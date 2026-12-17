# State

G1 bounded regression acceptance passed on 2026-12-17.

- Verified source commit `9486571106f193c55e5b9b5ee96b23994b87216c`.
- Executor `/root/evidence` and separate verifier `/root/verifier` signed this same commit under `engineering/evidence/g1/9486571106f193c55e5b9b5ee96b23994b87216c`.
- Both source manifests have SHA-256 `c5f2fead81072a4e55e64b06f48c837a55c52d2d4c49d24d6a8c25a87c6c8378`.
- Fresh `make smoke` passed numeric checks, package-inclusive lint and PE/1x1/4x4/8x8 simulations. Each array ran 100 randomized tiles across seeds 20261217–20261221 plus directed cases. Exact directed seeds and fixtures are in the hashed test source.
- Independent verification passed 10,000 encoder boundary cases, all 65,536 RTL PE products and a fresh 8x8 run.
- Verifier authored none of the candidate changes. Agents used the same model family. Acceptance is bounded simulation coverage, without formal proof or complete internal-state observation.
- No pending candidates or active leases. No synthesis or hardware measurements. Vivado is absent. ORFS image is available, execution remains untested. Recheck resources before EDA runs.
- Next programme milestone is G2 scratchpad banking/read contract, loader, accumulation and vector V03–V05. Current implementation remains G0/G1.

The documentation integration commit adds evidence and state only. Claims reference the tested source commit above.
