# Agents

This directory is MiniTPU G0/G1 only. Read `docs/adr/0001-os-int8-pipeline.md` before changing RTL or the golden.

Write only inside `05-mini-tpu`. Do not modify P01–P04, `management/`, portfolio `.cursor/`, or the shared `.venv`.

Do not invent simulation, timing, area, or bandwidth numbers. Do not store a missing metric as zero. Do not promote a local smoke into `engineering/CLAIMS.md`. Claims stay at "No MiniTPU observations yet" until an executor and a separate verifier both sign the same SHA.

`model/golden/matmul.py` is the scalar scoreboard. Do not generate it from the RTL and do not import it into SystemVerilog.

Baseline issue window is `K+R+C-2` enabled steps. `clear` beats `step`. A stall holds data, valids, skew state, and accumulators together.
