# ADR-0006 — Instruction sequencer

Status: implementation contract for `tpu_seq`. This record states the behavior below. It is not verified. It does not claim simulation, synthesis, timing, or hardware. Lint, if it is run, is not that verification.

## Execution

One instruction retires only after its own engine responds. There are no branches. Compute, vector, and DMA commands do not overlap. `cmd_valid` is high for at most one engine, and only after the checks below pass.

`imem_addr[7:0]` is the instruction index. `imem_rdata[127:0]` is the little-endian `pack()` record: opcode `[7:0]`, flags `[15:8]`, `m` `[31:16]`, `n` `[47:32]`, `k` `[63:48]`, `x` `[95:64]`, `y` `[127:96]`. The index is presented for a full cycle before the record is consumed.

`start` is accepted only while idle. `program_length` must be 1..256 or the start is ignored. The accepted length is latched. PC starts at 0. `busy` is high from that accept until `done` or `error`. `done` and `error` are exclusive. A new start clears both, and clears `fault_code` to OK.

Fetch, then validate, then issue. A validation failure sets `fault_code` and `fault_pc`, leaves every `cmd_valid` low, and returns to idle. `fault_pc` is the offending index. If PC equals the latched length and the program did not halt, the code is `BAD_FIELD`.

## Opcodes

| ISA opcode | Action |
|---|---|
| `HALT` `0xFF` | Other fields must be 0. Retires and raises `done`. No engine command. |
| `SYNC` `0xFE` | Other fields must be 0. Retires on the next cycle. No engine command. |
| `MATMUL` `0x10` | Compute `cmp_op` 0. |
| `MATMUL_ACC` `0x11` | Compute `cmp_op` 1. These are not the ISA bytes. |
| `ADD_BIAS` `0x20` | Vector `vec_op` 0. `x` is ACC, `y` is the W bias base. |
| `RELU` `0x21` | Vector `vec_op` 1. `x` is ACC. `y` must be 0. |
| `REQUANT` `0x22` | Vector `vec_op` 2. `x` is ACC, `y` is the O base. |
| `LOAD` `0x01` | DMA `dma_store` 0. |
| `STORE` `0x02` | DMA `dma_store` 1. |
| any other | `BAD_OPCODE`. No engine command. |

Field meaning matches `sw/assembler/encode.py`. For MATMUL, `x[15:0]` is `a_base` and `x[31:16]` is `w_base`, both zero-extended. `y` is `c_base`. DMA `dma_region` is `flags[1:0]`, `dma_ext_addr` is `x`, `dma_local` is `y`, and `dma_nbytes` is `{n,m}`.

`REQUANT` does not carry a multiplier or a shift in the instruction. ISA scale is a latched CSR, and this block has no scale port. The vector command is issued with `vec_multiplier` 0 and `vec_shift` 0. Both sit inside 0..2^31-1 and 0..62. This is not a claim that a nonzero scale was applied.

## Checks before any `cmd_valid`

The first match is the fault. Spans use a widened end address, so a sum cannot wrap into range. Status numbers are `spec/isa.yaml`: OK 0, `BAD_OPCODE` 1, `BAD_FIELD` 2, `RANGE` 3, `ALIGN` 4.

HALT and SYNC: any other field nonzero is `BAD_FIELD`.

MATMUL and MATMUL_ACC, flags must be 0 (`BAD_FIELD`). Then `m` in 1..`R`, `n` in 1..`C`, and `k` in 1..256 (`RANGE`). Then `c_base` 4-byte aligned (`ALIGN`). Then A span `m*k` at `a_base` inside `CAP_A`, W span `k*n` at `w_base` inside `CAP_W`, and ACC span `4*m*n` at `c_base` inside `CAP_ACC` (`RANGE`).

ADD_BIAS, RELU, and REQUANT: flags must be 0 and `k` must be 0 (`BAD_FIELD`). RELU `y` must be 0 (`BAD_FIELD`). Then `m` and `n` in 1..255 (`RANGE`). Then ACC `x` 4-byte aligned (`ALIGN`). ADD_BIAS `y` 4-byte aligned (`ALIGN`). Then ACC span `4*m*n` inside `CAP_ACC`. ADD_BIAS also checks W bias span `4*n` inside `CAP_W`. REQUANT also checks O span `m*n` inside `CAP_O`. A failed span is `RANGE`.

LOAD and STORE: `flags[7:2]` must be 0 and `k` must be 0 (`BAD_FIELD`). `dma_nbytes` 0 is `BAD_FIELD`. The local span `[y, y+nbytes)` must lie in the region selected by `flags[1:0]` (`CAP_A`, `CAP_W`, `CAP_ACC`, `CAP_O`). Otherwise `RANGE`. No DMA alignment check.

The sequencer then holds that engine's `cmd_valid` and payload until `cmd_ready`. It drives that engine's `resp_ready` while the command is outstanding. A later response is consumed in the wait state. If the response is already valid on the accept edge, it is consumed there. Status 0 advances PC. A nonzero status stops the program. Codes 1..8 are kept. Any other value becomes `INTERNAL` 8. `fault_pc` stays on that instruction.

## Parameters

`R`, `C`, `CAP_A`, `CAP_W`, `CAP_ACC`, and `CAP_O`. Defaults are 8, 8, 32768, 32768, 16384, and 16384. P04 is not instantiated.

## Out of scope

No test, simulation result, synthesis report, or board result is part of this contract.
