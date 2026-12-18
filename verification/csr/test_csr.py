"""TPU-G32-V07 independent CSR cocotb verification."""

import os

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

R = int(os.environ.get("R", "8"))
C = int(os.environ.get("C", "8"))
CAP_K = int(os.environ.get("CAP_K", "256"))
CAP_A = int(os.environ.get("CAP_A", "32768"))

RESP_OKAY = 0
RESP_SLVERR = 2
AXI_TIMEOUT = 500

A_ID = 0x0000_0000
A_ABI = 0x0000_0004
A_CAPARR = 0x0000_0008
A_CAPK = 0x0000_000C
A_CTRL = 0x0000_0010
A_STATUS = 0x0000_0014
A_PROG = 0x0000_0018
A_FAULT = 0x0000_001C
A_FPC = 0x0000_0020
A_SHIFT = 0x0000_0030
A_CAPA = 0x0000_0034
A_CTR0_LO = 0x0000_0100


def _idle_axi(dut):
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
    dut.busy.value = 0
    dut.done.value = 0
    dut.error.value = 0
    dut.fault_code.value = 0
    dut.fault_pc.value = 0
    dut.imem_addr.value = 0
    dut.ctr_delta.value = 0


async def tick(dut):
    await RisingEdge(dut.clk)
    await Timer(1, unit="ns")


async def reset_dut(dut):
    _idle_axi(dut)
    dut.rst_n.value = 0
    await tick(dut)
    dut.rst_n.value = 1
    await tick(dut)


async def axi_write(
    dut,
    addr: int,
    data: int,
    wstrb: int = 0xF,
    *,
    aw_first: bool = True,
    expect_bresp: int = RESP_OKAY,
    sample_start=None,
):
    dut.s_axi_awaddr.value = addr & 0xFFFF_FFFF
    dut.s_axi_awvalid.value = 0
    dut.s_axi_wdata.value = data & 0xFFFF_FFFF
    dut.s_axi_wstrb.value = wstrb & 0xF
    dut.s_axi_wvalid.value = 0
    dut.s_axi_bready.value = 1

    def sample():
        if sample_start is not None:
            sample_start.append(int(dut.start.value))

    if aw_first:
        dut.s_axi_awvalid.value = 1
        for _ in range(AXI_TIMEOUT):
            await RisingEdge(dut.clk)
            sample()
            if int(dut.s_axi_awready.value):
                break
        else:
            raise AssertionError("awready timeout")
        dut.s_axi_awvalid.value = 0
        dut.s_axi_wvalid.value = 1
        for _ in range(AXI_TIMEOUT):
            await RisingEdge(dut.clk)
            sample()
            if int(dut.s_axi_wready.value):
                break
        else:
            raise AssertionError("wready timeout")
        dut.s_axi_wvalid.value = 0
    else:
        dut.s_axi_wvalid.value = 1
        for _ in range(AXI_TIMEOUT):
            await RisingEdge(dut.clk)
            sample()
            if int(dut.s_axi_wready.value):
                break
        else:
            raise AssertionError("wready timeout")
        dut.s_axi_wvalid.value = 0
        dut.s_axi_awaddr.value = addr & 0xFFFF_FFFF
        dut.s_axi_awvalid.value = 1
        for _ in range(AXI_TIMEOUT):
            await RisingEdge(dut.clk)
            sample()
            if int(dut.s_axi_awready.value):
                break
        else:
            raise AssertionError("awready timeout")
        dut.s_axi_awvalid.value = 0

    for _ in range(AXI_TIMEOUT):
        await RisingEdge(dut.clk)
        sample()
        if int(dut.s_axi_bvalid.value):
            break
    else:
        raise AssertionError("bvalid timeout")
    got = int(dut.s_axi_bresp.value)
    assert got == expect_bresp, (hex(addr), got, expect_bresp)
    await RisingEdge(dut.clk)
    dut.s_axi_bready.value = 1


async def axi_write_hold_b(dut, addr: int, data: int, wstrb: int = 0xF) -> int:
    dut.s_axi_bready.value = 0
    dut.s_axi_awaddr.value = addr
    dut.s_axi_awvalid.value = 1
    for _ in range(AXI_TIMEOUT):
        await RisingEdge(dut.clk)
        if int(dut.s_axi_awready.value):
            break
    else:
        raise AssertionError("awready timeout")
    dut.s_axi_awvalid.value = 0
    dut.s_axi_wdata.value = data
    dut.s_axi_wstrb.value = wstrb
    dut.s_axi_wvalid.value = 1
    for _ in range(AXI_TIMEOUT):
        await RisingEdge(dut.clk)
        if int(dut.s_axi_wready.value):
            break
    else:
        raise AssertionError("wready timeout")
    dut.s_axi_wvalid.value = 0
    for _ in range(AXI_TIMEOUT):
        await RisingEdge(dut.clk)
        if int(dut.s_axi_bvalid.value):
            break
    else:
        raise AssertionError("bvalid timeout")
    samples = []
    for _ in range(4):
        assert int(dut.s_axi_bvalid.value)
        samples.append(int(dut.s_axi_bresp.value))
        await RisingEdge(dut.clk)
    assert len(set(samples)) == 1, samples
    dut.s_axi_bready.value = 1
    await RisingEdge(dut.clk)
    return samples[0]


