# TPU-G32-EXEC executor sign-off

- **Project:** MiniTPU
- **Task:** TPU-G32-EXEC
- **RTL under test:** `rtl/ctrl/tpu_csr.sv`
- **SHA-256 (pre/post):** `49934c9a6f03090ec29ac1c4ca334fbdbbf6cd11181bf98653edace189c75e7b`
- **Command:** `PYTHONDONTWRITEBYTECODE=1 make -C verification/csr`
- **Simulation:** RTL cocotb/Verilator (not synthesis)

## Evidence

- Reproduced CSR test from repo root per assignment
- `test_csr.test_csr_map_and_rw` — PASS (1/1)

## Verdict

**PASS** — `make -C verification/csr` exited 0; RTL hash unchanged pre/post run.