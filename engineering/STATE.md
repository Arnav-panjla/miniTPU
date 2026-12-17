# State

G1.5 verification baseline accepted on 2026-12-17.

- Signed source commit `1ccd9273eda7970389d22eca52b024d0f9ac6e8ca89f994d0244d9415f7f14d1`, tree `a67658830bb9e4352d4d59e38de1a02cca9e079f8a1259790a89f9f2058c42e8`.
- Executor and independent verifier evidence under `engineering/evidence/g1.5/1ccd9273eda7970389d22eca52b024d0f9ac6e8ca89f994d0244d9415f7f14d1/`; both SIGNOFF files record **PASS**.
- Source manifest SHA-256 (tracked sources, excluding `.agents/`, `.aws/`, `.codex/`, `engineering/evidence/`, `miniTPU-init/`): `67cd708c50cb83849d3ded8c705cfd2efd72d83f9aad2322ecb73f630d7e79d7`.
- `make smoke` and `make formal-pe` exit 0. Formal run ends with SymbiYosys **DONE (PASS, rc=0)**: bounded BMC depth **16**, engine **smtbmc z3**, module **`tpu_pe` only**. Skew and array contract checks remain Verilator simulation assertions in smoke, not formal properties.
- Acceptance is bounded simulation regression plus depth-16 PE BMC, not unbounded proof and not complete internal-state observation. No synthesis signoff and no hardware validation.
- Historical G1 evidence remains keyed by `9486571106f193c55e5b9b5ee96b23994b87216c` under `engineering/evidence/g1/`; that commit object is absent from this git database (see `engineering/evidence/g1/TRACE.md`). G1.5 does not replace that directory.
- Superseded formal-path failure evidence is retained at `engineering/evidence/g1.5/7aada623483e6a4b855ddde39d07facb78da7ead6ebbee901745ea643ee36e3a/executor/` (SymbiYosys could not copy RTL because `[files]` paths resolved from the repo root).
- Untracked `rtl/memory/tpu_spad.sv` is a draft only; it is **not** accepted and is **not** part of the signed commit.
- No pending candidates or active leases. Vivado is absent. ORFS image is available; execution remains untested.
- Next programme milestone is **G2.1 banked scratchpad**. Full G2 (loader, accumulation, vector V03–V05) is **not started**.

Evidence commits that record verification baselines are not the signed source commit above.