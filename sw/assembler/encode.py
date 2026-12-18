"""128-bit little-endian instruction record."""

import struct

from sw.assembler.isa import load_isa, opcode

BASELINE = load_isa()
_REGION_CAPS = ("cap_a", "cap_w", "cap_acc", "cap_o")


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


def _limits(isa: dict | None) -> dict:
    isa = isa or BASELINE
    return BASELINE["scalars"] | isa.get("scalars", {})


def _opcode_table(isa: dict) -> dict[int, str]:
    return {v: k for k, v in isa["opcodes"].items()}


def _nbytes_fields(nbytes: int) -> tuple[int, int]:
    if not 0 <= nbytes <= 0xFFFFFFFF:
        raise IsaError("nbytes")
    return nbytes & 0xFFFF, nbytes >> 16


def _nbytes_from_mn(m: int, n: int) -> int:
    return (n << 16) | m


def check_gemm(flags: int, m: int, n: int, k: int, rows: int, cols: int, max_k: int | None = None) -> None:
    cap = BASELINE["scalars"]["max_k"]
    max_k = cap if max_k is None else min(max_k, cap)
    if flags != 0:
        raise IsaError("flags")
    if not (1 <= m <= rows and 1 <= n <= cols and 1 <= k <= max_k):
        raise IsaError("range")


def _check_vector(flags: int, m: int, n: int, k: int, rows: int, cols: int) -> None:
    if flags != 0:
        raise IsaError("flags")
    if k != 0:
        raise IsaError("k")
    if not (1 <= m <= rows and 1 <= n <= cols):
        raise IsaError("range")


def _check_dma_flags(flags: int) -> int:
    region = flags & 0x03
    if flags & 0xFC:
        raise IsaError("flags")
    return region


def _check_acc_align(acc_off: int) -> None:
    if acc_off % 4:
        raise IsaError("ACC alignment")


def _check_w_align(w_off: int) -> None:
    if w_off % 4:
        raise IsaError("W alignment")


def _encode_gemm(
    op_name: str,
    m: int,
    n: int,
    k: int,
    a_off: int,
    w_off: int,
    acc_off: int,
    *,
    rows: int,
    cols: int,
    max_k: int | None = None,
    isa: dict | None = None,
) -> bytes:
    isa = isa or BASELINE
    limits = _limits(isa)
    cap = limits["max_k"]
    check_gemm(0, m, n, k, rows, cols, cap if max_k is None else min(max_k, cap))
    if not (0 <= a_off <= 0xFFFF and 0 <= w_off <= 0xFFFF and 0 <= acc_off <= 0xFFFFFFFF):
        raise IsaError("offset")
    _check_acc_align(acc_off)
    if (
        a_off + m * k > limits["cap_a"]
        or w_off + k * n > limits["cap_w"]
        or acc_off + 4 * m * n > limits["cap_acc"]
    ):
        raise IsaError("range")
    x = a_off | (w_off << 16)
    return pack(opcode(op_name, isa), 0, m, n, k, x, acc_off)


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
    return _encode_gemm(
        "MATMUL", m, n, k, a_off, w_off, acc_off, rows=rows, cols=cols, max_k=max_k, isa=isa
    )


