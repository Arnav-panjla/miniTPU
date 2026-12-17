# ADR-0004 — Tile load and compute

Status: accepted as the G2.2 implementation contract for `tpu_tile_loader`, `tpu_compute`, and `tpu_g2_top`. That acceptance freezes the contract below. It is not a verification result. It does not claim simulation, synthesis, timing, or hardware. A lint run is not V04.

## Array feed

The compute block instances `tpu_array`. That module already wires `tpu_skew` in front of `tpu_mxu`. Row `i` is delayed by `i` enabled steps and column `j` by `j` enabled steps inside that array. This controller does not add a second skew or a second dataflow.

An enabled step is a cycle with `step` high and `clear` low. For a command whose reduction length is `k` on an `R` by `C` array, the controller issues exactly `k+R+C-2` enabled steps. That is the same physical window `run_tile` uses. Stall cycles are not in the count, and there is no extra enabled step after the window.

At injection index `t` (the enabled-step count from 0), lane `i` of `raw_a` gets `A[i][t]` and mask 1 only when `t < k` and `i < m`. Lane `j` of `raw_w` gets `W[t][j]` and mask 1 only when `t < k` and `j < n`. Every other lane is mask 0 and is driven as byte 0. If a byte that this index would unmask is not in the buffer yet, `step` stays 0 and `t` does not advance.

## Command

The host port is `cmd_valid` / `cmd_ready`, `op[7:0]`, `a_base[31:0]`, `w_base[31:0]`, `c_base[31:0]`, `m[15:0]`, `n[15:0]`, `k[15:0]`, `resp_valid` / `resp_ready`, and `status[3:0]`. `cmd_ready` is high only in idle, while reset is released, and while no response is waiting. It does not depend on `cmd_valid`. The payload is sampled on the edge where `cmd_valid` and `cmd_ready` are both high. One command is outstanding. `status` stays with `resp_valid` until `resp_ready`. `cmd_ready` is low on that consume cycle.

`op` 0 is MATMUL and overwrites the active accumulator words. `op` 1 is MATMUL_ACC and adds the new partial to the INT32 already stored there. Any other `op` is `BAD_FIELD` (2). These are not the ISA opcode bytes `0x10` and `0x11`.

`R` and `C` default to 8. The maximum `k` is 256 (`MAX_K` in `tpu_pkg`). Capacities default to `CAP_A` 32768, `CAP_W` 32768, `CAP_ACC` 16384, and `CAP_O` 16384 bytes. `tpu_g2_top` passes all four capacities into `tpu_spad` and passes `CAP_A`, `CAP_W`, and `CAP_ACC` into the checker.

## Validate, then clear, then move data

The check runs on the latched command before any scratchpad request and before `clear`. A reject ends in the response and does not write scratchpad and does not clear the array. The first failing test wins:

1. `op` is not 0 or 1: `BAD_FIELD` (2).
2. `m` is outside 1..`R`, or `n` is outside 1..`C`, or `k` is outside 1..256: `RANGE` (3).
3. `c_base[1:0]` is not 0: `ALIGN` (4).
4. The A span `m*k` at `a_base`, the W span `k*n` at `w_base`, or the ACC span `4*m*n` at `c_base` does not lie in its region: `RANGE` (3).

Each span is `[base, base+length)`. The sum is widened past 32 bits, so an address near the top of the 32-bit space cannot wrap into range. A and W have no alignment requirement. A rejected span does not produce a later partial write.

A command that passes is cleared for one cycle with `step` held low. That edge zeros the array partials and the skew registers. The controller then reads the whole A tile on scratchpad client 0, region 0, and the whole W tile on client 1, region 1, into buffers. Enabled steps start only after both buffers are complete, and each step still requires its own bytes. Writeback follows the last enabled step.

## Layout and writeback

`A[i][t]` is the byte at `a_base + i*k + t`. `W[t][j]` is the byte at `w_base + t*n + j`. Accumulator element `(i,j)` is the little-endian INT32 at `c_base + 4*(i*n + j)`. Byte lane 0 on the scratchpad is the byte at `addr`.

Reads use length 1..8 and stay inside one A row or one W row. The loader keeps one response outstanding per client and does not present a request that can be accepted on the consume cycle. Read data is the registered response, visible the cycle after accept.

Writeback uses client 2, region 2, and only the active `m` by `n` partials. Each beat is 4 bytes. MATMUL stores the array partial. MATMUL_ACC reads the stored word, adds the partial with 32-bit wrap, and writes the sum back. Inactive lanes are not written. Bytes outside that packed tile stay as they were, so a later chunk can accumulate. The array is cleared on the next accepted command. ACC memory is not cleared by this block.

Products are the signed INT8 products already defined for the PE, accumulated in wrapping INT32. This block does not open a second accumulator.

If the scratchpad returns `error` on a beat after validation, the command ends with `INTERNAL` (8). The beat that reported the error is not written by this controller. Validation is what keeps a normal command off that path.

## Top

`tpu_g2_top` instances `tpu_spad` and `tpu_compute` only. It wires scratchpad clients 0, 1, and 2 to the compute block. Client 3 of the compute block is tied off (`req_valid` 0, `resp_ready` 0, no address and no strobes). The top connects the external `c3_*` port straight to scratchpad client 3. Compute's client 3 ready input is tied to 0 and is not connected to the scratchpad. `conflict_cycles`, `wait_cycles`, and `bank_conflict_cycles` are brought out of the top unchanged. They are scratchpad counters, not a compute status, and this record does not interpret them. The vector unit is not in this top.

## Out of scope

No test, simulation result, synthesis report, or board result is part of this contract. DMA, the sequencer, bias, ReLU, and requant stay outside it.
