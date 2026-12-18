# State

G1.5 verification baseline accepted on 2026-12-17.

- Signed source commit `1ccd9273eda7970389d22eca52b024d0f9ac6e8ca89f994d0244d9415f7f14d1`, tree `a67658830bb9e4352d4d59e38de1a02cca9e079f8a1259790a89f9f2058c42e8`.
- Executor and independent verifier evidence under `engineering/evidence/g1.5/1ccd9273eda7970389d22eca52b024d0f9ac6e8ca89f994d0244d9415f7f14d1/`; both SIGNOFF files record **PASS**.
- Source manifest SHA-256 (tracked sources, excluding `.agents/`, `.aws/`, `.codex/`, `engineering/evidence/`, `miniTPU-init/`): `67cd708c50cb83849d3ded8c705cfd2efd72d83f9aad2322ecb73f630d7e79d7`.
- `make smoke` and `make formal-pe` exit 0. Formal run ends with SymbiYosys **DONE (PASS, rc=0)**: bounded BMC depth **16**, engine **smtbmc z3**, module **`tpu_pe` only**. Skew and array contract checks remain Verilator simulation assertions in smoke, not formal properties.
- Acceptance is bounded simulation regression plus depth-16 PE BMC, not unbounded proof and not complete internal-state observation. No synthesis signoff and no hardware validation.
- Historical G1 evidence remains keyed by `9486571106f193c55e5b9b5ee96b23994b87216c` under `engineering/evidence/g1/`; that commit object is absent from this git database (see `engineering/evidence/g1/TRACE.md`). G1.5 does not replace that directory.
- Superseded formal-path failure evidence is retained at `engineering/evidence/g1.5/7aada623483e6a4b855ddde39d07facb78da7ead6ebbee901745ea643ee36e3a/executor/` (SymbiYosys could not copy RTL because `[files]` paths resolved from the repo root).

G2.1 banked scratchpad accepted on 2026-12-17.

- Signed source commit `3a13f8acd7297f83b96efd2e5abb5480a0336a71cb37ec979fc3cd964060135a` (includes the G1.5 baseline above; evidence commits that record this baseline are not the signed source).
- RTL `rtl/memory/tpu_spad.sv` SHA-256: `77755e20512ac5bb8a124aa53e2eaf0e755c2c8bfdd2bef226895635438c0d5b`.
- Architecture: four regions, eight banks, four clients, fixed priority, same-region serialization, cross-region parallel grants.
- V03 cocotb **PASS** (`verification/memory/test_spad.py`, seed **20261218**). Makefile elaborated capacities **64/64/32/32** (regions A/W/ACC/O), not a full 32 KiB fill.
- Executor reran `make -C verification/memory` and repo-root `make smoke` on the signed source; both exit **0** (see `engineering/evidence/g2.1/3a13f8acd7297f83b96efd2e5abb5480a0336a71cb37ec979fc3cd964060135a/executor/`).
- Independent verifier **PASS** on the same RTL hash before the evidence commit (`engineering/evidence/g2.1/verifier/SIGNOFF.md`); same-model-family review, not adversarial.
- Initialized-byte tracking is exercised in the testbench, not implemented in RTL. Per-bank arrays are simulation memory, not inferred-RAM or synthesis evidence. No synthesis signoff.

G2.2 tile loader and compute controller accepted on 2026-12-17.

- Signed source commit `d473ec37b82322cb47a6df09f00e9f0fb2345d7d`.
- RTL `rtl/compute/tpu_compute.sv` SHA-256: `6955a1ad4562f4ae4fb8308188e631bef26db0a6fa6780328489a403e2f56628`.
- V04 cocotb **9/9 PASS** (`verification/compute/test_compute.py`). Elaborated **R=4**, **C=4**; not a full-size memory fill. Enabled instruction steps remain **k+R+C-2**.
- Executor and verifier evidence under `engineering/evidence/g2.2/`; both SIGNOFF files record **PASS**.
- Not synthesis signoff. No hardware validation.

G2.3 sequential vector engine accepted on 2026-12-17.