async def axi_read(dut, addr: int, *, expect_rresp: int = RESP_OKAY) -> int:
    dut.s_axi_araddr.value = addr & 0xFFFF_FFFF
    dut.s_axi_arvalid.value = 1
    dut.s_axi_rready.value = 1
    for _ in range(AXI_TIMEOUT):
        await RisingEdge(dut.clk)
        if int(dut.s_axi_arready.value):
            break
    else:
        raise AssertionError("arready timeout")
    dut.s_axi_arvalid.value = 0
    for _ in range(AXI_TIMEOUT):
        await RisingEdge(dut.clk)
        if int(dut.s_axi_rvalid.value):
            break
    else:
        raise AssertionError("rvalid timeout")
    rresp = int(dut.s_axi_rresp.value)
    data = int(dut.s_axi_rdata.value)
    assert rresp == expect_rresp, (hex(addr), rresp, expect_rresp)
    await RisingEdge(dut.clk)
    return data


async def run_startup(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await reset_dut(dut)


@cocotb.test()
async def test_csr_map_and_rw(dut):
    await run_startup(dut)

    assert await axi_read(dut, A_ID) == 0x4D54_5055
    assert await axi_read(dut, A_ABI) == 0x0001_0000
    assert await axi_read(dut, A_CAPARR) == ((C & 0xFFFF) << 16) | (R & 0xFFFF)
    assert await axi_read(dut, A_CAPK) == CAP_K
    assert await axi_read(dut, A_CAPA) == CAP_A

    await axi_write(dut, A_PROG, 4, aw_first=False)
    assert await axi_read(dut, A_PROG) == 4

    await axi_write(dut, A_SHIFT, 5)
    shift_before = await axi_read(dut, A_SHIFT)
    assert shift_before == 5
    await axi_write(dut, A_SHIFT, 63, expect_bresp=RESP_SLVERR)
    assert await axi_read(dut, A_SHIFT) == shift_before

    await axi_write(dut, A_CTRL, 0x3, expect_bresp=RESP_SLVERR)
    await tick(dut)
    assert int(dut.start.value) == 0

    pulses = []
    await axi_write(dut, A_PROG, 4)
    await axi_write(dut, A_CTRL, 1, sample_start=pulses)
    assert pulses.count(1) == 1, pulses
    status = await axi_read(dut, A_STATUS)
    assert status & 1 == 0

    dut.busy.value = 1
    dut.done.value = 1
    dut.error.value = 1
    dut.fault_code.value = 0xAB
    dut.fault_pc.value = 0x42
    await tick(dut)
    status = await axi_read(dut, A_STATUS)
    assert status & 1 == 1
    assert await axi_read(dut, A_FAULT) == 0xAB
    assert await axi_read(dut, A_FPC) == 0x42
    dut.busy.value = 0
    dut.done.value = 0
    dut.error.value = 0

    await axi_write(dut, A_ID, 0xDEAD_BEEF, expect_bresp=RESP_SLVERR)
    await axi_read(dut, 0x003, expect_rresp=RESP_SLVERR)
    await axi_read(dut, 0x2000, expect_rresp=RESP_SLVERR)

    dut.busy.value = 1
    await tick(dut)
    await axi_write(dut, A_PROG, 8, expect_bresp=RESP_SLVERR)
    assert await axi_read(dut, A_PROG) == 4
    dut.busy.value = 0

    await axi_write(dut, 0x1000, 0xA1B2_C3D4, wstrb=0xF)
    dut.imem_addr.value = 0
    await tick(dut)
    imem_val = int(dut.imem_rdata.value)
    assert imem_val & 0xFFFF_FFFF == 0xA1B2_C3D4, hex(imem_val)

    await axi_write(dut, 0x1000, 0x0000_00EE, wstrb=0x1)
    dut.imem_addr.value = 0
    await tick(dut)
    imem_val = int(dut.imem_rdata.value)
    assert imem_val & 0xFF == 0xEE
    assert imem_val & 0xFFFF_FF00 == 0xA1B2_C300, hex(imem_val)

    bresp = await axi_write_hold_b(dut, A_SHIFT, 10)
    assert bresp == RESP_OKAY

    await axi_write(dut, A_PROG, 4)
    dut.busy.value = 1
    dut.ctr_delta.value = 1
    await tick(dut)
    await tick(dut)
    dut.ctr_delta.value = 0
    ctr = await axi_read(dut, A_CTR0_LO)
    assert ctr == 2, ctr
    dut.busy.value = 0

    await axi_write(dut, A_PROG, 4)
    await axi_write(dut, A_CTRL, 1)
    await tick(dut)
    ctr = await axi_read(dut, A_CTR0_LO)
    assert ctr == 0, ctr

@cocotb.test()
async def counter_deltas_saturate(dut):
    await run_startup(dut)
    dut.busy.value = 1
    maximum = (1 << 64) - 1
    dut.ctr_delta.value = (64 << (2 * 64)) | (8 << (4 * 64)) | (maximum - 2)
    await tick(dut)
    dut.ctr_delta.value = (64 << (2 * 64)) | (8 << (4 * 64)) | 9
    await tick(dut)
    dut.ctr_delta.value = 0
    dut.busy.value = 0
    assert await axi_read(dut, 0x100) == 0xFFFFFFFF
    assert await axi_read(dut, 0x104) == 0xFFFFFFFF
    assert await axi_read(dut, 0x110) == 128
    assert await axi_read(dut, 0x120) == 16
