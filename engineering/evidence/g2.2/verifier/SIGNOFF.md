# TPU-G22-V04 verifier signoff

| Field | Value |
|-------|-------|
| Task | TPU-G22-V04 |
| Project | MiniTPU |
| Verdict | **PASS** |
| Review | same-model-family |
| Exit code | 0 |
| Log | `engineering/evidence/g2.2/verifier/run.log` |

**SHA-256 (pre/post run):**
| File | Hash |
|------|------|
| `rtl/compute/tpu_tile_loader.sv` | `02834e13fa1cd273ace0b67b542cd62c654956a20cc732501b63a98f55764aa3` |
| `rtl/compute/tpu_compute.sv` | `6955a1ad4562f4ae4fb8308188e631bef26db0a6fa6780328489a403e2f56628` |
| `rtl/compute/tpu_g2_top.sv` | `8084b497dbbd709494e00ca076e0f8c83a9beff48e6eb8c33d705903acf56535` |

Command: `PYTHONDONTWRITEBYTECODE=1 make -C verification/compute` from project root. Test-only fix: `host_xfer` samples `c3_resp_valid` after the accept edge instead of polling `c3_req_ready` post-edge; `peek=True` for post-MATMUL ACC reads. RTL unchanged.

Result: cocotb **9/9 PASS**. Cases: `directed_2x2`, `identity_k1`, `zero_matrix`, `alternating_signs`, `int8_extremes`, `partial_mn_poison`, `repeated_tile`, `two_chunk_matmul_acc`, `illegal_m_k_align`.