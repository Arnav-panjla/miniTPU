"""TPU-G34-TEST-PREP independent tpu_top cocotb (prepared, not executed).

Small DDR-backed LOAD → MATMUL 1×1×1 smoke, not the 13×259 flagship.
Illegal START / busy CSR rules are covered in verification/csr/test_csr.py.
"""

from __future__ import annotations

import os
import sys
from pathlib import Path

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer
from cocotbext.axi import AxiReadBus, AxiWriteBus
from cocotbext.axi.axi_ram import AxiRamRead, AxiRamWrite
from cocotbext.axi.memory import Memory

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

from sw.assembler.encode import encode_halt, encode_load, encode_matmul

R = int(os.environ.get("R", "8"))
C = int(os.environ.get("C", "8"))

CLK_NS = 10
MEM_SIZE = 1 << 24
AXI_TIMEOUT = 500
CYCLE_LIMIT = 5_000_000

RESP_OKAY = 0

A_CTRL = 0x0000_0010
A_STATUS = 0x0000_0014
A_PROG = 0x0000_0018
A_IMEM = 0x0000_1000

REGION_A = 0
REGION_W = 1
REGION_ACC = 2

EXT_A = 0x0000_1000
EXT_W = 0x0000_1100


def _idle_lite(dut):
    dut.s_axi_awaddr.value = 0
    dut.s_axi_awprot.value = 0
    dut.s_axi_awvalid.value = 0
    dut.s_axi_wdata.value = 0
    dut.s_axi_wstrb.value = 0
    dut.s_axi_wvalid.value = 0
    dut.s_axi_bready.value = 1
    dut.s_axi_araddr.value = 0
    dut.s_axi_arprot.value = 0
    dut.s_axi_arvalid.value = 0
    dut.s_axi_rready.value = 1


def _idle_c3(dut):
    dut.c3_req_valid.value = 0
    dut.c3_resp_ready.value = 0
    dut.c3_region.value = 0
    dut.c3_addr.value = 0
    dut.c3_write.value = 0
    dut.c3_wdata.value = 0
    dut.c3_wstrb.value = 0
    dut.c3_nbytes.value = 0


async def tick(dut):
    await RisingEdge(dut.clk)
    await Timer(1, unit="ns")


async def axi_write(dut, addr: int, data: int, wstrb: int = 0xF):
    dut.s_axi_awaddr.value = addr & 0xFFFF_FFFF
    dut.s_axi_awvalid.value = 1
    dut.s_axi_wdata.value = data & 0xFFFF_FFFF
    dut.s_axi_wstrb.value = wstrb & 0xF
    dut.s_axi_wvalid.value = 1
    dut.s_axi_bready.value = 1
    for _ in range(AXI_TIMEOUT):
        await RisingEdge(dut.clk)
        if int(dut.s_axi_awready.value) and int(dut.s_axi_wready.value):
            break
    else:
        raise AssertionError("AXI-Lite write address/data timeout")
    dut.s_axi_awvalid.value = 0
    dut.s_axi_wvalid.value = 0
    for _ in range(AXI_TIMEOUT):
        await RisingEdge(dut.clk)
        if int(dut.s_axi_bvalid.value):
            break
    else:
        raise AssertionError("AXI-Lite BVALID timeout")
    assert int(dut.s_axi_bresp.value) == RESP_OKAY
    await tick(dut)


async def axi_read(dut, addr: int) -> int:
    dut.s_axi_araddr.value = addr & 0xFFFF_FFFF
    dut.s_axi_arvalid.value = 1
    dut.s_axi_rready.value = 1
    for _ in range(AXI_TIMEOUT):
        await RisingEdge(dut.clk)
        if int(dut.s_axi_arready.value):
            break
    else:
        raise AssertionError("AXI-Lite ARREADY timeout")
    dut.s_axi_arvalid.value = 0
    for _ in range(AXI_TIMEOUT):
        await RisingEdge(dut.clk)
        if int(dut.s_axi_rvalid.value):
            break
    else:
        raise AssertionError("AXI-Lite RVALID timeout")
    assert int(dut.s_axi_rresp.value) == RESP_OKAY
    data = int(dut.s_axi_rdata.value)
    await tick(dut)
    return data


async def write_instruction(dut, pc: int, blob: bytes):
    assert len(blob) == 16
    base = A_IMEM + pc * 16
    for lane in range(4):
        word = int.from_bytes(blob[lane * 4 : lane * 4 + 4], "little")
        await axi_write(dut, base + lane * 4, word)


async def setup_axi_mem(dut):
    mem = Memory(MEM_SIZE)
    rbus = AxiReadBus.from_prefix(dut, "m_axi")
    wbus = AxiWriteBus.from_prefix(dut, "m_axi")
    AxiRamRead(
        bus=rbus,
        clock=dut.clk,
        reset=dut.rst_n,
        reset_active_level=False,
        size=mem.size,
        mem=mem.mem,
    )
    AxiRamWrite(
        bus=wbus,
        clock=dut.clk,
        reset=dut.rst_n,
        reset_active_level=False,
        size=mem.size,
        mem=mem.mem,
    )
    return mem


async def host_read_acc(dut, addr: int = 0) -> int:
    dut.c3_region.value = REGION_ACC
    dut.c3_addr.value = addr
    dut.c3_write.value = 0
    dut.c3_nbytes.value = 4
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
    word = int(dut.c3_rdata.value) & 0xFFFF_FFFF
    dut.c3_resp_ready.value = 1
    await tick(dut)
    dut.c3_resp_ready.value = 0
    return word


async def wait_done(dut):
    for _ in range(CYCLE_LIMIT):
        status = await axi_read(dut, A_STATUS)
        if status & 0x4:
            fault = await axi_read(dut, 0x0000_001C)
            raise AssertionError(f"sequencer ERROR, fault_code={fault:#x}")
        if (status & 0x2) and not (status & 0x1):
            return
        await tick(dut)
    raise TimeoutError("DONE timeout")


def build_program() -> list[bytes]:
    return [
        encode_load(REGION_A, EXT_A, 0, 8),
        encode_load(REGION_W, EXT_W, 0, 8),
        encode_matmul(1, 1, 1, rows=R, cols=C),
        encode_halt(),
    ]


@cocotb.test()
async def test_ddr_load_matmul_1x1(dut):
    """LOAD A/W from AXI4 memory, MATMUL 1×1×1, read ACC via c3 host port."""
    cocotb.start_soon(Clock(dut.clk, CLK_NS, unit="ns").start())
    _idle_lite(dut)
    _idle_c3(dut)
    dut.rst_n.value = 0
    await Timer(50, unit="ns")
    dut.rst_n.value = 1
    await RisingEdge(dut.clk)
    await RisingEdge(dut.clk)

    mem = await setup_axi_mem(dut)
    mem.mem[EXT_A] = 0x02
    mem.mem[EXT_W] = 0x03

    program = build_program()
    for pc, blob in enumerate(program):
        await write_instruction(dut, pc, blob)

    await axi_write(dut, A_PROG, len(program))
    await axi_write(dut, A_CTRL, 1)

    await wait_done(dut)

    acc = await host_read_acc(dut, 0)
    assert acc == 6, f"wrapped INT32 product expected 6, got {acc}"