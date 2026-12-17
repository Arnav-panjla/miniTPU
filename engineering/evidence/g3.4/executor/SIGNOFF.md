# TPU-G34-EXEC executor signoff

- **Project:** MiniTPU (`05-mini-tpu`)
- **Task:** TPU-G34-EXEC
- **Verdict:** PASS
- **Exit code:** 0

## Frozen RTL

| Check | Value |
|-------|-------|
| `rtl/top/tpu_top.sv` SHA-256 (pre/post) | `727b4b3a668d1e4fc46b5ade783ba0175ce260282b1f9b944a4e8940821f2825` |

## Command

```text
PYTHONDONTWRITEBYTECODE=1 make -C verification/top
```

(from `05-mini-tpu` root)

## Result

Reproduced top cocotb/Verilator run (real P04 integration path via existing DMA; not the 13×259 flagship; not synthesis).

Four-instruction program: DDR LOAD of operand bytes **2** and **3**, MATMUL **1×1×1**, ACC read via host port **C3** → accumulator **6**.

| Test | Status |
|------|--------|
| `test_ddr_load_matmul_1x1` | PASS |

**Summary:** TESTS=1 PASS=1 FAIL=0. Cocotb seed: 1797536119.

## Notes

Performance counters are tied off in this top (`perf_*` unused).

## Evidence

- `engineering/evidence/g3.4/verifier/sim.log`
- `engineering/evidence/g3.4/verifier/SIGNOFF.md`