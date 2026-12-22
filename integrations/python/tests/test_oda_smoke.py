"""Opt-in smoke test: SASPy connects to SAS OnDemand for Academics and runs a step.

Run with ``make test-sas``. It is not part of ``make test`` or CI. It signs in the same way as
``make sas-run`` (``run_on_sas.connect``) and skips when SASPy, Java or a login is missing.
"""

from __future__ import annotations

import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import run_on_sas  # noqa: E402

pytestmark = pytest.mark.sas

SASHELP_CLASS_ROWS = 19


@pytest.fixture(scope="module")
def sas():
    try:
        run_on_sas.check_tools()
        run_on_sas.check_login(Path.home())
    except run_on_sas.RunError as error:
        pytest.skip(str(error))
    session = run_on_sas.connect()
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
    pytest.importorskip("pandas", reason="pandas is not installed: run make setup-migration")
    df = sas.sd2df(table="class", libref="sashelp")
    assert len(df) == SASHELP_CLASS_ROWS
    assert {"Name", "Sex", "Age", "Height", "Weight"} <= set(df.columns)
