"""Tests for sas_login.py. The logins are made up."""

from __future__ import annotations

import os
import subprocess
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import run_on_sas  # noqa: E402
import sas_login  # noqa: E402


@pytest.fixture
def home(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> Path:
    """An empty home folder and a clone, typing allowed, and no real connection."""
    clone = tmp_path / "clone"
    clone.mkdir()
    subprocess.run(["git", "init", "-q"], cwd=clone, check=True)
    monkeypatch.chdir(clone)
    for name in ("ODA_REGION", "ODA_USER", "ODA_PASSWORD"):
        monkeypatch.setenv(name, "")
    monkeypatch.setattr(run_on_sas, "ROOT", clone)
    monkeypatch.setattr(run_on_sas, "check_connection", lambda: None)
    monkeypatch.setattr(sas_login.Path, "home", lambda: tmp_path)
    monkeypatch.setattr(sys.stdin, "isatty", lambda: True, raising=False)
    return tmp_path


def answer(monkeypatch: pytest.MonkeyPatch, typed: list[str], passwords: list[str]) -> None:
    answers, secrets = iter(typed), iter(passwords)
    monkeypatch.setattr("builtins.input", lambda prompt: next(answers))
    monkeypatch.setattr(sas_login.getpass, "getpass", lambda prompt: next(secrets))


def test_login_is_saved_privately_and_not_shown(
    home: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    answer(monkeypatch, ["", "me@example.com", "mars", "euw1"], ["two words", "s3cret"])
    assert sas_login.main([]) == 0
    path = home / run_on_sas.AUTHINFO
    assert path.read_text().split() == ["oda", "user", "me@example.com", "password", "s3cret"]
    if os.name != "nt":
        assert path.stat().st_mode & 0o777 == 0o600
    assert "s3cret" not in "".join(capsys.readouterr())
    region = subprocess.run(["git", "config", "sas.region"], capture_output=True, text=True)
    assert region.stdout.strip() == "euw1"
    assert sas_login.has_login(home)


def test_other_logins_in_the_file_are_kept(home: Path) -> None:
    path = home / run_on_sas.AUTHINFO
    path.write_text("viya user a password b\noda user old password old\n")
    sas_login.save_login(home, "new", "pw")
    assert path.read_text() == "viya user a password b\noda user new password pw\n"


def test_saved_login_is_not_asked_for_again(home: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    sas_login.save_login(home, "me", "pw")
    answer(monkeypatch, [], [])
    assert sas_login.main(["--if-missing"]) == 0


@pytest.mark.parametrize(("args", "code"), [(["--if-missing"], 0), ([], 1)])
def test_without_a_terminal_nothing_is_asked(
    home: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    args: list[str],
    code: int,
) -> None:
    monkeypatch.setattr(sys.stdin, "isatty", lambda: False, raising=False)
    assert sas_login.main(args) == code
    assert "make sas-login" in capsys.readouterr().out


def test_cancelling_saves_nothing(home: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    def cancel(prompt: str) -> str:
        raise KeyboardInterrupt

    monkeypatch.setattr("builtins.input", cancel)
    assert sas_login.main([]) == 1
    assert not (home / run_on_sas.AUTHINFO).exists()
