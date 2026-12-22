"""Tests for ci/check_repo_guardrails.py."""

from __future__ import annotations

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
