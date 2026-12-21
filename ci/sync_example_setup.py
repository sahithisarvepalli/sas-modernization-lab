"""Copy the SETUP block from study/examples/_setup.sas into every example.

Each example carries its own copy so it runs as a single file in SAS
OnDemand. Run with --check to report drift without writing.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

EXAMPLES_DIR = Path("study/examples")
SETUP_FILE = EXAMPLES_DIR / "_setup.sas"
BLOCK_PATTERN = re.compile(
    r"^/\* ---- SETUP BEGIN\b.*?^/\* ---- SETUP END ---- \*/$", re.DOTALL | re.MULTILINE
)


def master_block() -> str:
    match = BLOCK_PATTERN.search(SETUP_FILE.read_text(encoding="utf-8"))
    if not match:
        raise SystemExit(f"{SETUP_FILE}: SETUP BEGIN/END block not found")
    return match.group(0)


def example_files() -> list[Path]:
    return sorted(EXAMPLES_DIR.glob("e[0-9][0-9]_*.sas"))


def drifted_files() -> list[str]:
    """Return a problem line for each example whose block is missing or stale."""
    block = master_block()
    problems = []
    for path in example_files():
        matches = BLOCK_PATTERN.findall(path.read_text(encoding="utf-8"))
        if len(matches) != 1:
            problems.append(f"{path}: expected one SETUP block, found {len(matches)}")
        elif matches[0] != block:
            problems.append(f"{path}: SETUP block differs from {SETUP_FILE}")
    return problems


def main() -> int:
    if "--check" in sys.argv[1:]:
        problems = drifted_files()
        for problem in problems:
            print(problem, file=sys.stderr)
        return 1 if problems else 0

    block = master_block()
    for path in example_files():
        text = path.read_text(encoding="utf-8")
        new_text, count = BLOCK_PATTERN.subn(lambda _m: block, text)
        if count != 1:
            print(f"{path}: expected one SETUP block, found {count}", file=sys.stderr)
            return 1
        if new_text != text:
            path.write_text(new_text, encoding="utf-8")
            print(f"updated {path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
