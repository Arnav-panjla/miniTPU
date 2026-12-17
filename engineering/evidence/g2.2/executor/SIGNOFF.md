# TPU-G22-EXEC executor signoff

| Field | Value |
|-------|-------|
| Task | TPU-G22-EXEC |
| Project | MiniTPU |
| Verdict | **PASS** |
| Exit code | 0 |
| Configuration | R=4, C=4 |
| Scope | Simulation only (not synthesis) |

**SHA-256 (pre/post run):**
| File | Hash |
|------|------|
| `rtl/compute/tpu_tile_loader.sv` | `02834e13fa1cd273ace0b67b542cd62c654956a20cc732501b63a98f55764aa3` |
| `rtl/compute/tpu_compute.sv` | `6955a1ad4562f4ae4fb8308188e631bef26db0a6fa6780328489a403e2f56628` |
| `rtl/compute/tpu_g2_top.sv` | `8084b497dbbd709494e00ca076e0f8c83a9beff48e6eb8c33d705903acf56535` |

Command: `PYTHONDONTWRITEBYTECODE=1 make -C verification/compute` from project root.

Result: cocotb **9/9 PASS** (Verilator). RTL hashes unchanged.