- Signed source commit `a3f007c894196b6aa1563494a2f6853bc1dc98ee2158987de720f5f5e1e79a5a`.
- RTL `rtl/vec/tpu_vec.sv` SHA-256: `6751628e6ff09b7374580eb5966a77cc630ffa742e7efa6b7fccdf0af8eced84`.
- V05 cocotb **PASS**. Elaborated capacities **64**; seed is not a full-size memory fill. **ADD_BIAS**, **RELU**, **REQUANT** exercised.
- Executor and verifier evidence under `engineering/evidence/g2.3/`; both SIGNOFF files record **PASS**.
- Not synthesis signoff. No hardware validation.

G2.4 small shared-memory chain accepted on 2026-12-17.

- Signed source commit `18b98f4b222ff9440e55bbaa44007eea2c3ab07e576345f8cde5112e35897509`.
- RTL `rtl/integ/tpu_g24_top.sv` SHA-256: `30c1bc630dd157fdc524e2cb6b48d35df3dfb64fae4d78df596770b13ee9dae4`.
- **2×2 K=3 MATMUL** then **ADD_BIAS**, **RELU**, **REQUANT**. Seed **20261218**. Elaborated **R=4**, **C=4**.
- Executor evidence under `engineering/evidence/g2.4/`; SIGNOFF records **PASS** (cocotb 1/1, `g24_chained_matmul_postprocess`).
- Not the **13×259** flagship workload. Not synthesis signoff. Full **G2** flagship remains open.

G3.1 sequencer accepted on 2026-12-17.

- Signed source commit `05de4859ffe6a536f692a96181e0f6f2b12673153672d404d04b44470db9589f`.
- RTL `rtl/ctrl/tpu_seq.sv` SHA-256: `95b0b5f61e4d4371148e08f77934379ba66a7ec122ffeafb78b68ba1d58fdedb`.
- V06 cocotb **10/10 PASS** (`verification/seq`). Directed single-instruction retirement for nine opcodes.
- `vec_multiplier` and `vec_shift` are **0** until a CSR exists (requant scale deferred). Not synthesis signoff. Next gate is **G3.2 AXI-Lite CSR**.

G3.2 AXI-Lite CSR accepted on 2026-12-18.

- Signed source commit `96e74bcdbefd990ff16cc27f10de8dad4d4d9b96b352a1e5385fe06078fb9cad`.
- RTL `rtl/ctrl/tpu_csr.sv` SHA-256: `49934c9a6f03090ec29ac1c4ca334fbdbbf6cd11181bf98653edace189c75e7b`.
- Cocotb **PASS** (`verification/csr`, `test_csr_map_and_rw`). Executor and verifier evidence under `engineering/evidence/g3.2/`; both SIGNOFF files record **PASS**.
- Not synthesis signoff. Next gate is the **P04 DMA adapter**. **P04** remains read-only.

G3.3 DMA adapter accepted on 2026-12-18.

- Signed source commit `5065aece69c459cc9e92d79ba16322b402b18f836848a22c58f3ff32d0da7081`.
- RTL `rtl/dma/tpu_dma_adapter.sv` SHA-256: `04c81992186aea0c02273dd0a3177be08432d2648968308ee1a7855c579abab9`.
- Real **P04** `dma_top` at `335ff7fdedf11b012d2cfaf45dc629209ff6473fe4f8993d890f7183fe25ec57` in `../04-axi-dma-controller`. **P04** sources were not modified.
- Four directed cases. Sticky errors and mid-transfer faults were not run.
- Executor and verifier evidence under `engineering/evidence/g3.3/`; both SIGNOFF files record **PASS**.
- Not synthesis signoff. Next gate is **tpu_top**.

G3.4 integrated accelerator top accepted on 2026-12-18.

