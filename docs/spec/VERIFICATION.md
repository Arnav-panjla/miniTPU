# Verification and evidence policy

## Method
Independent Python scalar reference uses arbitrary-width integers, explicit wrapping/requant rules. NumPy can accelerate test generation but avoid silent int8/int32 overflow. RTL cocotb scoreboard tracks accepted transactions, expected order, tile storage and memory writes. Independently authored tests, not just implementation-generated vectors. Golden emulator and cycle model are separate; cross-check both against hand computations. Verilator lint with rationale for each waiver. Formal optional via available solver/SymbiYosys; bounded proofs labeled bounded; simulation is not proof.

## Test matrix
| ID | Unit | Required coverage |
|---|---|---|
| V01 | PE | all 256x256 signed pairs at least once in unit/golden checks; extremes, clear/reset, stall, valid mismatch, wrap |
| V02 | skew/MXU | 1x1,4x4,8x8, rectangular optional; K=1,2,R-1,R,R+1,256; m/n tails; valid/mask; atomic random stalls; clear between tiles |
| V03 | scratchpad | first/last byte, aligned/unaligned legal, out-of-range reject, byte mask, backpressure, contention, reset, physical bank conflict traces |
| V04 | compute | random GEMM, all-zero, identity, alternating signs, all -128/127, overflow wrap tests, multi-K accumulation, overwrite, tails, repeated tiles and padding poison |
| V05 | vector | signed extremes, bias wrap, ReLU, requant shift 0/1/31/62, multiplier 0/max, ties at +/-, saturation; comparison to independent scalar |
| V06 | ISA | opcode decode/encode every instruction, malformed reserved bits, bounds, lengths, alignment, HALT missing/early, illegal PC, fault code and no further execution |
| V07 | CSR | AW before W and reverse, simultaneous, B/R backpressure, WSTRB, invalid offset, busy start/config, IRQ enable/ack, done/error exclusive, reset idle, counters |
| V08 | DMA | P04 tests unmodified; read/write errors, 4KiB boundaries, burst lengths, tail bytes, random stalls, early/late TLAST/RLAST as applicable, response errors, unsupported alignment rejection, full recovery contract |
| V09 | integrated | hand bytecode → DDR output, M/N/K tail, double-buffer variant if enabled, repeated launch, fault injection and timeout, output guards/canaries, scoreboards for AXI/local data and counters |
| V10 | compiler | randomized static shapes, allocator non-overlap and out-of-memory, program segmentation, unsupported ops, bit-exact emulator vs RTL, deterministic binary, MLP and Transformer fixture |
| V11 | simulator | known hand trace, randomized no-stall cross-check, fixed-latency and backpressure profiles, failed calibrations retained |
| V12 | multicore | disjoint outputs and shared inputs, round-robin fairness, imbalance, backpressure, fault/tag conservation, 1-core equivalence |
| V13 | physical | elaboration all stated configs; synth netlist checks, no inferred latches/multiple drivers, clock constraints, unconstrained paths, setup/hold/check reports |

Acceptance minimum proposed: 100 independent randomized GEMM cases per supported baseline array config, 5 seeds, each seed recorded; deterministic directed suite on each PR. More cases do not imply full coverage. Run stalls with legal bounded-fair mocks; timeout fails test unless specifically testing timeout. Differential parameters same in both models; for numeric quality compare against quantized reference exact; float baseline accuracy separately.

## Protocol assertions / formal candidates
- valid&&!ready implies valid and stable payload next cycle (except reset).
- no response without accepted command; one terminal response per command; busy remains until completion/fault.
- every accepted operand with both valid on a step contributes exactly once; no active MAC while stalled; no invalid tail writes.
- bounds checks pre-side-effect; write mask never modifies other bytes; exclusive bank owner.
- AXI legal burst, independent channels, no lost R/W beat, no DONE before final successful response; assume lawful external AXI behavior for proofs.
- at most one of DONE/ERROR; IRQ set/cleared per contract; no START while busy.
- multicore job IDs unique among outstanding; no unintended write overlap; arbitration fairness under explicitly bounded requester/response assumptions.
- bounded liveness only when environment supplies required handshakes; don't promise liveness under indefinitely stalled AXI.

## Evidence bundle
Each run: commit SHA, dirty diff hash or clean, source tree SHA-256 manifest, tool version/command, config hash, test seed, workload checksum, platform/clock/corner, start/end UTC, exit code, stdout/stderr path, result CSV/JSON checksums. Save failures too. Record exclusions and waiver reasons. Test fixtures immutable once preregistered; revised fixture gets new version.
Claim categories:
- PROPOSED: target or spec (nothing demonstrated).
- ANALYTICAL: formula plus assumptions.
- MODELLED: cycle/energy approximation; calibration status.
- RTL_SIM: observed cycles/functional checks, no implied hardware clock.
- SYNTH_EST: mapped resources/area for named target and flags.
- PNR: implementation timing/area at specified constraints/corner, not actual chip.
- BOARD_MEASURED: measured FPGA instrument, firmware, workload, clock.
- EXTERNAL: source paper or prior unrelated project.
CLAIMS.md row: ID | text | category | config/commit | evidence path | verified by | limitation. No promotion from target to observed without executor and independent verifier sign-off. For comparing alternatives keep target, workload, numeric behavior, timing definition, synthesis flags, capacity and boundary identical or explicitly separate. No fabricated rows.

## Gate procedure
Implementer submits scoped branch/worktree commit and tests. Executor checks clean snapshot, runs commands under pinned tools, writes logs and manifest. Verifier hashes exact snapshot before/after, reruns representative and adversarial tests independently, reviews diff and contract, writes PASS/FAIL/BLOCKED with repro. Verifier never alters production implementation. Consolidator merges only passing snapshots in dependency order, reruns integration gate; if merge changes tested bytes, reverify. Principal handles unresolved conflicts and scope/architecture decisions, not routine test runs.
