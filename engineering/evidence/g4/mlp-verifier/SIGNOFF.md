# TPU-G4-MLP-VERIFY compiler signoff

| Field | Value |
|-------|-------|
| Project | MiniTPU (`05-mini-tpu`) |
| Task | TPU-G4-MLP-VERIFY |
| Target | `sw/compiler/mlp.py` (read-only) |
| Verdict | **PASS** |
| Review | same-model-family (not adversarial) |

## Scope limits

- Does **not** execute the lowered program on RTL or hardware.
- Does **not** validate a trained model or ONNX graph; only static-shape lowering self-check.

## Command

```text
PYTHONDONTWRITEBYTECODE=1 …/FPGA_projects/.venv/bin/python sw/compiler/mlp.py
```

| Result | Value |
|--------|-------|
| Exit code | 0 |
| Stdout | `mlp ok` |

Cwd: project root `05-mini-tpu`.

## Static checks on `mlp.py`

- Module docstring: "Tiny static-shape MLP instruction lowerer (**not an ONNX importer**)."
- No `onnx` import or ONNX API usage.
- `main()` self-check: single layer with `m=1`, `n=1`, `k=1`; round-trip encode/disassemble per instruction; `validate_program`; terminal `HALT`.

## Source under test

| Path | SHA-256 |
|------|---------|
| `sw/compiler/mlp.py` | `813460f09bf31e1680ff00226d9cd63f3363c7cf0c6e4d50221a5acc6cad2a20` |

## Files changed

- `engineering/evidence/g4/mlp-verifier/SIGNOFF.md` (this report)

## Unsupported claims

- Functional correctness on silicon/RTL (not run).
- Numerical parity with any reference MLP weights (synthetic 1×1×1 layer only).