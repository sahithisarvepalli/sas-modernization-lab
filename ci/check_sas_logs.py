"""Check SAS logs saved from SAS OnDemand under results/logs/.

CI has no SAS, so a program is run in SAS OnDemand (``make sas-run``) and its log is
committed under ``results/logs/`` at the same path as the program:
``study/examples/e17_stack_monthly_files.sas`` has its log at
``results/logs/study/examples/e17_stack_monthly_files.log``. That log is the
proof the program ran.

The check fails when a saved log:

- has an ``ERROR:`` or ``WARNING:`` line (numbered ones such as ``ERROR 22-322:``
  included) that its program does not declare with an ``EXPECT-LOG`` tag;
- is missing a line its program declares, or has a different number of them;
- was made from other code: ``save_logs.sas`` prints the SHA-256 of the program and of the
  files it uses, and each one must match the file in the repo now, line endings aside;
- stops before its ``END`` line, unless the program declares the ``%ABORT CANCEL`` that
  stopped it;
- still contains a SAS OnDemand user ID, such as in ``/home/u12345678`` (``--fix`` replaces
  it; the pre-commit hook does this for you);
- contains something that looks like a login;
- has no program at the matching path (the log path without ``results/logs/``).

A ``.log`` saved beside its program instead of under ``results/logs/`` also fails.

A ``NOTE:`` that often means a bug (``REVIEW_NOTES``) is printed for a person to read and does
not fail the check, unless the program declares it.

The pipeline and every SAS test must have a log, so a pull request cannot merge without one.
Study examples without a log are listed but do not fail, unless ``--require-all`` is given;
``make validate`` and CI give it.

Declare an expected line anywhere in the program, usually in its header:

    EXPECT-LOG: 1 WARNING adj_reason
    EXPECT-LOG: 2 WARNING [e27_validate_ds]
    EXPECT-LOG: 1 NOTE Missing values were generated

The text after the kind must appear in the log message.
"""

from __future__ import annotations

import argparse
import hashlib
import re
import subprocess
import sys
from dataclasses import dataclass, field
from pathlib import Path

from check_repo_guardrails import find_secrets

PIPELINE = Path("src/pipeline/run_pipeline.sas")
# Programs that should have a saved log, in the order run_on_sas.py runs them.
EXPECTED_GLOBS = ("tests/test_*.sas", "study/examples/e[0-9][0-9]_*.sas", str(PIPELINE))
LOG_ROOT = Path("results/logs")
SKIP_DIRS = {".git", "data", ".venv", "node_modules"}

# A SAS message starts in column 1. Echoed source lines start with a line
# number, so `%put %str(E)RROR: ...;` in the code never matches; its output does.
MESSAGE = re.compile(r"^(ERROR|WARNING|NOTE)(?: \d+-\d+)?:")
EXPECT_TAG = re.compile(r"EXPECT-LOG: *(\d+) +(ERROR|WARNING|NOTE) +(\S.*)")
# docs/SAS_ONDEMAND.md explains these. Examples cause some of them on purpose.
REVIEW_NOTES = re.compile(
    r"is uninitialized"
    r"|repeats of BY values"
    r"|values have been converted"
    r"|Missing values were generated"
    r"|Invalid (?:numeric )?data"
    r"|Invalid argument"
    r"|Division by zero"
    r"|Mathematical operations could not"
    r"|LOST CARD"
    r"|went to a new line"
    r"|lines were truncated"
    r"|W\.D format was too small"
    r"|Cartesian product"
    r"|stopped processing this step",
    re.IGNORECASE,
)
SOURCE_LINE = re.compile(r"^NOTE: \[save_log\] SOURCE (\S+) sha256=([0-9a-f]{64})\b")
# SAS writes the user ID in home paths and in "Owner Name=" file notes.
USER_IDS = ((re.compile(r"/home/u\d+"), "~"), (re.compile(r"\bu\d{6,}\b"), "sas-user"))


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


def messages(lines: list[str]) -> list[tuple[int, str, str]]:
    """Each ERROR, WARNING and NOTE as (line number, kind, text), wrapped lines joined."""
    found: list[tuple[int, str, str]] = []
    in_message = False
    for n, line in enumerate(lines, start=1):
        match = MESSAGE.match(line)
        if match:
            found.append((n, match.group(1), line.strip()))
        elif in_message and line.startswith("      ") and line.strip():
            start, kind, text = found[-1]
            found[-1] = (start, kind, f"{text} {line.strip()}")
            continue
        in_message = match is not None
    return found


def check_messages(
    log: Path, lines: list[str], expected: list[Expected]
) -> tuple[list[str], list[str]]:
    """Return (problems, notes a person should read)."""
    problems = []
    review = []
    seen = [0] * len(expected)
    for n, line in enumerate(lines, start=1):
        if any(pattern.search(line) for pattern, _ in USER_IDS):
            problems.append(f"{log}:{n}: SAS OnDemand user ID; run with --fix")
        # Name the kind of secret only: CI output is public.
        problems.extend(f"{log}:{n}: looks like a {label}" for label in find_secrets(line))
    for n, kind, text in messages(lines):
        hit = next((i for i, e in enumerate(expected) if e.kind == kind and e.text in text), None)
        if hit is not None:
            seen[hit] += 1
        elif kind != "NOTE":
            problems.append(f"{log}:{n}: not declared with EXPECT-LOG: {text}")
        elif REVIEW_NOTES.search(text):
            review.append(f"{log}:{n}: {text}")
    for e, count in zip(expected, seen, strict=True):
        if count != e.count:
            problems.append(
                f"{log}: EXPECT-LOG says {e.count} {e.kind} line(s) with {e.text!r}, found {count}"
            )
    return problems, review


