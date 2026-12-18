# MiniTPU

Programmable 8×8 signed INT8 accelerator, checked in simulation.

The tree has a processing element, an output-stationary array, a banked scratchpad, a tile loader, a sequential vector unit, a 128-bit instruction sequencer, AXI-Lite control registers, live performance counters, and an adapter around the existing P04 DMA. `make demo` runs a 13×259×11 workload through that DMA path. A full compiler and place-and-route have not.

[Overview](#overview) • [Status](#status) • [Array](#array) • [Layout](#layout) • [Prerequisites](#prerequisites) • [Run the checks](#run-the-checks) • [Encode a program](#encode-a-program) • [Read next](#read-next)

> [!IMPORTANT]
> A green local run is a simulation result. It is not timing, area, or a board measurement. Signed claims and their limits are in [`engineering/CLAIMS.md`](engineering/CLAIMS.md) and [`engineering/STATE.md`](engineering/STATE.md). Each entry names the commit it covers.

## Overview

MiniTPU tiles `C[m, n] += A[m, k] × W[k, n]`. Activations and weights are signed INT8. The accumulator is wrapping INT32. The array is output-stationary: activations move east, weights move south, and the partial stays in the PE.

What runs today:

- Scalar golden in [`model/golden/matmul.py`](model/golden/matmul.py) and vector arithmetic in [`model/golden/vec.py`](model/golden/vec.py). Both are written by hand. RTL is scored against them.
- Enabled-step count `K + R + C - 2` in [`model/cycle/steps.py`](model/cycle/steps.py). Stalls, DMA, and vector issue are outside that count.
- Assembler for all nine opcodes in [`sw/assembler/encode.py`](sw/assembler/encode.py).
- RTL from the PE through [`rtl/top/tpu_top.sv`](rtl/top/tpu_top.sv). The top instantiates the scratchpad, compute controller, vector engine, sequencer, CSR block, and DMA adapter.
- The DMA adapter instantiates P04 `dma_top` from `../04-axi-dma-controller`. Those sources are not copied and are not edited.

Normative text is [`docs/spec/ARCHITECTURE.md`](docs/spec/ARCHITECTURE.md) and [`docs/spec/ISA_RUNTIME.md`](docs/spec/ISA_RUNTIME.md). Accepted decisions are the ADRs under [`docs/adr/`](docs/adr/).

## Status

| Gate | What was checked | State |
| --- | --- | --- |
| G0 | ISA file, generated package, ADR-0001, ADR-0002 | Contract checks passed |
| G1 / G1.5 | PE, skew, array, golden, step count, depth-16 PE BMC | Bounded regression accepted |
| G2.1 | Four-region scratchpad, eight banks, four clients | Passed at reduced capacities |
| G2.2 | Loader and compute controller, 4×4 | 9/9 cocotb |
| G2.3 | Bias, ReLU, requant | Passed |
| G2.4 | 2×2, K=3 chain on one scratchpad | Passed. This is what `make demo-g2` runs |
| G3.1 | Sequencer, nine opcodes | 10/10 cocotb |
| G3.2 | AXI-Lite register map and nine counters | Passed. Counters take per-cycle deltas |
| G3.3 | P04 DMA adapter | Four directed transfers. Sticky faults not run |
| G3.4 | Integrated top | 1×1 product 6, and the 13×259×11 DMA flagship |
| G4 | Tiny MLP lowerer | Assembler self-check only. Not run on RTL |
| G5 | Yosys `synth` of `tpu_top` | 591,540 generic cells at reduced scratchpad sizes. Not 32 KiB, not timing, not place-and-route |
| G6–G8 | Double buffer, two cores, reproduction | Not started |

Detail, hashes, and evidence paths are in [`engineering/STATE.md`](engineering/STATE.md). The short version is in [`engineering/ROADMAP.md`](engineering/ROADMAP.md).

> [!WARNING]
> The flagship MAC count and enabled-step count matched constants in the test. They were not recounted from PE operand valids. DMA byte counts were checked against a cocotb bus monitor. Requant scale is taken from the CSR when the top drives the vector engine. The sequencer itself still emits a multiplier and shift of zero. Sticky DMA faults and a separate local-memory copy of the 13×259 workload have not been run.

> [!NOTE]
> The historical G1 evidence directory is keyed by commit `9486571106f193c55e5b9b5ee96b23994b87216c`. That object is not in this git database. [`engineering/evidence/g1/TRACE.md`](engineering/evidence/g1/TRACE.md) records that fact. Later gates do not replace that directory.

## Array

| Item | Contract |
| --- | --- |
| Activations, weights | Signed INT8. The product is exact: `-128 * -128` is 16384. |
| Accumulator | Signed INT32, wrap modulo 2^32. |
| Dataflow | Output-stationary. PE forwarding registers are the hop. |
| Skew | Row `i` waits `i` enabled steps. Column `j` waits `j`. |
| Issue window | `K + R + C - 2` enabled steps for the physical array. |
| Stall | `step == 0` holds data, valids, skew state, and accumulators together. |
| Clear | `clear` beats `step` and zeros the accumulator and both forwarded valids. |
| Mask | Rows `i >= m` and columns `j >= n` do not contribute a product. |
| Local memory | A and W 32 KiB, ACC and O 16 KiB. Eight byte banks. Address `a` is bank `a % 8`, row `a / 8`. |
| Instruction | 128 bits, 256 deep. Opcodes `LOAD`, `STORE`, `MATMUL`, `MATMUL_ACC`, `ADD_BIAS`, `RELU`, `REQUANT`, `SYNC`, `HALT`. |

`R` and `C` are parameters. The default array is 8×8. Several cocotb runs elaborate a smaller array or smaller scratchpads. Those runs do not fill the 32 KiB memories.

## Layout

```text
rtl/common/tpu_pkg.sv     generated from spec/isa.yaml — do not edit
rtl/mxu/                  PE, skew, array
rtl/memory/               four-region scratchpad
rtl/compute/              tile loader and compute controller
rtl/vec/                  bias, ReLU, requant
rtl/ctrl/                 sequencer and AXI-Lite CSR
rtl/dma/                  adapter around P04 dma_top
rtl/integ/                scratchpad + compute + vector, no DMA
rtl/top/                  integrated accelerator
model/golden/             scalar INT8 tile and vector arithmetic
model/cycle/              enabled-step count
sw/assembler/             nine-opcode encoder and disassembler
sw/compiler/              tiny MLP lowerer
spec/isa.yaml             opcodes, status codes, capacities
verification/             one cocotb directory per gate
docs/spec/                programme specification
docs/adr/                 accepted decisions
engineering/              state, roadmap, claims, evidence
```

Write only inside `05-mini-tpu`. Leave `04-axi-dma-controller` and the other portfolio projects unchanged.

## Prerequisites

The Makefile prepends the portfolio virtualenv and OSS CAD Suite, one directory above this project.

| Tool | Where the Makefile finds it |
| --- | --- |
| Python 3.13, cocotb 2.1.0 | `../.venv` |
| Verilator 5.055, SymbiYosys, Yosys | `../.tools/oss-cad-suite/bin` |

Probed versions are in [`engineering/manifests/tools.md`](engineering/manifests/tools.md). Vivado is not installed. OpenROAD has not been run from this tree.

## Run the checks

From this directory:

```sh
make smoke
make formal-pe
make test-g2
make test-g3
make regression
make verify-manifest
make demo-g2
make demo
```

`make smoke` checks the generated package, runs the numeric tests, lints the array, then simulates the PE and the 1×1, 4×4, and 8×8 arrays. Each array run is 100 randomized tiles across seeds `20261217`–`20261221`, plus directed cases. `make formal-pe` is a depth-16 bounded model check of `tpu_pe` only. It is not a proof of the array.

`make test-g2` runs memory, compute, vector, and the shared-memory chain. `make test-g3` runs the sequencer, CSR, DMA adapter, and top. `make regression` runs smoke, the PE formal check, and both of those. `make verify-manifest` hashes the tracked source set and checks that `../04-axi-dma-controller` is the pinned commit and is clean.

`make demo-g2` is the 2×2 chain. `make demo` is the top suite: the 1×1 program and the 13×259×11 DMA flagship.

The lowerer self-check does not simulate RTL:

```sh
../.venv/bin/python sw/compiler/mlp.py
```

After editing `spec/isa.yaml`, regenerate the package before smoke:

```sh
make gen
make smoke
```

`sim_build/` directories are generated. Copy results out before the next run.

> [!NOTE]
> Several gate Makefiles pass smaller `R`, `C`, or capacity parameters. A pass there is not a pass of the full 32 KiB memories. The 13×259 flagship is only in `make demo`.

## Flagship

`make demo` runs `A[13][259] × W[259][11]` through the assembler, sequencer, real P04 DMA, array, and vector path, then reads the stored outputs back. Two launches on commit `4344102` reported 143 correct outputs each. The CSR values from that simulation:

| Counter | Launch 0 | Launch 1 |
| --- | ---: | ---: |
| Busy cycles | 12,462 | 12,466 |
| Retired instructions | 58 | 58 |
| MAC count and useful MACs | 37,037 | 37,037 |
| DMA read bytes | 13,264 | 13,264 |
| DMA write bytes | 720 | 720 |
| Enabled array steps | 1,148 | 1,148 |
| DMA wait | 6,165 | 6,169 |
| Compute stall | 2,116 | 2,116 |

Useful MACs divided by `1,148 × 64` is 50.41%. That is the analytical array-window figure from those two counts. End-to-end utilization uses the busy-cycle column instead, and the two launches are not the same number. The raw dump is [`engineering/evidence/flagship/verifier/flagship.json`](engineering/evidence/flagship/verifier/flagship.json).

## Encode a program

One instruction is 16 little-endian bytes: opcode, flags, `m`, `n`, `k`, `x`, `y`. `MATMUL` is opcode `0x10`. An 8×8 tile with `k = 16` and every offset zero is:

```text
10 00 08 00 08 00 10 00 00 00 00 00 00 00 00 00
```

```python
from sw.assembler.encode import encode_halt, encode_matmul, unpack, validate_program

blob = encode_matmul(8, 8, 16, rows=8, cols=8)
assert unpack(blob) == (0x10, 0, 8, 8, 16, 0, 0)
validate_program([blob, encode_halt()])
```

`encode_load`, `encode_store`, `encode_matmul_acc`, `encode_add_bias`, `encode_relu`, `encode_requant`, `encode_sync`, and `encode_halt` cover the rest of the ISA. `validate_program` rejects an empty program and a program whose last instruction is not `HALT`. DMA byte count uses instruction field `m` as bits 15:0 and `n` as bits 31:16. Transfers through the adapter must be 8-byte aligned.

## Read next

- [State](engineering/STATE.md) — signed commits, hashes, and what each gate did not cover
- [Roadmap](engineering/ROADMAP.md) — gates still open
- [Architecture](docs/spec/ARCHITECTURE.md) — memories, ports, and the issue window
- [ISA and CSR map](docs/spec/ISA_RUNTIME.md) — instruction fields and the host register file
- [ADR-0001](docs/adr/0001-os-int8-pipeline.md) — numeric rules and the output-stationary pipeline
- [ADR-0002](docs/adr/0002-p04-boundary.md) — the read-only DMA boundary
- [ADR-0011](docs/adr/0011-performance-counters.md) — what each of the nine counters counts
- [Flagship dump](engineering/evidence/flagship/verifier/flagship.json) — the two CSR readbacks
- [Yosys stat](engineering/evidence/g5/yosys/stat.txt) — the reduced-capacity cell count the tool printed
