"""TPU-G31-SEQ-V06-PREP sequencer cocotb (prepared, not executed)."""

import os
import sys
from pathlib import Path

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

from sw.assembler.encode import (
    disassemble,
    encode_halt,
    encode_load,
    encode_matmul,
    encode_matmul_acc,
    encode_requant,
    encode_sync,
    pack,
    unpack,
)
from sw.assembler.isa import load_isa, opcode

R = int(os.environ.get("R", "8"))
C = int(os.environ.get("C", "8"))

ST_OK = 0
ST_BAD_OPCODE = 1
ST_BAD_FIELD = 2
ST_DMA_READ = 5

CYCLE_LIMIT = 200_000


def blob_to_imem_word(blob: bytes) -> int:
    assert len(blob) == 16
    return int.from_bytes(blob, "little")


class InstrMem:
    def __init__(self):
        self.words: dict[int, int] = {}

    def load(self, blobs: list[bytes]) -> None:
        self.words.clear()
        for idx, blob in enumerate(blobs):
            self.words[idx] = blob_to_imem_word(blob)


def idle_engines(dut):
    dut.cmp_cmd_ready.value = 1
    dut.cmp_resp_ready.value = 0
    dut.vec_cmd_ready.value = 1
    dut.vec_resp_ready.value = 0
    dut.dma_cmd_ready.value = 1
    dut.dma_resp_ready.value = 0


async def imem_serve(dut, imem: InstrMem):
    while True:
        addr = int(dut.imem_addr.value) & 0xFF
        dut.imem_rdata.value = imem.words.get(addr, 0)
        await RisingEdge(dut.clk)


async def tick(dut):
    await RisingEdge(dut.clk)
    await Timer(1, unit="ns")


async def reset_seq(dut, imem: InstrMem):
    dut.rst_n.value = 0
    dut.start.value = 0
    dut.program_length.value = 0
    idle_engines(dut)
    dut.imem_rdata.value = 0
    await tick(dut)
    dut.rst_n.value = 1
    await tick(dut)
    cocotb.start_soon(imem_serve(dut, imem))


async def pulse_start(dut, program_length: int):
    assert 1 <= program_length <= 256
    dut.program_length.value = program_length
    dut.start.value = 1
    await tick(dut)
    dut.start.value = 0


async def wait_done(dut, *, cycles=CYCLE_LIMIT):
    for _ in range(cycles):
        await tick(dut)
        if int(dut.done.value):
            assert not int(dut.error.value), "done and error both set"
            assert not int(dut.busy.value), "busy after done"
            return
        if int(dut.error.value):
            raise AssertionError("unexpected error before done")
    raise AssertionError("done timeout")


async def wait_fault(dut, *, expect_code: int | set[int], expect_pc: int, cycles=CYCLE_LIMIT):
    codes = {expect_code} if isinstance(expect_code, int) else set(expect_code)
    cmp_issued = False
    for _ in range(cycles):
        await tick(dut)
        if int(dut.cmp_cmd_valid.value) and int(dut.cmp_cmd_ready.value):
            cmp_issued = True
        if int(dut.error.value):
            got = int(dut.fault_code.value)
            assert got in codes, (codes, got, int(dut.fault_pc.value))
            assert int(dut.fault_pc.value) == expect_pc, (
                expect_pc,
                int(dut.fault_pc.value),
            )
            assert not int(dut.done.value), "done and error both set"
            assert not int(dut.busy.value), "busy after fault"
            return cmp_issued
    raise AssertionError("fault timeout")


async def accept_cmp_and_resp(dut, *, expect_op: int, fields: dict | None = None):
    for _ in range(CYCLE_LIMIT):
        await tick(dut)
        if int(dut.cmp_cmd_valid.value) and int(dut.cmp_cmd_ready.value):
            break
    else:
        raise AssertionError("cmp_cmd_valid never accepted")
    got_op = int(dut.cmp_op.value)
    assert got_op == expect_op, (got_op, expect_op)
    if fields is not None:
        for key, val in fields.items():
            sig = getattr(dut, key)
            assert int(sig.value) == val, (key, int(sig.value), val)
    dut.cmp_resp_ready.value = 1
    dut.cmp_resp_valid.value = 1
    dut.cmp_status.value = ST_OK
    await tick(dut)
    dut.cmp_resp_valid.value = 0
    dut.cmp_resp_ready.value = 0


async def accept_vec_and_resp(dut, *, expect_op: int, fields: dict | None = None):
    for _ in range(CYCLE_LIMIT):
        await tick(dut)
        if int(dut.vec_cmd_valid.value) and int(dut.vec_cmd_ready.value):
            break
    else:
        raise AssertionError("vec_cmd_valid never accepted")
    assert int(dut.vec_op.value) == expect_op
    if fields is not None:
        for key, val in fields.items():
            assert int(getattr(dut, key).value) == val, (key, val)
    assert int(dut.vec_multiplier.value) == 0
    assert int(dut.vec_shift.value) == 0
    dut.vec_resp_ready.value = 1
    dut.vec_resp_valid.value = 1
    dut.vec_status.value = ST_OK
    await tick(dut)
    dut.vec_resp_valid.value = 0
    dut.vec_resp_ready.value = 0


async def accept_dma_and_resp(dut, *, expect_store: int, expect_fields: dict, status: int = ST_OK):
    for _ in range(CYCLE_LIMIT):
        await tick(dut)
        if int(dut.dma_cmd_valid.value) and int(dut.dma_cmd_ready.value):
            break
    else:
        raise AssertionError("dma_cmd_valid never accepted")
    assert int(dut.dma_store.value) == expect_store
    for key, val in expect_fields.items():
        assert int(getattr(dut, key).value) == val, (key, val)
    dut.dma_resp_ready.value = 1
    dut.dma_resp_valid.value = 1
    dut.dma_status.value = status
    await tick(dut)
    dut.dma_resp_valid.value = 0
    dut.dma_resp_ready.value = 0


