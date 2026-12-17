"""Cocotb scoreboard for tpu_pe and tpu_array. G1_DUT selects which top is built."""

import os
import random
import sys
from pathlib import Path

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, RisingEdge, Timer

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

from model.cycle.steps import enabled_steps
from model.golden.matmul import add_i32, mul_i8, tile

def _env_int(name: str) -> int:
    raw = os.environ.get(name, "").strip()
    return int(raw) if raw else 0


DUT = os.environ.get("G1_DUT", "")
R = _env_int("G1_R")
C = _env_int("G1_C")
if DUT not in ("pe", "array"):
    raise RuntimeError("set G1_DUT=pe or G1_DUT=array")

POISON = 0x5A


def pack_bytes(vals) -> int:
    word = 0
    for i, val in enumerate(vals):
        word |= (val & 0xFF) << (8 * i)
    return word


def pack_mask(bits) -> int:
    word = 0
    for i, bit in enumerate(bits):
        if bit:
            word |= 1 << i
    return word


def partials(dut, rows: int, cols: int):
    raw = int(dut.partial.value)
    return [[(raw >> ((i * cols + j) * 32)) & 0xFFFFFFFF for j in range(cols)] for i in range(rows)]


async def tick(dut):
    await RisingEdge(dut.clk)
    await Timer(1, unit="ns")


async def boot(dut, kind: str):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    dut.rst_n.value = 0
    dut.clear.value = 0
    dut.step.value = 0
    if kind == "pe":
        dut.a_i.value = 0
        dut.a_v.value = 0
        dut.b_i.value = 0
        dut.b_v.value = 0
    else:
        dut.raw_a.value = 0
        dut.raw_a_mask.value = 0
        dut.raw_w.value = 0
        dut.raw_w_mask.value = 0
    await tick(dut)
    await tick(dut)
    dut.rst_n.value = 1
    await tick(dut)


async def pe_cycle(dut, a, b, a_v, b_v, step=1, clear=0):
    dut.a_i.value = a & 0xFF
    dut.b_i.value = b & 0xFF
    dut.a_v.value = a_v
    dut.b_v.value = b_v
    dut.step.value = step
    dut.clear.value = clear
    await tick(dut)


def fill(rows, cols, k, m, n, rng):
    a_rows = [[rng.randint(-128, 127) for _ in range(k)] for _ in range(rows)]
    w_rows = [[rng.randint(-128, 127) for _ in range(cols)] for _ in range(k)]
    return a_rows, w_rows


async def run_tile(dut, a_rows, w_rows, rows, cols, m, n, k, stalls=None):
    stalls = stalls or {}
    steps = enabled_steps(k, rows, cols)
    assert steps == k + rows + cols - 2
    expected = [[0] * cols for _ in range(rows)]
    for t in range(steps):
        burst = stalls.get(t, 0)
        if burst:
            dut.clear.value = 0
            dut.step.value = 0
            dut.raw_a.value = pack_bytes([0xA5] * rows)
            dut.raw_a_mask.value = pack_mask([1] * rows)
            dut.raw_w.value = pack_bytes([0xA5] * cols)
            dut.raw_w_mask.value = pack_mask([1] * cols)
            for _ in range(burst):
                await tick(dut)
                assert partials(dut, rows, cols) == expected, f"stall before step {t}"
        a_bytes = []
        a_mask = []
        for i in range(rows):
            if t < k and i < m:
                a_bytes.append(a_rows[i][t] & 0xFF)
                a_mask.append(1)
            else:
                a_bytes.append(POISON)
                a_mask.append(0)
        w_bytes = []
        w_mask = []
        for j in range(cols):
            if t < k and j < n:
                w_bytes.append(w_rows[t][j] & 0xFF)
                w_mask.append(1)
            else:
                w_bytes.append(POISON)
                w_mask.append(0)
        dut.clear.value = 0
        dut.step.value = 1
        dut.raw_a.value = pack_bytes(a_bytes)
        dut.raw_a_mask.value = pack_mask(a_mask)
        dut.raw_w.value = pack_bytes(w_bytes)
        dut.raw_w_mask.value = pack_mask(w_mask)
        await tick(dut)
        # ADR-0001 places input index p at PE(i,j) on enabled step p+i+j.
        for i in range(m):
            for j in range(n):
                p = t - i - j
                if 0 <= p < k:
                    expected[i][j] = (expected[i][j] + a_rows[i][p] * w_rows[p][j]) & 0xFFFFFFFF
        assert partials(dut, rows, cols) == expected, f"step {t}, m={m}, n={n}, k={k}"
    got = partials(dut, rows, cols)
    exp = tile(a_rows, w_rows, rows, cols, m, n, k)
    if got != exp:
        raise AssertionError(f"R={rows} C={cols} m={m} n={n} k={k} stalls={stalls}\n got={got}\n exp={exp}")


