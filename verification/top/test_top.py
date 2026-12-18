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
from cocotb.triggers import RisingEdge, FallingEdge, Timer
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


async def setup_axi_mem(dut, stalls=False):
    mem = Memory(MEM_SIZE)
    rbus = AxiReadBus.from_prefix(dut, "m_axi")
    wbus = AxiWriteBus.from_prefix(dut, "m_axi")
    reader = AxiRamRead(
        bus=rbus,
        clock=dut.clk,
        reset=dut.rst_n,
        reset_active_level=False,
        size=mem.size,
        mem=mem.mem,
    )
    writer = AxiRamWrite(
        bus=wbus,
        clock=dut.clk,
        reset=dut.rst_n,
        reset_active_level=False,
        size=mem.size,
        mem=mem.mem,
    )
    if stalls:
        from itertools import cycle
        reader.r_channel.set_pause_generator(cycle([0, 0, 1, 0, 1]))
        writer.w_channel.set_pause_generator(cycle([0, 1, 0, 0]))
        writer.b_channel.set_pause_generator(cycle([0, 0, 1]))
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

def scalar_expected(work):
    raw, output = [], []
    for i, row in enumerate(work['a']):
        raw_row, out_row = [], []
        for j in range(len(work['w'][0])):
            word = sum(row[k] * work['w'][k][j] for k in range(len(row))) & 0xffffffff
            raw_row.append(word)
            biased = (word + work['bias'][j]) & 0xffffffff
            signed = biased - (1 << 32) if biased & (1 << 31) else biased
            product = max(0, signed) * work['multiplier']
            shift = work['shift']
            rounded = (product + (1 << (shift - 1))) >> shift if shift else product
            out_row.append(min(127, rounded))
        raw.append(raw_row)
        output.append(out_row)
    return raw, output


async def count_axi_bytes(dut, counts):
    while True:
        await FallingEdge(dut.clk)
        read = int(dut.m_axi_rvalid.value) and int(dut.m_axi_rready.value)
        write = int(dut.m_axi_wvalid.value) and int(dut.m_axi_wready.value)
        strobes = int(dut.m_axi_wstrb.value)
        await RisingEdge(dut.clk)
        counts[0] += 8 * read
        counts[1] += strobes.bit_count() * write


@cocotb.test()
async def test_flagship_dma_roundtrip(dut):
    """13x259x11, all tiles and K chunks, real DMA STORE, two launches."""
    from sw.workloads.flagship import build_workload, gather_output
    assert (R, C) == (8, 8), 'flagship requires the baseline 8x8 array'
    work = build_workload()
    raw, expected = scalar_expected(work)
    cocotb.start_soon(Clock(dut.clk, CLK_NS, unit='ns').start())
    _idle_lite(dut)
    _idle_c3(dut)
    dut.rst_n.value = 0
    await Timer(50, unit='ns')
    dut.rst_n.value = 1
    await tick(dut)
    mem = await setup_axi_mem(dut, stalls=True)
    counts = [0, 0]
    monitor = cocotb.start_soon(count_axi_bytes(dut, counts))
    for pc, blob in enumerate(work['program']):
        await write_instruction(dut, pc, blob)
    await axi_write(dut, A_PROG, len(work['program']))
    await axi_write(dut, 0x2c, work['multiplier'])
    await axi_write(dut, 0x30, work['shift'])
    reports = []
    for launch in range(2):
        mem.mem[:len(work['memory'])] = work['memory']
        before = bytes(mem.mem[:len(work['memory'])])
        byte_start = counts.copy()
        await axi_write(dut, A_CTRL, 1)
        await wait_done(dut)
        image = bytearray(mem.mem[:len(work['memory'])])
        assert gather_output(image, work) == expected
        guards = bytearray(image)
        for desc in work['outputs']:
            for i in range(desc['m']):
                for j in range(desc['n']):
                    pos = desc['raw_ext'] + 4 * (i * desc['n'] + j)
                    assert int.from_bytes(image[pos:pos+4], 'little') == raw[desc['row']+i][desc['col']+j]
            for base, length in ((desc['ext'], desc['nbytes']), (desc['raw_ext'], desc['raw_nbytes'])):
                guards[base:base+length] = before[base:base+length]
        assert guards == before, 'DMA modified bytes outside staging destinations'
        counters = []
        for idx in range(9):
            lo = await axi_read(dut, 0x100 + idx * 8)
            hi = await axi_read(dut, 0x104 + idx * 8)
            counters.append(lo | hi << 32)
        assert counters[1] == len(work['program'])
        assert counters[2:4] == [37037, 37037]
        assert counters[4:6] == [counts[i] - byte_start[i] for i in range(2)]
        assert counters[6] == 1148
        assert counters[0] >= counters[6]
        reports.append(dict(launch=launch, counters=counters, outputs=143, correctness='PASS'))
    monitor.cancel()
    import json
    report = Path(os.environ.get('DEMO_REPORT', 'sim_build/top/flagship.json'))
    report.parent.mkdir(parents=True, exist_ok=True)
    report.write_text(json.dumps({'shape': [13,259,11], 'runs': reports}, indent=2)+'\n')
