"""V03 four-client scratchpad contract. Scoreboard seed 20261218."""

import os
import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

RNG = random.Random(20261218)

CAP = {
    0: int(os.environ.get("CAP_A", "64")),
    1: int(os.environ.get("CAP_W", "64")),
    2: int(os.environ.get("CAP_ACC", "32")),
    3: int(os.environ.get("CAP_O", "32")),
}
MASK32 = 0xFFFFFFFF


def bank_set(addr: int, nbytes: int) -> set[int]:
    if not (1 <= nbytes <= 8):
        return set()
    return {(addr + k) & 7 for k in range(nbytes)}


def legal_span(region: int, addr: int, nbytes: int, write: bool, wstrb: int) -> bool:
    if not (1 <= nbytes <= 8):
        return False
    cap = CAP[region]
    if addr + nbytes > cap:
        return False
    if write and (wstrb & ~((1 << nbytes) - 1)):
        return False
    return True


class Scoreboard:
    def __init__(self):
        self.mem = {r: bytearray(CAP[r]) for r in range(4)}
        self.init = {r: set() for r in range(4)}

    def apply_write(self, region, addr, nbytes, wdata, wstrb):
        for k in range(nbytes):
            if wstrb & (1 << k):
                self.mem[region][addr + k] = (wdata >> (8 * k)) & 0xFF
                self.init[region].add(addr + k)

    def read_expect(self, region, addr, nbytes) -> int:
        for k in range(nbytes):
            assert addr + k in self.init[region], f"uninit read r={region} a={addr + k}"
        return int.from_bytes(self.mem[region][addr : addr + nbytes], "little")


def pack_wdata(data: int, nbytes: int) -> int:
    return data & ((1 << (8 * nbytes)) - 1)


def wr_port(dut):
    return dut["write"]


def idle_clients(dut):
    for i in range(4):
        dut.req_valid[i].value = 0
    wr = wr_port(dut)
    for i in range(4):
        dut.resp_ready[i].value = 0
        dut.region[i].value = 0
        dut.addr[i].value = 0
        wr[i].value = 0
        dut.wdata[i].value = 0
        dut.wstrb[i].value = 0
        dut.nbytes[i].value = 1


def drive_client(dut, c: int, *, valid, region, addr, write, wdata, wstrb, nbytes):
    wr = wr_port(dut)
    dut.req_valid[c].value = int(valid)
    if valid:
        dut.region[c].value = region
        dut.addr[c].value = addr
        wr[c].value = int(write)
        dut.wdata[c].value = wdata
        dut.wstrb[c].value = wstrb
        dut.nbytes[c].value = nbytes


async def reset_dut(dut, sb: Scoreboard):
    dut.rst_n.value = 0
    idle_clients(dut)
    await RisingEdge(dut.clk)
    assert int(dut.conflict_cycles.value) == 0
    assert int(dut.wait_cycles.value) == 0
    assert int(dut.bank_conflict_cycles.value) == 0
    for i in range(4):
        assert not int(dut.resp_valid[i].value)
    dut.rst_n.value = 1
    await RisingEdge(dut.clk)


def counters(dut):
    return (
        int(dut.conflict_cycles.value) & MASK32,
        int(dut.wait_cycles.value) & MASK32,
        int(dut.bank_conflict_cycles.value) & MASK32,
    )


def req_fields(region, addr, nbytes, write, wdata, wstrb):
    return {
        "region": region,
        "addr": addr,
        "nbytes": nbytes,
        "write": int(write),
        "wstrb": wstrb,
        "wdata": wdata,
    }


