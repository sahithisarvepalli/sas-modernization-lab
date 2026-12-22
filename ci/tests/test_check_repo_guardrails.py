"""Tests for ci/check_repo_guardrails.py. The logins are made up."""

from __future__ import annotations

import subprocess
from pathlib import Path

import check_repo_guardrails as guardrails
import pytest


def test_missing_required_path_fails_and_is_named(
    monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    monkeypatch.setattr(guardrails, "REQUIRED_PATHS", [Path("README.md"), Path("gone/x.sas")])
    assert guardrails.main() == 1
    err = capsys.readouterr().err
    assert "gone/x.sas" in err
    assert "README.md" not in err


def test_committed_logins_are_found_and_not_shown(tmp_path: Path) -> None:
    (tmp_path / "notes.md").write_text("oda user me@example.com " + "password s3cret\n")
    (tmp_path / ".authinfo").write_text("x\n")
    (tmp_path / "keys.md").write_text("gh" + "p_" + "a" * 36 + " AK" + "IA" + "A" * 16)
    (tmp_path / "ok.md").write_text("Run make sas-login.\n")
    subprocess.run(["git", "init", "-q"], cwd=tmp_path, check=True)
    subprocess.run(["git", "add", "-A"], cwd=tmp_path, check=True)
    assert guardrails.committed_logins(tmp_path) == [
        ".authinfo: a login file must not be committed",
        "keys.md: looks like a GitHub token",
        "keys.md: looks like a AWS key",
        "notes.md: looks like a SAS OnDemand login",
    ]
