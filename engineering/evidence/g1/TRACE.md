# G1 evidence traceability note

Historical executor and verifier evidence for the original G1 verification remains on disk under `engineering/evidence/g1/9486571106f193c55e5b9b5ee96b23994b87216c/`, keyed by the original commit identifier `9486571106f193c55e5b9b5ee96b23994b87216c`. That directory was present when this note was written.

That commit object is not present in the current git database. A type query fails with:

```
fatal: Not a valid object name 9486571106f193c55e5b9b5ee96b23994b87216c
```

The repository tip at the time of this note (not a new verification baseline) is:

`5ee4ba415699f1bb91483180e96d031928a2a54fd519e05f1deccce5a563f4e7`

`engineering/STATE.md` records the source-manifest SHA-256 as `c5f2fead81072a4e55e64b06f48c837a55c52d2d4c49d24d6a8c25a87c6c8378`.

The executor sign-off opens with:

> Signed by Codex agent /root/evidence as executor for commit 9486571106f193c55e5b9b5ee96b23994b87216c, tree d7f641a4df5fc9f0dfb8810d18416bcbfa2d5bba.

The verifier sign-off opens with:

> Signed by Codex agent /root/verifier for commit 9486571106f193c55e5b9b5ee96b23994b87216c, tree d7f641a4df5fc9f0dfb8810d18416bcbfa2d5bba.

No files inside `engineering/evidence/g1/9486571106f193c55e5b9b5ee96b23994b87216c/` were modified to produce this note. This document is a traceability record only; it is not a G1.5 sign-off.