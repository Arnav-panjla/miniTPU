# Phased milestones
Proposed 15–22 weeks of part-time engineering; can be shortened via parallelism but verification gates cannot be skipped. No fixed date or hardware purchase assumed.

| Phase | Approximate effort | Work and acceptance |
|---|---|---|
| G0 | week 1 | Inventory actual repo, toolchain, P04/P03 revisions; choose 4/8 array and target; schema v0.1; ADR on RAM packing/DMA alignment; immutable baseline specs; task IDs and claims ledger |
| G1 | weeks 2–3 | TPU-01 PE/MXU/skew + independent golden; directed and randomized V01/V02; TPU-02 analytical/cycle skeleton; TPU-03 assembler schema tests |
| G2 | weeks 4–5 | TPU-01 scratchpad/loader/compute tile accumulation and vector; V03–V05; simulator no-stall parity; emulator/runtime mock |
| G3 | weeks 6–8 | TPU-01 CSR/ISA/P04 adapter and integrated top, V06–V09; synthetic multi-tile GEMM, actual DMA use or labeled replacement; tag baseline |
| G4 | weeks 9–10 | TPU-03 compiler MLP, V10; real model only if available; TPU-02 calibration V11, E01/E03/E06; verified public-style report |
| G5 | weeks 11–13 | Transformer projection/FFN, explicit host fallback; E05/E07/E11/E12; TPU-04 synthesis baseline, E09; choose extension based on evidence |
| G6 | weeks 14–16 | Optional double buffer or WS (one first), E02/E04; routed FPGA/ASIC if tools available; stable baseline remains |
| G7 | weeks 17–20 | TPU-05 two cores, V12, E10, fixed bandwidth; four cores optional; TPU-04 route if feasible |
| G8 | weeks 21–22 | Independent reproduction on clean snapshot, final docs/demo/CV, claims review, limitations |

Concurrency: TPU-02 model and TPU-03 schema/emulator begin G1; TPU-04 flow probe can run G0 while maps await RTL; TPU-05 only design study before single-core baseline. No premature integration of unverified branches. Baseline completion at G4 is strong enough to show in applications, even if two-core or ASIC fails feasibility.

## Toolchain operation
Probe python/verilator/yosys/cocotb imports and versions; run exact repo tests with suitable virtual environment; discover container/ORFS/platforms. Record binary/container digests; avoid global package upgrades. Pin dependencies within new subtree. Local commands must be implemented in Makefile, and documented with actual tool invocations and output paths. CI smoke on each change; long tests in scheduled local executor lanes, not assumed available services. For FPGA choose known part only after board confirmation; Yosys xc7 mapping generic is labeled synthesis estimate. For ASIC choose installed platform and real SRAM macro mapping if available; area comparison with flop RAM clearly labeled. No paid tool/license/remote spend without approval.

## Completion checklist
- [ ] versioned architecture, generated schema, independent golden, tests and trace.
- [ ] baseline tag and integrated verified status.
- [ ] reproducible calibrated simulator; preregistered research results.
- [ ] compiled workload and fallback manifest.
- [ ] mapped area/resources with exact tool and configuration; route separately.
- [ ] two-core correctness and fair scaling if attempted.
- [ ] clean reproduction of every CV claim; provenance and licensing.
- [ ] README one-command smoke and a demo; no speculative claims as facts.
