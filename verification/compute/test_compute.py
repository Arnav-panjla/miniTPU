"""V04 compute controller via tpu_g2_top. Scoreboard seed 20261218."""

import os
import random
import sys
from pathlib import Path

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

from model.golden.matmul import add_i32, tile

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
OP_MATMUL_ACC = 1
ST_OK = 0
ST_BAD_FIELD = 2
ST_RANGE = 3
ST_ALIGN = 4
POISON = 0xBD
CYCLE_LIMIT = 500_000


class MemScoreboard:
    def __init__(self):
        self.mem = {r: bytearray(CAP[r]) for r in range(4)}

    def poke_byte(self, region, addr, val):
        self.mem[region][addr] = val & 0xFF

    def poke_acc_i32(self, c_base, i, j, n, val):
        addr = c_base + 4 * (i * n + j)
        self.mem[2][addr : addr + 4] = int(val & 0xFFFFFFFF).to_bytes(4, "little")

    def peek_acc_i32(self, c_base, i, j, n):
        addr = c_base + 4 * (i * n + j)
        return int.from_bytes(self.mem[2][addr : addr + 4], "little")

    def load_a(self, base, a_rows, m, k):
        for i in range(m):
            for t in range(k):
                self.mem[0][base + i * k + t] = a_rows[i][t] & 0xFF

    def load_w(self, base, w_rows, k, n):
        for t in range(k):
            for j in range(n):
                self.mem[1][base + t * n + j] = w_rows[t][j] & 0xFF


async def tick(dut):
    await RisingEdge(dut.clk)
    await Timer(1, unit="ns")


def idle_host(dut):
    dut.c3_req_valid.value = 0
    dut.c3_resp_ready.value = 0
    dut.c3_region.value = 0
    dut.c3_addr.value = 0
    dut.c3_write.value = 0
    dut.c3_wdata.value = 0
    dut.c3_wstrb.value = 0
    dut.c3_nbytes.value = 0


def idle_cmd(dut):
    dut.cmd_valid.value = 0
    dut.resp_ready.value = 0


async def reset_top(dut, sb: MemScoreboard):
    dut.rst_n.value = 0
    idle_host(dut)
    idle_cmd(dut)
    dut.op.value = 0
    dut.a_base.value = 0
    dut.w_base.value = 0
    dut.c_base.value = 0
    dut.m.value = 0
    dut.n.value = 0
    dut.k.value = 0
    for _ in range(4):
        await tick(dut)
    dut.rst_n.value = 1
    for _ in range(8):
        await tick(dut)
        if int(dut.cmd_ready.value):
            return
    raise AssertionError("cmd_ready low after reset")


async def write_span(dut, sb: MemScoreboard, region, base, length):
    addr = base
    end = base + length
    while addr < end:
        chunk = min(8, end - addr)
        mask = (1 << chunk) - 1
        wdata = int.from_bytes(sb.mem[region][addr : addr + chunk], "little")
        await host_xfer(dut, sb, region, addr, chunk, write=True, wdata=wdata, wstrb=mask)
        addr += chunk


async def sync_spad_a(dut, sb, base, m, k):
    await write_span(dut, sb, 0, base, m * k)


async def sync_spad_w(dut, sb, base, k, n):
    await write_span(dut, sb, 1, base, k * n)


async def stage_gemm(dut, sb, a_base, w_base, a_rows, w_rows, m, k, n):
    sb.load_a(a_base, a_rows, m, k)
    sb.load_w(w_base, w_rows, k, n)
    await sync_spad_a(dut, sb, a_base, m, k)
    await sync_spad_w(dut, sb, w_base, k, n)


async def sync_spad_acc_poison(dut, sb, c_base, n):
    for i in range(R):
        for j in range(C):
            addr = c_base + 4 * (i * n + j)
            await write_span(dut, sb, 2, addr, 4)


async def read_acc_from_hw(dut, sb, c_base, m, n):
    for i in range(m):
        for j in range(n):
            addr = c_base + 4 * (i * n + j)
            await host_xfer(dut, sb, 2, addr, 4, write=False, peek=True)
            sb.mem[2][addr : addr + 4] = (int(dut.c3_rdata.value) & 0xFFFFFFFF).to_bytes(4, "little")


async def host_xfer(dut, sb: MemScoreboard, region, addr, nbytes, *, write=False, wdata=0, wstrb=0, peek=False):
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
                sb.mem[region][addr + k] = (wdata >> (8 * k)) & 0xFF
    else:
        got = int(dut.c3_rdata.value) & ((1 << (8 * nbytes)) - 1)
        if not peek:
            exp = int.from_bytes(sb.mem[region][addr : addr + nbytes], "little")
            assert got == exp, (region, addr, nbytes, exp, got)
    dut.c3_resp_ready.value = 1
    await tick(dut)
    dut.c3_resp_ready.value = 0
    await tick(dut)


async def host_write_byte(dut, sb, region, addr, val):
    await host_xfer(dut, sb, region, addr, 1, write=True, wdata=val, wstrb=1)


