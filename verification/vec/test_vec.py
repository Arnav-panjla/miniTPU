"""V05 vector engine cocotb. Golden: model.golden.vec. Seed 20261218."""

import os
import sys

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from model.golden import vec as golden

CAP = {
    0: int(os.environ.get("CAP_A", "64")),
    1: int(os.environ.get("CAP_W", "64")),
    2: int(os.environ.get("CAP_ACC", "64")),
    3: int(os.environ.get("CAP_O", "64")),
}

RGN_W, RGN_ACC, RGN_O = 1, 2, 3
OP_ADD_BIAS, OP_RELU, OP_REQUANT = 0, 1, 2
ST_OK, ST_BAD_FIELD, ST_RANGE, ST_ALIGN = 0, 2, 3, 4
MUL_MAX = (1 << 31) - 1


def _sig(dut, *candidates):
    for name in candidates:
        if hasattr(dut, name):
            return getattr(dut, name)
    raise AttributeError(f"no signal among {candidates!r}")


def poke_slice(dut, poke_idx: int):
    """poke_idx 0..2 maps to scratchpad client poke_idx + 1 (mem_* host port)."""
    return {
        "req_valid": dut.mem_req_valid[poke_idx],
        "req_ready": dut.mem_req_ready[poke_idx],
        "region": dut.mem_region[poke_idx],
        "addr": dut.mem_addr[poke_idx],
        "write": dut.mem_write[poke_idx],
        "wdata": dut.mem_wdata[poke_idx],
        "wstrb": dut.mem_wstrb[poke_idx],
        "nbytes": dut.mem_nbytes[poke_idx],
        "resp_valid": dut.mem_resp_valid[poke_idx],
        "resp_ready": dut.mem_resp_ready[poke_idx],
        "rdata": dut.mem_rdata[poke_idx],
        "error": dut.mem_error[poke_idx],
    }


def cmd_ports(dut):
    return {
        "cmd_valid": dut.cmd_valid,
        "cmd_ready": dut.cmd_ready,
        "op": dut.op,
        "m": dut.m,
        "n": dut.n,
        "k": dut.k,
        "acc_base": dut.acc_base,
        "other_base": dut.other_base,
        "multiplier": dut.multiplier,
        "shift": dut.shift,
        "resp_valid": dut.resp_valid,
        "resp_ready": dut.resp_ready,
        "status": dut.status,
    }


class Mem:
  def __init__(self):
    self.buf = {r: bytearray(CAP[r]) for r in (RGN_W, RGN_ACC, RGN_O)}

  def write_i32(self, region, addr, word):
    self.buf[region][addr : addr + 4] = int(word & 0xFFFFFFFF).to_bytes(4, "little")

  def read_i32(self, region, addr) -> int:
    return int.from_bytes(self.buf[region][addr : addr + 4], "little")

  def write_i8(self, region, addr, val):
    self.buf[region][addr] = val & 0xFF

  def read_i8(self, region, addr) -> int:
    b = self.buf[region][addr]
    return b - 256 if b >= 128 else b


def idle_pokes(dut):
  for i in range(3):
    p = poke_slice(dut, i)
    p["req_valid"].value = 0
    p["resp_ready"].value = 0


def idle_cmd(dut):
  c = cmd_ports(dut)
  c["cmd_valid"].value = 0
  c["resp_ready"].value = 0


async def reset_dut(dut, mem: Mem):
  dut.rst_n.value = 0
  idle_pokes(dut)
  idle_cmd(dut)
  await RisingEdge(dut.clk)
  dut.rst_n.value = 1
  await RisingEdge(dut.clk)


