# G2.3 executor signoff

## Verdict

**PASS**

## Scope

Executor reproduction of V05 vector verification (`verification/vec`).

## Command

`PYTHONDONTWRITEBYTECODE=1 make -C verification/vec`

## Result

- Exit code: **0**
- Cocotb: **TESTS=1 PASS=1 FAIL=0** (`test_vec.vec_v05_directed`)

## RTL hashes (unchanged before and after run)

| File | SHA-256 |
|------|---------|
| `rtl/vec/tpu_vec.sv` | `6751628e6ff09b7374580eb5966a77cc630ffa742e7efa6b7fccdf0af8eced84` |
| `rtl/vec/tpu_vec_top.sv` | `eefe61ebe57c1bc3758798c87176de97a2bf8a6baf3e84e0d5a746b8368d8ca9` |

## Parameters

- CAP: **64** (CAP_A, CAP_W, CAP_ACC, CAP_O via Makefile generics)

## Notes

- Simulation only; not synthesis.