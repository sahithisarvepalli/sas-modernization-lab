"""Check SAS logs saved from SAS OnDemand under results/logs/.

CI has no SAS, so a program is run by hand in SAS OnDemand and its log is
committed under ``results/logs/`` at the same path as the program:
``study/examples/e17_stack_monthly_files.sas`` has its log at
``results/logs/study/examples/e17_stack_monthly_files.log``. That log is the
proof the program ran.

The check fails when a saved log:

- has an ``ERROR:`` or ``WARNING:`` line (numbered ones such as ``ERROR 22-322:``
  included) that its program does not declare with an ``EXPECT-LOG`` tag;
- is missing a line its program declares, or has a different number of them;
- is older than its program: the ``.sas`` changed in a later commit than the
  ``.log``, or has uncommitted changes while the ``.log`` does not;
- still contains a SAS OnDemand home path such as ``/home/u12345678``
  (``--fix`` replaces it with ``~``; the pre-commit hook does this for you);
- has no program at the matching path (the log path without ``results/logs/``).\n\nA ``.log`` saved beside its program instead of under ``results/logs/`` also fails.

Study examples (``study/examples/eNN_*.sas``) without a log are listed but do
not fail, unless ``--require-all`` is given.

Declare an expected line anywhere in the program, usually in its header:

    EXPECT-LOG: 1 WARNING adj_reason
    EXPECT-LOG: 2 WARNING [e27_validate_ds]

The text after the kind must appear on the first line of the log message.
"""

from __future__ import annotations

import argparse
import re
import subprocess
import sys
from dataclasses import dataclass, field
from pathlib import Path

REQUIRED_GLOB = "study/examples/e[0-9][0-9]_*.sas"
LOG_ROOT = Path("results/logs")
SKIP_DIRS = {".git", "data", ".venv", "node_modules"}

# A SAS message starts in column 1. Echoed source lines start with a line
# number, so `%put %str(E)RROR: ...;` in the code never matches; its output does.
MESSAGE = re.compile(r"^(ERROR|WARNING)(?: \d+-\d+)?:")
EXPECT_TAG = re.compile(r"EXPECT-LOG: *(\d+) +(ERROR|WARNING) +(\S.*)")
HOME_PATH = re.compile(r"/home/u\d+")


@dataclass
class Result:
    violations: list[str] = field(default_factory=list)
    missing_logs: list[str] = field(default_factory=list)
    checked: int = 0
    notes: list[str] = field(default_factory=list)


@dataclass
class Expected:
    count: int
    kind: str
    text: str


def _git(root: Path, *args: str) -> str | None:
    try:
        out = subprocess.run(["git", *args], cwd=root, capture_output=True, text=True, check=True)
    except (OSError, subprocess.CalledProcessError):
        return None
    return out.stdout.rstrip()  # keep leading spaces: git status --porcelain needs them


def _all_logs(root: Path) -> list[Path]:
    """Every .log in the repo that git would track (committed, staged or new), outside data/."""
    listed = _git(root, "ls-files", "--cached", "--others", "--exclude-standard", "--", "*.log")
    if listed is None:
        paths = [p.relative_to(root) for p in root.rglob("*.log")]
    else:
        paths = [Path(line) for line in listed.splitlines() if line]
    return sorted({p for p in paths if not SKIP_DIRS.intersection(p.parts) and (root / p).exists()})


def find_logs(root: Path) -> list[Path]:
    """Saved SAS logs: every tracked .log under results/logs/."""
    return [p for p in _all_logs(root) if p.is_relative_to(LOG_ROOT)]


def program_for(log: Path) -> Path:
    """The program a saved log belongs to: results/logs/a/b.log -> a/b.sas."""
    return log.relative_to(LOG_ROOT).with_suffix(".sas")


def log_for(program: Path) -> Path:
    """Where a program's saved log goes: a/b.sas -> results/logs/a/b.log."""
    return LOG_ROOT / program.with_suffix(".log")


def misplaced_logs(root: Path) -> list[Path]:
    """Logs saved beside a program instead of under results/logs/."""
    return [
        p
        for p in _all_logs(root)
        if not p.is_relative_to(LOG_ROOT) and (root / p.with_suffix(".sas")).exists()
    ]


def expected_lines(sas_text: str) -> list[Expected]:
    return [
        Expected(int(m.group(1)), m.group(2), m.group(3).removesuffix("*/").strip())
        for line in sas_text.splitlines()
        if (m := EXPECT_TAG.search(line))
    ]


