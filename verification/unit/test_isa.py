"""ISA encode/disassemble. Run: python verification/unit/test_isa.py"""

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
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
    encode_sync,
    pack,
    unpack,
    validate_program,
)
from sw.assembler.isa import load_isa


def round_trip(blob: bytes, **encode_kwargs) -> None:
    fields = disassemble(blob)
    name = fields["opcode"]
    encoders = {
        "LOAD": lambda: encode_load(
            fields["region"], fields["ext"], fields["local"], fields["nbytes"]
        ),
        "STORE": lambda: encode_store(
            fields["region"], fields["ext"], fields["local"], fields["nbytes"]
        ),
        "MATMUL": lambda: encode_matmul(
            fields["m"],
            fields["n"],
            fields["k"],
            fields["a_off"],
            fields["w_off"],
            fields["acc_off"],
            rows=encode_kwargs.get("rows", 8),
            cols=encode_kwargs.get("cols", 8),
        ),
        "MATMUL_ACC": lambda: encode_matmul_acc(
            fields["m"],
            fields["n"],
            fields["k"],
            fields["a_off"],
            fields["w_off"],
            fields["acc_off"],
            rows=encode_kwargs.get("rows", 8),
            cols=encode_kwargs.get("cols", 8),
        ),
        "ADD_BIAS": lambda: encode_add_bias(
            fields["m"], fields["n"], fields["acc_off"], fields["w_off"], rows=8, cols=8
        ),
        "RELU": lambda: encode_relu(fields["m"], fields["n"], fields["acc_off"], rows=8, cols=8),
        "REQUANT": lambda: encode_requant(
            fields["m"], fields["n"], fields["acc_off"], fields["o_off"], rows=8, cols=8
        ),
        "SYNC": encode_sync,
        "HALT": encode_halt,
    }
    assert encoders[name]() == blob


def main() -> None:
    isa = load_isa()
    load_b = encode_load(0, 0x1000, 0, 128)
    assert unpack(load_b) == (0x01, 0, 128, 0, 0, 0x1000, 0)
    round_trip(load_b)
    round_trip(encode_store(2, 0x3000, 8, 256))
    round_trip(encode_matmul(8, 8, 16, rows=8, cols=8))
    round_trip(encode_matmul_acc(2, 3, 4, 1, 2, 8, rows=8, cols=8))
    round_trip(encode_add_bias(4, 4, 0, 0, rows=8, cols=8))
    round_trip(encode_relu(8, 8, 0, rows=8, cols=8))
    round_trip(encode_requant(2, 2, 0, 64, rows=8, cols=8))
    round_trip(encode_sync())
    round_trip(encode_halt())

    prog = [encode_load(0, 0, 0, 64), encode_matmul(8, 8, 16, rows=8, cols=8), encode_halt()]
    validate_program(prog)

    rejects_prog = (
        lambda: validate_program([]),
        lambda: validate_program([encode_halt()] * 257),
        lambda: validate_program([encode_sync()]),
    )
    for call in rejects_prog:
        try:
            call()
        except IsaError:
            continue
        raise SystemExit(f"accepted illegal program: {call}")

    rejects_insn = (
        lambda: encode_load(0, 1, 0, 8),
        lambda: encode_store(0, 0, 1, 8),
        lambda: encode_load(0, 0, 0, 7),
        lambda: encode_load(0, 0xfffffff8, 0, 16),
        lambda: encode_load(4, 0, 0, 1),
        lambda: encode_load(0, 0, 0, 0),
        lambda: encode_load(0, 0, 32768, 1),
        lambda: encode_load(0, 0, 0, 128, isa={**isa, "scalars": {"cap_a": 64}}),
        lambda: disassemble(pack(0x99, 0, 0, 0, 0, 0, 0)),
        lambda: disassemble(pack(0x01, 0x04, 0, 0, 0, 0, 0)),
        lambda: disassemble(pack(0xFE, 1, 0, 0, 0, 0, 0)),
        lambda: encode_add_bias(1, 1, 1, 0, rows=8, cols=8),
        lambda: encode_requant(8, 8, 0, 16384, rows=8, cols=8),
    )
    for call in rejects_insn:
        try:
            call()
        except IsaError:
            continue
        raise SystemExit(f"accepted illegal: {call}")

    wide = {**isa, "scalars": {"cap_a": 70000}}
    big = encode_load(0, 0, 0, (1 << 16) + 256, isa=wide)
    assert disassemble(big)["nbytes"] == (1 << 16) + 256
    assert encode_load(0, 0, 0, (1 << 16) + 256, isa=wide) == big
    print("isa ok")


if __name__ == "__main__":
    main()