async def step(dut, sb: Scoreboard, *, consume=None, expect_delta=None, active=None):
    """Rising edge; optional per-client resp_ready consume bits."""
    if consume is None:
        consume = [0, 0, 0, 0]
    if active is None:
        active = {}
    for i in range(4):
        dut.resp_ready[i].value = int(consume[i])

    c0 = counters(dut)
    resp_before = [int(dut.resp_valid[i].value) for i in range(4)]
    ready_before = [int(dut.req_ready[i].value) for i in range(4)]
    valid_before = [int(dut.req_valid[i].value) for i in range(4)]
    wr = wr_port(dut)
    snap = []
    for i in range(4):
        if i in active:
            valid_before[i] = 1
            snap.append(dict(active[i]))
        else:
            snap.append(
                {
                    "region": int(dut.region[i].value),
                    "addr": int(dut.addr[i].value),
                    "nbytes": int(dut.nbytes[i].value),
                    "write": int(wr[i].value),
                    "wstrb": int(dut.wstrb[i].value),
                    "wdata": int(dut.wdata[i].value),
                }
            )

    await RisingEdge(dut.clk)
    await Timer(1, unit="ns")

    c1 = counters(dut)
    if expect_delta is not None:
        dc, dw, db = expect_delta
        assert (c1[0] - c0[0]) & MASK32 == dc, (c0, c1, dc)
        assert (c1[1] - c0[1]) & MASK32 == dw, (c0, c1, dw)
        assert (c1[2] - c0[2]) & MASK32 == db, (c0, c1, db)

    for i in range(4):
        granted = int(dut.resp_valid[i].value) and not resp_before[i]
        if granted:
            region = snap[i]["region"]
            addr = snap[i]["addr"]
            nbytes = snap[i]["nbytes"]
            write = snap[i]["write"]
            wstrb = snap[i]["wstrb"]
            wdata = snap[i]["wdata"]
            ok = legal_span(region, addr, nbytes, write, wstrb)
            assert int(dut.resp_valid[i].value), f"client {i} missing resp"
            assert int(dut.error[i].value) == (0 if ok else 1)
            if ok:
                if write:
                    sb.apply_write(region, addr, nbytes, wdata, wstrb)
                else:
                    exp = sb.read_expect(region, addr, nbytes)
                    got = int(dut.rdata[i].value) & ((1 << (8 * nbytes)) - 1)
                    assert got == exp, (i, region, addr, nbytes, exp, got)
            else:
                assert int(dut.rdata[i].value) == 0

    return c1


async def xfer(
    dut,
    sb: Scoreboard,
    client: int,
    region: int,
    addr: int,
    nbytes: int,
    *,
    write=False,
    wdata=0,
    wstrb=0,
    hold=0,
    clear_valid=True,
):
    fields = req_fields(region, addr, nbytes, write, wdata, wstrb)
    drive_client(
        dut,
        client,
        valid=1,
        region=region,
        addr=addr,
        write=write,
        wdata=wdata,
        wstrb=wstrb,
        nbytes=nbytes,
    )
    await step(dut, sb, active={client: fields})
    if clear_valid:
        dut.req_valid[client].value = 0
    snap_rdata = int(dut.rdata[client].value)
    snap_err = int(dut.error[client].value)
    assert int(dut.resp_valid[client].value)
    assert not int(dut.req_ready[client].value)

    # Present a new request while response is held; must not accept.
    drive_client(
        dut,
        client,
        valid=1,
        region=region,
        addr=0,
        write=1,
        wdata=0xA5A5A5A5A5A5A5A5,
        wstrb=0xFF,
        nbytes=8,
    )
    for _ in range(hold):
        await step(dut, sb)
        assert int(dut.resp_valid[client].value)
        assert int(dut.rdata[client].value) == snap_rdata
        assert int(dut.error[client].value) == snap_err
        assert not int(dut.req_ready[client].value)

    dut.req_valid[client].value = 0
    cons = [0, 0, 0, 0]
    cons[client] = 1
    dut.resp_ready[client].value = 1
    await step(dut, sb, consume=cons)
    assert not int(dut.req_ready[client].value), "req_ready must stay low through consume"
    cons[client] = 0
    dut.resp_ready[client].value = 0
    await step(dut, sb, consume=cons)
    assert not int(dut.resp_valid[client].value)