- Signed source commit `2723d542c4ac9cc5b060e8d6211301f714a3e3ac40dfa370501230a9660b762f`.
- RTL `rtl/top/tpu_top.sv` SHA-256: `727b4b3a668d1e4fc46b5ade783ba0175ce260282b1f9b944a4e8940821f2825`.
- One program: bytes **2** and **3**, accumulator **6**, real **P04** DMA. Performance counters are tied to **0**.
- Cocotb **PASS** (`verification/top`, `test_ddr_load_matmul_1x1`). Executor and verifier evidence under `engineering/evidence/g3.4/`; both SIGNOFF files record **PASS**.
- Not the **13×259** flagship. Not synthesis signoff. Next open gate is a **labeled Yosys estimate**.

DMA flagship simulation recorded on 2026-12-18 (not full G2 or G3 signoff).

- Live performance counters and the DMA **13×259×11** flagship are committed at `4344102af91436c2b8aa5b379b6e13208760588c75d804233570a99e6fca80dd`; counter CSR wiring is at parent `51d692daae07aed41b710a26350d14cce0e137479be868b6de412b58d797fa90`.
- Executor and verifier evidence under `engineering/evidence/flagship/`; both SIGNOFF files record **PASS**.
- Independent verifier reran `verification/isa` (`test_isa`), `verification/integ`, and `verification/top`; all exited **0** (see logs under `engineering/evidence/flagship/verifier/`).
- Two launches of **13×259×11** reported **143** correct outputs each (`engineering/evidence/flagship/verifier/flagship.json`). CSR counter readbacks: launch **0** `[12462, 58, 37037, 37037, 13264, 720, 1148, 6165, 2116]`; launch **1** `[12466, 58, 37037, 37037, 13264, 720, 1148, 6169, 2116]`. Busy cycles **12462** and **12466**; retired instructions **58**; MAC **37037**; enabled steps **1148** on both; DMA read bytes **13264**, write **720**; DMA wait **6165** and **6169**; compute stall **2116**.
- Cocotb AXI monitor checked DMA byte counters; MAC and step counters matched constants in the test — not recounted from PE operand-valid pairs.
- `make demo` runs `verification/top`; `make demo-g2` runs `verification/integ`, not a separate **13×259** local-memory binary.
- **G2** and **G3** are **not fully complete**: no separate local-memory flagship, no sticky DMA fault test, no cycle-model parity, and no claim that the emulator was compared to RTL in this sign-off.
- Not synthesis signoff. Same-model-family review, not adversarial.

G4 tiny MLP lowerer (partial; not full G4).

- Committed at `3eb61d4ff2446f07d0cb54d2b4423ca1dd73b126082a45f9a9f386cc8dad7ec3`.
- Lowers one **1×1×1** layer to assembler instructions; self-check **PASS** (`engineering/evidence/g4/mlp-verifier/SIGNOFF.md`).
- The lowered program was **not** executed on RTL. This is **not** an ONNX compiler and **not** a trained model. Calibration and full **G4** are **not** complete.

G5 Yosys estimate (partial; not full G5).

- Generic Yosys synthesis of `tpu_top` exited **0** (`engineering/evidence/g5/yosys/stat.txt`, `SIGNOFF.md` **PASS**).
- Elaboration used **R=8**, **C=8**, **CAP_A=256**, **CAP_W=256**, **CAP_ACC=128**, **CAP_O=128** — reduced scratchpad capacities, **not** the 32 KiB defaults.
- Yosys printed **591540** generic cells for `tpu_top` in the final `stat` pass. This is **not** block-RAM evidence, **not** timing, **not** place-and-route, and **not** Vivado.
- Transformer projection, host-fallback experiments, and the **13×259** flagship were **not** run. Full **G5** is **not** complete.

- No pending candidates or active leases. Vivado is absent. ORFS image is available; execution remains untested.
- DMA **13×259×11** flagship simulation is recorded at `4344102` (CSR live counters). Full **G2** and **G3** remain **not fully complete** (see flagship section). **G3.1**, **G3.2**, **G3.3**, and **G3.4** are accepted. **G4** is **not complete** (tiny lowerer only). **G5** is **not complete** (reduced-capacity Yosys estimate only). Not synthesis or place-and-route signoff.

Evidence commits that record verification baselines are not the signed source commits above.