"""The static checker fails on a hardcoded project root in any .sas file (Build 1)."""

from __future__ import annotations

import subprocess
import sys
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(REPO / "scripts"))

from check_sas_static import hardcoded_path_violations  # noqa: E402


def _sas(tmp_path: Path, text: str) -> list[str]:
    path = tmp_path / "stage.sas"
    path.write_text(text, encoding="utf-8")
    return hardcoded_path_violations([path])


@pytest.mark.parametrize(
    "line",
    [
        "%let PROJECT_ROOT = /workspaces/sas-modernization-lab;",
        "%LET data_root=/opt/sas/data;",
        r"%let root = C:\projects\lab;",
        '%include "/workspaces/sas-modernization-lab/sas_code/00_config_and_macros.sas";',
        r"%include 'D:\lab\sas_code\00_config_and_macros.sas';",
        "/* old path: /workspaces/sas-modernization-lab */",
    ],
)
def test_hardcoded_root_fails(tmp_path: Path, line: str) -> None:
    violations = _sas(tmp_path, f"data _null_; run;\n{line}\n")
    assert len(violations) == 1
    assert "stage.sas:2: hardcoded path" in violations[0]


@pytest.mark.parametrize(
    "line",
    [
        '%include "%sysget(PROJECT_ROOT)/sas_code/00_config_and_macros.sas";',
        "%let DATA_ROOT = &PROJECT_ROOT./data;",
        "%let ODA_HOME = %sysget(HOME);",
        '%include "sas_code/macros/logging.sas";',
    ],
)
def test_root_from_environment_passes(tmp_path: Path, line: str) -> None:
    assert _sas(tmp_path, line + "\n") == []


def test_checker_passes_on_repo() -> None:
    result = subprocess.run(
        [sys.executable, "scripts/check_sas_static.py"],
        cwd=REPO,
        capture_output=True,
        text=True,
        check=False,
    )
    assert result.returncode == 0, result.stderr
