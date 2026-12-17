# G2.1 executor reproduction — SIGNOFF

**Role:** executor reproduction (not independent verifier).

**Commit:** `3a13f8acd7297f83b96efd2e5abb5480a0336a71cb37ec979fc3cd964060135a`  
**Tree:** `511d8bf8e94a5bc310c63eb474e3e94bae06599ae90d8dcbc3f902904aed35a3`

## RTL hash (`rtl/memory/tpu_spad.sv`)

```
77755e20512ac5bb8a124aa53e2eaf0e755c2c8bfdd2bef226895635438c0d5b
```

Matches verifier baseline recorded in `engineering/evidence/g2.1/verifier/SIGNOFF.md`.

## V03 scratchpad contract

| Check | Result |
|-------|--------|
| `sha256sum rtl/memory/tpu_spad.sv` matches verifier digest | PASS |
| `PYTHONDONTWRITEBYTECODE=1 make -C verification/memory` exit code | **0** — `test_spad.v03_scratchpad_contract` PASS |

**V03 verdict:** PASS (hash match + memory make exit 0).

Build capacities are Makefile overrides **64/64/32/32** (regions A/W/ACC/O), not a full 32 KiB fill. Initialized-byte tracking is exercised in the testbench, not implemented in RTL.

## Repo smoke (informational)

`PYTHONDONTWRITEBYTECODE=1 COCOTB_RANDOM_SEED=20261217 make -j1 smoke` exit code: **0**.

No synthesis claim.

## Artifacts

- `commands.sh` — command sequence
- `memory_make.log` — full `make -C verification/memory` output
- `smoke.log` — full repo-root smoke output
- `rtl_hash.txt`, `exit_codes.txt`