async def do_clear(dut):
    dut.clear.value = 1
    dut.step.value = 1
    dut.raw_a_mask.value = 0
    dut.raw_w_mask.value = 0
    await tick(dut)
    dut.clear.value = 0


def expect_shape(dut):
    if len(dut.raw_a.value) != R * 8 or len(dut.raw_w.value) != C * 8:
        raise AssertionError(f"built {len(dut.raw_a.value)}x{len(dut.raw_w.value)}, env {R}x{C}")


@cocotb.test(skip=DUT != "pe")
async def test_pe(dut):
    await boot(dut, "pe")
    assert int(dut.acc.value) == 0
    assert int(dut.a_vo.value) == 0
    assert int(dut.b_vo.value) == 0

    await pe_cycle(dut, 0x80, 0x80, 1, 1)
    assert int(dut.acc.value) == 16384
    assert int(dut.a_o.value) == 0x80
    assert int(dut.a_vo.value) == 1
    assert int(dut.b_vo.value) == 1

    await pe_cycle(dut, 5, 7, 1, 0)
    assert int(dut.acc.value) == 16384
    assert int(dut.a_o.value) == 5
    assert int(dut.a_vo.value) == 1
    assert int(dut.b_vo.value) == 0

    held_a = int(dut.a_o.value)
    await pe_cycle(dut, 9, 9, 1, 1, step=0)
    assert int(dut.acc.value) == 16384
    assert int(dut.a_o.value) == held_a
    assert int(dut.a_vo.value) == 1
    assert int(dut.b_o.value) == 7
    assert int(dut.b_vo.value) == 0

    await pe_cycle(dut, 3, 0xFF, 0, 1)
    assert int(dut.acc.value) == 16384
    assert int(dut.a_vo.value) == 0
    assert int(dut.b_vo.value) == 1
    assert int(dut.b_o.value) == 0xFF

    await pe_cycle(dut, 127, 127, 1, 1)
    assert int(dut.acc.value) == add_i32(16384, mul_i8(127, 127))

    await pe_cycle(dut, 0x80, 127, 1, 1, clear=1)
    assert int(dut.acc.value) == 0
    assert int(dut.a_vo.value) == 0
    assert int(dut.b_vo.value) == 0

    acc = 0
    pairs = ((0, 0), (0xFF, 0xFF), (127, 0x80), (0x80, 1), (1, 0xFF), (127, 127))
    for a, b in pairs:
        await pe_cycle(dut, a, b, 1, 1)
        acc = add_i32(acc, mul_i8(a, b))
        assert int(dut.acc.value) == acc

    dut.step.value = 0
    dut.rst_n.value = 0
    await tick(dut)
    assert int(dut.acc.value) == 0
    assert int(dut.a_vo.value) == 0
    dut.rst_n.value = 1
    await tick(dut)
    assert int(dut.acc.value) == 0
    assert int(dut.a_vo.value) == 0
    assert int(dut.b_vo.value) == 0

    # Hold the maximum product across both signed overflow and unsigned wrap.
    await pe_cycle(dut, -128, -128, 1, 1)
    await ClockCycles(dut.clk, (1 << 17) - 1)
    await Timer(1, unit="ns")
    assert int(dut.acc.value) == 0x80000000
    await ClockCycles(dut.clk, 1 << 17)
    await Timer(1, unit="ns")
    assert int(dut.acc.value) == 0


