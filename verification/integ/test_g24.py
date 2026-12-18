"""G2.4 integration cocotb: MATMUL chain to REQUANT. Seed 20261218."""

import os
import random
import sys
from pathlib import Path

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

from model.golden import vec as golden_vec
from model.golden.matmul import tile

RNG = random.Random(20261218)

R = int(os.environ.get("R", "4"))
C = int(os.environ.get("C", "4"))
CAP = {
    0: int(os.environ.get("CAP_A", "4096")),
    1: int(os.environ.get("CAP_W", "4096")),
    2: int(os.environ.get("CAP_ACC", "2048")),
    3: int(os.environ.get("CAP_O", "2048")),
}

OP_MATMUL = 0
CMP_ST_OK = 0
VEC_ST_OK = 0
VEC_OP_ADD_BIAS, VEC_OP_RELU, VEC_OP_REQUANT = 0, 1, 2
POISON = 0xBD
CYCLE_LIMIT = 2_000_000


class Mem:
    def __init__(self):
        self.buf = {r: bytearray(CAP[r]) for r in range(4)}

    def write_i32(self, region, addr, word):
        self.buf[region][addr : addr + 4] = int(word & 0xFFFFFFFF).to_bytes(4, "little")

    def read_i32(self, region, addr) -> int:
        return int.from_bytes(self.buf[region][addr : addr + 4], "little")

    def read_i8(self, region, addr) -> int:
        b = self.buf[region][addr]
        return b - 256 if b >= 128 else b


async def tick(dut):
    await RisingEdge(dut.clk)
    await Timer(1, unit="ns")


def idle_host(dut):
    dut.c3_req_valid.value = 0
    dut.c3_resp_ready.value = 0


def idle_cmp(dut):
    dut.cmp_cmd_valid.value = 0
    dut.cmp_resp_ready.value = 0


def idle_vec(dut):
    dut.vec_cmd_valid.value = 0
    dut.vec_resp_ready.value = 0


def assert_exclusive(dut):
    assert not (int(dut.cmp_cmd_valid.value) and int(dut.vec_cmd_valid.value)), (
        "client 2 shared: do not overlap compute and vector commands"
    )


async def reset_top(dut, mem: Mem):
    dut.rst_n.value = 0
    idle_host(dut)
    idle_cmp(dut)
    idle_vec(dut)
    dut.cmp_op.value = 0
    dut.cmp_a_base.value = 0
    dut.cmp_w_base.value = 0
    dut.cmp_c_base.value = 0
    dut.cmp_m.value = 0
    dut.cmp_n.value = 0
    dut.cmp_k.value = 0
    for _ in range(4):
        await tick(dut)
    dut.rst_n.value = 1
    for _ in range(8):
        await tick(dut)
        if int(dut.cmp_cmd_ready.value) and int(dut.vec_cmd_ready.value):
            return
    raise AssertionError("command ports not ready after reset")


async def host_xfer(dut, mem: Mem, region, addr, nbytes, *, write=False, wdata=0, wstrb=0, peek=False):
    dut.c3_region.value = region
    dut.c3_addr.value = addr
    dut.c3_write.value = int(write)
    dut.c3_wdata.value = wdata
    dut.c3_wstrb.value = wstrb
    dut.c3_nbytes.value = nbytes
    dut.c3_req_valid.value = 1
    await tick(dut)
    dut.c3_req_valid.value = 0
    if not int(dut.c3_resp_valid.value):
        for _ in range(CYCLE_LIMIT):
            await tick(dut)
            if int(dut.c3_resp_valid.value):
                break
        else:
            raise AssertionError("c3_resp_valid timeout")
    assert not int(dut.c3_error.value)
    if write:
        for k in range(nbytes):
            if wstrb & (1 << k):
                mem.buf[region][addr + k] = (wdata >> (8 * k)) & 0xFF
    elif not peek:
        got = int(dut.c3_rdata.value) & ((1 << (8 * nbytes)) - 1)
        exp = int.from_bytes(mem.buf[region][addr : addr + nbytes], "little")
        assert got == exp, (region, addr, nbytes, exp, got)
    dut.c3_resp_ready.value = 1
    await tick(dut)
    dut.c3_resp_ready.value = 0
    await tick(dut)


async def write_span(dut, mem: Mem, region, base, length):
    addr = base
    end = base + length
    while addr < end:
        chunk = min(8, end - addr)
        mask = (1 << chunk) - 1
        wdata = int.from_bytes(mem.buf[region][addr : addr + chunk], "little")
        await host_xfer(dut, mem, region, addr, chunk, write=True, wdata=wdata, wstrb=mask)
        addr += chunk


async def read_byte_host(dut, mem: Mem, region, addr) -> int:
    await host_xfer(dut, mem, region, addr, 1, write=False, peek=True)
    val = int(dut.c3_rdata.value) & 0xFF
    mem.buf[region][addr] = val
    return val


