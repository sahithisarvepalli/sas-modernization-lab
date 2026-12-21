"""Tests for ci/check_sas_logs.py: SAS logs saved under results/logs/."""

from __future__ import annotations

import importlib.util
import subprocess
import sys
from pathlib import Path

import pytest

_SPEC = importlib.util.spec_from_file_location(
    "check_sas_logs", Path(__file__).resolve().parents[1] / "check_sas_logs.py"
)
assert _SPEC is not None
assert _SPEC.loader is not None
logs = importlib.util.module_from_spec(_SPEC)
sys.modules["check_sas_logs"] = logs  # dataclasses look the module up by name
_SPEC.loader.exec_module(logs)

CLEAN_LOG = """\
1          options nomprint;
2          %put %str(E)RROR: [EX_ASSERT_ROWS] only printed when a check fails;
NOTE: [EX_ASSERT_ROWS] PASS e01 raw: 10 row(s).
"""
APPEND_WARNING = (
    "WARNING: Variable adj_reason was not found on BASE file. "
    "The variable will not be added to the BASE file.\n"
)


def _git(root: Path, *args: str) -> None:
    subprocess.run(["git", *args], cwd=root, check=True, capture_output=True)


@pytest.fixture
def repo(tmp_path: Path) -> Path:
    """A git repo with two study examples, e17 declaring one expected warning."""
    ex = tmp_path / "study" / "examples"
    ex.mkdir(parents=True)
    (ex / "e01_demo.sas").write_text("data x; run;\n", encoding="utf-8")
    (ex / "e17_append.sas").write_text(
        "/* EXPECT-LOG: 1 WARNING adj_reason */\nproc append; run;\n", encoding="utf-8"
    )
    _git(tmp_path, "init", "-q")
    _git(tmp_path, "config", "user.email", "t@example.com")
    _git(tmp_path, "config", "user.name", "t")
    _git(tmp_path, "add", ".")
    _git(tmp_path, "commit", "-qm", "programs")
    return tmp_path


LOGS = Path("results") / "logs" / "study" / "examples"


def _save(root: Path, name: str, text: str, commit: bool = True) -> None:
    """Write a program into study/examples/, or a .log into results/logs/study/examples/."""
    folder = root / (LOGS if name.endswith(".log") else Path("study") / "examples")
    folder.mkdir(parents=True, exist_ok=True)
    (folder / name).write_text(text, encoding="utf-8")
    if commit:
        _git(root, "add", ".")
        _git(root, "commit", "-qm", f"save {name}")


def test_clean_log_passes_and_echoed_source_is_ignored(repo: Path) -> None:
    _save(repo, "e01_demo.log", CLEAN_LOG)
    result = logs.check(repo)
    assert result.violations == []
    assert result.checked == 1
    assert result.missing_logs == ["study/examples/e17_append.sas"]


def test_just_saved_log_is_checked_before_commit(repo: Path) -> None:
    _save(repo, "e01_demo.log", CLEAN_LOG + "ERROR: boom\n", commit=False)
    assert any("not declared" in v for v in logs.check(repo).violations)


@pytest.mark.parametrize(
    "line",
    [
        "ERROR: [EX_ASSERT_ROWS] FAIL e01 raw: 9 row(s), expected 10.",
        "ERROR 22-322: Syntax error, expecting one of the following: ;, (.",
        "WARNING: Variable x is uninitialized.",
    ],
)
def test_undeclared_error_or_warning_fails(repo: Path, line: str) -> None:
    _save(repo, "e01_demo.log", CLEAN_LOG + line + "\n")
    violations = logs.check(repo).violations
    assert any("e01_demo.log:4: not declared with EXPECT-LOG" in v for v in violations)


def test_declared_warning_passes(repo: Path) -> None:
    _save(repo, "e17_append.log", APPEND_WARNING)
    assert logs.check(repo).violations == []


