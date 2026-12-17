# Architecture contract (proposed v0.1)
Normative until an ADR revises it. Parameterization is a build configuration, not a promise that all values synthesize.

## 1. System
```
Host / DDR <---- AXI4 MM master ---- DMA adapter
    | AXI4-Lite slave                    |
    v                                    v
 CSR + command RAM --> sequencer --> A / W banked scratchpads
                           |             |           |
                           |             v           v
                           +--------> skew --> R x C OS MXU
                                             |
                                       ACC scratchpad (INT32)
                                             |
                                       vector / requant
                                             |
                                   O scratchpad --> DMA --> DDR
```
Host writes program and starts sequencer, not individual PEs. MVP serializes DMA, compute and vector instructions. Each output tile lives in accumulator storage across K chunks; PE local partial sums are drained after each MATMUL. No simultaneous writers to a bank. Double buffering and overlapped queues are later separate variants.

### Baseline config
| Parameter | Initial selection | Notes |
|---|---|---|
| R,C | 8,8; 4x4 smoke; 16x16 target | synthesis and board-dependent; rectangular later |
| Input / weight | signed INT8 | two's complement, symmetric zero point=0 |
| Accumulator | signed INT32 | modulo 2^32 addition (explicit); compiler rejects possible overflow for quality workflows |
| K chunk | up to 256 | arbitrary legal K chunks via compiler |
| A, W | 32 KiB each | byte-addressed; row-major packed tiles |
| ACC | 16 KiB | word aligned, byte-addressed |
| O | 16 KiB | signed INT8 output or ACC raw stores |
| Program RAM | 4 KiB | 256 × 16-byte instructions |
| Host address | 32-bit byte address | no virtual memory or coherent DMA |
| AXI data | 64-bit proposal | match P04 after audit; adapter if different |
| Clock | single synchronous 100 MHz constraint first | 200 MHz aspirational, not achieved |
| reset | active-low synchronous internal | wrapper synchronizes external reset; reset only after bus quiescent or platform-wide reset |

16x16 at 200 MHz: 256 MAC/cycle peak = 102.4 GOPS (MAC counts as 2 ops), ideal on-chip input at full occupancy 32 B/cycle = 6.4 GB/s. These are calculations, not measurements. 8x8 @100 MHz = 12.8 GOPS theoretical. DDR requirement depends on reuse, output traffic and scheduling.

## 2. Mathematical and timing contract
Compute C[M,N] += A[M,K] × W[K,N]. Host tiles M by R, N by C, K by at most 256. Tail M/N dimensions are masked; tail K only injects valid elements. No padded operands may contribute to visible outputs. For local row i and column j, operands at k enter edges at logical step k+i and k+j respectively; their valid product occurs at k+i+j. A flows east, W south; PE holds partial sum.

Ideal first MAC logical step 0, final MAC at K+m+n-3, so K+m+n-2 enabled compute steps for active tile m,n. Baseline controller may always drain physical R,C dimensions, giving K+R+C-2 enabled steps; explicitly define which in simulator. Extra init, scratchpad reads, stalls, drain/writeback and DMA excluded. Array stalls atomically: data, validity, skew queues, and accumulator hold together. Never count logical steps while stalled. No stale valid tokens after clear/reset.
Each K chunk starts with cleared PEs; drain partials to ACC: overwrite for MATMUL, wrap-add for MATMUL_ACC. Bias and requant only after final chunk. For each dot product worst-case magnitude bound K*16384 + abs(bias); reject a known unsafe bound unless caller explicitly selects wrap semantics.

## 3. Memory and packing
A tile offset = a_base + i*K+k; W = w_base+k*n+j; ACC = c_base+4*(i*n+j); O = o_base+i*n+j. Little endian, contiguous rows, no implicit row padding. Compiler repacks external strided tensors into contiguous tiles in host staging buffers; count that cost. Baseline scratchpads use logical byte storage; bank mapping must support required per-cycle reads (A by row lane, W by column lane; arbitrary K/n means simple address-mod-N banking may conflict). Implement explicit banked tile staging/transposition in loader or a conflict-scheduled gather stage; document any additional reads/latency. No claim of conflict-free arbitrary packing without tests. MVP can stage tiles into lane buffers before compute and stall on refill. Define synchronous read response valid, latency 1 initially. Physical RAM inference and port constraints must be verified in synthesis. Range validation uses widened arithmetic: [base,base+length) within destination; align ACC to four bytes, DMA to bus requirements; if DMA cannot handle partial beats, use staging/padded transaction and mask valid bytes, never overwrite neighboring user data.

