# ADR-0003 — Local scratchpad

Status: accepted as the G2.1 implementation contract for `tpu_spad`. That acceptance freezes the contract. It is not a verification result, and it does not claim simulation, synthesis, or hardware. The single-port draft is withdrawn.

## Storage

`tpu_spad` is one module with four independent regions. The region code is 0 for A, 1 for W, 2 for ACC, and 3 for O. Parameters `CAP_A`, `CAP_W`, `CAP_ACC`, and `CAP_O` default to 32768, 32768, 16384, and 16384 bytes. Each parameter has to be a positive integer. A nonpositive value is reported as an error.

Each region holds eight plain byte arrays. Byte address `a` in the selected region is bank `a % 8` and row `a / 8`. A request is a contiguous span of `nbytes` bytes starting at `addr`. Lane 0 of `wdata`, `rdata`, and `wstrb` is byte `addr`. Lane `k` is byte `addr + k` and occupies bits `[k*8 +: 8]`. Legal lengths are 1 through 8, so a legal request touches each bank of its region at most once. Unaligned addresses are legal, including a span that crosses a row boundary. The RTL does not enforce a wider alignment. ACC word alignment, if required, belongs to the command layer above this block.

The arrays are ordinary variables. Their bank layout is not evidence that a tool inferred block RAM. Physical RAM inference and port limits stay outside this contract until a synthesis run says otherwise.

## Clients and arbitration

Four clients use packed vectors. Client index 0 has the highest priority. A client is eligible when `rst_n` is high, `req_valid` is high, and that client has no response pending. Arbitration is combinational and fixed. Each region grants at most one eligible client in a cycle: the lowest index that targets it. Clients that target different regions can all be granted in the same cycle, so the module can accept up to four requests at once when the regions differ. Same-region requests are serialized to that one grant. The grant occupies the region for that cycle only. A pending response does not keep the region busy.

`req_ready[i]` is high only for the client that won its region. It is low in reset, low while that client's response is pending, and low on the cycle the response is consumed. A client cannot present a replacement that is accepted on the consume edge. `req_ready` depends on `req_valid`. The grant does not depend on `req_ready`, so the module has no ready/valid loop. A client must not derive `req_valid` from `req_ready` in the same cycle.

Acceptance is the rising clock edge where `req_valid[i]` and `req_ready[i]` are both high. One response can be outstanding per client.

## Responses, checks, and writes

The response is registered on the accept edge and is visible on the next edge. Latency is one cycle. `resp_valid`, `rdata`, and `error` then stay stable until `resp_ready`.

Before any byte is modified, the block checks the whole request. The address is widened to 33 bits, and the end address is `addr + nbytes` in that width, so a value near the top of the 32-bit space cannot wrap into range. The span is `[addr, addr+nbytes)`. It has to lie inside `[0, capacity)` of the selected region. The request is an error, with no byte modified and `rdata` zero, when `nbytes` is outside 1..8, when the span is outside that range, or when a write has a `wstrb` bit set at lane `nbytes` or above. An illegal grant still occupies its region for that cycle and still returns a response. `error` is one bit per client. There is no separate error code.

A legal write updates only the bytes whose strobe is set. Strobes are applied together after the check passes, so a failing span never becomes a partial write. A legal write with no selected strobes leaves memory unchanged and returns `error` 0. Writes return `rdata` 0. They do not echo `wdata` and they do not return the stored bytes. A legal read ignores `wstrb`, returns the requested bytes in the low lanes, and zeros the unused high lanes.

## Counters

`conflict_cycles`, `wait_cycles`, and `bank_conflict_cycles` are wrapping 32-bit registers. They update on the rising clock edge, clear when `rst_n` is low, and do not increment while reset is asserted.

`conflict_cycles` adds one when at least one eligible client is not the winner of the region it targets.

`wait_cycles` adds the number of clients with `req_valid` and `req_ready` low. A lost grant and a client held by its own pending response both count. A reset cycle does not.

`bank_conflict_cycles` adds one when at least one losing eligible client targets the winner's region and the two bank sets intersect. The bank set is `{(addr+k) % 8}` for `k` from 0 through `nbytes-1`. An illegal `nbytes` contributes no banks. A malformed request can still lose arbitration and count as a conflict and a wait without counting as a bank conflict. Same-region serialization alone is not a bank conflict when the bank sets are disjoint.

## Reset

`rst_n` is synchronous and active low. Reset clears every response and all three counters. Readiness is low during reset. Reset retains memory. It does not wipe a region and it does not undo a write accepted on an earlier edge.

This module does not record which bytes have been written. Initialized-byte tracking belongs to the testbench, not to this RTL. A read of a byte this module has not stored has no defined data in the contract.

## Out of scope

No test, simulation result, synthesis report, or board result is part of this contract. Loader scheduling, DMA alignment, and command-level range checks stay above `tpu_spad`.
