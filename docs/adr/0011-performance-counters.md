# ADR-0011 — Live performance counters

Accepted for G3. Supersedes the counter wiring descriptions in ADR-0008 and ADR-0010. CSR offsets and instruction encodings are unchanged.

The CSR accepts nine packed unsigned 64-bit per-cycle deltas through `ctr_delta[8:0][63:0]`. On each rising edge with sequencer `busy` high, it saturating-adds the deltas to its nine counters. Accepted START clears all counters with priority. Idle preserves values. These events are sampled before the rising edge.

| Index | Event |
|---|---|
| 0 | One for every edge with sequencer busy |
| 1 | One for successful engine response retirement, SYNC advancement or valid HALT execution. Faulting instructions do not retire |
| 2 | Number of active MACs on this enabled array step |
| 3 | Same active MAC count under the masked output-stationary baseline |
| 4 | Eight bytes per accepted AXI R beat, including error responses |
| 5 | Popcount of WSTRB per accepted AXI W beat |
| 6 | One per compute `step_fire` |
| 7 | One while the sequencer is issuing or waiting for a DMA instruction, including its completion edge |
| 8 | One while compute gathers operands in LOAD or is in RUN without an enabled step. Writeback and validation are excluded |

Compute counts active MACs using the ADR-0001 arrival schedule. PE(i,j) contributes when i<m, j<n and 0<=issue_t-i-j<k on an enabled step. This is exact for the current contiguous issue contract. Independent verification must observe operand-valid pairs or compare against the golden workload before publishing measurements.

DMA read accounting assumes the current adapter contract of eight-byte-aligned addresses and transfer lengths. It measures physical bus bytes. Logical tensor bytes and padding remain software report fields. If partial AXI read beats become supported, update this event definition and its tests.

The compute block exports `perf_step`, `perf_stall` and 32-bit `perf_macs`. The sequencer exports `perf_retire` and `perf_dma_wait`. The G2 tops leave these optional outputs unconnected. Counters may overlap and should not be summed to infer total cycles.

This ADR specifies events. It does not assert measured performance or independent sign-off.
