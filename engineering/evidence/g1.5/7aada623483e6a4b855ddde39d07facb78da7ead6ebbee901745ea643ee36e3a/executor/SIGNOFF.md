# G1.5 executor sign-off — FAIL

Signed by the worker-executor as **executor, not independent verifier**, for commit `7aada623483e6a4b855ddde39d07facb78da7ead6ebbee901745ea643ee36e3a`, tree `8af682eef83a8c6c04e431d853ac872f92783056b6d858426090f3b19336ecce`.

Scope: **RTL_SIM** (Cocotb/Verilator smoke) plus **bounded BMC**; depth **16**; engine **smtbmc z3**; **PE only**. Skew and array checks are **simulation-only**. No synthesis and no hardware run.

Historical commit `9486571106f193c55e5b9b5ee96b23994b87216c` is absent from this git database; its evidence directory under `engineering/evidence/g1/` was not modified. The untracked scratchpad draft (`docs/adr/0003-scratchpad.md` and related memory paths) was not part of this commit or this run.

## Result

| Step | Exit code |
|------|-----------|
| `make -j1 smoke` | 0 |
| `sby -f verification/formal/tpu_pe.sby` | 1 |

**Overall: FAIL.** Smoke passed. Formal did not start: SymbiYosys failed while copying the RTL source listed in `[files]` (`../../rtl/mxu/tpu_pe.sv`); file not found (see `sby.log`). No BMC PASS summary was produced.

Source-manifest digest for tracked sources (excluding `.agents/`, `.aws/`, `.codex/`, `engineering/evidence/`, `miniTPU-init/`): `4120f52d43302c4e1527dce17459e9657e90eec2374bc8b6f06a1828a810330d`. This does **not** match the historical manifest `c5f2fead81072a4e55e64b06f48c837a55c52d2d4c49d24d6a8c25a87c6c8378` because AGENTS.md and MXU sources changed on this baseline.