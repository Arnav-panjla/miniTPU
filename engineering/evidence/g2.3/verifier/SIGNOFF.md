# TPU-G23-V05 verifier signoff

| Field | Value |
|-------|-------|
| Project | MiniTPU |
| Task | TPU-G23-V05 |
| Verdict | **PASS** |
| Review | same-model-family (not adversarial) |
| Golden | `model/golden/vec.py` |
| Test | `verification/vec/test_vec.py` |
| Build | `make -C verification/vec` (CAP 64) |
| Exit code | **0** |
| Log | `engineering/evidence/g2.3/verifier/run.log` |

## RTL SHA-256 (pre- and post-run)

| File | SHA-256 |
|------|---------|
| `rtl/vec/tpu_vec.sv` | `6751628e6ff09b7374580eb5966a77cc630ffa742e7efa6b7fccdf0af8eced84` |
| `rtl/vec/tpu_vec_top.sv` | `eefe61ebe57c1bc3758798c87176de97a2bf8a6baf3e84e0d5a746b8368d8ca9` |

## Result

Cocotb `vec_v05_directed`: **1/1 PASS** @ 2360 ns. Directed V05 vs golden: bias wrap, RELU, requant ties/shifts/multipliers/saturation, rejected shift 63 and unaligned ACC (memory unchanged).

## Commands

```sh
make -C verification/vec
```

Test-only fixes this wave: scratchpad `mem_*` resp consume handshake; requant addresses within CAP_ACC=64.