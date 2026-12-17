# TPU-G31-SEQ-V06 verifier signoff

| Field | Value |
|--------|--------|
| Task | TPU-G31-SEQ-V06 |
| Verdict | **PASS** |
| Review | same-model-family (functional cocotb only) |
| RTL SHA-256 | `95b0b5f61e4d4371148e08f77934379ba66a7ec122ffeafb78b68ba1d58fdedb` |
| Command | `PYTHONDONTWRITEBYTECODE=1 make -C verification/seq` (from MiniTPU root) |
| Exit code | 0 |
| Cases | **10 / 10** passed (`TESTS=10 PASS=10 FAIL=0`) |

## Scope

Independent cocotb against `tpu_seq` only (no compute/vec/DMA engines). Instruction bytes from `sw.assembler.encode`. REQUANT checks `vec_acc_base` / `vec_other_base`; `vec_multiplier` and `vec_shift` expected 0 per ADR.

## Evidence

- `engineering/evidence/g3.1/seq-verifier/run.log`
- `verification/seq/sim_build/seq/results.xml`
- `verification/seq/test_seq.py` (test fix: `pack()` arity for k=0 MATMUL case)

## Notes

Adversarial Grok review of RTL assumptions not performed in this pass.