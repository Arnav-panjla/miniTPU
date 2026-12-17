# ISA, CSR and software ABI v0.1 (proposed)

## Instruction encoding
Fixed 128-bit little-endian record (16 bytes). 4 KiB instruction RAM holds 256 records. Encoding is deliberately wide for simple decoding. PC is an instruction index. One instruction retires only after its effects complete. No branches, interrupts within an instruction, speculative execution or out-of-order execution. Generate SV constants and Python decoder from spec/isa.yaml; independent golden implementation must not share execution code.

| Bits | Field | Semantics |
|---|---|---|
| 7:0 | opcode | table below |
| 15:8 | flags | zero unless explicitly assigned |
| 31:16 | m | rows or zero |
| 47:32 | n | columns or zero |
| 63:48 | k | reduction length or zero |
| 95:64 | x | opcode-dependent |
| 127:96 | y | opcode-dependent |

For MATMUL/MATMUL_ACC, x packs A local byte offset [15:0] and W local byte offset [31:16]; y holds ACC byte offset. All offsets unsigned. Reserved bits/fields required zero. No implicit state besides PC, CSR and scratchpads. DMA x=external byte address, y=local byte offset, nbytes = {n,m} (unsigned 32-bit; k=0); flags[1:0] select 0=A,1=W,2=ACC,3=O, others zero. DMA load/store may address any region subject to alignment and bounds. Do not read uninitialized data: software must initialize all consumed bytes; simulator/debug asserts valid-byte state. Reset does not require clearing RAM (except validity bookkeeping in model).

| Code | Mnemonic | m,n,k | x | y | Meaning |
|---|---|---|---|---|---|
| 0x01 | LOAD | nbytes packed, k=0 | ext | local | DDR → region |
| 0x02 | STORE | nbytes packed, k=0 | ext | local | region → DDR |
| 0x10 | MATMUL | m,n,k | packed A/W | ACC | overwrite ACC tile |
| 0x11 | MATMUL_ACC | m,n,k | packed A/W | ACC | wrap-add partial |
| 0x20 | ADD_BIAS | m,n,0 | ACC offset | W offset | W contains n little-endian INT32 biases; in-place wrap-add |
| 0x21 | RELU | m,n,0 | ACC offset | 0 | in-place signed max(0,v) |
| 0x22 | REQUANT | m,n,0 | ACC offset | O offset | uses latched CSR multiplier/shift |
| 0xFE | SYNC | 0,0,0 | 0 | 0 | blocking MVP no-op; future fence |
| 0xFF | HALT | 0,0,0 | 0 | 0 | retire then DONE |

All non-DMA flags zero. m in [1,R], n in [1,C], k in [1,256] for GEMM; vector dimensions same, k=0. x and y region range checks precede side effects. ADD_BIAS W offset aligned 4. ACC aligned 4. A/W ranges m*k and k*n, ACC 4*m*n, bias 4*n, O m*n. Compute dimensions are per tile, not full tensor. Reject missing HALT by PC bounds (BAD_FIELD). Error PC is offending instruction. A mid-DMA bus error may partially modify destination: invalidate results; no rollback claim.

### Numeric semantics
A/B signed [-128,127], multiply in signed 16+ bits, accumulate modulo 2^32 then interpret signed. RELU uses signed compare. REQUANT: multiplier unsigned 31-bit (0…2^31-1), shift 0…62, signed product exact in 64 bits. Divide by 2^shift with round-to-nearest ties away from zero (abs, add half if shift>0, shift, restore sign); clamp to [-128,127]. Python golden use unbounded ints and explicit wrap, not host signed overflow. CSR scale is per launch; layers requiring different scales run separate programs after completion. No asymmetric zero point or per-channel scales in MVP (explicit fallback or reject). Bias quantization follows activation_scale*weight_scale; output effective multiplier approximates that product divided by output_scale. Record approximation error; use same integer arithmetic in model and RTL. Optional per-channel extension ADR.

### Example
Single output tile 8x8, K=16, bias disabled; external A/W contiguous 128 B each, C 256 B. Pseudocode (assembler emits actual bytes):
```asm
LOAD region=A, ext=0x1000, local=0, bytes=128
LOAD region=W, ext=0x2000, local=0, bytes=128
MATMUL m=8,n=8,k=16,a=0,w=0,acc=0
STORE region=ACC, ext=0x3000, local=0, bytes=256
HALT
```
Example MATMUL instruction bytes in increasing address order:
10 00 08 00 08 00 10 00 00 00 00 00 00 00 00 00.
Tool must round-trip it and reject illegal fields. Larger reduction: issue first MATMUL then MATMUL_ACC for subsequent chunks; no requant before final sum. Program segmentation across launches preserves scratchpad state only if no reset/fault; prefer complete output tile per segment. Capacity checks and liveness required.

