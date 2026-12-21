"""Opt-in smoke test: SASPy connects to SAS OnDemand for Academics and runs a step.

Run with ``make test-sas``. It is not part of ``make test`` or CI. Every test here skips
when a prerequisite is missing (saspy, Java, a SASPy config with the ``oda`` profile, or
ODA credentials), and fails only when all of them are present and SAS does not answer.

Environment variables
---------------------
SASPY_CFG
    Path to the SASPy config. Defaults to ``integrations/python/sascfg_personal.py``.
SASPY_CFGNAME
    Profile to connect with. Defaults to ``oda``.
ODA_USER, ODA_PASSWORD
    ODA credentials, used when ``~/.authinfo`` has no ``oda`` line.
"""

from __future__ import annotations

import os
import shutil
from pathlib import Path

import pytest

pytestmark = pytest.mark.sas

DEFAULT_CFG = Path(__file__).resolve().parents[1] / "sascfg_personal.py"
SASHELP_CLASS_ROWS = 19


def _config_path() -> Path:
    return Path(os.environ.get("SASPY_CFG") or DEFAULT_CFG)


def _has_authinfo_entry(authkey: str) -> bool:
    for name in (".authinfo", "_authinfo"):
        path = Path.home() / name
        if path.is_file():
            for line in path.read_text(encoding="utf-8").splitlines():
                if line.split()[:1] == [authkey]:
                    return True
    return False


def _missing_prerequisite() -> str | None:
    cfg = _config_path()
    if not cfg.is_file():
        return f"no SASPy config at {cfg}: copy sascfg_personal.py.example there"
    if not (os.environ.get("JAVA") or shutil.which("java")):
        return "no Java on PATH: SASPy's IOM mode needs it (make setup-migration installs it)"
    if not (
        (os.environ.get("ODA_USER") and os.environ.get("ODA_PASSWORD"))
        or _has_authinfo_entry("oda")
    ):
        return "no ODA credentials: add an 'oda' line to ~/.authinfo or set ODA_USER/ODA_PASSWORD"
    return None


@pytest.fixture(scope="module")
def sas():
    saspy = pytest.importorskip("saspy", reason="saspy is not installed: run make setup-migration")
    reason = _missing_prerequisite()
    if reason:
        pytest.skip(reason)
    session = saspy.SASsession(
        cfgfile=str(_config_path()),
        cfgname=os.environ.get("SASPY_CFGNAME", "oda"),
        results="TEXT",
    )
    yield session
    session.endsas()


def test_submit_reads_sashelp_class(sas):
    result = sas.submit(
        """
        data _null_;
            if 0 then set sashelp.class nobs=n;
            put 'SMOKE_ROWS=' n;
            stop;
        run;
        """
    )
    log = result["LOG"]
    errors = [line for line in log.splitlines() if line.startswith("ERROR")]
    assert not errors, "\n".join(errors)
    assert f"SMOKE_ROWS={SASHELP_CLASS_ROWS}" in log


def test_sd2df_returns_sashelp_class(sas):
    df = sas.sd2df(table="class", libref="sashelp")
    assert len(df) == SASHELP_CLASS_ROWS
    assert {"Name", "Sex", "Age", "Height", "Weight"} <= set(df.columns)
