# TPU-G21-V03 verifier signoff

| Field | Value |
|-------|-------|
| Task | TPU-G21-V03 |
| RTL | `rtl/memory/tpu_spad.sv` |
| SHA-256 | `77755e20512ac5bb8a124aa53e2eaf0e755c2c8bfdd2bef226895635438c0d5b` |
| Match `result.json` | yes |
| Test | `verification/memory/test_spad.py` (seed 20261218) |
| Build | `verification/memory/Makefile` (CAP_* 64/64/32/32) |
| Verdict | **PASS** |
| Review | same-model-family (not adversarial) |
| Exit code | 0 |
| Log | `engineering/evidence/g2.1/verifier/run.log` |

Simulation: `make -C verification/memory` from project root. One cocotb regression, 1/1 PASS @ 13241 ns.

RTL contract breaks observed: none on this hash.

Testbench notes (not RTL defects): cocotb `write` port via `dut["write"]`; scoreboard uses `active` metadata and `resp_valid` rising edges; contention drain keeps loser `req_valid` through winner consume; wait `+1` on the cycle a waiter is granted; counter delta math `c1[i]-c0[i]`; reset check uses packed `resp_valid.value` after 1 ns settle.