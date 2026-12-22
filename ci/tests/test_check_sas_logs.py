"""Tests for ci/check_sas_logs.py: SAS logs saved under results/logs/."""

from __future__ import annotations

import hashlib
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


def _ran(root: Path, program: str, body: str, *shared: str, end: bool = True) -> str:
    """A log as save_logs.sas writes it for the files as they are now."""
    lines = [f"NOTE: [save_log] START {program} commit=unknown sas=9.04.01M9"]
    for name in (f"{program}.sas", *shared):
        sha256 = hashlib.sha256((root / name).read_bytes()).hexdigest()
        lines.append(f"NOTE: [save_log] SOURCE {name} sha256={sha256}")
    return "\n".join([*lines, body, f"NOTE: [save_log] END {program}\n" if end else ""])


def _save(root: Path, name: str, text: str, commit: bool = True) -> None:
    """Write a program into study/examples/, or a .log into results/logs/study/examples/."""
    folder = root / (LOGS if name.endswith(".log") else Path("study") / "examples")
    folder.mkdir(parents=True, exist_ok=True)
    if name.endswith(".log") and (root / f"study/examples/{name[:-4]}.sas").exists():
        text = _ran(root, f"study/examples/{name[:-4]}", text)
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


@pytest.mark.parametrize("program", ["tests/test_x", "src/pipeline/run_pipeline"])
def test_test_or_pipeline_without_a_log_fails(repo: Path, program: str) -> None:
    _write_all(repo, {f"{program}.sas": "run;\n"})
    assert logs.check(repo).violations == [f"results/logs/{program}.log: missing; run make sas-run"]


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
    assert any("e01_demo.log:6: not declared with EXPECT-LOG" in v for v in violations)


def test_declared_warning_passes(repo: Path) -> None:
    _save(repo, "e17_append.log", APPEND_WARNING)
    assert logs.check(repo).violations == []


def test_declared_warning_that_disappears_fails(repo: Path) -> None:
    _save(repo, "e17_append.log", "NOTE: Appending WORK.A to WORK.B.\n")
    violations = logs.check(repo).violations
    assert any("EXPECT-LOG says 1 WARNING" in v and "found 0" in v for v in violations)


@pytest.mark.parametrize("commit", [True, False])
def test_log_is_stale_after_its_program_changes(repo: Path, commit: bool) -> None:
    _save(repo, "e01_demo.log", CLEAN_LOG)
    _save(repo, "e01_demo.sas", "data y; run;\n", commit=commit)
    violations = logs.check(repo).violations
    assert any("stale, study/examples/e01_demo.sas changed since" in v for v in violations)


def test_log_from_a_clone_with_windows_line_endings_passes(repo: Path) -> None:
    program = repo / "study/examples/e01_demo.sas"
    program.write_bytes(b"data x; run;\r\n")
    _save(repo, "e01_demo.log", CLEAN_LOG, commit=False)
    program.write_bytes(b"data x; run;\n")
    assert logs.check(repo).violations == []


def test_log_without_run_info_fails(repo: Path) -> None:
    path = repo / LOGS / "e01_demo.log"
    path.parent.mkdir(parents=True)
    path.write_text(CLEAN_LOG, encoding="utf-8")
    assert any("no SOURCE lines" in v for v in logs.check(repo).violations)


def _write_all(root: Path, files: dict[str, str]) -> None:
    for name, text in files.items():
        (root / name).parent.mkdir(parents=True, exist_ok=True)
        (root / name).write_text(text, encoding="utf-8")


def test_pipeline_log_covers_its_macros_and_input_data(repo: Path) -> None:
    shared = ["src/macros/validation.sas", "data/raw/a.csv"]
    _write_all(repo, {name: "x\n" for name in [*shared, "src/pipeline/run_pipeline.sas"]})
    program = "src/pipeline/run_pipeline"
    text = _ran(repo, program, "NOTE: ok", *shared)
    _write_all(repo, {f"results/logs/{program}.log": text})
    assert logs.check(repo).violations == []
    for name in shared:
        _write_all(repo, {name: "changed\n"})
        assert any(f"stale, {name} changed" in v for v in logs.check(repo).violations)
        _write_all(repo, {name: "x\n"})
    _write_all(repo, {"src/macros/new.sas": "x\n"})
    assert any("new.sas was not there" in v for v in logs.check(repo).violations)


def test_cut_off_log_fails_unless_the_program_cancels_itself(repo: Path) -> None:
    program = "study/examples/e01_demo"
    cancel = "ERROR: Execution canceled by an %ABORT CANCEL statement."
    log = f"results/logs/{program}.log"
    _write_all(repo, {log: _ran(repo, program, "NOTE: ok", end=False)})
    assert any("cut off" in v for v in logs.check(repo).violations)
    _write_all(repo, {f"{program}.sas": "/* EXPECT-LOG: 1 ERROR ABORT CANCEL */\n"})
    _write_all(repo, {log: _ran(repo, program, cancel, end=False)})
    assert logs.check(repo).violations == []


def test_suspicious_note_is_listed_unless_declared(repo: Path) -> None:
    note = "NOTE: Missing values were generated as a result of performing an operation."
    _save(repo, "e01_demo.log", note)
    result = logs.check(repo)
    assert result.violations == []
    assert len(result.notes) == 1
    _save(repo, "e01_demo.sas", "/* EXPECT-LOG: 1 NOTE Missing values were generated */\n")
    _save(repo, "e01_demo.log", note)
    result = logs.check(repo)
    assert (result.violations, result.notes) == ([], [])


def test_text_on_a_wrapped_line_is_part_of_the_message(repo: Path) -> None:
    _save(repo, "e17_append.log", "WARNING: Variable\n         adj_reason was not found.")
    assert logs.check(repo).violations == []


def test_login_in_a_log_fails_without_being_shown(repo: Path) -> None:
    _save(repo, "e01_demo.log", "oda user me " + "password s3cret")
    violations = logs.check(repo).violations
    assert any("looks like a SAS OnDemand login" in v for v in violations)
    assert "s3cret" not in "".join(violations)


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
    text = _ran(repo, "tests/test_x", "ERROR: [validate_ds] bad mode")
    (log_dir / "test_x.log").write_text(text, encoding="utf-8")
    result = logs.check(repo)
    assert result.violations == []
    assert result.checked == 1


def test_user_id_fails_until_fixed(repo: Path) -> None:
    _save(
        repo,
        "e01_demo.log",
        CLEAN_LOG + "NOTE: Log at /home/u63123456/logs.\nOwner Name=u63123456\n",
    )
    assert any("user ID" in v for v in logs.check(repo).violations)
    log = repo / LOGS / "e01_demo.log"
    assert logs.fix([log], repo) == 1
    assert "~/logs" in log.read_text(encoding="utf-8")
    assert "Owner Name=sas-user" in log.read_text(encoding="utf-8")
    assert not any("user ID" in v for v in logs.check(repo).violations)


def test_fix_only_touches_logs_inside_the_repo(repo: Path) -> None:
    outside = repo.parent / f"{repo.name}-outside.log"
    outside.write_text("/home/u1/x\n", encoding="utf-8")
    program = repo / "study" / "examples" / "e01_demo.sas"
    program.write_text("/* /home/u1/x */\n", encoding="utf-8")
    assert logs.fix([outside, program, repo / ".." / outside.name], repo) == 0
    assert "/home/u1" in outside.read_text(encoding="utf-8")
    assert "/home/u1" in program.read_text(encoding="utf-8")
    outside.unlink()
