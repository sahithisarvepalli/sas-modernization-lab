"""Static checks for SAS source files."""

from __future__ import annotations

import re
import sys
from pathlib import Path

from sync_example_setup import drifted_files

REQUIRED_HEADERS = ("Purpose:", "Inputs:", "Outputs:", "Usage:")
ABSOLUTE_LIBNAME_PATTERN = re.compile(
    r"^\s*libname\s+\w+\s+['\"](/|[A-Za-z]:\\)", re.IGNORECASE | re.MULTILINE
)
# Hardcoded roots: an absolute path in a %LET value or a quoted %INCLUDE path,
# plus the dev container path anywhere. These run on every .sas file.
HARDCODED_PATH_PATTERNS = {
    "absolute path in %let": re.compile(
        r"^\s*%let\s+\w+\s*=\s*(/|[A-Za-z]:\\)", re.IGNORECASE | re.MULTILINE
    ),
    "absolute path in %include": re.compile(r"%include\s+['\"](/|[A-Za-z]:\\)", re.IGNORECASE),
    "dev container path": re.compile(r"/workspaces/"),
}
RISKY_EXECUTION_PATTERNS = {
    "x command": re.compile(r"^\s*x\s+['\"]", re.IGNORECASE | re.MULTILINE),
    "systask": re.compile(r"\bsystask\b", re.IGNORECASE),
    "filename pipe": re.compile(r"^\s*filename\s+\w+\s+pipe\b", re.IGNORECASE | re.MULTILINE),
}


def hardcoded_path_violations(paths: list[Path]) -> list[str]:
    """Return one message per line with a hardcoded root in *paths* (any .sas file)."""
    violations = []
    for path in paths:
        text = path.read_text(encoding="utf-8")
        hits: dict[int, list[str]] = {}
        for label, pattern in HARDCODED_PATH_PATTERNS.items():
            for match in pattern.finditer(text):
                hits.setdefault(_line(text, match.start()), []).append(label)
        for line, labels in sorted(hits.items()):
            violations.append(
                f"{path}:{line}: hardcoded path ({', '.join(labels)}); use %sysget(PROJECT_ROOT)"
            )
    return violations


BLOCK_COMMENT = re.compile(r"/\*.*?\*/", re.DOTALL)
MACRO_BODY = re.compile(r"%macro\b.*?%mend\b", re.IGNORECASE | re.DOTALL)
BRANCH_WITHOUT_DO = re.compile(r"%(?:then|else)\s+(?!%do\b|%if\b)", re.IGNORECASE)


def _blank(pattern: re.Pattern[str], text: str) -> str:
    """Remove what *pattern* matches but keep the line numbers."""
    return pattern.sub(lambda m: "\n" * m.group().count("\n"), text)


def _line(text: str, at: int) -> int:
    return text.count("\n", 0, at) + 1


def _is_closed(text: str, start: int) -> bool:
    """Whether the bracket at *start* is closed, ignoring brackets in quotes."""
    depth, quote = 0, ""
    for char in text[start:]:
        if quote:
            quote = "" if char == quote else quote
        elif char in "\"'":
            quote = char
        elif char in "()":
            depth += 1 if char == "(" else -1
            if depth == 0:
                return True
    return False


def endless_code_violations(paths: list[Path]) -> list[str]:
    """Find code that leaves SAS waiting for more, which makes a run through SASPy hang."""
    violations = []
    for path in paths:
        text = _blank(BLOCK_COMMENT, path.read_text(encoding="utf-8"))
        violations += [
            f"{path}:{_line(text, call.start())}: {call.group()} is never closed"
            for call in re.finditer(r"%\w+\(", text)
            if not _is_closed(text, call.end() - 1)
        ]
        code = _blank(MACRO_BODY, text)
        violations += [
            f"{path}:{_line(code, m.start())}: %IF outside a macro needs %DO; ... %END;"
            for m in BRANCH_WITHOUT_DO.finditer(code)
        ]
    return violations


# A statement that starts with * is a comment up to the next semicolon, but the macro
# processor still resolves % and & inside it, and a stray one swallows the next statement.
STAR_COMMENT = re.compile(r"(?:\A|;)\s*(\*[^;]*)")
MACRO_TRIGGER = re.compile(r"[%&][A-Za-z_]\w*")


def hidden_macro_violations(paths: list[Path]) -> list[str]:
    """Find * comment statements that hold a macro call or reference."""
    violations = []
    for path in paths:
        text = _blank(BLOCK_COMMENT, path.read_text(encoding="utf-8"))
        for match in STAR_COMMENT.finditer(text):
            trigger = MACRO_TRIGGER.search(match.group(1))
            if trigger:
                at = match.start(1) + trigger.start()
                violations.append(
                    f"{path}:{_line(text, at)}: {trigger.group()} inside a * comment still runs; "
                    "use /* */ or %* for comments"
                )
    return violations


def all_sas_files(root: Path = Path(".")) -> list[Path]:
    """Every .sas file in the repo, outside .git."""
    return sorted(p for p in root.rglob("*.sas") if ".git" not in p.parts)


def main() -> int:
    # Macros, modules, SAS tests, SAS OnDemand runners and study examples need
    # the Purpose/Inputs/Outputs/Usage header. The pipeline programs in
    # src/pipeline/ use their own PROGRAM/PURPOSE block and are excluded here.
    sas_dirs = [
        Path("src/macros"),
        Path("src/modules"),
        Path("tests"),
        Path("ondemand"),
        Path("study/examples"),
    ]
    sas_files = sorted(f for d in sas_dirs if d.exists() for f in d.rglob("*.sas"))
    violations: list[str] = []

    for path in sas_files:
        text = path.read_text(encoding="utf-8")
        missing_headers = [header for header in REQUIRED_HEADERS if header not in text]
        if missing_headers:
            violations.append(f"{path}: missing headers {', '.join(missing_headers)}")

        if ABSOLUTE_LIBNAME_PATTERN.search(text):
            violations.append(f"{path}: hardcoded absolute libname path found")

        for label, pattern in RISKY_EXECUTION_PATTERNS.items():
            if pattern.search(text):
                violations.append(f"{path}: risky shell execution pattern found ({label})")

    # Paths: every .sas file, including the pipeline programs in src/pipeline (Build 1).
    violations.extend(hardcoded_path_violations(all_sas_files()))
    violations.extend(endless_code_violations(all_sas_files()))
    violations.extend(hidden_macro_violations(all_sas_files()))

    # Each example carries its own copy of the shared SETUP block so it runs
    # as a single file; fail if any copy has drifted from _setup.sas.
    violations.extend(drifted_files())

    if violations:
        print("SAS static checks failed:", file=sys.stderr)
        for violation in violations:
            print(f"- {violation}", file=sys.stderr)
        return 1

    print(f"SAS static checks passed for {len(sas_files)} file(s).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
