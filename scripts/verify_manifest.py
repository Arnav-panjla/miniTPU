"""Build and verify a tracked-source manifest for MiniTPU."""

from __future__ import annotations

import hashlib
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
P04 = ROOT.parent / "04-axi-dma-controller"
P04_EXPECTED_HEAD = (
    "335ff7fdedf11b012d2cfaf45dc629209ff6473fe4f8993d890f7183fe25ec57"
)

SKIP_PREFIXES = (
    "engineering/evidence/",
    ".agents/",
    ".aws/",
    ".codex/",
    "miniTPU-init/",
)


def _run(cmd: list[str], cwd: Path) -> str:
    return subprocess.check_output(cmd, cwd=cwd, text=True).strip()


def _tracked_files() -> list[str]:
    paths = _run(["git", "ls-files", "-z"], ROOT).split("\0")
    out: list[str] = []
    for rel in paths:
        if not rel:
            continue
        if any(rel.startswith(p) for p in SKIP_PREFIXES):
            continue
        out.append(rel)
    return sorted(out)


def _p04_section() -> tuple[list[str], str]:
    head = _run(["git", "rev-parse", "HEAD"], P04)
    porcelain = _run(["git", "status", "--porcelain"], P04)
    lines = [
        f"# p04-axi-dma-controller HEAD {head}",
        f"# p04-axi-dma-controller status --porcelain",
    ]
    if porcelain:
        lines.extend(porcelain.splitlines())
    return lines, head


def build_manifest() -> str:
    body: list[str] = []
    for rel in _tracked_files():
        digest = hashlib.sha256((ROOT / rel).read_bytes()).hexdigest()
        body.append(f"{digest}  {rel}")
    p04_meta, _ = _p04_section()
    body.extend(p04_meta)
    return "\n".join(body) + "\n"


def main() -> None:
    manifest_path = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / ".source-manifest.sha256"
    _, p04_head = _p04_section()
    porcelain = _run(["git", "status", "--porcelain"], P04)
    if p04_head != P04_EXPECTED_HEAD:
        raise SystemExit(
            f"P04 HEAD mismatch: expected {P04_EXPECTED_HEAD}, got {p04_head}"
        )
    if porcelain.strip():
        raise SystemExit(f"P04 tree is dirty:\n{porcelain}")

    text = build_manifest()
    manifest_path.write_text(text)
    digest = hashlib.sha256(text.encode()).hexdigest()
    print(digest)


if __name__ == "__main__":
    main()