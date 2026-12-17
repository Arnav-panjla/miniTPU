# TPU-G32-V07 verifier sign-off

- **Project:** MiniTPU
- **Task:** TPU-G32-V07
- **RTL under test:** `rtl/ctrl/tpu_csr.sv`
- **SHA-256 (pre/post):** `49934c9a6f03090ec29ac1c4ca334fbdbbf6cd11181bf98653edace189c75e7b`
- **Command:** `PYTHONDONTWRITEBYTECODE=1 make -C verification/csr`
- **Review label:** same-model-family (independent cocotb only; not adversarial RTL review)

## Evidence

- `verification/csr/test_csr.py` — independent AXI-Lite cocotb (decoupled AW/W, B/R hold until ready)
- `verification/csr/Makefile` — Verilator + `tpu_pkg.sv`, no `-Wno-UNOPTFLAT`
- `engineering/evidence/g3.2/verifier/csr_sim.log` — full simulator transcript and exit code

## Verdict

**PASS** when `make -C verification/csr` exits 0 and RTL hash is unchanged.