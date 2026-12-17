"""Scalar checks. No pytest. Run: python verification/unit/test_numeric.py"""

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

from model.cycle.steps import enabled_steps
from model.golden.matmul import add_i32, mul_i8, tile
from scripts.gen_pkg import render_pkg
from sw.assembler.encode import IsaError, check_gemm, encode_matmul, pack, unpack
from sw.assembler.isa import load_isa


def indep_prod(a: int, b: int) -> int:
    if a >= 128:
        a -= 256
    if b >= 128:
        b -= 256
    return a * b


def main() -> None:
    isa = load_isa()
    pkg = ROOT / "rtl" / "common" / "tpu_pkg.sv"
    assert pkg.read_bytes() == render_pkg(isa).encode(), "stale tpu_pkg.sv, run make gen"
    assert isa["scalars"]["abi_version"] == 0x00010000
    assert isa["status"]["INTERNAL"] == 8
    assert isa["opcodes"]["MATMUL"] == 0x10
    assert isa["scalars"]["id"] == 0x4D545055
    assert isa["scalars"]["max_k"] == 256
    assert [isa["scalars"][f"cap_{region}"] for region in ("a", "w", "acc", "o")] == [
        32768, 32768, 16384, 16384
    ]

    for a in range(256):
        for b in range(256):
            assert mul_i8(a, b) == indep_prod(a, b)
    assert mul_i8(0x80, 0x80) == 16384
    assert mul_i8(0x80, 127) == -16256
    assert mul_i8(127, 127) == 16129
    assert mul_i8(0xFF, 0xFF) == 1

    prod = 16384
    n = (1 << 32) // prod + 3
    acc = 0
    for _ in range(n):
        acc = add_i32(acc, prod)
    assert n * prod > (1 << 32)
    assert acc == (n * prod) & 0xFFFFFFFF

    assert enabled_steps(1, 1, 1) == 1
    assert enabled_steps(1, 4, 4) == 7
    assert enabled_steps(256, 4, 4) == 262
    assert enabled_steps(16, 8, 8) == 30
    try:
        enabled_steps(0, 4, 4)
    except ValueError:
        pass
    else:
        raise SystemExit("k=0 accepted")

    assert tile([[1], [3]], [[5, 7]], 2, 2, 2, 2, 1) == [[5, 7], [15, 21]]
    assert tile([[1, 2]], [[3], [4]], 1, 1, 1, 1, 2) == [[11]]
    assert tile([[1], [9]], [[4, 8]], 2, 2, 1, 1, 1) == [[4, 0], [0, 0]]

    example = bytes.fromhex("10 00 08 00 08 00 10 00 00 00 00 00 00 00 00 00")
    blob = encode_matmul(8, 8, 16, rows=8, cols=8)
    assert blob == example
    assert unpack(blob) == (0x10, 0, 8, 8, 16, 0, 0)
    assert unpack(pack(0x10, 0, 8, 8, 16, 0, 0)) == (0x10, 0, 8, 8, 16, 0, 0)
    packed = encode_matmul(2, 3, 4, a_off=1, w_off=2, acc_off=8, rows=8, cols=8)
    assert unpack(packed) == (0x10, 0, 2, 3, 4, 0x00020001, 8)

    a_end, w_end, acc_end = 32768 - 2 * 5, 32768 - 5 * 3, 16384 - 4 * 2 * 3
    edge = encode_matmul(2, 3, 5, a_end, w_end, acc_end, rows=8, cols=8)
    assert unpack(edge)[5:] == (a_end | w_end << 16, acc_end)
    small = {**isa, "scalars": {"max_k": 4, "cap_a": 8}}
    assert encode_matmul(2, 3, 4, rows=8, cols=8, isa=small) == pack(0x10, 0, 2, 3, 4, 0, 0)

    rejects = (
        lambda: check_gemm(1, 8, 8, 16, 8, 8),
        lambda: check_gemm(0, 0, 8, 16, 8, 8),
        lambda: check_gemm(0, 8, 9, 16, 8, 8),
        lambda: check_gemm(0, 8, 8, 0, 8, 8),
        lambda: check_gemm(0, 8, 8, 257, 8, 8),
        lambda: check_gemm(0, 8, 8, 257, 8, 8, max_k=257),
        lambda: encode_matmul(1, 1, 257, rows=8, cols=8, max_k=257),
        lambda: encode_matmul(1, 1, 5, rows=8, cols=8, isa=small, max_k=256),
        lambda: encode_matmul(8, 8, 16, rows=4, cols=8),
        lambda: encode_matmul(2, 3, 5, a_off=a_end + 1, rows=8, cols=8),
        lambda: encode_matmul(2, 3, 5, w_off=w_end + 1, rows=8, cols=8),
        lambda: encode_matmul(2, 3, 5, acc_off=acc_end + 4, rows=8, cols=8),
        lambda: encode_matmul(2, 3, 5, acc_off=1, rows=8, cols=8),
        lambda: encode_matmul(1, 1, 5, rows=8, cols=8, isa=small),
        lambda: encode_matmul(3, 1, 4, rows=8, cols=8, isa=small),
        lambda: pack(0x100, 0, 1, 1, 1, 0, 0),
    )
    for call in rejects:
        try:
            call()
        except IsaError:
            continue
        raise SystemExit(f"accepted illegal: {call}")
    print("numeric ok")


if __name__ == "__main__":
    main()
