# Skew lane-0 weight monitor review (novel check)

Location: `rtl/mxu/tpu_skew.sv`, `g_w/g0`, `ifdef VERILATOR`.

Stall-cycle check (same posedge, when `rst_n && !clear && !step`):

```systemverilog
assert (w_edge[7:0] == hold_d);
```

Datapath context: `live = rst_n && !clear && step`. While stalled, `live` is 0 and
`assign w_edge[7:0] = live ? raw_w[7:0] : hold_d`, so `w_edge` is combinational alias of `hold_d`.

**False-fail:** On any stalled cycle the equality is enforced by the assign, not only by the monitor. The assert does not compare against `raw_w` during stall. No scenario found where correct RTL would trip this assert without also violating the assign.

**One-cycle miss:** The check is disabled when `step` is 1. A defect visible only on the step edge (e.g. `hold_d` failing to latch `raw_w` while `live` exposes `raw_w` on `w_edge`) is not covered by `w_edge == hold_d` that cycle; the delayed `hold_d == w0_d` / `hold_v == w0_v` checks on the following stall cycles are meant to catch hold-register drift. A one-cycle break where `w_edge` and `hold_d` diverge only during `step` (when both should track `raw_w`) would not fire `w_edge == hold_d`; whether simulation stimulus would still catch that via the delayed asserts is stimulus-dependent.

Verdict: review note only; not a FAIL.