def check_messages(log: Path, lines: list[str], expected: list[Expected]) -> list[str]:
    problems = []
    seen = [0] * len(expected)
    for n, line in enumerate(lines, start=1):
        if HOME_PATH.search(line):
            problems.append(f"{log}:{n}: SAS OnDemand home path; run with --fix")
        match = MESSAGE.match(line)
        if not match:
            continue
        hit = next(
            (i for i, e in enumerate(expected) if e.kind == match.group(1) and e.text in line),
            None,
        )
        if hit is None:
            problems.append(f"{log}:{n}: not declared with EXPECT-LOG: {line.strip()}")
        else:
            seen[hit] += 1
    for e, count in zip(expected, seen, strict=True):
        if count != e.count:
            problems.append(
                f"{log}: EXPECT-LOG says {e.count} {e.kind} line(s) with {e.text!r}, found {count}"
            )
    return problems


def is_stale(root: Path, sas: Path, log: Path) -> str | None:
    """Return why the log is older than its program, or None when it is not."""
    status = _git(root, "status", "--porcelain", "--untracked-files=all", "--", str(sas), str(log))
    if status is None:
        return None
    dirty = {line[3:] for line in status.splitlines()}
    if str(sas) in dirty and str(log) not in dirty:
        return f"{sas.name} has changes that are newer than {log.name}"
    if str(log) in dirty:
        return None  # just saved, not yet committed
    sas_commit = _git(root, "log", "-1", "--format=%H", "--", str(sas))
    log_commit = _git(root, "log", "-1", "--format=%H", "--", str(log))
    if not sas_commit or not log_commit:
        return None
    if _git(root, "merge-base", "--is-ancestor", sas_commit, log_commit) is None:
        return f"{sas.name} changed in a later commit than {log.name}"
    return None


def check(root: Path = Path(".")) -> Result:
    result = Result()
    if _git(root, "rev-parse", "--is-inside-work-tree") is None:
        result.notes.append("not a git checkout: stale-log check skipped")
    for stray in misplaced_logs(root):
        result.violations.append(f"{stray}: move it to {log_for(stray.with_suffix('.sas'))}")
    logs = find_logs(root)
    for log in logs:
        sas = program_for(log)
        if not (root / sas).exists():
            result.violations.append(f"{log}: no program at {sas}")
            continue
        result.checked += 1
        sas_text = (root / sas).read_text(encoding="utf-8")
        lines = (root / log).read_text(encoding="utf-8", errors="replace").splitlines()
        result.violations.extend(check_messages(log, lines, expected_lines(sas_text)))
        why = is_stale(root, sas, log)
        if why:
            result.violations.append(f"{log}: stale, {why}; rerun it and save the log again")
    have = {program_for(log) for log in logs}
    result.missing_logs = [
        str(p.relative_to(root))
        for p in sorted(root.glob(REQUIRED_GLOB))
        if p.relative_to(root) not in have
    ]
    return result


def _inside_repo_log(path: Path, root: Path) -> bool:
    """Only rewrite .log files inside the repo, whatever path is passed in."""
    full = path.resolve()
    base = root.resolve()
    return full.suffix == ".log" and full.is_file() and full.is_relative_to(base)


def fix(paths: list[Path], root: Path = Path(".")) -> int:
    """Replace SAS OnDemand home paths with ~ in *paths*; return how many files changed.

    Paths that are not .log files inside *root* are skipped with a message.
    """
    changed = 0
    for path in paths:
        if not _inside_repo_log(path, root):
            print(f"skipped {path}: not a .log file inside the repo", file=sys.stderr)
            continue
        text = path.read_text(encoding="utf-8", errors="replace")
        clean = HOME_PATH.sub("~", text)
        if clean != text:
            path.write_text(clean, encoding="utf-8")
            changed += 1
    return changed


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Check SAS logs saved under results/logs/.")
    ap.add_argument(
        "--fix", action="store_true", help="replace /home/uNNNN paths with ~, then check"
    )
    ap.add_argument(
        "--fix-only",
        action="store_true",
        help="only replace home paths; exit 1 if a log changed (the pre-commit hook)",
    )
    ap.add_argument(
        "--require-all", action="store_true", help="fail when a study example has no log"
    )
    args = ap.parse_args(argv)

    if args.fix or args.fix_only:
        # The logs to rewrite come from git, never from the command line.
        changed = fix(find_logs(Path(".")), Path("."))
        print(f"Replaced home paths in {changed} log(s).")
        if args.fix_only:
            return 1 if changed else 0

    result = check()
    for note in result.notes:
        print(f"note: {note}")
    if args.require_all and result.missing_logs:
        result.violations += [f"{p}: no saved log" for p in result.missing_logs]
    if result.violations:
        print("SAS log checks failed:", file=sys.stderr)
        for violation in result.violations:
            print(f"- {violation}", file=sys.stderr)
        return 1
    print(f"SAS log checks passed for {result.checked} saved log(s).")
    if result.missing_logs:
        print(f"{len(result.missing_logs)} study example(s) have no saved log yet.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