def test_declared_warning_that_disappears_fails(repo: Path) -> None:
    _save(repo, "e17_append.log", "NOTE: Appending WORK.A to WORK.B.\n")
    violations = logs.check(repo).violations
    assert any("EXPECT-LOG says 1 WARNING" in v and "found 0" in v for v in violations)


def test_log_is_stale_after_program_changes_in_a_later_commit(repo: Path) -> None:
    _save(repo, "e01_demo.log", CLEAN_LOG)
    _save(repo, "e01_demo.sas", "data y; run;\n")
    assert any("later commit" in v for v in logs.check(repo).violations)


def test_log_is_stale_while_program_has_uncommitted_changes(repo: Path) -> None:
    _save(repo, "e01_demo.log", CLEAN_LOG)
    _save(repo, "e01_demo.sas", "data y; run;\n", commit=False)
    assert any("newer than e01_demo.log" in v for v in logs.check(repo).violations)


def test_program_and_log_in_the_same_commit_is_fresh(repo: Path) -> None:
    (repo / "study" / "examples" / "e01_demo.sas").write_text("data y; run;\n", encoding="utf-8")
    _save(repo, "e01_demo.log", CLEAN_LOG)
    assert logs.check(repo).violations == []


def test_log_without_program_fails(repo: Path) -> None:
    _save(repo, "e99_gone.log", CLEAN_LOG)
    assert any(
        "no program at study/examples/e99_gone.sas" in v for v in logs.check(repo).violations
    )


def test_log_beside_its_program_fails(repo: Path) -> None:
    (repo / "study" / "examples" / "e01_demo.log").write_text(CLEAN_LOG, encoding="utf-8")
    violations = logs.check(repo).violations
    assert any("move it to results/logs/study/examples/e01_demo.log" in v for v in violations)


def test_logs_work_in_any_folder(repo: Path) -> None:
    (repo / "tests").mkdir()
    (repo / "tests" / "test_x.sas").write_text(
        "/* EXPECT-LOG: 1 ERROR bad mode */\n", encoding="utf-8"
    )
    log_dir = repo / "results" / "logs" / "tests"
    log_dir.mkdir(parents=True)
    (log_dir / "test_x.log").write_text("ERROR: [validate_ds] bad mode\n", encoding="utf-8")
    result = logs.check(repo)
    assert result.violations == []
    assert result.checked == 1


def test_home_path_fails_until_fixed(repo: Path) -> None:
    _save(repo, "e01_demo.log", CLEAN_LOG + "NOTE: Log at /home/u63123456/logs.\n")
    assert any("home path" in v for v in logs.check(repo).violations)
    log = repo / LOGS / "e01_demo.log"
    assert logs.fix([log], repo) == 1
    assert "~/logs" in log.read_text(encoding="utf-8")
    assert not any("home path" in v for v in logs.check(repo).violations)


def test_fix_only_touches_logs_inside_the_repo(repo: Path) -> None:
    outside = repo.parent / f"{repo.name}-outside.log"
    outside.write_text("/home/u1/x\n", encoding="utf-8")
    program = repo / "study" / "examples" / "e01_demo.sas"
    program.write_text("/* /home/u1/x */\n", encoding="utf-8")
    assert logs.fix([outside, program, repo / ".." / outside.name], repo) == 0
    assert "/home/u1" in outside.read_text(encoding="utf-8")
    assert "/home/u1" in program.read_text(encoding="utf-8")
    outside.unlink()


def test_expect_tag_in_a_one_line_comment(repo: Path) -> None:
    tags = logs.expected_lines("/* EXPECT-LOG: 2 WARNING [e27_validate_ds] */\n")
    assert [(t.count, t.kind, t.text) for t in tags] == [(2, "WARNING", "[e27_validate_ds]")]


def test_repo_passes() -> None:
    """The real repository passes as committed."""
    root = Path(__file__).resolve().parents[2]
    assert logs.check(root).violations == []
