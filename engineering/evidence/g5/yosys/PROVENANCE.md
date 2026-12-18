# Yosys console logs (untracked)

These files are the full Yosys console from the reduced-capacity `tpu_top` synthesis run already summarized in `stat.txt` and `SIGNOFF.md` (generic cells, `CAP_*` 256/256/128/128, not 32 KiB, not timing, not place-and-route).

| File | Role |
| --- | --- |
| `yosys.log` | `yosys -l` transcript (includes `stat`; 591,540 cells in the tool output) |
| `yosys_console.txt` | Duplicate of the same console capture |

They are about 20 MiB each. SHA-256 digests are recorded in `checksums.sha256` for `sha256sum -c`. The log files stay **untracked** in git so the repository does not store multi-megabyte blobs. Do not delete or rewrite the logs when refreshing checksums; only update `checksums.sha256` if a log file is replaced deliberately.