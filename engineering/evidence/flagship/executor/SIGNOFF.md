# TPU-B-FLAGSHIP-COMM executor signoff

- **Project:** MiniTPU (`05-mini-tpu`)
- **Task:** TPU-B-FLAGSHIP-COMM
- **Verdict:** PASS

## Commits

| Commit | Subject |
|--------|---------|
| `51d692daae07aed41b710a26350d14cce0e137479be868b6de412b58d797fa90` | Wire live performance counters. |
| `4344102af91436c2b8aa5b379b6e13208760588c75d804233570a99e6fca80dd` | Add DMA flagship workload. |

## Commands (sequential, exit 0 each)

```text
PYTHONDONTWRITEBYTECODE=1 ../.venv/bin/python verification/unit/test_isa.py
PYTHONDONTWRITEBYTECODE=1 make -C verification/csr
PYTHONDONTWRITEBYTECODE=1 make -C verification/integ
PYTHONDONTWRITEBYTECODE=1 make -C verification/top
```

## Result

RTL simulation (cocotb/Verilator). Flagship **13×259×11** program via real P04 DMA path: all **143** guarded outputs checked; K-chunk boundary exercised. Live performance counters: busy-time pair **37037** / **37037**, DMA-wait **1148**.