@cocotb.test()
async def v03_scratchpad_contract(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    sb = Scoreboard()
    dut.rst_n.value = 0
    idle_clients(dut)
    await RisingEdge(dut.clk)
    await reset_dut(dut, sb)

    # Seed every byte in all regions for legal reads.
    for region in range(4):
        cap = CAP[region]
        for base in range(0, cap, 8):
            n = min(8, cap - base)
            w = RNG.getrandbits(64)
            await xfer(
                dut,
                sb,
                region % 4,
                region,
                base,
                n,
                write=True,
                wdata=w,
                wstrb=(1 << n) - 1,
                hold=0,
                clear_valid=True,
            )

    # First/last byte per region, boundary spans.
    for region in range(4):
        cap = CAP[region]
        c = region  # use matching client index when possible
        await xfer(dut, sb, c, region, 0, 1, write=True, wdata=0x11, wstrb=1)
        await xfer(dut, sb, c, region, cap - 1, 1, write=True, wdata=0x22, wstrb=1)
        if cap >= 2:
            await xfer(
                dut,
                sb,
                c,
                region,
                cap - 2,
                2,
                write=True,
                wdata=0x3344,
                wstrb=3,
            )
        snap = bytes(sb.mem[region])
        await xfer(dut, sb, c, region, cap - 1, 2, write=True, wdata=0xFF, wstrb=3, hold=1)
        assert sb.mem[region] == snap, "illegal span mutated memory"
        await xfer(dut, sb, c, region, cap, 1, write=True, wdata=1, wstrb=1)
        assert sb.mem[region] == snap

    # Partial strobes and unaligned row cross (region A).
    await xfer(dut, sb, 0, 0, 5, 4, write=True, wdata=0xAABBCCDD, wstrb=0b1011, hold=2)
    await xfer(dut, sb, 0, 0, 5, 4)

    # Illegal nbytes / strobe.
    for nbytes, wstrb in ((0, 0), (9, 0xFF), (1, 2), (3, 8)):
        before = bytes(sb.mem[0])
        await xfer(dut, sb, 0, 0, 0, nbytes, write=True, wdata=0xDEAD, wstrb=wstrb, hold=1)
        assert sb.mem[0] == before

    # Neighbor bytes unchanged after 1-byte write.
    await xfer(dut, sb, 0, 0, 10, 1, write=True, wdata=0x77, wstrb=1)
    await xfer(dut, sb, 0, 0, 9, 1)
    await xfer(dut, sb, 0, 0, 11, 1)

    # Region isolation at same address.
    await xfer(dut, sb, 0, 0, 20, 1, write=True, wdata=0xAA, wstrb=1)
    await xfer(dut, sb, 1, 1, 20, 1, write=True, wdata=0xBB, wstrb=1)
    await xfer(dut, sb, 1, 1, 20, 1)
    assert (sb.mem[1][20], sb.mem[0][20]) == (0xBB, 0xAA)

    # Same-region contention: overlapping banks (0 vs 8).
    idle_clients(dut)
    drive_client(dut, 0, valid=1, region=0, addr=0, write=1, wdata=1, wstrb=0xFF, nbytes=8)
    drive_client(dut, 1, valid=1, region=0, addr=8, write=1, wdata=2, wstrb=0xFF, nbytes=8)
    await step(
        dut,
        sb,
        active={
            0: req_fields(0, 0, 8, 1, 1, 0xFF),
            1: req_fields(0, 8, 8, 1, 2, 0xFF),
        },
        expect_delta=(1, 1, 1),
    )
    dut.req_valid[0].value = 0
    await step(dut, sb, consume=[1, 0, 0, 0])
    await step(
        dut,
        sb,
        active={1: req_fields(0, 8, 8, 1, 2, 0xFF)},
        expect_delta=(0, 1, 0),
    )
    dut.req_valid[1].value = 0
    await step(dut, sb, consume=[0, 1, 0, 0])

    # Disjoint banks (0 vs 1).
    idle_clients(dut)
    drive_client(dut, 0, valid=1, region=0, addr=0, write=1, wdata=3, wstrb=1, nbytes=1)
    drive_client(dut, 1, valid=1, region=0, addr=1, write=1, wdata=4, wstrb=1, nbytes=1)
    await step(
        dut,
        sb,
        active={
            0: req_fields(0, 0, 1, 1, 3, 1),
            1: req_fields(0, 1, 1, 1, 4, 1),
        },
        expect_delta=(1, 1, 0),
    )
    dut.req_valid[0].value = 0
    await step(dut, sb, consume=[1, 0, 0, 0])
    await step(
        dut,
        sb,
        active={1: req_fields(0, 1, 1, 1, 4, 1)},
        expect_delta=(0, 1, 0),
    )
    dut.req_valid[1].value = 0
    await step(dut, sb, consume=[0, 1, 0, 0])

    # Two regions, one cycle — no conflict increment.
    idle_clients(dut)
    for i in range(4):
        assert not int(dut.resp_valid[i].value)
    drive_client(dut, 0, valid=1, region=0, addr=30, write=1, wdata=0x55, wstrb=1, nbytes=1)
    dut.req_valid[1].value = 1
    dut.region[1].value = 1
    dut.addr[1].value = 30
    wr_port(dut)[1].value = 1
    dut.wdata[1].value = 0x66
    dut.wstrb[1].value = 1
    dut.nbytes[1].value = 1
    await step(
        dut,
        sb,
        active={
            0: req_fields(0, 30, 1, 1, 0x55, 1),
            1: req_fields(1, 30, 1, 1, 0x66, 1),
        },
        expect_delta=(0, 0, 0),
    )
    for i in range(4):
        dut.req_valid[i].value = 0
    await step(dut, sb, consume=[1, 1, 0, 0])
    await step(dut, sb)

    # Reset drops pending response, keeps byte, clears counters.
    marker = 0x5C
    await xfer(dut, sb, 2, 2, 3, 1, write=True, wdata=marker, wstrb=1)
    drive_client(dut, 2, valid=1, region=2, addr=0, write=0, wdata=0, wstrb=0, nbytes=1)
    dut.resp_ready[2].value = 0
    await step(dut, sb, active={2: req_fields(2, 0, 1, 0, 0, 0)})
    assert int(dut.resp_valid[2].value)
    before_mem = bytes(sb.mem[2])
    cc, wc, bc = counters(dut)
    assert (cc, wc, bc) != (0, 0, 0)
    dut.rst_n.value = 0
    idle_clients(dut)
    await RisingEdge(dut.clk)
    await Timer(1, unit="ns")
    assert int(dut.resp_valid.value) == 0, int(dut.resp_valid.value)
    assert counters(dut) == (0, 0, 0)
    dut.rst_n.value = 1
    await RisingEdge(dut.clk)
    assert bytes(sb.mem[2]) == before_mem
    await xfer(dut, sb, 2, 2, 3, 1)

    # Randomized stress (seed fixed).
    for _ in range(300):
        c = RNG.randint(0, 3)
        region = RNG.randint(0, 3)
        cap = CAP[region]
        nbytes = RNG.randint(1, 8)
        addr = RNG.randint(0, cap - nbytes)
        if RNG.random() < 0.5:
            w = RNG.getrandbits(64)
            mask = RNG.randrange(1 << nbytes)
            await xfer(
                dut,
                sb,
                c,
                region,
                addr,
                nbytes,
                write=True,
                wdata=w,
                wstrb=mask,
                hold=RNG.randrange(3),
            )
        else:
            await xfer(dut, sb, c, region, addr, nbytes, hold=RNG.randrange(2))

    dut._log.info("V03 spad contract seed=20261218 caps=%s", CAP)