# Tool manifest

Probed 2026-12-17. No packages were installed for this project. The shared portfolio virtualenv and the OSS CAD suite are used read-only.

| Tool | Location | Version |
|---|---|---|
| Python | `../.venv/bin/python` | 3.13.18 |
| cocotb | same venv | 2.1.0 |
| cocotbext-axi | same venv | 0.1.28 |
| PyYAML | not installed | ISA loader is a flat-file reader. Switch to PyYAML if `spec/isa.yaml` grows past two-level maps. |
| System Python | `/usr/bin/python3` | 3.14.10, no cocotb. Do not use it for smoke. |
| Verilator | `../.tools/oss-cad-suite/bin/verilator` | 5.055 devel rev v5.054-621-gdca5d296d |
| Yosys | same `bin/` | 0.71+245 (git sha1 db1aa28dd) |
| sby | same `bin/` | present, not used in G1 |
| Vivado | absent | |
| Docker ORFS | `openroad/orfs:latest` | image id `sha256:13a7a45ddc12ca65a60a9ca40b0c30fd077fe0db0b481c67e126fad702483747`, repo digest `sha256:6b48e124be21c0cc8d46e258261b6031f93a49a86f9d91a7fe6be6e9485fc3d7`. Not run. |

Host at inventory: 12 CPUs, 15 GiB RAM, about 1.2 GiB available. Smoke runs one Verilator build at a time.

P03 (`03-fpga-design-space-exploration`, git `b024b90`) has a SHA-256 config helper in `src/dse.py`. It is not imported. P02 (`02-riscv-physical-design`, git `b090d34`) is a flow reference only. P01 is untouched.
