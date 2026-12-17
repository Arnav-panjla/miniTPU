# Roadmap

| Phase | Status | Acceptance |
|---|---|---|
| G0 | contract/package checks passed | Spec copy, tool manifest, ADR-0001, ADR-0002, `spec/isa.yaml`, generated package |
| G1 | bounded regression accepted at `9486571`; G1.5 re-checked at `1ccd927` | PE, skew, MXU, golden, `K+R+C-2` step count, assembler example, `make smoke`; G1.5 adds simulation assertions and depth-16 PE BMC |
| G2 | not complete | Scratchpad, loader, accumulate, vector. V03–V05. **G2.1 scratchpad passed** at `3a13f8a`. **G2.2 loader/compute passed** at `d473ec3` (V04 cocotb 9/9). **G2.3 vector passed** at `a3f007c` (V05 cocotb: bias, ReLU, requant). Accumulation/integration chain remains open. |
| G3 | not started | CSR, sequencer, DMA adapter, top. V06–V09 |
| G4–G8 | not started | Compiler, calibration, synthesis, multi-core, reproduction |

G1 does not instantiate P04. DMA stays at the boundary in ADR-0002.