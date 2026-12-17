# TPU-G24-TEST-PREP verifier signoff

| Field | Value |
|-------|-------|
| Task | TPU-G24-TEST-PREP |
| Project | MiniTPU |
| Verdict | **PASS** |
| Review | same-model-family |
| Exit code | 0 |
| Log | `engineering/evidence/g2.4/verifier/run.log` |

**RTL SHA-256 (pre/post run):** `30c1bc630dd157fdc524e2cb6b48d35df3dfb64fae4d78df596770b13ee9dae4` (`rtl/integ/tpu_g24_top.sv`, unchanged)

Command: `PYTHONDONTWRITEBYTECODE=1 make -C verification/integ` from project root. Seed **20261218**. Test: `g24_chained_matmul_postprocess` — 2×2, K=3 MATMUL → ADD_BIAS → RELU → REQUANT (mul=1, shift=0); golden `matmul.tile` + `vec`; INT8 region-O check; non-overlapping inactive ACC lanes (i≥m or j≥n, no addr alias with active tile).

Test-only fixes: `write_span` advances `addr`; inactive snapshot skips ACC addresses shared with the active m×n tile; `cmp_*` / `vec_*` / `c3_*` host pulse protocol per G2.2. RTL untouched.

Result: cocotb **1/1 PASS** (1481 ns sim time).