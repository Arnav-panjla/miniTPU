# ADR-0009 — DMA adapter

Status: implementation contract for `tpu_dma_adapter`. This record states the behavior below. It is not verified. It does not claim simulation, synthesis, timing, or hardware. Lint, if it is run, is not that verification.

## P04 instance

The module instantiates `dma_top` from P04 git commit `335ff7fdedf11b012d2cfaf45dc629209ff6473fe4f8993d890f7183fe25ec57` (`335ff7fdedf1`). `READ_IMPL` is 0 and `WRITE_IMPL` is 0. P04 sources are not copied into this repository and are not modified. The compile supplies those sources. This module does not contain an AXI memory model.

The AXI4 master pins are `dma_top`'s master: 32-bit address, 64-bit data, 1-bit ID, 8-bit write strobes. The adapter drives the AXI-Lite slave. `IRQ_ENABLE` stays at reset 0, and `irq` is not forwarded.

`clk` and `rst_n` are the sequencer and scratchpad clock. `rst_n` is `dma_top.aresetn`, synchronous and active-low. The adapter does not pulse it. Reset is supported only while AXI, AXI-Lite, and both streams are quiescent. It does not clear a sticky P04 error while a burst is open.

## Command

The command port matches the sequencer. `dma_store` 0 is a load (MM2S). `dma_store` 1 is a store (S2MM). `dma_cmd_ready` is high only in idle, out of reset, with no response waiting, and only when a previous P04 error has not left the engine busy. It does not depend on `dma_cmd_valid`. The payload is sampled on the edge where both are high. One command is outstanding. `dma_status` stays with `dma_resp_valid` until `dma_resp_ready`. `dma_cmd_ready` is low on that consume cycle.

Status values used here are OK 0, RANGE 3, ALIGN 4, DMA_READ 5, and DMA_WRITE 6.

## Reject before any P04 write

The first match wins. That response does not start an AXI-Lite transfer or a scratchpad request.

1. `dma_nbytes` is 0: RANGE. Zero is a multiple of 8, so this test is first.
2. `dma_ext_addr[2:0]`, `dma_nbytes[2:0]`, or `dma_local[2:0]` is not 0: ALIGN.
3. The local span `[dma_local, dma_local+dma_nbytes)` leaves the selected region: RANGE.

Regions 0, 1, 2, and 3 are A, W, ACC, and O. `CAP_A`, `CAP_W`, `CAP_ACC`, and `CAP_O` default to 32768, 32768, 16384, and 16384. The end address is widened to 33 bits. A nonpositive capacity is an elaboration error.

An external address whose sum with the length exceeds 2^32 is not in this list. The adapter programs P04. P04's start classification sets the channel error and does not start the engine. The adapter returns DMA_READ or DMA_WRITE. The next legal start of that same channel clears that classification.

## One channel

Writes use `wstrb` 4'hF. A load writes `MM2S_SRC` at 0x08, `MM2S_LEN` at 0x0C, then `MM2S_CTRL` at 0x04 with bit 0 set. A store writes `S2MM_DST` at 0x18, `S2MM_LEN` at 0x1C, then `S2MM_CTRL` at 0x14 with bit 0 set. Status is read from 0x10 or 0x20. Bit 0 is idle, bit 1 is busy, bit 2 is done, and bit 3 is error, as in P04 `axi_lite_ctrl.sv`. Bits [7:4] are the code only while error is set.

A status word whose idle bit is not the complement of busy, whose bits [31:8] are nonzero, or whose code is nonzero while error is clear, is a channel DMA fault. The adapter then waits for reset. A `SLVERR` on the CTRL write means that channel was busy. That also waits for reset.

## Streams and one scratchpad client

`sp_req_valid` is high only in the request state and does not depend on `sp_req_ready`. Ready is the scratchpad's combinational grant. The response is registered on the accept edge. `sp_resp_ready` is high in the response state while the response is valid. The next request is not presented on the consume edge.

Load beats are scratchpad writes. Lane 0 is the byte at the current local address. `tkeep` selects lanes, and lanes at or past the bytes still remaining are not written. Each accepted data beat advances the local address by `min(8, remaining)`, including lanes `tkeep` left clear. A beat whose selected strobes are all zero does not issue a scratchpad request. `tlast` ends the packet: later beats are accepted and not written. A `tlast` before the local count is finished is not OK.

Store beats are 8-byte scratchpad reads, then S2MM beats. `tkeep` is 8'hFF and `tlast` is 0 on every beat except the last, which has `tlast` 1. The read data is held, with `tvalid` kept high, through any status read, until `tready`. An unaccepted store beat is withdrawn only after a P04 error, so the stream can return to idle. `sp_nbytes` is 4 bits.

## Completion

OK requires the channel done bit, a clear error bit, a finished local count, no early `tlast`, and every scratchpad response this command issued already consumed. The completing status read is after that consume.

A P04 error returns DMA_READ for a load and DMA_WRITE for a store. Load beats already written stay written, and beats that arrive after the error may still be written. This record does not say the local buffer is unchanged. A store issues scratchpad reads only; a P04 error can leave a prefix of the external buffer written. Nothing is rolled back, and `aresetn` is not pulsed.

If that error has busy set, `dma_cmd_ready` stays low until `rst_n`. That is P04's halt, which ignores start until reset. An idle classification error does not lock the adapter. A scratchpad `sp_error` uses the same DMA status and locks until reset. The scratchpad's own rule leaves that rejected beat unwritten.

## Out of scope

No test, simulation result, synthesis report, or board result is part of this contract.