@cocotb.test()
async def seq_round_trip_halt(dut):
    """HALT record round-trips through disassemble; single-instruction program completes."""
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    halt_b = encode_halt()
    assert disassemble(halt_b)["opcode"] == "HALT"
    assert halt_b == encode_halt()
    imem = InstrMem()
    imem.load([halt_b])
    await reset_seq(dut, imem)
    await pulse_start(dut, 1)
    await wait_done(dut)


@cocotb.test()
async def seq_sync_then_halt(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    imem = InstrMem()
    imem.load([encode_sync(), encode_halt()])
    await reset_seq(dut, imem)
    await pulse_start(dut, 2)
    await wait_done(dut)


@cocotb.test()
async def seq_missing_halt(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    imem = InstrMem()
    imem.load([encode_sync()])
    await reset_seq(dut, imem)
    await pulse_start(dut, 1)
    await wait_fault(dut, expect_code=ST_BAD_FIELD, expect_pc=1)


@cocotb.test()
async def seq_bad_opcode(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    bad = pack(0x03, 0, 0, 0, 0, 0, 0)
    imem = InstrMem()
    imem.load([bad, encode_halt()])
    await reset_seq(dut, imem)
    await pulse_start(dut, 2)
    await wait_fault(dut, expect_code=ST_BAD_OPCODE, expect_pc=0)


@cocotb.test()
async def seq_matmul_op0_retires(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    mat = encode_matmul(2, 2, 2, 0, 0, 0, rows=R, cols=C)
    fields = disassemble(mat)
    imem = InstrMem()
    imem.load([mat, encode_halt()])
    await reset_seq(dut, imem)
    await pulse_start(dut, 2)
    cocotb.start_soon(
        accept_cmp_and_resp(
            dut,
            expect_op=0,
            fields={
                "cmp_m": fields["m"],
                "cmp_n": fields["n"],
                "cmp_k": fields["k"],
                "cmp_a_base": fields["a_off"],
                "cmp_w_base": fields["w_off"],
                "cmp_c_base": fields["acc_off"],
            },
        )
    )
    await wait_done(dut)


@cocotb.test()
async def seq_matmul_acc_op1(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    mat = encode_matmul_acc(1, 1, 1, 0, 0, 4, rows=R, cols=C)
    imem = InstrMem()
    imem.load([mat, encode_halt()])
    await reset_seq(dut, imem)
    await pulse_start(dut, 2)
    cocotb.start_soon(accept_cmp_and_resp(dut, expect_op=1))
    await wait_done(dut)


@cocotb.test()
async def seq_matmul_k_zero_no_cmp_issue(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    isa = load_isa()
    bad_gemm = pack(opcode("MATMUL", isa), 0, 2, 2, 0, 0, 0)
    imem = InstrMem()
    imem.load([bad_gemm, encode_halt()])
    await reset_seq(dut, imem)
    await pulse_start(dut, 2)
    issued = await wait_fault(dut, expect_code={ST_BAD_FIELD, 3}, expect_pc=0)
    assert not issued, "cmp_cmd_valid must not pulse on k=0"


@cocotb.test()
async def seq_requant_issues_vec(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    acc_off, o_off = 8, 16
    rq = encode_requant(1, 1, acc_off, o_off, rows=R, cols=C)
    fl = disassemble(rq)
    imem = InstrMem()
    imem.load([rq, encode_halt()])
    await reset_seq(dut, imem)
    await pulse_start(dut, 2)
    cocotb.start_soon(
        accept_vec_and_resp(
            dut,
            expect_op=2,
            fields={
                "vec_acc_base": fl["acc_off"],
                "vec_other_base": fl["o_off"],
            },
        )
    )
    await wait_done(dut)


@cocotb.test()
async def seq_load_dma_nbytes(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    nbytes = 128
    load_b = encode_load(0, 0x1000, 0, nbytes)
    fl = disassemble(load_b)
    imem = InstrMem()
    imem.load([load_b, encode_halt()])
    await reset_seq(dut, imem)
    await pulse_start(dut, 2)
    m_lo, n_hi = unpack(load_b)[2], unpack(load_b)[3]
    expect_nbytes = (n_hi << 16) | m_lo
    assert expect_nbytes == fl["nbytes"] == nbytes
    cocotb.start_soon(
        accept_dma_and_resp(
            dut,
            expect_store=0,
            expect_fields={
                "dma_region": fl["region"],
                "dma_ext_addr": fl["ext"],
                "dma_local": fl["local"],
                "dma_nbytes": nbytes,
            },
        )
    )
    await wait_done(dut)


@cocotb.test()
async def seq_dma_status_maps_fault(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    load_b = encode_load(0, 0, 0, 64)
    imem = InstrMem()
    imem.load([load_b, encode_halt()])
    await reset_seq(dut, imem)
    await pulse_start(dut, 2)
    fl = disassemble(load_b)

    async def dma_fault():
        await accept_dma_and_resp(
            dut,
            expect_store=0,
            expect_fields={
                "dma_region": fl["region"],
                "dma_ext_addr": fl["ext"],
                "dma_local": fl["local"],
                "dma_nbytes": fl["nbytes"],
            },
            status=ST_DMA_READ,
        )

    cocotb.start_soon(dma_fault())
    await wait_fault(dut, expect_code=ST_DMA_READ, expect_pc=0)