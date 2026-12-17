"""128-bit little-endian instruction record."""

import struct

from sw.assembler.isa import load_isa, opcode

BASELINE = load_isa()


class IsaError(ValueError):
    pass


def pack(op: int, flags: int, m: int, n: int, k: int, x: int, y: int) -> bytes:
    for name, val, limit in (
        ("opcode", op, 0xFF),
        ("flags", flags, 0xFF),
        ("m", m, 0xFFFF),
        ("n", n, 0xFFFF),
        ("k", k, 0xFFFF),
        ("x", x, 0xFFFFFFFF),
        ("y", y, 0xFFFFFFFF),
    ):
        if not 0 <= val <= limit:
            raise IsaError(name)
    return struct.pack("<BBHHHII", op, flags, m, n, k, x, y)


def unpack(blob: bytes) -> tuple[int, int, int, int, int, int, int]:
    if len(blob) != 16:
        raise IsaError("length")
    return struct.unpack("<BBHHHII", blob)


def check_gemm(flags: int, m: int, n: int, k: int, rows: int, cols: int, max_k: int | None = None) -> None:
    cap = BASELINE["scalars"]["max_k"]
    max_k = cap if max_k is None else min(max_k, cap)
    if flags != 0:
        raise IsaError("flags")
    if not (1 <= m <= rows and 1 <= n <= cols and 1 <= k <= max_k):
        raise IsaError("range")


def encode_matmul(
    m: int,
    n: int,
    k: int,
    a_off: int = 0,
    w_off: int = 0,
    acc_off: int = 0,
    *,
    rows: int,
    cols: int,
    max_k: int | None = None,
    isa: dict | None = None,
) -> bytes:
    isa = isa or BASELINE
    limits = BASELINE["scalars"] | isa.get("scalars", {})
    cap = limits["max_k"]
    check_gemm(0, m, n, k, rows, cols, cap if max_k is None else min(max_k, cap))
    if not (0 <= a_off <= 0xFFFF and 0 <= w_off <= 0xFFFF and 0 <= acc_off <= 0xFFFFFFFF):
        raise IsaError("offset")
    if acc_off % 4:
        raise IsaError("ACC alignment")
    if (
        a_off + m * k > limits["cap_a"]
        or w_off + k * n > limits["cap_w"]
        or acc_off + 4 * m * n > limits["cap_acc"]
    ):
        raise IsaError("range")
    x = a_off | (w_off << 16)
    op = opcode("MATMUL", isa)
    return pack(op, 0, m, n, k, x, acc_off)
