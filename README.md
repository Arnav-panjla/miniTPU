# MiniTPU

Output-stationary signed INT8 matrix unit, checked in simulation.

This directory is gate G0 (the frozen contract) and gate G1 (the array). It contains a processing element, a skew network, an R×C array, a scalar golden, and a 128-bit `MATMUL` encoder. Scratchpads, the sequencer, DMA, the compiler, synthesis, and multi-core are specified under [`docs/spec/`](docs/spec/README.md) and are later gates.

[Overview](#overview) • [Status](#status) • [Array](#array) • [Layout](#layout) • [Prerequisites](#prerequisites) • [Run the checks](#run-the-checks) • [Encode a MATMUL](#encode-a-matmul) • [Read next](#read-next)

> [!IMPORTANT]
> `make smoke` is a local Verilator and cocotb result. Timing, area, and board numbers are outside that result. Signed simulation evidence lives in [`engineering/CLAIMS.md`](engineering/CLAIMS.md) and names the commit it covers.

## Overview

MiniTPU is an inference-first tensor accelerator. The programme goal is a programmable single-core RTL accelerator for tiled INT8 GEMM, a cycle model, a small compiler, a synthesis flow, and a two-core study. This tree stops at the compute array.

What runs today:

- Scalar golden for one signed INT8 tile, in [`model/golden/matmul.py`](model/golden/matmul.py). It is written by hand and is the scoreboard for the RTL.
- Enabled-step count `K + R + C - 2`, in [`model/cycle/steps.py`](model/cycle/steps.py). Stalls, DMA, fills, and drains are outside that count.
- Encoder for one `MATMUL` instruction, in [`sw/assembler/encode.py`](sw/assembler/encode.py).
- RTL: `tpu_pe`, `tpu_skew`, `tpu_mxu`, and `tpu_array` (a sim top that wires skew into the array).
- `make smoke`: package check, numeric tests, Verilator lint, then PE and 1×1 / 4×4 / 8×8 simulations.

Normative text is [`docs/spec/ARCHITECTURE.md`](docs/spec/ARCHITECTURE.md) and [`docs/spec/ISA_RUNTIME.md`](docs/spec/ISA_RUNTIME.md). Accepted decisions are [ADR-0001](docs/adr/0001-os-int8-pipeline.md) and [ADR-0002](docs/adr/0002-p04-boundary.md).

## Status

| Gate | Covers | State |
| --- | --- | --- |
| G0 | ISA file, generated package, ADR-0001, ADR-0002 | Contract checks passed |
| G1 | PE, skew, MXU, golden, step count, `MATMUL` encoder | Bounded regression accepted |
| G2 | Scratchpad, loader, accumulate, vector | Not started |
| G3 | CSR, sequencer, DMA adapter, top | Not started |
| G4–G8 | Compiler, calibration, synthesis, multi-core | Not started |

The accepted G1 run is commit `9486571106f193c55e5b9b5ee96b23994b87216c`. It covered the PE, 1×1, 4×4, and 8×8 arrays, including an independent pass over all 65,536 signed PE products. Detail and the evidence paths are in [`engineering/STATE.md`](engineering/STATE.md).

> [!NOTE]
> G1 compute tests use no bus. The read-only audit of `04-axi-dma-controller` is [ADR-0002](docs/adr/0002-p04-boundary.md). A later adapter is what connects that DMA.

## Array

The tile computes `C[m, n] += A[m, k] × W[k, n]`.

| Item | Contract |
| --- | --- |
| Activations, weights | Signed INT8, two's complement, zero point 0. The product is exact: `-128 * -128` is 16384. |
| Accumulator | Signed INT32, wrap modulo 2^32. |
| Dataflow | Output-stationary. Activations move east, weights move south. The PE forwarding registers are the hop. |
| Skew | Row `i` waits `i` enabled steps. Column `j` waits `j`. Operand `k` is valid at PE `(i, j)` on enabled step `k + i + j`. |
| Issue window | Always `K + R + C - 2` enabled steps for the physical array, including tail tiles. |
| Stall | `step == 0` holds PE data, valids, skew registers, and accumulators. Inputs during a stall are ignored. |
| Clear | `clear` beats `step`. It zeros the accumulator and both forwarded valids. Reset does the same. |
| Mask | Rows `i >= m` and columns `j >= n` never contribute a product. |
| Packing | Lane `i` of an 8-bit bus is bits `[i*8 +: 8]`. Accumulator `(i, j)` is bits `[(i*C+j)*32 +: 32]` of `partial`. |

`R` and `C` are module parameters. Smoke builds 1×1, 4×4, and 8×8. A MAC commits on the rising edge when `step` and both valids are high and `clear` is low.

## Layout

```text
rtl/common/tpu_pkg.sv     generated from spec/isa.yaml — do not edit
rtl/mxu/                  tpu_pe, tpu_skew, tpu_mxu, tpu_array
model/golden/             scalar INT8 tile
model/cycle/              enabled-step count
sw/assembler/             16-byte MATMUL encoder
spec/isa.yaml             opcodes, status codes, capacities
verification/unit/        numeric checks and the cocotb scoreboard
scripts/gen_pkg.py        ISA file to SystemVerilog package
docs/spec/                programme specification
docs/adr/                 accepted decisions
engineering/              state, roadmap, claims, tool manifest, evidence
```

`spec/isa.yaml` fixes the ABI id `0x4D545055`, `MAX_K` 256, and byte capacities A 32 KiB, W 32 KiB, ACC 16 KiB, O 16 KiB. Opcodes for load, store, bias, ReLU, requant, sync, and halt are named there. This RTL executes none of them.

## Prerequisites

Smoke expects the portfolio virtualenv and OSS CAD Suite one directory above this project. The Makefile prepends both to `PATH`. System Python has no cocotb; leave it unused.

| Tool | Where smoke finds it |
| --- | --- |
| Python 3.13, cocotb 2.1.0 | `../.venv` |
| Verilator 5.055 | `../.tools/oss-cad-suite/bin` |

Versions were probed on 2026-12-17 and written down in [`engineering/manifests/tools.md`](engineering/manifests/tools.md). Vivado is absent. The OpenROAD image on this machine has not been run from this tree.

Write only inside `05-mini-tpu`. Leave `01-fpga-market-data`, `02-riscv-physical-design`, `03-fpga-design-space-exploration`, `04-axi-dma-controller`, `management/`, and the portfolio `.venv` unchanged.

## Run the checks

From this directory:

```sh
make smoke
```

Smoke runs four steps, in order, and refuses to overlap Verilator builds:

1. Compares `rtl/common/tpu_pkg.sv` with the bytes `scripts/gen_pkg.py` would emit from `spec/isa.yaml`.
2. Runs [`verification/unit/test_numeric.py`](verification/unit/test_numeric.py): every INT8 product, INT32 wrap, the step formula, and the assembler round-trip.
3. Lints the package and `rtl/mxu/*.sv` with Verilator (`--top-module tpu_array`).
4. Simulates the PE, then 1×1, 4×4, and 8×8 arrays. Each array run is 100 randomized tiles across seeds `20261217`–`20261221`, plus directed cases.

Each configuration writes its own results file:

```text
verification/unit/sim_build/pe/results.xml
verification/unit/sim_build/r1c1/results.xml
verification/unit/sim_build/r4c4/results.xml
verification/unit/sim_build/r8c8/results.xml
```

Copy those files out before you run smoke again. `sim_build/` is gitignored.

After editing `spec/isa.yaml` or the generator, regenerate the package, then smoke:

```sh
make gen
make smoke
```

Single targets: `make numeric`, `make lint`, `make sim-pe`, `make sim-1x1`, `make sim-4x4`, `make sim-8x8`.

> [!NOTE]
> A green smoke on your machine is a local simulation result. [`engineering/CLAIMS.md`](engineering/CLAIMS.md) changes only after an executor and a separate verifier both sign the same source commit.

## Encode a MATMUL

One instruction is 16 little-endian bytes:

| Bytes | Field |
| --- | --- |
| 0 | opcode (`MATMUL` is `0x10`) |
| 1 | flags (must be 0) |
| 2–3 | `m`, rows |
| 4–5 | `n`, columns |
| 6–7 | `k`, reduction length |
| 8–11 | `x`: A byte offset in `[15:0]`, W byte offset in `[31:16]` |
| 12–15 | `y`: ACC byte offset, 4-byte aligned |

An 8×8 tile with `k = 16` and every offset zero is:

```text
10 00 08 00 08 00 10 00 00 00 00 00 00 00 00 00
```

```python
from sw.assembler.encode import encode_matmul, unpack

blob = encode_matmul(8, 8, 16, rows=8, cols=8)
assert unpack(blob) == (0x10, 0, 8, 8, 16, 0, 0)
```

Run it from this directory with the portfolio interpreter:

```sh
../.venv/bin/python -c 'from sw.assembler.encode import encode_matmul, unpack; print(unpack(encode_matmul(8, 8, 16, rows=8, cols=8)))'
```

The encoder rejects non-zero flags, `k` above 256, `m` or `n` above the array, an ACC offset that is not a multiple of 4, and a tile that would pass the end of A, W, or ACC. `MATMUL_ACC`, load, store, and the vector ops are in the ISA and have no encoder path yet.

## Read next

- [Architecture contract](docs/spec/ARCHITECTURE.md) — system, memories, and module ports
- [ISA and CSR map](docs/spec/ISA_RUNTIME.md) — instruction fields and the host register file
- [ADR-0001](docs/adr/0001-os-int8-pipeline.md) — numeric rules and the output-stationary pipeline
- [ADR-0002](docs/adr/0002-p04-boundary.md) — what was observed on the existing DMA, and what G1 leaves alone
- [State](engineering/STATE.md) — the signed G1 run
- [Roadmap](engineering/ROADMAP.md) — remaining gates
- [Claims](engineering/CLAIMS.md) — the one simulation claim and its limit
