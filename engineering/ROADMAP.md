# Roadmap

| Phase | Status | Acceptance |
|---|---|---|
| G0 | contract/package checks passed | Spec copy, tool manifest, ADR-0001, ADR-0002, `spec/isa.yaml`, generated package |
| G1 | bounded regression accepted at `9486571`; G1.5 re-checked at `1ccd927` | PE, skew, MXU, golden, `K+R+C-2` step count, assembler example, `make smoke`; G1.5 adds simulation assertions and depth-16 PE BMC |
| G2 | not fully complete | Scratchpad, loader, accumulate, vector, integration chain. V03–V05, G2.4 executor. **G2.1 scratchpad passed** at `3a13f8a`. **G2.2 loader/compute passed** at `d473ec3` (V04 cocotb 9/9). **G2.3 vector passed** at `a3f007c` (V05 cocotb: bias, ReLU, requant). **G2.4 small shared-memory chain passed** at `18b98f4` (2×2 K=3 MATMUL + postprocess). **DMA 13×259 flagship simulation recorded** at `4344102` (two launches, 143 outputs, CSR counters; not a separate local-memory flagship). G2 remains open. |
| G3 | not fully complete | CSR, sequencer, DMA adapter, top. V06–V09. **G3.1 sequencer passed** at `05de4859` (V06 cocotb 10/10). **G3.2 AXI-Lite CSR passed** at `96e74bc`. **DMA adapter passed** at `5065aec`. **G3 top passed** at `2723d54` (one program, DMA load + 1×1 product). **DMA 13×259 flagship simulation recorded** at `4344102` (see `engineering/evidence/flagship/`). Full G3 not approved. Place-and-route not done. |
| G4 | not complete | Compiler, calibration. **Tiny MLP lowerer** committed at `3eb61d4` (one **1×1×1** layer to assembler; self-check PASS; not run on RTL; not ONNX; not a trained model). Full G4 not approved. |
| G5 | not complete | Synthesis and wider integration. **Reduced-capacity Yosys estimate only** recorded under `engineering/evidence/g5/yosys/` (8×8, small scratchpads; generic cell count; not 32 KiB, not timing, not P&R, not Vivado). Full G5 not approved. |
| G6–G8 | not started | Multi-core, reproduction |

G1 does not instantiate P04. DMA stays at the boundary in ADR-0002.

**G2** and **G3** remain **not fully complete**. DMA **13×259** flagship simulation is on record at `4344102` (`engineering/evidence/flagship/`); separate local-memory flagship, sticky DMA faults, and cycle-model parity are still open. Sequencer, CSR, DMA adapter, and **G3 top** passed at `2723d54` for the small top program. **G4** is **not complete**; tiny lowerer at `3eb61d4` only. **G5** is **not complete**; only a reduced-capacity Yosys generic cell estimate is on record (not place-and-route or Vivado).