## 4. RTL interfaces
Freeze shared SystemVerilog package and schema-generated constants first. Below are normative signal groups; widths derive from parameters except specified. All ready/valid transfers on rising edge when both high; valid and payload held stable until accepted. One command outstanding per engine initially; done/error response is held valid until response ready. No zero-length commands. Payloads use packed structs or flattened ports with identical semantics.

| Module | Inputs | Outputs | Contract |
|---|---|---|---|
| tpu_pe | clk,rst_n,clear,step,a_i[7:0],a_v,b_i[7:0],b_v | a_o[7:0],a_vo,b_o[7:0],b_vo,acc[31:0] | registered forwarding; multiply only both valid and step; clear priority |
| tpu_mxu | clk,rst_n,clear,step,a_edge[R][8],a_mask[R],w_edge[C][8],w_mask[C] | partial[R][C][32] | hierarchical generate PEs, signed math; snapshot partial after last step |
| tpu_skew | clk,rst_n,clear,step, raw_a[R],raw_w[C],raw masks | delayed edge buses/masks | per-lane delay i/j, aligned with model |
| tpu_spad | clk,rst_n,req_valid,addr,write,wdata,wstrb,resp_ready | req_ready,resp_valid,rdata,error | byte strobes, read/write response, widened bounds, defined arbitration; no unspecified collision reliance |
| tpu_tile_loader | cmd_v, a_base,w_base,m,n,k, step/consumer handshake, resp_r | cmd_r, lane vectors/masks, step_available, resp_v,status | explicit packing/port schedule and backpressure |
| tpu_compute | cmd_v, op,a_base,w_base,c_base,m,n,k, resp_r | cmd_r,resp_v,status | load/skew/compute/drain; exclusive ACC ownership |
| tpu_vec | cmd_v,op,src,dst,m,n,multiplier,shift,resp_r | cmd_r,resp_v,status | operations in ISA_RUNTIME; sequential baseline |
| tpu_dma_adapter | cmd_v,dir,ext_addr,local_region,local_off,nbytes,resp_r | cmd_r,resp_v,status, AXI4 master or P04 handshake | complete only after final successful bus response and local beat; propagate errors |
| tpu_seq | start,abort_pending,program_length,imem_rdata,engine responses | imem_addr,engine commands,busy,done,error,fault_pc | validate fields, wait, advance; stop on error |
| tpu_csr | AXI4-Lite slave, seq status,counters | start pulse,irq,program RAM host port | register protocol in ISA_RUNTIME |
| tpu_top | clk,reset,AXI4-Lite slave,AXI4 master | irq | integrate and expose capability ID |
| tpu_dispatch (TPU-05) | jobs,core ready,completion | core job streams,tagged responses | later; no changes to single-core ISA |

Engine structs also carry latched opcode, flags and all relevant addresses. Status enum: OK, BAD_OPCODE, BAD_FIELD, RANGE, ALIGN, DMA_READ, DMA_WRITE, TIMEOUT_HOST, INTERNAL; host timeout is software status, not proof bus quiescent. Assertions enforce handshake stability and command/response conservation. Explicit resource arbitration and read latency in RTL and cycle model.

## 5. DMA reuse boundary
Discover P04 exact path + commit, inspect AXI width, register programming, stream TKEEP/TLAST, MM2S/S2MM directions, error behavior, burst/4KiB split and reset semantics. Use an adapter or pinned licensed copy/submodule according to existing repo policy. Do not edit P04. Map MM2S stream into local writes, S2MM stream out of local reads; ensure byte count/TLAST, endianness, tail masks and backpressure. If unsupported unaligned transfer, reject or stage; no silent truncation. If P04 busy-on-error until reset as reported, mark accelerator faulted and follow documented quiescent recovery / platform reset, not blindly toggle local reset. For standalone compute tests use a mock AXI memory; for integrated gate require actual reused DMA or an independently verified compatible replacement, identified in claims.

## 6. Extensions
OS → WS requires separate datapath, preload and sum movement contract. Double buffers require ownership state FREE/FILLING/READY/COMPUTING/DRAINING, fence and bank hazard rules. BF16/INT4 separate numerical spec; INT4 packing alone does not imply extra MACs/cycle. Multi-core uses replicated cores and shared-memory arbitration; no optical fabric or production TPU equivalence.