def expected_programs(root: Path) -> list[Path]:
    """Programs that should have a saved log: SAS tests, study examples, then the pipeline."""
    return [p.relative_to(root) for glob in EXPECTED_GLOBS for p in sorted(root.glob(glob))]


def sources_for(root: Path, program: Path) -> list[Path]:
    """*program* plus the files it uses, as save_logs.sas lists them. Examples stand alone."""
    patterns = []
    if program.parts[0] != "study":
        patterns.append("src/macros/*.sas")
    if program.is_relative_to("src/pipeline"):
        patterns += ["src/pipeline/*.sas", "data/raw/*.csv"]
    shared = {p.relative_to(root) for pattern in patterns for p in root.glob(pattern)}
    return sorted(shared | {program})


def _hashes(path: Path) -> set[str]:
    """SHA-256 with LF and with CRLF line endings: an older Windows clone uploads CRLF."""
    lf = path.read_bytes().replace(b"\r\n", b"\n")
    return {hashlib.sha256(text).hexdigest() for text in (lf, lf.replace(b"\n", b"\r\n"))}


def check_run(
    root: Path, log: Path, program: Path, lines: list[str], expected: list[Expected]
) -> list[str]:
    """Check that the log is complete and was made from the code in the repo now."""
    ran = {m.group(1): m.group(2) for line in lines if (m := SOURCE_LINE.match(line))}
    if not ran:
        return [f"{log}: no SOURCE lines; run it with make sas-run or save_logs.sas"]
    problems = []
    for source in sources_for(root, program):
        name = source.as_posix()
        if ran.get(name) not in _hashes(root / source):
            why = "changed since" if name in ran else "was not there for"
            problems.append(f"{log}: stale, {name} {why} this run; run make sas-run")
    problems += [
        f"{log}: ran with {name}, which is not in the repo"
        for name in sorted(ran)
        if not (root / name).exists()
    ]
    stops_itself = any(e.kind == "ERROR" and "ABORT CANCEL" in e.text for e in expected)
    ended = f"NOTE: [save_log] END {program.with_suffix('').as_posix()}" in lines
    if not ended and not stops_itself:
        problems.append(f"{log}: no END line, so the run was cut off")
    return problems


def check_log(root: Path, log: Path) -> tuple[list[str], list[str]]:
    """Return (problems, notes a person should read) for one saved log."""
    program = program_for(log)
    if not (root / program).exists():
        return [f"{log}: no program at {program}"], []
    expected = expected_lines((root / program).read_text(encoding="utf-8"))
    text = (root / log).read_text(encoding="utf-8", errors="replace")
    lines = [line.rstrip() for line in text.splitlines()]
    problems, review = check_messages(log, lines, expected)
    return problems + check_run(root, log, program, lines, expected), review


def check(root: Path = Path(".")) -> Result:
    result = Result()
    for stray in misplaced_logs(root):
        result.violations.append(f"{stray}: move it to {log_for(stray.with_suffix('.sas'))}")
    logs = find_logs(root)
    for log in logs:
        problems, review = check_log(root, log)
        result.violations += problems
        result.notes += review
        result.checked += (root / program_for(log)).exists()
    for program in expected_programs(root):
        if log_for(program) in logs:
            continue
        if program.is_relative_to("study"):
            result.missing_logs.append(str(program))
        else:
            result.violations.append(f"{log_for(program)}: missing; run make sas-run")
    return result


def _inside_repo_log(path: Path, root: Path) -> bool:
    """Only rewrite .log files inside the repo, whatever path is passed in."""
    full = path.resolve()
    base = root.resolve()
    return full.suffix == ".log" and full.is_file() and full.is_relative_to(base)


def fix(paths: list[Path], root: Path = Path(".")) -> int:
    """Replace SAS OnDemand user IDs in *paths*; return how many files changed.

    Paths that are not .log files inside *root* are skipped with a message.
    """
    changed = 0
    for path in paths:
        if not _inside_repo_log(path, root):
            print(f"skipped {path}: not a .log file inside the repo", file=sys.stderr)
            continue
        text = path.read_text(encoding="utf-8", errors="replace")
        clean = text
        for pattern, replacement in USER_IDS:
            clean = pattern.sub(replacement, clean)
        if clean != text:
            path.write_text(clean, encoding="utf-8")
            changed += 1
    return changed


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Check SAS logs saved under results/logs/.")
    ap.add_argument("--fix", action="store_true", help="replace SAS OnDemand user IDs, then check")
    ap.add_argument(
        "--fix-only",
        action="store_true",
        help="only replace user IDs; exit 1 if a log changed (the pre-commit hook)",
    )
    ap.add_argument(
        "--require-all", action="store_true", help="also fail when a study example has no log"
    )
    args = ap.parse_args(argv)

    if args.fix or args.fix_only:
        # The logs to rewrite come from git, never from the command line.
        changed = fix(find_logs(Path(".")), Path("."))
        print(f"Replaced user IDs in {changed} log(s).")
        if args.fix_only:
            return 1 if changed else 0

    result = check()
    for note in result.notes:
        print(f"review: {note}")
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
