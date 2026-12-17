# State

G1.5 verification baseline accepted on 2026-12-17.

- Signed source commit `1ccd9273eda7970389d22eca52b024d0f9ac6e8ca89f994d0244d9415f7f14d1`, tree `a67658830bb9e4352d4d59e38de1a02cca9e079f8a1259790a89f9f2058c42e8`.
- Executor and independent verifier evidence under `engineering/evidence/g1.5/1ccd9273eda7970389d22eca52b024d0f9ac6e8ca89f994d0244d9415f7f14d1/`; both SIGNOFF files record **PASS**.
- Source manifest SHA-256 (tracked sources, excluding `.agents/`, `.aws/`, `.codex/`, `engineering/evidence/`, `miniTPU-init/`): `67cd708c50cb83849d3ded8c705cfd2efd72d83f9aad2322ecb73f630d7e79d7`.
- `make smoke` and `make formal-pe` exit 0. Formal run ends with SymbiYosys **DONE (PASS, rc=0)**: bounded BMC depth **16**, engine **smtbmc z3**, module **`tpu_pe` only**. Skew and array contract checks remain Verilator simulation assertions in smoke, not formal properties.
- Acceptance is bounded simulation regression plus depth-16 PE BMC, not unbounded proof and not complete internal-state observation. No synthesis signoff and no hardware validation.
- Historical G1 evidence remains keyed by `9486571106f193c55e5b9b5ee96b23994b87216c` under `engineering/evidence/g1/`; that commit object is absent from this git database (see `engineering/evidence/g1/TRACE.md`). G1.5 does not replace that directory.
- Superseded formal-path failure evidence is retained at `engineering/evidence/g1.5/7aada623483e6a4b855ddde39d07facb78da7ead6ebbee901745ea643ee36e3a/executor/` (SymbiYosys could not copy RTL because `[files]` paths resolved from the repo root).

G2.1 banked scratchpad accepted on 2026-12-17.

- Signed source commit `3a13f8acd7297f83b96efd2e5abb5480a0336a71cb37ec979fc3cd964060135a` (includes the G1.5 baseline above; evidence commits that record this baseline are not the signed source).
- RTL `rtl/memory/tpu_spad.sv` SHA-256: `77755e20512ac5bb8a124aa53e2eaf0e755c2c8bfdd2bef226895635438c0d5b`.
- Architecture: four regions, eight banks, four clients, fixed priority, same-region serialization, cross-region parallel grants.
- V03 cocotb **PASS** (`verification/memory/test_spad.py`, seed **20261218**). Makefile elaborated capacities **64/64/32/32** (regions A/W/ACC/O), not a full 32 KiB fill.
- Executor reran `make -C verification/memory` and repo-root `make smoke` on the signed source; both exit **0** (see `engineering/evidence/g2.1/3a13f8acd7297f83b96efd2e5abb5480a0336a71cb37ec979fc3cd964060135a/executor/`).
- Independent verifier **PASS** on the same RTL hash before the evidence commit (`engineering/evidence/g2.1/verifier/SIGNOFF.md`); same-model-family review, not adversarial.
- Initialized-byte tracking is exercised in the testbench, not implemented in RTL. Per-bank arrays are simulation memory, not inferred-RAM or synthesis evidence. No synthesis signoff.

- No pending candidates or active leases. Vivado is absent. ORFS image is available; execution remains untested.
- Next programme milestone is **G2.2 tile loader and compute controller**. G2.3, G2.4, and full **G2** (loader beyond G2.2 scope as phased, accumulation, vector V03–V05) are **not started**. **G3** is **not started**.

Evidence commits that record verification baselines are not the signed source commits above.