async def read_acc_hw(dut, mem: Mem, c_base, i, j, n):
    addr = c_base + 4 * (i * n + j)
    await host_xfer(dut, mem, 2, addr, 4, write=False, peek=True)
    word = int(dut.c3_rdata.value) & 0xFFFFFFFF
    mem.write_i32(2, addr, word)
    return word


async def run_cmp(dut, *, op, a_base, w_base, c_base, m, n, k, expect_status=CMP_ST_OK):
    assert_exclusive(dut)
    dut.cmp_op.value = op
    dut.cmp_a_base.value = a_base
    dut.cmp_w_base.value = w_base
    dut.cmp_c_base.value = c_base
    dut.cmp_m.value = m
    dut.cmp_n.value = n
    dut.cmp_k.value = k
    for _ in range(CYCLE_LIMIT):
        await tick(dut)
        if int(dut.cmp_cmd_ready.value):
            break
    else:
        raise AssertionError("cmp_cmd_ready timeout")
    dut.cmp_cmd_valid.value = 1
    await tick(dut)
    dut.cmp_cmd_valid.value = 0
    for _ in range(CYCLE_LIMIT):
        await tick(dut)
        if int(dut.cmp_resp_valid.value):
            break
    else:
        raise AssertionError("cmp_resp_valid timeout")
    status = int(dut.cmp_status.value)
    assert status == expect_status, f"cmp status {status} != {expect_status}"
    dut.cmp_resp_ready.value = 1
    await tick(dut)
    dut.cmp_resp_ready.value = 0
    await tick(dut)


async def run_vec(dut, *, op, m, n, acc_base, other_base, multiplier=0, shift=0, expect_status=VEC_ST_OK):
    assert_exclusive(dut)
    assert not int(dut.cmp_resp_valid.value), "finish compute before vector"
    dut.vec_op.value = op
    dut.vec_m.value = m
    dut.vec_n.value = n
    dut.vec_k.value = 0
    dut.vec_acc_base.value = acc_base
    dut.vec_other_base.value = other_base
    dut.vec_multiplier.value = multiplier
    dut.vec_shift.value = shift
    for _ in range(CYCLE_LIMIT):
        await tick(dut)
        if int(dut.vec_cmd_ready.value):
            break
    else:
        raise AssertionError("vec_cmd_ready timeout")
    dut.vec_cmd_valid.value = 1
    await tick(dut)
    dut.vec_cmd_valid.value = 0
    for _ in range(CYCLE_LIMIT):
        await tick(dut)
        if int(dut.vec_resp_valid.value):
            break
    else:
        raise AssertionError("vec_resp_valid timeout")
    status = int(dut.vec_status.value)
    assert status == expect_status, f"vec status {status} != {expect_status}"
    dut.vec_resp_ready.value = 1
    await tick(dut)
    dut.vec_resp_ready.value = 0
    await tick(dut)


def load_mat(mem: Mem, region, base, rows, row_len):
    for i, row in enumerate(rows):
        for t, val in enumerate(row):
            mem.buf[region][base + i * row_len + t] = val & 0xFF


def acc_addr(c_base, i, j, n):
    return c_base + 4 * (i * n + j)


def active_acc_addrs(c_base, m, n):
    return {acc_addr(c_base, i, j, n) for i in range(m) for j in range(n)}


def snapshot_inactive(mem: Mem, c_base, m, n):
    active = active_acc_addrs(c_base, m, n)
    snap = {}
    for i in range(R):
        for j in range(C):
            if i >= m or j >= n:
                addr = acc_addr(c_base, i, j, n)
                if addr in active:
                    continue
                snap[(i, j)] = bytes(mem.buf[2][addr : addr + 4])
    return snap


def check_inactive(mem: Mem, c_base, m, n, snap):
    for (i, j), before in snap.items():
        addr = acc_addr(c_base, i, j, n)
        assert bytes(mem.buf[2][addr : addr + 4]) == before, f"inactive ACC ({i},{j}) changed"


def golden_chain(a_rows, w_rows, bias_words, m, n, k):
    part = tile(a_rows, w_rows, R, C, m, n, k)
    flat = [part[i][j] for i in range(m) for j in range(n)]
    flat = golden_vec.add_bias(flat, bias_words, m, n)
    flat = golden_vec.relu(flat)
    return [golden_vec.requant(w, 1, 0) for w in flat]