async def check_flush(dut, rows, cols):
    for reset in (False, True):
        for step in (0, 1):
            dut.step.value = 1
            dut.raw_a.value = pack_bytes([2] * rows)
            dut.raw_w.value = pack_bytes([3] * cols)
            dut.raw_a_mask.value = (1 << rows) - 1
            dut.raw_w_mask.value = (1 << cols) - 1
            await tick(dut)
            assert int(dut.partial.value) == 6
            dut.rst_n.value = int(not reset)
            dut.clear.value = int(not reset)
            dut.step.value = step
            await tick(dut)
            assert int(dut.partial.value) == 0
            dut.rst_n.value = 1
            dut.clear.value = 0
            dut.step.value = 1
            dut.raw_a_mask.value = 0
            dut.raw_w_mask.value = 0
            for _ in range(rows + cols - 1):
                await tick(dut)
                assert int(dut.partial.value) == 0, f"stale product after reset={reset}, step={step}"


async def array_cases(dut, rows, cols, ks, extra=False):
    expect_shape(dut)
    await boot(dut, "array")
    assert partials(dut, rows, cols) == [[0] * cols for _ in range(rows)]
    await check_flush(dut, rows, cols)
    for k in ks:
        rng = random.Random(20261217 + k + rows * 100 + cols)
        m = rows if k != ks[0] else max(1, rows - 1) if extra and rows > 1 else rows
        n = cols if k != ks[0] else max(1, cols - 2) if extra and cols > 2 else cols
        # first K of an extra run uses a tail; others use the full array
        if not extra:
            m, n = rows, cols
        a_rows, w_rows = fill(rows, cols, k, m, n, rng)
        stalls = {1: 4} if extra and k == 5 else None
        await run_tile(dut, a_rows, w_rows, rows, cols, m, n, k, stalls)
        await do_clear(dut)
        if partials(dut, rows, cols) != [[0] * cols for _ in range(rows)]:
            raise AssertionError("clear left a partial")
    if extra:
        rng = random.Random(20261217)
        a_rows, w_rows = fill(rows, cols, 4, rows, cols, rng)
        await run_tile(dut, a_rows, w_rows, rows, cols, rows, cols, 4, {0: 3})
        await do_clear(dut)
        a_rows, w_rows = fill(rows, cols, 4, 3, 2, random.Random(99))
        await run_tile(dut, a_rows, w_rows, rows, cols, 3, 2, 4)
        await do_clear(dut)
    for seed in range(20261217, 20261222):
        rng = random.Random(seed)
        dut._log.info("R=%d C=%d seed=%d cases=20", rows, cols, seed)
        for case in range(20):
            m, n, k = rng.randint(1, rows), rng.randint(1, cols), rng.randint(1, 256)
            a_rows, w_rows = fill(rows, cols, k, m, n, rng)
            stalls = {t: rng.randint(1, 4) for t in range(k + rows + cols - 2) if rng.randrange(8) == 0}
            try:
                await run_tile(dut, a_rows, w_rows, rows, cols, m, n, k, stalls)
            except AssertionError as exc:
                raise AssertionError(f"seed={seed} case={case}") from exc
            await do_clear(dut)


@cocotb.test(skip=DUT != "array" or (R, C) != (1, 1))
async def test_1x1(dut):
    await array_cases(dut, 1, 1, (1, 2, 3, 4, 5, 256))


@cocotb.test(skip=DUT != "array" or (R, C) != (4, 4))
async def test_4x4(dut):
    await array_cases(dut, 4, 4, (1, 2, 3, 4, 5, 256), extra=True)


@cocotb.test(skip=DUT != "array" or (R, C) != (8, 8))
async def test_8x8(dut):
    await array_cases(dut, 8, 8, (1, 2, 7, 8, 9, 256), extra=True)
    rng = random.Random(20261217)
    a_rows, w_rows = fill(8, 8, 2, 8, 8, rng)
    await run_tile(dut, a_rows, w_rows, 8, 8, 8, 8, 2)
