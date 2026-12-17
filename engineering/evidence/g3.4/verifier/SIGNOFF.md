# TPU-G34-TEST-PREP verifier signoff

- **Project:** MiniTPU (`05-mini-tpu`)
- **Task:** TPU-G34-TEST-PREP (execute)
- **Review:** same-model-family
- **Verdict:** PASS
- **Exit code:** 0

## Frozen inputs (unchanged pre/post run)

| Check | Value |
|-------|-------|
| `rtl/top/tpu_top.sv` SHA-256 | `727b4b3a668d1e4fc46b5ade783ba0175ce260282b1f9b944a4e8940821f2825` |

## Command

```text
PYTHONDONTWRITEBYTECODE=1 make -C verification/top
```

(from `05-mini-tpu` root)

## Test harness edits (verifier only)

- `verification/top/Makefile`: drop Verilator-invalid `-Pdma_top.*` (READ/WRITE_IMPL fixed at 0 in `tpu_dma_adapter`); pass only `tpu_top` parameters on `-G` (`CAP_K` / `CAP_IMEM` are internal to `tpu_csr`).

## Results (cocotb / Verilator)

| Test | Status |
|------|--------|
| `test_ddr_load_matmul_1x1` | PASS |

**Summary:** 1 pass / 0 fail. Cocotb seed (from log): 1797536088. ACC word after DDR LOAD + MATMUL 1×1×1 = 6.

## Evidence

- `engineering/evidence/g3.4/verifier/sim.log`
- `verification/top/sim_build/top/results.xml`

## Scope

Not the 13×259 flagship. Illegal START coverage remains in `verification/csr`.