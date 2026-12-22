"""Tests for the login check in ci/check_repo_guardrails.py. The logins are made up."""

from __future__ import annotations

import subprocess
from pathlib import Path

import check_repo_guardrails as guardrails


def test_committed_logins_are_found_and_not_shown(tmp_path: Path) -> None:
    (tmp_path / "notes.md").write_text("oda user me@example.com " + "password s3cret\n")
    (tmp_path / ".authinfo").write_text("x\n")
    (tmp_path / "ok.md").write_text("Run make sas-login.\n")
    subprocess.run(["git", "init", "-q"], cwd=tmp_path, check=True)
    subprocess.run(["git", "add", "-A"], cwd=tmp_path, check=True)
    assert guardrails.committed_logins(tmp_path) == [
        ".authinfo: a login file must not be committed",
        "notes.md: looks like a SAS OnDemand login",
    ]
