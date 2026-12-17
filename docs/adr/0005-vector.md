# ADR-0005 — Sequential vector engine

Status: implementation contract for `tpu_vec` and `tpu_vec_top`. This acceptance freezes the numeric rule below. It is not a verification result. It does not claim simulation, synthesis, timing, or hardware. Lint, if it is run on these files, is not V05.

## Numeric rule

INT32 values are little-endian 4-byte words. Lane 0 of a scratchpad data bus is the byte at `addr`. Arithmetic wraps modulo `2^32`.

`ADD_BIAS` (`op` 0), for `i` in `0 .. m-1` and `j` in `0 .. n-1`:

`ACC[acc_base + 4*(i*n+j)] = wrap32(ACC + bias[j])`

`bias[j]` is the INT32 at `other_base + 4*j` in region W. The add is in place on ACC.

`RELU` (`op` 1) is the signed maximum with zero, in place on ACC. A negative INT32 becomes 0. Zero and positive values stay. `other_base`, `multiplier`, and `shift` are not used.

`REQUANT` (`op` 2) reads each ACC word as a signed INT32 and multiplies it by an unsigned multiplier in `0 .. 2^31-1`. The 64-bit product is exact. If `shift` is 0, no half is added. If `shift > 0`, round-to-nearest, ties away from zero: take the absolute value, add `2^(shift-1)`, logical shift right by `shift`, and restore the sign. Saturate to signed INT8, `-128 .. 127`. Write one byte at `other_base + i*n+j` in region O. Do not modify ACC.

Visit order is row-major, `j` inside `i`. The per-element results do not depend on that order.

## Rejections

The engine latches a command only from `S_IDLE`, when `cmd_valid` is high. `cmd_ready` is low in reset, while a command is running, and while the response is waiting. A new command is not accepted on the cycle the response is consumed. Every rejection below is decided from the latched command before the first scratchpad request. The first match in this list is the status:

| Order | Condition | Status |
|---|---|---|
| 1 | `op` is not 0, 1, or 2 | `BAD_FIELD` 2 |
| 2 | `k != 0` | `BAD_FIELD` 2 |
| 3 | `m` or `n` outside `1 .. 255` | `BAD_FIELD` 2 |
| 4 | `REQUANT` and `multiplier` above `2^31-1` | `BAD_FIELD` 2 |
| 5 | `REQUANT` and `shift` outside `0 .. 62` | `BAD_FIELD` 2 |
| 6 | `acc_base` is not 4-byte aligned | `ALIGN` 4 |
| 7 | `ADD_BIAS` and `other_base` is not 4-byte aligned | `ALIGN` 4 |
| 8 | A span used by the operation does not lie in its region | `RANGE` 3 |

`ADD_BIAS` and `RELU` do not consult `multiplier` or `shift`. `RELU` does not consult `other_base`. O addresses have no 4-byte alignment check.

Spans, with an exclusive end widened to 33 bits:

| Operation | Region | Span |
|---|---|---|
| all three | ACC, code 2 | `[acc_base, acc_base + 4*m*n)` against `CAP_ACC` |
| `ADD_BIAS` | W, code 1 | `[other_base, other_base + 4*n)` against `CAP_W` |
| `REQUANT` | O, code 3 | `[other_base, other_base + m*n)` against `CAP_O` |

`m` and `n` are in `1 .. 255` before this multiply, so `4*m*n` fits in 32 bits. A span that would wrap past `2^32` is outside the region.

`OK` is 0. An unexpected scratchpad `error` after those checks stops the command with `ST_INTERNAL` 8 and issues no further request. Bytes already written by that command stay written. That code is defensive. It is not one of the numeric rejections. `tpu_vec` capacities must be the capacities of the scratchpad it drives. `tpu_vec_top` passes one set of parameters to both.

## Microarchitecture

One scratchpad client. One outstanding request. `nbytes` is 4 for an INT32 access and 1 for the INT8 store. `wstrb` is `8'h0F` or `8'h01`. The INT32 sits in `wdata[31:0]` and `rdata[31:0]` because lane 0 is the address byte, including when the 4-byte word is not 8-byte aligned.

`sp_req_valid` is high only in the request state and is not a function of `sp_req_ready`. The payload is held until accept. The response state asserts `sp_resp_ready` on the cycle `sp_resp_valid` is high, captures `rdata`, and keeps `sp_req_valid` low. The following cycle may present the next request. That matches a one-cycle registered response and refuses a new accept on the consume edge.

`ADD_BIAS` reads ACC, reads `bias[j]`, and writes the wrapped sum. It reads the bias again for every row. `RELU` reads ACC and writes the max with zero. `REQUANT` reads ACC and writes one O byte.

With an immediate grant, the implemented schedule is 6 cycles per `ADD_BIAS` element and 4 cycles per `RELU` or `REQUANT` element. The command response is valid the cycle after the last store is consumed. A rejection's response is valid the cycle after the command is accepted, with no scratchpad request. This schedule is the FSM, not a measured cycle count. Client 0 outranks the other scratchpad clients, so those clients do not stretch this schedule.

## Ports

`m`, `n`, and `k` are 16 bits, matching the instruction fields. `k` must be zero. `multiplier` and `shift` are 32 bits so an out-of-range value can be presented. `status` is 8 bits.

Scratchpad pins on `tpu_vec` use an `sp_` prefix because the command response already uses `resp_valid` and `resp_ready`. The signals are one client of `tpu_spad`: `sp_req_valid`, `sp_req_ready`, `sp_region[1:0]`, `sp_addr[31:0]`, `sp_write`, `sp_wdata[63:0]`, `sp_wstrb[7:0]`, `sp_nbytes[3:0]`, `sp_resp_valid`, `sp_resp_ready`, `sp_rdata[63:0]`, `sp_error`.

`tpu_vec_top` instantiates `tpu_spad` and `tpu_vec` and wires client 0 only. `mem_*[0]`, `mem_*[1]`, and `mem_*[2]` are scratchpad clients 1, 2, and 3. The scratchpad counters are brought out unchanged.

## Out of scope

No per-channel scale, zero point, bias cache, or multi-element datapath. No test, simulation result, synthesis report, or board result is part of this contract.
