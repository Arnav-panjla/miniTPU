# Independent verifier signoff — TPU-G15-VERIFY

**Project:** MiniTPU (P05)  
**Task:** TPU-G15-VERIFY  
**Reviewer role:** worker-verifier (did not author RTL, sby, Makefile, or executor evidence)  
**Label:** same-model-family (verifier did not implement G1.5; not a substitute for adversarial review)

## Candidate

| Item | Value |
|------|-------|
| HEAD commit | `1ccd9273eda7970389d22eca52b024d0f9ac6e8ca89f994d0244d9415f7f14d1` |
| Tree | `a67658830bb9e4352d4d59e38de1a02cca9e079f8a1259790a89f9f2058c42e8` |
| Source manifest digest (before & after) | `67cd708c50cb83849d3ded8c705cfd2efd72d83f9aad2322ecb73f630d7e79d7` |

Manifest method matches executor: `git ls-files` minus `.agents/`, `.aws/`, `.codex/`, `engineering/evidence/`, `miniTPU-init/`; per-file SHA-256, sorted, digest of list. Untracked paths (docs/adr, rtl/memory, etc.) were excluded.

## Diff review (`5ee4ba4..1ccd927`)

Two commits: `7aada62` (G1.5 PE/skew/array monitors + formal), `1ccd927` (formal path fix).

- **`tpu_pe.sv`:** Existing `always_ff` MAC/forward datapath unchanged. Additions are `ifdef FORMAL`/`VERILATOR` contract monitors only; comments state monitors do not drive PE ports. Confirmed: monitors are separate `always_ff` that sample ports and assert; no assignments to `a_o`, `b_o`, `acc`, etc.
- **`tpu_skew.sv`, `tpu_mxu.sv`:** Simulation assertions only under `VERILATOR`.
- **`verification/formal/tpu_pe.sby`, Makefile `formal-pe`:** Bounded BMC on `tpu_pe` only.

## Commands and results

| Command | Exit | Evidence |
|---------|------|----------|
| `PYTHONDONTWRITEBYTECODE=1 COCOTB_RANDOM_SEED=20261217 make -j1 smoke` | 0 | `smoke.log` |
| `make -j1 formal-pe` | 0 | `formal-pe.log` |

Formal log contains: `DONE (PASS, rc=0)` (depth 16, smtbmc/z3).

## Novel check

See `skew-w0-monitor-review.md`. Stall-time `w_edge == hold_d` is structurally redundant with the lane-0 mux; false-fail not shown. Step-cycle hold bugs may rely on delayed `w0_d` checks.

## Limitations

- Formal: bounded BMC depth **16** on **`tpu_pe` only**; not unbounded proof.
- Skew and array properties: **Verilator simulation assertions** in smoke, not formal.
- Not synthesis signoff; not hardware validation.
- Historical commit `9486571106f193c55e5b9b5ee96b23994b87216c` is **not** in this git database; this run does **not** replace `engineering/evidence/g1/9486571106f193c55e5b9b5ee96b23994b87216c/`.

## Verdict

**PASS** — HEAD/tree/manifest match executor; smoke and formal-pe exit 0 with required formal DONE line.

Artifacts: `source-manifest.txt`, `commands.log`, `checksums.sha256`, logs above.