@cocotb.test()
async def g24_chained_matmul_postprocess(dut):
    """2x2, k=3 MATMUL then ADD_BIAS, RELU, REQUANT (mul=1, shift=0)."""
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    mem = Mem()
    await reset_top(dut, mem)

    m, n, k = 2, 2, 3
    a_base, w_base, c_base = 0, 128, 0
    bias_base, o_base = 512, 0

    a_rows = [[RNG.randint(-15, 15) for _ in range(k)] for _ in range(m)]
    w_rows = [[RNG.randint(-15, 15) for _ in range(n)] for _ in range(k)]
    bias_words = [RNG.randint(-8, 8) for _ in range(n)]

    for i in range(R):
        for j in range(C):
            addr = acc_addr(c_base, i, j, n)
            for b in range(4):
                mem.buf[2][addr + b] = POISON
    inactive_before = snapshot_inactive(mem, c_base, m, n)

    load_mat(mem, 0, a_base, a_rows, k)
    load_mat(mem, 1, w_base, w_rows, n)
    for j, b in enumerate(bias_words):
        mem.write_i32(1, bias_base + 4 * j, b & 0xFFFFFFFF)

    await write_span(dut, mem, 2, c_base, 4 * R * n)
    await write_span(dut, mem, 0, a_base, m * k)
    await write_span(dut, mem, 1, w_base, k * n)
    await write_span(dut, mem, 1, bias_base, 4 * n)

    await run_cmp(
        dut, op=OP_MATMUL, a_base=a_base, w_base=w_base, c_base=c_base, m=m, n=n, k=k
    )
    assert_exclusive(dut)

    part = tile(a_rows, w_rows, R, C, m, n, k)
    for i in range(m):
        for j in range(n):
            got = await read_acc_hw(dut, mem, c_base, i, j, n)
            assert got == part[i][j], (i, j, got, part[i][j])
    check_inactive(mem, c_base, m, n, inactive_before)

    await run_vec(dut, op=VEC_OP_ADD_BIAS, m=m, n=n, acc_base=c_base, other_base=bias_base)
    await run_vec(dut, op=VEC_OP_RELU, m=m, n=n, acc_base=c_base, other_base=0)
    await run_vec(
        dut,
        op=VEC_OP_REQUANT,
        m=m,
        n=n,
        acc_base=c_base,
        other_base=o_base,
        multiplier=1,
        shift=0,
    )

    expect_o = golden_chain(a_rows, w_rows, bias_words, m, n, k)
    for idx, exp in enumerate(expect_o):
        row, col = divmod(idx, n)
        addr = o_base + row * n + col
        got = await read_byte_host(dut, mem, 3, addr)
        signed = got - 256 if got >= 128 else got
        assert signed == exp, (row, col, signed, exp)

    check_inactive(mem, c_base, m, n, inactive_before)

@cocotb.test()
async def flagship_local_memory(dut):
    """Full 13x259x11 reduction with intermediate sums and guarded outputs."""
    from sw.workloads.flagship import build_workload
    work = build_workload()
    cocotb.start_soon(Clock(dut.clk, 10, unit='ns').start())
    mem = Mem()
    await reset_top(dut, mem)
    for row in range(0, 13, R):
        for col in range(0, 11, C):
            m, n = min(R, 13-row), min(C, 11-col)
            c_base, o_base, bias_base = 64, 64, 3072
            for region, base, length in ((2,c_base-8,m*n*4+16),(3,o_base-8,m*n+16)):
                mem.buf[region][base:base+length] = bytes([POISON])*length
                await write_span(dut, mem, region, base, length)
            for offset in (0, 256):
                k = min(256,259-offset)
                aa = [r[offset:offset+k] for r in work['a'][row:row+m]]
                ww = [r[col:col+n] for r in work['w'][offset:offset+k]]
                load_mat(mem,0,0,aa,k)
                load_mat(mem,1,0,ww,n)
                # Poison bytes beyond the active packed operands.
                for region, count in ((0,m*k),(1,k*n)):
                    mem.buf[region][count:count+8] = bytes([POISON])*8
                    await write_span(dut,mem,region,0,count+8)
                await run_cmp(dut,op=int(offset != 0),a_base=0,w_base=0,c_base=c_base,m=m,n=n,k=k)
                for i in range(m):
                    for j in range(n):
                        expected = sum(work['a'][row+i][p]*work['w'][p][col+j] for p in range(offset+k)) & 0xffffffff
                        assert await read_acc_hw(dut,mem,c_base,i,j,n) == expected
            for j in range(n):
                mem.write_i32(1,bias_base+4*j,work['bias'][col+j])
            await write_span(dut,mem,1,bias_base,4*n)
            await run_vec(dut,op=VEC_OP_ADD_BIAS,m=m,n=n,acc_base=c_base,other_base=bias_base)
            await run_vec(dut,op=VEC_OP_RELU,m=m,n=n,acc_base=c_base,other_base=0)
            await run_vec(dut,op=VEC_OP_REQUANT,m=m,n=n,acc_base=c_base,other_base=o_base,multiplier=work['multiplier'],shift=work['shift'])
            for i in range(m):
                for j in range(n):
                    word = (sum(work['a'][row+i][p]*work['w'][p][col+j] for p in range(259))+work['bias'][col+j]) & 0xffffffff
                    signed = word-(1<<32) if word & (1<<31) else word
                    product = max(0,signed)*work['multiplier']
                    shift = work['shift']
                    expected = min(127,(product+(1<<(shift-1)))>>shift if shift else product)
                    assert await read_byte_host(dut,mem,3,o_base+i*n+j) == expected
            for region,base,count in ((2,c_base,4*m*n),(3,o_base,m*n)):
                for address in list(range(base-8,base))+list(range(base+count,base+count+8)):
                    assert await read_byte_host(dut,mem,region,address) == POISON