## CSR map (AXI4-Lite 32-bit data)
| offset | name | access | semantics |
|---|---|---|---|
| 0x000 | ID | RO | project-chosen magic 0x4D545055 |
| 0x004 | ABI_VERSION | RO | 0x00010000 |
| 0x008 | CAP_ARRAY | RO | R[15:0], C[31:16] |
| 0x00C | CAP_K | RO | max K chunk |
| 0x010 | CONTROL | WO | bit0 START; bit1 CLEAR_STATUS (idle only) |
| 0x014 | STATUS | RO | bit0 BUSY, bit1 DONE, bit2 ERROR, bit3 IRQ_PENDING |
| 0x018 | PROG_LEN | RW | instructions, 1..256 |
| 0x01C | FAULT_CODE | RO | status enum, numeric IDs in schema |
| 0x020 | FAULT_PC | RO | instruction index |
| 0x024 | IRQ_EN | RW | bit0 |
| 0x028 | IRQ_ACK | WO | W1C bit0 (does not clear DONE/ERROR) |
| 0x02C | REQ_MULT | RW | 31-bit |
| 0x030 | REQ_SHIFT | RW | 0..62 |
| 0x034..0x040 | CAP_A/W/ACC/O | RO | bytes per region |
| 0x044 | CAP_IMEM | RO | instruction count |
| 0x100..0x147 | counters | RO | nine 64-bit low/high pairs, see below |
| 0x1000..0x1FFF | IMEM aperture | RW | little-endian 32-bit words, host access idle only |

Counter pairs in order: total enabled clock cycles while BUSY (including wait), retired instructions, successful MAC count, useful output MAC count (same under masked baseline), DMA read transferred bytes, DMA write transferred bytes, compute enabled steps, DMA-wait cycles, compute-stall cycles. Distinguish logical bytes and physically transferred bytes in software reports; count accepted bus data bytes using byte enables where applicable, log burst/padding separately. Counters reset at accepted START and saturate at 2^64-1. Read after idle for consistency. Counters may overlap by definition in future versions; report each definition. IRQ sticky on completion/error; DONE and ERROR exclusive; accepted START clears previous DONE/ERROR/IRQ, requires idle and no unrecovered DMA fault. AXI-Lite independent AW/W handshake, AR/R, B; honor WSTRB for RW aperture/CSRs; invalid address/misalignment/RO writes and busy config writes return SLVERR; ignored reserved bits only if schema explicitly allows. START write accepted once; simultaneous START/CLEAR invalid. No host-visible abort that leaves bus outstanding. Host timeout: inspect fault/busy, stop submission, recover via documented DMA sequence.

## Runtime
Python reference + assembler first; C++17 backend later. API: Device.capabilities(), allocate/stage tensor, upload_program(), set_scale(), submit(), wait(timeout), read_counters(), download(), close(). Backend abstract interface read32/write32, memory_write/read, poll; implement golden emulator, Verilator/cocotb bridge, then board backend only with known hardware. No fabricated hardware support. Buffer mapping uses physical/bus addresses under driver control; align staging, flush/invalidate noncoherent buffers on board, synchronize writes before START, check results only after successful DONE. Reject address overflow, overlapping output/input unless safe explicit staging, unknown ABI/capacity. Software owns layout, segmentation, quantization parameters, model metadata and reproducibility manifest.

## Compiler pipeline (TPU-03)
Static tensor IR: shape, dtype, scale, layout, lifetime; nodes MatMul, BiasAdd, Relu, Requant, Input, Output, HostCall. Import restricted ONNX or PyTorch-export adapter after core IR; freeze supported opset/version after inspection. Reject dynamic shapes, unsupported broadcast/transposes unless explicitly lowered, unknown dtypes; no silent CPU fallback. Passes: validate → canonicalize supported linear ops → quantize/calibrate on held-out training/calibration samples → tile M/N/K → pack → buffer allocation/liveness → instruction selection → schedule → encode → validate → manifest. First-fit scratchpad allocator with alignment; simple blocking schedule; later loop reorder and ping-pong only gated by hazards and model parity. Program boundaries must not lose partial ACC before STORE; insert SYNC if future queue mode. CPU fallback explicit in manifest/timing report (softmax, normalization, embeddings, unsupported nonlinear ops). Transformer phase first accelerates QKV and FFN GEMMs; attention score/value GEMMs only after scale/layout validation, host softmax. Compare host reference exact integer intermediates and final classification accuracy relative to same quantized baseline, separately report FP32 accuracy loss. Optional StableHLO/MLIR import/lowering after baseline, not full XLA. No inference claim for unsupported graphs.
