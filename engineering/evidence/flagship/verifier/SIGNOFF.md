# TPU-B-FLAGSHIP-VERIFY independent verifier signoff

- **Project:** MiniTPU (`05-mini-tpu`)
- **Task:** TPU-B-FLAGSHIP-VERIFY
- **Review:** same-model-family (did not author counter RTL or flagship workload)
- **Verdict:** PASS

## Git gate

| Check | Value |
|-------|--------|
| HEAD | `4344102af91436c2b8aa5b379b6e13208760588c75d804233570a99e6fca80dd` |
| HEAD^ | `51d692daae07aed41b710a26350d14cce0e137479be868b6de412b58d797fa90` |
| Tracked modifications | none (untracked evidence only) |

## Commands (sequential, MiniTPU root)

| Step | Command | Exit |
|------|---------|------|
| 1 | `PYTHONDONTWRITEBYTECODE=1 ../.venv/bin/python verification/unit/test_isa.py` | 0 |
| 2 | `PYTHONDONTWRITEBYTECODE=1 make -C verification/integ` | 0 |
| 3 | `PYTHONDONTWRITEBYTECODE=1 make -C verification/top` | 0 |

Integ summary: `TESTS=2 PASS=2 FAIL=0` (`g24_chained_matmul_postprocess`, `flagship_local_memory`).

## Top suite (`top.log`)

- Cocotb regression line: `** test_top.test_flagship_dma_roundtrip   PASS**` (see `engineering/evidence/flagship/verifier/top.log`).
- Summary: `TESTS=2 PASS=2 FAIL=0 SKIP=0`.
- **Counter literals in `top.log`:** `37037` and `1148` do **not** appear in the cocotb stdout log (assertions are silent on pass). The same top run wrote `engineering/evidence/flagship/verifier/flagship.json` with busy counters `[37037, 37037]` and index-6 value `1148` on both launches.

## Scope note

Evidence is **RTL simulation** (cocotb/Verilator), not synthesis or place-and-route.

Root `Makefile` target `demo-g2` runs `$(MAKE) -C verification/integ` only; it is **not** a separate 13×259 local-memory binary target.

## Artifacts

- `engineering/evidence/flagship/verifier/isa.log`
- `engineering/evidence/flagship/verifier/integ.log`
- `engineering/evidence/flagship/verifier/top.log`
- `engineering/evidence/flagship/verifier/flagship.json`