# TPU-G33-EXEC executor signoff

- **Project:** MiniTPU (`05-mini-tpu`)
- **Task:** TPU-G33-EXEC
- **Verdict:** PASS
- **Exit code:** 0

## Frozen inputs (unchanged pre/post run)

| Check | Value |
|-------|-------|
| `rtl/dma/tpu_dma_adapter.sv` SHA-256 | `04c81992186aea0c02273dd0a3177be08432d2648968308ee1a7855c579abab9` |
| P04 HEAD | `335ff7fdedf11b012d2cfaf45dc629209ff6473fe4f8993d890f7183fe25ec57` |

## Command

```text
PYTHONDONTWRITEBYTECODE=1 make -C verification/dma
```

(from `05-mini-tpu` root)

## Scope

- **4 directed cocotb cases** against `tpu_dma_adapter` with **real P04 `dma_top`** (Verilator simulation, **not synthesis**).
- Sticky P04 errors and mid-transfer faults were **not** in this run.

## Results

**Summary:** TESTS=4 PASS=4 FAIL=0 (940 ns sim time).