def encode_matmul_acc(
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
    return _encode_gemm(
        "MATMUL_ACC", m, n, k, a_off, w_off, acc_off, rows=rows, cols=cols, max_k=max_k, isa=isa
    )


def _encode_dma(
    op_name: str,
    region: int,
    ext: int,
    local: int,
    nbytes: int,
    *,
    isa: dict | None = None,
) -> bytes:
    isa = isa or BASELINE
    limits = _limits(isa)
    if not 0 <= region <= 3:
        raise IsaError("region")
    if nbytes == 0:
        raise IsaError("nbytes")
    m, n = _nbytes_fields(nbytes)
    flags = region
    if not (0 <= ext <= 0xFFFFFFFF and 0 <= local <= 0xFFFFFFFF):
        raise IsaError("offset")
    if (ext | local | nbytes) & 7:
        raise IsaError("DMA alignment")
    if ext + nbytes > 1 << 32:
        raise IsaError("external range")
    cap = limits[_REGION_CAPS[region]]
    if local + nbytes > cap:
        raise IsaError("range")
    return pack(opcode(op_name, isa), flags, m, n, 0, ext, local)


def encode_load(
    region: int,
    ext: int,
    local: int,
    nbytes: int,
    *,
    isa: dict | None = None,
) -> bytes:
    return _encode_dma("LOAD", region, ext, local, nbytes, isa=isa)


def encode_store(
    region: int,
    ext: int,
    local: int,
    nbytes: int,
    *,
    isa: dict | None = None,
) -> bytes:
    return _encode_dma("STORE", region, ext, local, nbytes, isa=isa)


def encode_add_bias(
    m: int,
    n: int,
    acc_off: int,
    w_off: int,
    *,
    rows: int,
    cols: int,
    isa: dict | None = None,
) -> bytes:
    isa = isa or BASELINE
    limits = _limits(isa)
    _check_vector(0, m, n, 0, rows, cols)
    if not (0 <= acc_off <= 0xFFFFFFFF and 0 <= w_off <= 0xFFFFFFFF):
        raise IsaError("offset")
    _check_acc_align(acc_off)
    _check_w_align(w_off)
    if w_off + 4 * n > limits["cap_w"] or acc_off + 4 * m * n > limits["cap_acc"]:
        raise IsaError("range")
    return pack(opcode("ADD_BIAS", isa), 0, m, n, 0, acc_off, w_off)


def encode_relu(
    m: int,
    n: int,
    acc_off: int,
    *,
    rows: int,
    cols: int,
    isa: dict | None = None,
) -> bytes:
    isa = isa or BASELINE
    limits = _limits(isa)
    _check_vector(0, m, n, 0, rows, cols)
    if not 0 <= acc_off <= 0xFFFFFFFF:
        raise IsaError("offset")
    _check_acc_align(acc_off)
    if acc_off + 4 * m * n > limits["cap_acc"]:
        raise IsaError("range")
    return pack(opcode("RELU", isa), 0, m, n, 0, acc_off, 0)


def encode_requant(
    m: int,
    n: int,
    acc_off: int,
    o_off: int,
    *,
    rows: int,
    cols: int,
    isa: dict | None = None,
) -> bytes:
    isa = isa or BASELINE
    limits = _limits(isa)
    _check_vector(0, m, n, 0, rows, cols)
    if not (0 <= acc_off <= 0xFFFFFFFF and 0 <= o_off <= 0xFFFFFFFF):
        raise IsaError("offset")
    _check_acc_align(acc_off)
    if acc_off + 4 * m * n > limits["cap_acc"] or o_off + m * n > limits["cap_o"]:
        raise IsaError("range")
    return pack(opcode("REQUANT", isa), 0, m, n, 0, acc_off, o_off)


def encode_sync(*, isa: dict | None = None) -> bytes:
    return pack(opcode("SYNC", isa or BASELINE), 0, 0, 0, 0, 0, 0)


def encode_halt(*, isa: dict | None = None) -> bytes:
    return pack(opcode("HALT", isa or BASELINE), 0, 0, 0, 0, 0, 0)


def disassemble(blob: bytes, *, isa: dict | None = None) -> dict:
    isa = isa or BASELINE
    by_op = _opcode_table(isa)
    op, flags, m, n, k, x, y = unpack(blob)
    name = by_op.get(op)
    if name is None:
        raise IsaError("opcode")
    fields: dict = {"opcode": name, "flags": flags, "m": m, "n": n, "k": k, "x": x, "y": y}
    if name in ("LOAD", "STORE"):
        _check_dma_flags(flags)
        if k != 0:
            raise IsaError("k")
        fields["region"] = flags & 0x03
        fields["ext"] = x
        fields["local"] = y
        fields["nbytes"] = _nbytes_from_mn(m, n)
    elif name in ("MATMUL", "MATMUL_ACC"):
        if flags != 0:
            raise IsaError("flags")
        fields["a_off"] = x & 0xFFFF
        fields["w_off"] = x >> 16
        fields["acc_off"] = y
    elif name == "ADD_BIAS":
        if flags != 0 or k != 0:
            raise IsaError("flags")
        fields["acc_off"] = x
        fields["w_off"] = y
    elif name == "RELU":
        if flags != 0 or k != 0 or y != 0:
            raise IsaError("flags")
        fields["acc_off"] = x
    elif name == "REQUANT":
        if flags != 0 or k != 0:
            raise IsaError("flags")
        fields["acc_off"] = x
        fields["o_off"] = y
    elif name in ("SYNC", "HALT"):
        if flags or m or n or k or x or y:
            raise IsaError("flags")
    else:
        raise IsaError("opcode")
    return fields


def validate_program(blobs: list[bytes], *, isa: dict | None = None) -> None:
    isa = isa or BASELINE
    if not blobs:
        raise IsaError("empty")
    if len(blobs) > 256:
        raise IsaError("length")
    for blob in blobs:
        if len(blob) != 16:
            raise IsaError("length")
    last = unpack(blobs[-1])[0]
    if last != opcode("HALT", isa):
        raise IsaError("HALT")