# 05-mini-tpu

G0 contract freeze and G1 output-stationary INT8 array. Later gates (scratchpad, ISA top, DMA, compiler, synthesis, multi-core) are not in this tree.

`docs/spec/` is a byte copy of the programme markdown. Normative text is `docs/spec/ARCHITECTURE.md` and `docs/spec/ISA_RUNTIME.md`. Accepted decisions are `docs/adr/0001-os-int8-pipeline.md` and `docs/adr/0002-p04-boundary.md`.

## Smoke

Run from this directory. It must stay next to the portfolio `.venv` and `.tools` (`../.venv`, `../.tools/oss-cad-suite`).

```sh
make smoke
```

Smoke checks the committed ISA package against the generator, runs Python numeric and assembler checks, then runs `make lint` and serial Verilator/cocotb simulations. Each configuration writes its own `verification/unit/sim_build/{pe,r1c1,r4c4,r8c8}/results.xml`. Archive these files before repeating a run. Use `make gen` explicitly after changing the ISA or generator.

A green smoke is a local simulation result recorded in `engineering/STATE.md`. It is not an independent-verifier sign-off and not a hardware measurement. `engineering/CLAIMS.md` stays empty of observations until that sign-off exists.

Do not edit `01-fpga-market-data`, `02-riscv-physical-design`, `03-fpga-design-space-exploration`, `04-axi-dma-controller`, `management/`, or the portfolio `.cursor/` and `.venv` from this project.