async def host_read_byte(dut, sb, region, addr) -> int:
    await host_xfer(dut, sb, region, addr, 1, write=False)
    return sb.mem[region][addr]


async def run_cmd(dut, sb, *, op, a_base, w_base, c_base, m, n, k, expect_status=ST_OK):
    dut.cmd_valid.value = 0
    dut.op.value = op
    dut.a_base.value = a_base
    dut.w_base.value = w_base
    dut.c_base.value = c_base
    dut.m.value = m
    dut.n.value = n
    dut.k.value = k
    for _ in range(CYCLE_LIMIT):
        await tick(dut)
        if int(dut.cmd_ready.value):
            break
    else:
        raise AssertionError("cmd_ready timeout")
    dut.cmd_valid.value = 1
    await tick(dut)
    dut.cmd_valid.value = 0
    for _ in range(CYCLE_LIMIT):
        await tick(dut)
        if int(dut.resp_valid.value):
            break
    else:
        raise AssertionError("resp_valid timeout")
    status = int(dut.status.value)
    assert status == expect_status, f"status {status} != {expect_status}"
    dut.resp_ready.value = 1
    await tick(dut)
    dut.resp_ready.value = 0
    await tick(dut)
    return status


def expect_acc(sb, c_base, m, n, a_rows, w_rows, *, acc_mode=OP_MATMUL, prior=None):
    part = tile(a_rows, w_rows, R, C, m, n, len(w_rows))
    for i in range(R):
        for j in range(C):
            addr = c_base + 4 * (i * n + j)
            if i < m and j < n:
                if acc_mode == OP_MATMUL_ACC and prior is not None:
                    want = add_i32(prior[i][j], part[i][j])
                else:
                    want = part[i][j]
                got = int.from_bytes(sb.mem[2][addr : addr + 4], "little")
                assert got == want, f"ACC ({i},{j}) got={got} want={want}"
            elif prior is not None:
                old = prior_bytes(sb, c_base, m, n, i, j)
                cur = bytes(sb.mem[2][addr : addr + 4])
                assert cur == old, f"inactive lane ({i},{j}) touched"


def prior_bytes(sb, c_base, m, n, i, j):
    addr = c_base + 4 * (i * n + j)
    return bytes(sb.mem[2][addr : addr + 4])


