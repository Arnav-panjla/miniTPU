"""TPU-G33-V08 independent tpu_dma_adapter + pinned P04 dma_top."""

from __future__ import annotations

import os

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer
from cocotbext.axi import AxiReadBus, AxiWriteBus
from cocotbext.axi.axi_ram import AxiRamRead, AxiRamWrite
from cocotbext.axi.memory import Memory

ST_OK = 0
ST_RANGE = 3
ST_ALIGN = 4

CLK_NS = 10
MEM_SIZE = 1 << 24

CAP = {
    0: int(os.environ.get("CAP_A", "32768")),
    1: int(os.environ.get("CAP_W", "32768")),
    2: int(os.environ.get("CAP_ACC", "16384")),
    3: int(os.environ.get("CAP_O", "16384")),
}

LOAD_PATTERN = bytes((0xA0 + i) for i in range(16))


class ScratchpadModel:
    def __init__(self) -> None:
        self.mem = {r: bytearray(CAP[r]) for r in range(4)}

    async def serve(self, dut) -> None:
        dut.sp_resp_valid.value = 0
        dut.sp_error.value = 0
        dut.sp_rdata.value = 0
        while True:
            outstanding = int(dut.sp_resp_valid.value) and not int(dut.sp_resp_ready.value)
            dut.sp_req_ready.value = 0 if outstanding else 1
            accept = int(dut.sp_req_valid.value) and int(dut.sp_req_ready.value)
            await RisingEdge(dut.clk)
            if not int(dut.rst_n.value):
                dut.sp_resp_valid.value = 0
                continue
            if int(dut.sp_resp_valid.value) and int(dut.sp_resp_ready.value):
                dut.sp_resp_valid.value = 0
            if not accept:
                continue
            region = int(dut.sp_region.value)
            addr = int(dut.sp_addr.value)
            nbytes = int(dut.sp_nbytes.value)
            if int(dut.sp_write.value):
                wdata = int(dut.sp_wdata.value)
                wstrb = int(dut.sp_wstrb.value)
                for lane in range(nbytes):
                    if wstrb & (1 << lane):
                        self.mem[region][addr + lane] = (wdata >> (8 * lane)) & 0xFF
            else:
                dut.sp_rdata.value = int.from_bytes(
                    self.mem[region][addr : addr + nbytes], "little"
                )
            dut.sp_error.value = 0
            dut.sp_resp_valid.value = 1


class AxiTrafficWatch:
    def __init__(self) -> None:
        self.saw_ar = False
        self.saw_aw = False

    async def run(self, dut) -> None:
        while True:
            await RisingEdge(dut.clk)
            if int(dut.m_axi_arvalid.value):
                self.saw_ar = True
            if int(dut.m_axi_awvalid.value):
                self.saw_aw = True

    def assert_quiet(self) -> None:
        assert not self.saw_ar and not self.saw_aw, "unexpected AXI master traffic"


async def setup_env(dut):
    sp = ScratchpadModel()
    watch = AxiTrafficWatch()
    cocotb.start_soon(Clock(dut.clk, CLK_NS, unit="ns").start())
    dut.rst_n.value = 0
    dut.dma_cmd_valid.value = 0
    dut.dma_resp_ready.value = 0
    dut.dma_store.value = 0
    dut.dma_region.value = 0
    dut.dma_ext_addr.value = 0
    dut.dma_local.value = 0
    dut.dma_nbytes.value = 0
    await Timer(50, unit="ns")
    dut.rst_n.value = 1
    await RisingEdge(dut.clk)
    await RisingEdge(dut.clk)
    cocotb.start_soon(sp.serve(dut))
    cocotb.start_soon(watch.run(dut))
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
    return mem, sp, watch


async def issue_cmd(dut, *, store, region, ext_addr, local_addr, nbytes) -> None:
    while not int(dut.dma_cmd_ready.value):
        await RisingEdge(dut.clk)
    dut.dma_store.value = store
    dut.dma_region.value = region
    dut.dma_ext_addr.value = ext_addr
    dut.dma_local.value = local_addr
    dut.dma_nbytes.value = nbytes
    dut.dma_cmd_valid.value = 1
    await RisingEdge(dut.clk)
    dut.dma_cmd_valid.value = 0


async def finish_cmd(dut, expect_status: int, timeout: int = 500_000) -> None:
    for _ in range(timeout):
        await RisingEdge(dut.clk)
        if int(dut.dma_resp_valid.value):
            got = int(dut.dma_status.value)
            assert got == expect_status, f"status {got} expected {expect_status}"
            dut.dma_resp_ready.value = 1
            await RisingEdge(dut.clk)
            dut.dma_resp_ready.value = 0
            return
    raise TimeoutError("dma_resp_valid timeout")


def ax_write(mem: Memory, addr: int, data: bytes) -> None:
    for off, byte in enumerate(data):
        mem.mem[addr + off] = byte


def ax_read(mem: Memory, addr: int, n: int) -> bytes:
    return bytes(mem.mem[addr : addr + n])


@cocotb.test()
async def test_align_rejects(dut):
    _, _, watch = await setup_env(dut)
    cases = [
        dict(ext_addr=1, local_addr=0, nbytes=8),
        dict(ext_addr=0x1000, local_addr=0, nbytes=4),
        dict(ext_addr=0x1000, local_addr=1, nbytes=8),
    ]
    for case in cases:
        await issue_cmd(
            dut, store=0, region=0, ext_addr=case["ext_addr"], local_addr=case["local_addr"], nbytes=case["nbytes"]
        )
        await finish_cmd(dut, ST_ALIGN)
    watch.assert_quiet()


@cocotb.test()
async def test_range_rejects(dut):
    _, _, watch = await setup_env(dut)
    await issue_cmd(dut, store=0, region=0, ext_addr=0x1000, local_addr=0, nbytes=0)
    await finish_cmd(dut, ST_RANGE)
    await issue_cmd(dut, store=0, region=0, ext_addr=0x1000, local_addr=CAP[0], nbytes=8)
    await finish_cmd(dut, ST_RANGE)
    watch.assert_quiet()


@cocotb.test()
async def test_load_16_bytes(dut):
    mem, sp, watch = await setup_env(dut)
    ax_write(mem, 0x1000, LOAD_PATTERN)
    await issue_cmd(
        dut, store=0, region=0, ext_addr=0x1000, local_addr=0, nbytes=16
    )
    await finish_cmd(dut, ST_OK)
    assert sp.mem[0][0:16] == bytearray(LOAD_PATTERN)
    assert watch.saw_ar, "load should issue AXI read"


@cocotb.test()
async def test_store_16_bytes(dut):
    mem, sp, watch = await setup_env(dut)
    sp.mem[0][0:16] = bytearray(LOAD_PATTERN)
    await issue_cmd(
        dut, store=1, region=0, ext_addr=0x2000, local_addr=0, nbytes=16
    )
    await finish_cmd(dut, ST_OK)
    assert ax_read(mem, 0x2000, 16) == LOAD_PATTERN
    assert watch.saw_aw, "store should issue AXI write"