async def poke_xfer(dut, poke_idx: int, region, addr, nbytes, *, write=False, wdata=0, wstrb=0):
  p = poke_slice(dut, poke_idx)
  fields = (region, addr, nbytes, write, wdata, wstrb)
  p["req_valid"].value = 1
  p["region"].value = region
  p["addr"].value = addr
  p["write"].value = int(write)
  p["wdata"].value = wdata
  p["wstrb"].value = wstrb
  p["nbytes"].value = nbytes
  p["resp_ready"].value = 0
  for _ in range(32):
    await RisingEdge(dut.clk)
    await Timer(1, unit="ns")
    if int(p["resp_valid"].value):
      break
  else:
    raise AssertionError(f"mem response timeout {fields}")
  assert int(p["error"].value) == 0, fields
  rdata = int(p["rdata"].value)
  p["resp_ready"].value = 1
  await RisingEdge(dut.clk)
  p["req_valid"].value = 0
  p["resp_ready"].value = 0
  await RisingEdge(dut.clk)
  return rdata


async def poke_write_i32(dut, poke_idx, region, addr, word, mem: Mem):
  wstrb = 0x0F
  await poke_xfer(dut, poke_idx, region, addr, 4, write=True, wdata=word & 0xFFFFFFFF, wstrb=wstrb)
  mem.write_i32(region, addr, word)


async def poke_read_i32(dut, poke_idx, region, addr, mem: Mem, *, expect=None) -> int:
  got = await poke_xfer(dut, poke_idx, region, addr, 4, write=False)
  if expect is None:
    expect = mem.read_i32(region, addr)
  assert got == expect, (region, addr, got, expect)
  mem.write_i32(region, addr, got)
  return got


async def poke_read_i8(dut, poke_idx, region, addr, mem: Mem, *, expect=None) -> int:
  raw = await poke_xfer(dut, poke_idx, region, addr, 1, write=False) & 0xFF
  signed = raw - 256 if raw >= 128 else raw
  if expect is None:
    expect = mem.read_i8(region, addr)
  assert signed == expect, (region, addr, signed, expect)
  mem.write_i8(region, addr, signed)
  return signed


async def run_cmd(
  dut,
  *,
  op,
  m,
  n,
  acc_base,
  other_base,
  multiplier=0,
  shift=0,
  k=0,
):
  c = cmd_ports(dut)
  c["cmd_valid"].value = 1
  c["op"].value = op
  c["m"].value = m
  c["n"].value = n
  c["k"].value = k
  c["acc_base"].value = acc_base
  c["other_base"].value = other_base
  c["multiplier"].value = multiplier
  c["shift"].value = shift
  c["resp_ready"].value = 0
  while True:
    await RisingEdge(dut.clk)
    if int(c["cmd_ready"].value) and int(c["cmd_valid"].value):
      break
  c["resp_ready"].value = 1
  while True:
    await RisingEdge(dut.clk)
    if int(c["resp_valid"].value):
      break
  status = int(c["status"].value)
  c["cmd_valid"].value = 0
  c["resp_ready"].value = 0
  await RisingEdge(dut.clk)
  return status


async def run_vector_op(dut, mem: Mem, *, op, m, n, acc_base, other_base=0, multiplier=0, shift=0):
  poke = 0 if op == OP_ADD_BIAS else 0
  poke_w = 0
  poke_o = 2
  status = await run_cmd(
    dut,
    op=op,
    m=m,
    n=n,
    acc_base=acc_base,
    other_base=other_base,
    multiplier=multiplier,
    shift=shift,
  )
  assert status == ST_OK, f"op={op} status={status}"
  if op == OP_ADD_BIAS:
    acc_words = [mem.read_i32(RGN_ACC, acc_base + 4 * (i * n + j)) for i in range(m) for j in range(n)]
    bias_words = [mem.read_i32(RGN_W, other_base + 4 * j) for j in range(n)]
    exp = golden.add_bias(acc_words, bias_words, m, n)
    for idx, word in enumerate(exp):
      await poke_read_i32(dut, poke, RGN_ACC, acc_base + 4 * idx, mem, expect=word)
  elif op == OP_RELU:
    acc_words = [mem.read_i32(RGN_ACC, acc_base + 4 * idx) for idx in range(m * n)]
    exp = golden.relu(acc_words)
    for idx, word in enumerate(exp):
      await poke_read_i32(dut, 0, RGN_ACC, acc_base + 4 * idx, mem, expect=word)
  else:
    for i in range(m):
      for j in range(n):
        acc_w = mem.read_i32(RGN_ACC, acc_base + 4 * (i * n + j))
        exp_b = golden.requant(acc_w, multiplier, shift)
        got_b = await poke_read_i8(dut, poke_o, RGN_O, other_base + i * n + j, mem)
        assert got_b == exp_b, (i, j, acc_w, got_b, exp_b)
        acc_after = await poke_read_i32(dut, 0, RGN_ACC, acc_base + 4 * (i * n + j), mem)
        assert acc_after == acc_w


