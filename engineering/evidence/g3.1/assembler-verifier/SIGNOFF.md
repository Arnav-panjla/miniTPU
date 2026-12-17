# TPU-G31-ASM-VERIFY assembler signoff

| Field | Value |
|-------|-------|
| Project | MiniTPU (`05-mini-tpu`) |
| Task | TPU-G31-ASM-VERIFY |
| Target | `sw/assembler/encode.py` (read-only) |
| Verdict | **PASS** |
| Review | same-model-family (not adversarial) |

## Commands

| Test | Exit |
|------|------|
| `verification/unit/test_numeric.py` | 0 |
| `verification/unit/test_isa.py` | 0 |

Run: `PYTHONDONTWRITEBYTECODE=1 …/.venv/bin/python` from project root.

## encode.py static checks

- Opcodes with encoders / disassemble paths: LOAD, STORE, MATMUL, MATMUL_ACC, ADD_BIAS, RELU, REQUANT, SYNC, HALT (nine).
- DMA `nbytes`: `_nbytes_fields` sets `m = nbytes & 0xFFFF`, `n = nbytes >> 16`; `_nbytes_from_mn` inverts.
- `validate_program`: last instruction opcode must be HALT or raises `IsaError("HALT")`.

## Files changed

- `engineering/evidence/g3.1/assembler-verifier/SIGNOFF.md` (this report)