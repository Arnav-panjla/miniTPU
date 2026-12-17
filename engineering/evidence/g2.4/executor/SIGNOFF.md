# TPU-G24-EXEC executor signoff

| Field | Value |
|-------|-------|
| Task | TPU-G24-EXEC |
| Project | MiniTPU |
| Verdict | **PASS** |
| Exit code | 0 |
| Log | `engineering/evidence/g2.4/verifier/run.log` (chain reproduced via same make target) |

**RTL SHA-256 (pre/post run):** `30c1bc630dd157fdc524e2cb6b48d35df3dfb64fae4d78df596770b13ee9dae4` (`rtl/integ/tpu_g24_top.sv`, unchanged)

Command: `PYTHONDONTWRITEBYTECODE=1 make -C verification/integ` from project root. Seed **20261218**. **R=4 C=4** (not 13×259 flagship). Simulation only — **not synthesis**.

Chain: 2×2, **K=3** MATMUL → ADD_BIAS → RELU → REQUANT on one shared scratchpad; scalar golden match.

Result: cocotb **1/1 PASS** (`g24_chained_matmul_postprocess`, 1481 ns sim time).