@cocotb.test()
async def vec_v05_directed(dut):
  cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
  mem = Mem()
  await reset_dut(dut, mem)

  # ADD_BIAS: wrap past 2**31-1
  base = 0
  await poke_write_i32(dut, 0, RGN_ACC, base, 0x7FFFFFFF, mem)
  await poke_write_i32(dut, 0, RGN_W, 0, 1, mem)
  await run_vector_op(dut, mem, op=OP_ADD_BIAS, m=1, n=1, acc_base=base, other_base=0)
  assert mem.read_i32(RGN_ACC, base) == golden.add_bias([0x7FFFFFFF], [1], 1, 1)[0]

  # RELU: negative, zero, positive
  relu_cases = [(0xFFFFFFFF, 0), (0, 0), (1, 1), (0x80000000, 0)]
  for idx, (inp, _) in enumerate(relu_cases):
    off = 16 + 4 * idx
    await poke_write_i32(dut, 0, RGN_ACC, off, inp, mem)
  await run_vector_op(dut, mem, op=OP_RELU, m=1, n=len(relu_cases), acc_base=16, other_base=0)
  words = [mem.read_i32(RGN_ACC, 16 + 4 * i) for i in range(len(relu_cases))]
  assert words == golden.relu([inp for inp, _ in relu_cases])

  # REQUANT: rounding ties (shift 1 and 2), multiplier 0, multiplier max, shifts, saturation
  requant_specs = [
    (1, 1, 1, 1),
    (0xFFFFFFFF, 1, 1, -1),
    (2, 1, 2, 1),
    (0xFFFFFFFE, 1, 2, -1),
    (100, 0, 0, 0),
    (1, MUL_MAX, 0, 127),
    (64, 1, 0, 64),
    (4, 1, 1, 2),
    (1 << 30, 1, 31, 2),
    (1 << 62, 1, 62, 2),
    (0x7FFFFFFF, MUL_MAX, 0, 127),
    (0x80000000, MUL_MAX, 0, -128),
  ]
  for acc_w, mul, sh, _ in requant_specs:
    aoff, ooff = 32, 32
    await poke_write_i32(dut, 0, RGN_ACC, aoff, acc_w, mem)
    st = await run_cmd(
      dut,
      op=OP_REQUANT,
      m=1,
      n=1,
      acc_base=aoff,
      other_base=ooff,
      multiplier=mul,
      shift=sh,
    )
    assert st == ST_OK, (acc_w, mul, sh, st)
    exp = golden.requant(acc_w, mul, sh)
    await poke_read_i8(dut, 2, RGN_O, ooff, mem, expect=exp)

  # Rejected: shift 63 must not modify ACC
  guard = 48
  await poke_write_i32(dut, 0, RGN_ACC, guard, 0x12345678, mem)
  st = await run_cmd(
    dut,
    op=OP_REQUANT,
    m=1,
    n=1,
    acc_base=guard,
    other_base=0,
    multiplier=1,
    shift=63,
  )
  assert st in (ST_BAD_FIELD, ST_RANGE)
  assert await poke_read_i32(dut, 0, RGN_ACC, guard, mem) == 0x12345678

  # Rejected: unaligned ACC
  unal = 2
  await poke_write_i32(dut, 0, RGN_ACC, unal, 0xAABBCCDD, mem)
  st = await run_cmd(
    dut,
    op=OP_RELU,
    m=1,
    n=1,
    acc_base=unal,
    other_base=0,
  )
  assert st == ST_ALIGN
  assert await poke_read_i32(dut, 0, RGN_ACC, unal, mem) == 0xAABBCCDD