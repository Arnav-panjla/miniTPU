# ADR-0002 — P04 DMA boundary

Status: accepted as an audit record. G1 does not instantiate the DMA.

Read-only audit of `04-axi-dma-controller` on 2026-12-17. Git HEAD `335ff7f`, working tree clean. `rtl/dma/dma_top.sv` SHA-256 is `dbb2658d924f87b11367ff39ce11fc65f7ef695923cc090b6c44fc0844208ee5`, the same digest recorded in that project's `engineering/STATE.md`.

Observed ports on `dma_top`:

- AXI4 memory data is 64 bits. Address is 32 bits. ID is 1 bit. `wstrb` is 8 bits.
- AXI-Stream `tdata` is 64 bits. `tkeep` is 8 bits. `tlast` is present.
- AXI-Lite data and address are 32 bits. `wstrb` is 4 bits.
- The verified baseline is 8-byte aligned. Unaligned transfers are out of scope there.
- Reset is supported only while AXI, AXI-Lite, and both streams are quiescent. Mid-transfer reset is unsupported and does not cancel a beat the far side already accepted.

G1 compute tests use no bus. A later adapter may connect MM2S into local writes and S2MM out of local reads. It must honor byte count, `TLAST`, tail masks, and backpressure. If P04 reports a sticky error, the accelerator is faulted and recovery follows that DMA's quiescent-reset rule. Do not clear the fault by pulsing only the TPU reset while a burst is open.

This ADR does not copy P04 sources and does not change them.
