"""Flat reader for spec/isa.yaml.

ponytail: no PyYAML. Accepts comments, top-level scalars, and one indented map.
Upgrade when the file needs lists or nested maps.
"""

from pathlib import Path


class IsaParseError(ValueError):
    pass


def _value(text: str) -> int:
    text = text.strip()
    try:
        return int(text, 16) if text.lower().startswith("0x") else int(text, 10)
    except ValueError as exc:
        raise IsaParseError(text) from exc


def load_isa(path: Path | None = None) -> dict:
    if path is None:
        path = Path(__file__).resolve().parents[2] / "spec" / "isa.yaml"
    scalars: dict[str, int] = {}
    maps: dict[str, dict[str, int]] = {}
    section: str | None = None
    for lineno, raw in enumerate(path.read_text().splitlines(), 1):
        line = raw.split("#", 1)[0].rstrip()
        if not line.strip():
            continue
        if line[0] in " \t":
            if section is None or not line.startswith("  ") or line.startswith("   "):
                raise IsaParseError(f"line {lineno}")
            name, sep, val = line.strip().partition(":")
            if not sep or not name or not val.strip():
                raise IsaParseError(f"line {lineno}")
            maps[section][name] = _value(val)
            continue
        name, sep, val = line.partition(":")
        if not sep or not name:
            raise IsaParseError(f"line {lineno}")
        if val.strip():
            section = None
            scalars[name] = _value(val)
        else:
            section = name
            maps[name] = {}
    if "opcodes" not in maps or "status" not in maps:
        raise IsaParseError("missing opcodes or status")
    return {"scalars": scalars, "opcodes": maps["opcodes"], "status": maps["status"]}


def opcode(name: str, isa: dict | None = None) -> int:
    table = (isa or load_isa())["opcodes"]
    if name not in table:
        raise KeyError(name)
    return table[name]
