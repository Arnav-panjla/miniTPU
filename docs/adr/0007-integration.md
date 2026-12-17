# ADR-0007 — G2.4 integration wiring

Status: wiring contract for `tpu_g24_top`. This acceptance freezes the connections below. It is not a verified result. It does not claim simulation, synthesis, timing, or hardware. It is not the 13 by 259 flagship. The flagship waits until a small chained command passes. A lint run on this file is not that result.

## Instances

The top instantiates the existing `tpu_spad`, `tpu_compute`, and `tpu_vec`. Their ports are unchanged. There is no fifth scratchpad client, no second scratchpad, and no sequencer or DMA in this module.

`R` and `C` default to 8 and are passed only to `tpu_compute`. `CAP_A`, `CAP_W`, `CAP_ACC`, and `CAP_O` default to 32768, 32768, 16384, and 16384. `CAP_A` goes to `tpu_compute` and `tpu_spad`. `CAP_W` and `CAP_ACC` go to all three. `CAP_O` goes to `tpu_vec` and `tpu_spad`. `tpu_compute` has no `CAP_O` port. `tpu_vec` has no `R`, `C`, or `CAP_A` port.

## Scratchpad clients

Client 0 is compute client 0, the A load. Client 1 is compute client 1, the W load. Both are wired straight through.

Client 2 is shared. The request select is combinational:

- If `tpu_vec` `sp_req_valid` is high, client 2 is the vector port. The scratchpad sees the vector region, address, write, data, strobes, and length, and `req_ready` is returned only to the vector. Compute client 2 sees `req_ready` 0.
- Otherwise client 2 is compute client 2. The vector sees `sp_req_ready` 0.

The testbench must not issue a compute command and a vector command at the same time. One command has to retire, with that engine idle and no client-2 request outstanding, before the other command is accepted. This top does not arbitrate two outstanding commands and does not add a client to hold both. Overlap is outside this contract. If both request valids are high anyway, the vector request is the one presented.

The scratchpad response is registered and becomes visible the cycle after accept. By that cycle the vector request valid is already low, and compute has left its client-2 request state. A one-bit owner, loaded on the client-2 accept edge with the select above, steers `resp_valid`, `rdata`, `error`, and `resp_ready` to the master that was accepted. The next accept cannot occur while that response is still pending, so the owner covers the whole response. The live request valid does not steer the response.

Client 3 is the scalar host port. The names and directions match `tpu_g2_top`: `c3_req_valid`, `c3_req_ready`, `c3_region`, `c3_addr`, `c3_write`, `c3_wdata`, `c3_wstrb`, `c3_nbytes`, `c3_resp_valid`, `c3_resp_ready`, `c3_rdata`, `c3_error`. Compute client 3 stays inside `tpu_compute` as a tie-off. This top drives compute client 3 `req_ready` to 0 and does not connect that client to the scratchpad.

Scratchpad priority is unchanged. Vector traffic is client 2, not client 0. The no-overlap rule is what keeps compute clients 0 and 1 idle during a vector command. This record does not restate the vector engine's client-0 schedule as a property of this top.

## Command ports

Compute's command port is exposed with a `cmp_` prefix: `cmp_cmd_valid`, `cmp_cmd_ready`, `cmp_op[7:0]`, `cmp_a_base`, `cmp_w_base`, `cmp_c_base`, `cmp_m`, `cmp_n`, `cmp_k`, `cmp_resp_valid`, `cmp_resp_ready`, `cmp_status[3:0]`.

The vector command port is exposed with a `vec_` prefix: `vec_cmd_valid`, `vec_cmd_ready`, `vec_op[1:0]`, `vec_m`, `vec_n`, `vec_k`, `vec_acc_base`, `vec_other_base`, `vec_multiplier`, `vec_shift`, `vec_resp_valid`, `vec_resp_ready`, `vec_status[7:0]`.

`m`, `n`, and `k` stay 16 bits on both ports. The prefixes exist because the two command ports share those names on the engines. Widths are the engine widths.

## Counters

`conflict_cycles`, `wait_cycles`, and `bank_conflict_cycles` are the scratchpad counters, brought out unchanged. They are not a compute status and not a vector status. This record does not interpret them.

## Out of scope

No test, simulation result, synthesis report, or board result is part of this contract. The 13 by 259 flagship is not this top. It waits until a small chained command passes.
