"""Tiny static-shape MLP instruction lowerer (not an ONNX importer)."""

from __future__ import annotations

import os
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sw.assembler.encode import (
    IsaError,
    disassemble,
    encode_add_bias,
    encode_halt,
    encode_load,
    encode_matmul,
    encode_matmul_acc,
    encode_relu,
    encode_requant,
    encode_store,
    validate_program,
)

REGION_A = 0
REGION_W = 1
REGION_ACC = 2
REGION_O = 3


def _shape_ok(layer: dict) -> bool:
    m, n, k = layer["m"], layer["n"], layer["k"]
    return 1 <= m <= 8 and 1 <= n <= 8 and 1 <= k <= 256


def _gemm_enc(
    layer: dict,
    m: int,
    n: int,
    k: int,
    acc_local: int,
    *,
    rows: int,
    cols: int,
) -> bytes:
    args = dict(
        m=m,
        n=n,
        k=k,
        a_off=0,
        w_off=0,
        acc_off=acc_local,
        rows=rows,
        cols=cols,
    )
    if layer.get("matmul_acc"):
        return encode_matmul_acc(**args)
    return encode_matmul(**args)


def compile_mlp(layers: list[dict], *, rows: int | None = None, cols: int | None = None) -> list[bytes]:
    if rows is None:
        rows = int(os.environ.get("R", "8"))
    if cols is None:
        cols = int(os.environ.get("C", "8"))
    prog: list[bytes] = []
    for layer in layers:
        if not _shape_ok(layer):
            raise ValueError("layer shape out of range")
        m, n, k = layer["m"], layer["n"], layer["k"]
        acc_local = layer["acc_local"]
        prog.append(encode_load(REGION_A, layer["a_ext"], 0, m * k))
        prog.append(encode_load(REGION_W, layer["w_ext"], 0, k * n))
        prog.append(_gemm_enc(layer, m, n, k, acc_local, rows=rows, cols=cols))
        bias_local = layer.get("bias_local")
        if bias_local is not None:
            prog.append(
                encode_add_bias(m, n, acc_local, bias_local, rows=rows, cols=cols)
            )
        if layer.get("relu"):
            prog.append(encode_relu(m, n, acc_local, rows=rows, cols=cols))
        requant = layer.get("requant")
        if requant is not None:
            o_local = requant["o_local"]
            prog.append(
                encode_requant(m, n, acc_local, o_local, rows=rows, cols=cols)
            )
            prog.append(encode_store(REGION_O, layer["o_ext"], o_local, m * n))
        else:
            prog.append(
                encode_store(REGION_ACC, layer["o_ext"], acc_local, 4 * m * n)
            )
    prog.append(encode_halt())
    return prog


def _round_trip(blob: bytes, *, rows: int, cols: int) -> None:
    fields = disassemble(blob)
    name = fields["opcode"]
    if name == "LOAD":
        assert encode_load(fields["region"], fields["ext"], fields["local"], fields["nbytes"]) == blob
    elif name == "STORE":
        assert encode_store(fields["region"], fields["ext"], fields["local"], fields["nbytes"]) == blob
    elif name == "MATMUL":
        assert (
            encode_matmul(
                fields["m"],
                fields["n"],
                fields["k"],
                fields["a_off"],
                fields["w_off"],
                fields["acc_off"],
                rows=rows,
                cols=cols,
            )
            == blob
        )
    elif name == "MATMUL_ACC":
        assert (
            encode_matmul_acc(
                fields["m"],
                fields["n"],
                fields["k"],
                fields["a_off"],
                fields["w_off"],
                fields["acc_off"],
                rows=rows,
                cols=cols,
            )
            == blob
        )
    elif name == "ADD_BIAS":
        assert (
            encode_add_bias(
                fields["m"], fields["n"], fields["acc_off"], fields["w_off"], rows=rows, cols=cols
            )
            == blob
        )
    elif name == "RELU":
        assert encode_relu(fields["m"], fields["n"], fields["acc_off"], rows=rows, cols=cols) == blob
    elif name == "REQUANT":
        assert (
            encode_requant(
                fields["m"], fields["n"], fields["acc_off"], fields["o_off"], rows=rows, cols=cols
            )
            == blob
        )
    elif name == "HALT":
        assert encode_halt() == blob
    else:
        raise IsaError("opcode")


def main() -> None:
    rows, cols = int(os.environ.get("R", "8")), int(os.environ.get("C", "8"))
    layer = {
        "m": 1,
        "n": 1,
        "k": 1,
        "a_ext": 0x1000,
        "w_ext": 0x1100,
        "acc_local": 0,
        "o_ext": 0x2000,
        "bias_local": None,
        "relu": False,
        "requant": None,
    }
    prog = compile_mlp([layer], rows=rows, cols=cols)
    for blob in prog:
        _round_trip(blob, rows=rows, cols=cols)
    validate_program(prog)
    if disassemble(prog[-1])["opcode"] != "HALT":
        raise SystemExit("missing HALT")
    print("mlp ok")


if __name__ == "__main__":
    try:
        main()
    except (IsaError, ValueError, AssertionError, KeyError):
        raise SystemExit(1) from None