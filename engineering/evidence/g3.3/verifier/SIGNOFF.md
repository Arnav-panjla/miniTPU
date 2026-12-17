# TPU-G33-V08 verifier signoff

- **Project:** MiniTPU (`05-mini-tpu`)
- **Task:** TPU-G33-V08
- **Review:** same-model-family (Composer implementation; independent cocotb only)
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

## Files created (verifier only)

- `verification/dma/test_dma.py`
- `verification/dma/Makefile`
- `engineering/evidence/g3.3/verifier/sim.log`

## Results (cocotb / Verilator)

| Test | Status |
|------|--------|
| `test_align_rejects` | PASS |
| `test_range_rejects` | PASS |
| `test_load_16_bytes` | PASS |
| `test_store_16_bytes` | PASS |

**Summary:** 4 pass / 0 fail. Cocotb seed (from log): 1797535679.

## Coverage vs assignment

- **ALIGN:** ext=1, nbytes=4, local=1 → status 4; no `m_axi_arvalid` / `m_axi_awvalid`.
- **RANGE:** nbytes=0; local=CAP_A → status 3; no AXI traffic.
- **LOAD:** 16 B from AXI `0x1000` → region 0 local 0; status 0; scratchpad match.
- **STORE:** 16 B to AXI `0x2000`; status 0; AXI memory match.

## Evidence

- Log: `engineering/evidence/g3.3/verifier/sim.log`
- Results XML: `verification/dma/sim_build/dma/results.xml`

## Unsupported / not claimed

- Independent Grok adversarial RTL review not performed here.
- ADR-0009 items outside exercised cases (wrap, sticky P04 error, mid-transfer faults) not covered.