async def boot(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    sb = MemScoreboard()
    await reset_top(dut, sb)
    return sb


def make_a(m, k, fn):
    return [[fn(i, t) for t in range(k)] for i in range(m)]


def make_w(k, n, fn):
    return [[fn(t, j) for j in range(n)] for t in range(k)]


@cocotb.test()
async def directed_2x2(dut):
    sb = await boot(dut)
    m, n, k = 2, 2, 2
    a = [[1, 2], [3, 4]]
    w = [[5, 6], [7, 8]]
    await stage_gemm(dut, sb, 0, 0, a, w, m, k, n)
    await run_cmd(dut, sb, op=OP_MATMUL, a_base=0, w_base=0, c_base=0, m=m, n=n, k=k)
    await read_acc_from_hw(dut, sb, 0, m, n)
    expect_acc(sb, 0, m, n, a, w)


@cocotb.test()
async def identity_k1(dut):
    sb = await boot(dut)
    m, n, k = 2, 2, 1
    a = [[3, 0], [0, 5]]
    w = [[1, 2]]
    await stage_gemm(dut, sb, 0, 0, a, w, m, k, n)
    await run_cmd(dut, sb, op=OP_MATMUL, a_base=0, w_base=0, c_base=0, m=m, n=n, k=k)
    await read_acc_from_hw(dut, sb, 0, m, n)
    expect_acc(sb, 0, m, n, a, w)


@cocotb.test()
async def zero_matrix(dut):
    sb = await boot(dut)
    m, n, k = R, C, 3
    a = make_a(m, k, lambda _i, _t: 0)
    w = make_w(k, n, lambda _t, _j: 0)
    await stage_gemm(dut, sb, 0, 0, a, w, m, k, n)
    await run_cmd(dut, sb, op=OP_MATMUL, a_base=0, w_base=0, c_base=0, m=m, n=n, k=k)
    await read_acc_from_hw(dut, sb, 0, m, n)
    expect_acc(sb, 0, m, n, a, w)


@cocotb.test()
async def alternating_signs(dut):
    sb = await boot(dut)
    m, n, k = 3, 3, 3
    a = make_a(m, k, lambda i, t: (-1) ** (i + t))
    w = make_w(k, n, lambda t, j: (-1) ** (t + j))
    await stage_gemm(dut, sb, 0, 0, a, w, m, k, n)
    await run_cmd(dut, sb, op=OP_MATMUL, a_base=0, w_base=0, c_base=0, m=m, n=n, k=k)
    await read_acc_from_hw(dut, sb, 0, m, n)
    expect_acc(sb, 0, m, n, a, w)


@cocotb.test()
async def int8_extremes(dut):
    sb = await boot(dut)
    m, n, k = 2, 2, 2
    vals = [127, -128]
    a = make_a(m, k, lambda i, t: vals[(i + t) % 2])
    w = make_w(k, n, lambda t, j: vals[(t + j) % 2])
    a_u = [[v & 0xFF for v in row] for row in a]
    w_u = [[v & 0xFF for v in row] for row in w]
    await stage_gemm(dut, sb, 0, 0, a_u, w_u, m, k, n)
    await run_cmd(dut, sb, op=OP_MATMUL, a_base=0, w_base=0, c_base=0, m=m, n=n, k=k)
    await read_acc_from_hw(dut, sb, 0, m, n)
    expect_acc(sb, 0, m, n, a, w)


@cocotb.test()
async def partial_mn_poison(dut):
    sb = await boot(dut)
    m, n, k = 2, 3, 2
    c_base = 0
    for i in range(R):
        for j in range(C):
            addr = c_base + 4 * (i * n + j)
            for b in range(4):
                sb.mem[2][addr + b] = POISON
    prior = [[int.from_bytes(prior_bytes(sb, c_base, m, n, i, j), "little") for j in range(C)] for i in range(R)]
    a = make_a(m, k, lambda i, t: RNG.randint(-9, 9))
    w = make_w(k, n, lambda t, j: RNG.randint(-9, 9))
    await sync_spad_acc_poison(dut, sb, c_base, n)
    await stage_gemm(dut, sb, 0, 0, a, w, m, k, n)
    await run_cmd(dut, sb, op=OP_MATMUL, a_base=0, w_base=0, c_base=c_base, m=m, n=n, k=k)
    await read_acc_from_hw(dut, sb, c_base, m, n)
    expect_acc(sb, c_base, m, n, a, w, prior=prior)


@cocotb.test()
async def repeated_tile(dut):
    sb = await boot(dut)
    m, n, k = 2, 2, 2
    a = make_a(m, k, lambda i, t: i + t + 1)
    w = make_w(k, n, lambda t, j: t + j + 1)
    await stage_gemm(dut, sb, 0, 0, a, w, m, k, n)
    await run_cmd(dut, sb, op=OP_MATMUL, a_base=0, w_base=0, c_base=0, m=m, n=n, k=k)
    await read_acc_from_hw(dut, sb, 0, m, n)
    await run_cmd(dut, sb, op=OP_MATMUL, a_base=0, w_base=0, c_base=0, m=m, n=n, k=k)
    await read_acc_from_hw(dut, sb, 0, m, n)
    expect_acc(sb, 0, m, n, a, w)


@cocotb.test()
async def two_chunk_matmul_acc(dut):
    sb = await boot(dut)
    m, n, k_chunk = 2, 2, 2
    k_total = 4
    a_full = make_a(m, k_total, lambda i, t: (i + 1) * (t + 1))
    w_full = make_w(k_total, n, lambda t, j: t + j + 2)
    await stage_gemm(dut, sb, 0, 0, [row[:k_chunk] for row in a_full], w_full[:k_chunk], m, k_chunk, n)
    await run_cmd(dut, sb, op=OP_MATMUL, a_base=0, w_base=0, c_base=0, m=m, n=n, k=k_chunk)
    await read_acc_from_hw(dut, sb, 0, m, n)
    a2_base = m * k_chunk
    w2_base = k_chunk * n
    await stage_gemm(
        dut,
        sb,
        a2_base,
        w2_base,
        [row[k_chunk:] for row in a_full],
        w_full[k_chunk:],
        m,
        k_chunk,
        n,
    )
    await run_cmd(
        dut,
        sb,
        op=OP_MATMUL_ACC,
        a_base=a2_base,
        w_base=w2_base,
        c_base=0,
        m=m,
        n=n,
        k=k_chunk,
    )
    await read_acc_from_hw(dut, sb, 0, m, n)
    expect_acc(sb, 0, m, n, a_full, w_full)


@cocotb.test()
async def illegal_m_k_align(dut):
    sb = await boot(dut)
    marker_addr = 16
    await host_write_byte(dut, sb, 2, marker_addr, 0xAB)
    before = sb.mem[2][marker_addr]
    await run_cmd(
        dut,
        sb,
        op=OP_MATMUL,
        a_base=0,
        w_base=0,
        c_base=0,
        m=0,
        n=1,
        k=1,
        expect_status=ST_RANGE,
    )
    await run_cmd(
        dut,
        sb,
        op=OP_MATMUL,
        a_base=0,
        w_base=0,
        c_base=0,
        m=R + 1,
        n=1,
        k=1,
        expect_status=ST_RANGE,
    )
    assert sb.mem[2][marker_addr] == before
    await run_cmd(
        dut,
        sb,
        op=OP_MATMUL,
        a_base=0,
        w_base=0,
        c_base=0,
        m=1,
        n=1,
        k=0,
        expect_status=ST_RANGE,
    )
    assert sb.mem[2][marker_addr] == before
    await run_cmd(
        dut,
        sb,
        op=OP_MATMUL,
        a_base=0,
        w_base=0,
        c_base=2,
        m=1,
        n=1,
        k=1,
        expect_status=ST_ALIGN,
    )
    assert sb.mem[2][marker_addr] == before