# TPU-G5-YOSYS executor signoff

- **Project:** MiniTPU (`05-mini-tpu`)
- **Task:** TPU-G5-YOSYS
- **Verdict:** PASS
- **Exit code:** 0

## Scope disclaimer

This is a **generic Yosys estimate** with **reduced scratchpad capacities** (`CAP_*` 256/256/128/128), not place-and-route, not Vivado, not the 32 KiB default configuration, and not a timing result.

## Command

```text
export PATH="/home/arnav-panjla/Desktop/Codes/ToDo/serious_todo/FPGA_projects/.tools/oss-cad-suite/bin:$PATH"
yosys -l engineering/evidence/g5/yosys/yosys.log engineering/evidence/g5/yosys/synth.ys
```

(from `05-mini-tpu` root; script uses `read_slang --top tpu_top` with `-G R=8 -G C=8 -G CAP_A=256 -G CAP_W=256 -G CAP_ACC=128 -G CAP_O=128`, then `hierarchy -check -top tpu_top`, `synth -top tpu_top`, `stat`.)

## Result

Yosys completed `synth` and printed `stat` for `tpu_top`. Peak memory in log: 1855.73 MB. Full console: `engineering/evidence/g5/yosys/yosys_console.txt`.

## Evidence

- `engineering/evidence/g5/yosys/stat.txt` — command, exit code, tool-printed stat block
- `engineering/evidence/g5/yosys/synth.ys` — synthesis script (evidence only; RTL unchanged)