#!/usr/bin/env python3
"""Generate the index table in .agents/memory/memory.md from the dated entries.

The dated `.agents/memory/YYYY-MM-DD.md` files are the source of truth. The
index in `memory.md` is derived: one row per dated file, sorted by date, with a
summary taken from the file's first `## ` heading and its first `- Landed:` (or
older `- What landed:`) line, truncated at a word boundary.

    ./scripts/ci/memory-index.sh           regenerate the index section
    ./scripts/ci/memory-index.sh --check   fail if the checked-in index drifted

Only the text between the BEGIN/END markers is generated. The rest of
`memory.md` is hand-maintained prose. Agents add a dated entry file, never
hand-edit the table, and regenerate it before committing.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
MEMORY_DIR = ROOT / ".agents" / "memory"
INDEX = MEMORY_DIR / "memory.md"

BEGIN = (
    "<!-- BEGIN GENERATED INDEX: run ./scripts/ci/memory-index.sh; "
    "do not hand-edit -->"
)
END = "<!-- END GENERATED INDEX -->"

DATE_FILE = re.compile(r"^\d{4}-\d{2}-\d{2}\.md$")
HEADING = re.compile(r"^##\s+(.+?)\s*$")
LANDED = re.compile(r"^-\s+(?:What\s+)?[Ll]anded:\s*(.*?)\s*$")
MAX_SUMMARY = 200


def one_line(text: str) -> str:
    """Collapse whitespace so a wrapped source line stays one table cell."""
    return re.sub(r"\s+", " ", text).strip()


def truncate(text: str, limit: int = MAX_SUMMARY) -> str:
    text = one_line(text)
    if len(text) <= limit:
        return text
    cut = text[:limit]
    last_space = cut.rfind(" ")
    if last_space > limit // 2:
        cut = cut[:last_space]
    return cut.rstrip(" ,;:-\u2014") + " \u2026"


def summary(path: Path) -> str:
    """First `## ` heading plus the first landed line under it."""
    heading = ""
    landed = ""
    in_landed = False
    for line in path.read_text(encoding="utf-8").splitlines():
        if not heading:
            match = HEADING.match(line)
            if match:
                heading = match.group(1).strip()
            continue
        match = LANDED.match(line)
        if match and not landed:
            landed = match.group(1).strip()
            in_landed = True
            continue
        if in_landed:
            if not line.strip() or line.startswith(("- ", "## ", "# ")):
                break
            landed += " " + line.strip()
    if not heading:
        heading = path.stem  # empty or still-being-written entry
    return truncate(f"{heading}: {landed}" if landed else heading)


def cell(text: str) -> str:
    """A pipe would split a Markdown table cell, even inside backticks."""
    return text.replace("|", "\\|")


def render(paths: list[Path]) -> str:
    lines = [BEGIN, "", "| File | Contents |", "|---|---|"]
    for path in paths:
        name = path.name
        lines.append(f"| [{name}]({name}) | {cell(summary(path))} |")
    lines += ["", END]
    return "\n".join(lines)


def generated_index() -> str:
    dated = sorted(
        (p for p in MEMORY_DIR.iterdir() if DATE_FILE.match(p.name)),
        key=lambda p: p.name,
    )
    return render(dated)


def main(argv: list[str]) -> int:
    check = "--check" in argv
    if not INDEX.exists():
        raise SystemExit(f"missing {INDEX.relative_to(ROOT)}")

    current = INDEX.read_text(encoding="utf-8")
    if BEGIN not in current or END not in current:
        raise SystemExit(
            f"{INDEX.relative_to(ROOT)} is missing the generated-index markers "
            f"({BEGIN} ... {END})"
        )

    before, rest = current.split(BEGIN, 1)
    _, after = rest.split(END, 1)
    block = generated_index()
    updated = (
        before.rstrip("\n")
        + "\n\n"
        + block
        + "\n\n"
        + after.lstrip("\n").rstrip("\n")
        + "\n"
    )

    if check:
        if current != updated:
            print(
                f"memory: {INDEX.relative_to(ROOT)} is out of date",
                file=sys.stderr,
            )
            print("run ./scripts/ci/memory-index.sh", file=sys.stderr)
            return 1
        count = sum(1 for line in block.splitlines() if line.startswith("| ["))
        print(f"memory: index matches {count} dated entries")
        return 0

    if current != updated:
        INDEX.write_text(updated, encoding="utf-8")
    count = sum(1 for line in block.splitlines() if line.startswith("| ["))
    print(f"memory: wrote {INDEX.relative_to(ROOT)} ({count} dated entries)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
