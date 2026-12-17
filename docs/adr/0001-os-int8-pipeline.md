# ADR-0001 — Output-stationary INT8 pipeline

Status: accepted for G1. Supersedes nothing.

## Numeric

Activations and weights are signed INT8, two's complement, zero point 0. The product is the exact signed product (range -16256..16384). `-128 * -128` is 16384. The accumulator is signed INT32 with wrap modulo `2^32`. The golden uses unbounded Python integers and an explicit mask. It does not use host overflow.

## Pipeline

Output-stationary. `tpu_skew` delays only the array edges: activation row `i` by `i` enabled steps, weight column `j` by `j` enabled steps. `tpu_pe` registered forwarding is the hop to the next PE. There is no second delay inside the PE.

Operand `k` is presented to every skew input at enabled step `k`. It is valid at PE `(i,j)` at enabled step `k+i+j`, and the MAC is committed on that step's rising edge. The baseline window is always `K+R+C-2` enabled steps for the physical array, including tail tiles. Rows `i >= m` and columns `j >= n` are masked. A masked lane never contributes a product. Padding bytes must not change a visible accumulator.

`clear` has priority over `step`. It zeros `acc` and both forwarded valids on that edge. Reset does the same. No valid token survives clear or reset.

`step == 0` holds PE data, PE valids, skew shift registers, and accumulators. Inputs presented during a stall are ignored. A stall is not an enabled step.

A MAC happens only when `step && a_v && b_v && !clear`. One valid operand still forwards; it does not accumulate.

## Parameters

`R` and `C` are module parameters. Smoke covers 1x1, 4x4, and one directed 8x8. 16x16 waits on a resource audit that does not exist. Weight-stationary, double buffering, and multi-core are out of this ADR.

## Ports

G1 flattens the architecture's unpacked edge buses. Lane `i` of an activation bus is bits `[i*8 +: 8]`. Accumulator `(i,j)` is bits `[(i*C+j)*32 +: 32]` of `partial`, little-endian within the word. `tpu_array` only wires `tpu_skew` to `tpu_mxu` so the simulator has one top. It is not a new architectural block.

## Issue window

`model/cycle/steps.py` returns `K+R+C-2`. That count excludes stalls, DMA, fills, and drains. Those are not modeled.
