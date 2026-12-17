# G1.5 executor sign-off — PASS

Signed by the worker-executor as **executor, not independent verifier**, for commit `1ccd9273eda7970389d22eca52b024d0f9ac6e8ca89f994d0244d9415f7f14d1`, tree `a67658830bb9e4352d4d59e38de1a02cca9e079f8a1259790a89f9f2058c42e8`.

Scope: **RTL_SIM** (Cocotb/Verilator smoke) plus **bounded BMC**; depth **16**; engine **smtbmc z3**; **PE only**. Skew and array assertions are **simulation-only**. No synthesis and no hardware run.

Previous commit `7aada623483e6a4b855ddde39d07facb78da7ead6ebbee901745ea643ee36e3a` failed formal only because SymbiYosys resolved `[files]` from cwd; that evidence remains under `engineering/evidence/g1.5/7aada623483e6a4b855ddde39d07facb78da7ead6ebbee901745ea643ee36e3a/executor/`. Historical commit `9486571106f193c55e5b9b5ee96b23994b87216c` is absent from git; its evidence was not modified. Untracked scratchpad files are not in this commit.

## Result

| Step | Exit code |
|------|-----------|
| `make -j1 smoke` | 0 |
| `make -j1 formal-pe` | 0 |

**Overall: PASS.** `formal-pe.log` ends with `DONE (PASS, rc=0)`.

Source-manifest digest for tracked sources (excluding `.agents/`, `.aws/`, `.codex/`, `engineering/evidence/`, `miniTPU-init/`): `67cd708c50cb83849d3ded8c705cfd2efd72d83f9aad2322ecb73f630d7e79d7`. Does not match `c5f2fead81072a4e55e64b06f48c837a55c52d2d4c49d24d6a8c25a87c6c8378` or `4120f52d43302c4e1527dce17459e9657e90eec2374bc8b6f06a1828a810330d` (Makefile and `tpu_pe.sby` path fix on this baseline).