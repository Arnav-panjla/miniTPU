# MiniTPU — research and engineering programme
Revision 0.1 · 2026-12-17 · SPECIFICATION / NOT IMPLEMENTED

## Mission
Build an original, programmable, inference-first tensor accelerator and a reproducible hardware/software research stack. The goal is credible evidence for TPU/AI accelerator, FPGA, ASIC, ML systems and compiler engineering positions, not a clone of Google's production TPU or a claim of Google affiliation.

## Start here
1. Read [ARCHITECTURE.md](ARCHITECTURE.md) and [ISA_RUNTIME.md](ISA_RUNTIME.md).
2. Read [PROJECTS.md](PROJECTS.md), [VERIFICATION.md](VERIFICATION.md), [EXPERIMENTS.md](EXPERIMENTS.md), [MILESTONES.md](MILESTONES.md).
3. Copy the programme into a **new** directory in the existing FPGA portfolio. Preserve P01–P04. Follow [CURSOR_ORCHESTRATION.md](CURSOR_ORCHESTRATION.md); paste the kickoff prompt into Cursor.
4. Review [REFERENCES.md](REFERENCES.md); create the locked tool/dependency manifest and record decisions before coding.

## Five connected deliverables
| ID | Deliverable | Baseline exit |
|---|---|---|
| TPU-01 | Single-core programmable RTL accelerator | Bit-exact signed INT8 tiled GEMM and MLP on an independently verified RTL top |
| TPU-02 | Architecture simulator / design space | Calibrated cycle model; reproducible controlled sweeps |
| TPU-03 | Tensor compiler / runtime | End-to-end compiled MLP on RTL; transformer GEMMs with explicit host fallbacks |
| TPU-04 | Physical implementation | Reproducible synthesis and routed timing/area evidence for a stated platform, if available |
| TPU-05 | Multi-core accelerator | Two-core correctness and contention/scaling study; four cores stretch |

## Evidence status at kickoff
All TPU programme numbers are design proposals, analytical estimates or experiment thresholds. **No TPU RTL, simulation, synthesis, FPGA bitstream, silicon or measured performance has been produced by this specification.** Existing portfolio claims are historical context supplied in conversation, not revalidated here.

Existing project context to audit locally:
- P04 AXI DMA: reported 21/21 integrated tests, reported xc7 fast synthesis 1,723 LUT / 836 FF / 185 CARRY / 24 RAM32M; not a MiniTPU result. Audit actual source, revision, interface and test logs before reuse.
- P03 streaming design-space framework: reported YAML validation, deterministic SHA-256 IDs, mock backend, 33 tests passed. Reuse tooling only after checking actual revision and schema.
- P02 physical-design project: PicoRV32 baseline; use its flow as a reference, not its PPA.
- P01 market-data accelerator: unrelated workload; retain independently and avoid edits.
- Reported available Python 3.13.18, Cocotb 2.1.0, cocotbext-axi 0.1.28, Verilator 5.055, Yosys 0.71+245, ORFS Docker OpenROAD 26Q4-3723-ge545fa7c8a. Re-probe; versions and feature compatibility are not guaranteed. Vivado, target board, SKY130 and KLayout/OpenSTA configuration must be checked.

## Proposed repository layout
```text
portfolio/
  01-fpga-market-data/               # keep unchanged
  <existing P02/P03/P04 directories> # discover exact paths; read-only by default
  05-mini-tpu/
    README.md  AGENTS.md
    docs/spec/                       # these Markdown files
    docs/adr/                        # accepted decisions; numbered
    rtl/{common,mxu,mem,dma,ctrl,vec,top,multicore}/
    spec/{isa.yaml,registers.yaml,configs/,schemas/}
    model/{golden,cycle}/
    sw/{assembler,runtime,compiler,workloads}/
    verification/{unit,integration,formal,vectors}/
    flows/{fpga,asic}/
    research/{prereg,workloads,sweeps,analysis,reports}/
    third_party/                     # pinned licenses/adapter provenance
    scripts/  tests/  Makefile
    engineering/{STATE.md,ROADMAP.md,RESEARCH_LOG.md,CLAIMS.md,tasks,reviews,manifests}
    results/                         # compact manifests/summaries; big artifacts external
```
Do not assume the existing project paths or modify global .cursor rules automatically. Use a scoped rule/agent setup and confirm whether Cursor supports the requested worker model labels. No secrets or licensed proprietary files in Git.

## Scope controls
MVP = OS dataflow, single clock domain, static shapes, signed symmetric INT8, blocking ISA, single core, simulation-first. No full training/FP8/sparsity, PCIe/Linux driver, arbitrary ONNX/StableHLO, or tapeout requirement. Each stretch feature needs an ADR + evidence and must preserve the verified baseline. Prefer a finished small accelerator over an unverified complex one.
