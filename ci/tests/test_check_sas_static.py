"""Tests for ci/check_sas_static.py: each rule fails on the SAS it is there to stop."""

from __future__ import annotations

from pathlib import Path

import check_sas_static as static
import pytest

HEADER = "/*\nPurpose: x\nInputs: x\nOutputs: x\nUsage: x\n*/\n"
SETUP = "/* ---- SETUP BEGIN ---- */\n%let x = 1;\n/* ---- SETUP END ---- */\n"


@pytest.fixture
def repo(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> Path:
    """The smallest repo that passes: one macro and one example in step with _setup.sas."""
    files = {
        "src/macros/ok.sas": HEADER,
        "study/examples/_setup.sas": HEADER + SETUP,
        "study/examples/e01_demo.sas": HEADER + SETUP,
    }
    for name, text in files.items():
        (tmp_path / name).parent.mkdir(parents=True, exist_ok=True)
        (tmp_path / name).write_text(text, encoding="utf-8")
    monkeypatch.chdir(tmp_path)
    return tmp_path


def test_clean_repo_passes(repo: Path) -> None:
    assert static.main() == 0


@pytest.mark.parametrize(
    ("name", "text", "message"),
    [
        ("src/macros/bad.sas", HEADER.replace("Usage:", ""), "missing headers Usage:"),
        ("src/macros/bad.sas", HEADER + "libname raw '/data/raw';\n", "absolute libname"),
        ("src/macros/bad.sas", HEADER + "x 'rm -rf data';\n", "(x command)"),
        ("src/macros/bad.sas", HEADER + "systask command 'ls';\n", "(systask)"),
        ("src/macros/bad.sas", HEADER + "filename f pipe 'ls';\n", "(filename pipe)"),
        # Pipeline programs skip the header rule but not the path rule.
        ("src/pipeline/bad.sas", "%let root = /opt/lab;\n", "absolute path in %let"),
        ("src/pipeline/bad.sas", "%if &n. > 0 %then\n  %put x;\n", "bad.sas:1: %IF outside"),
        ("src/pipeline/bad.sas", "%log(m=%str(0 to (500]));\nrun;\n", "%log( is never closed"),
        ("src/macros/bad.sas", HEADER + "* %AUDIT_LOG writes a file\n;\n", "%AUDIT_LOG inside"),
        ("src/macros/bad.sas", HEADER + "run;\n  * see &root. first;\n", "bad.sas:8: &root inside"),
        ("study/examples/e02_bad.sas", HEADER + SETUP.replace("1", "2"), "SETUP block differs"),
        ("study/examples/e02_bad.sas", HEADER, "expected one SETUP block, found 0"),
    ],
)
def test_broken_rule_fails(
    repo: Path, capsys: pytest.CaptureFixture[str], name: str, text: str, message: str
) -> None:
    (repo / name).parent.mkdir(parents=True, exist_ok=True)
    (repo / name).write_text(text, encoding="utf-8")
    assert static.main() == 1
    violations = capsys.readouterr().err.splitlines()[1:]
    assert len(violations) == 1
    assert name in violations[0]
    assert message in violations[0]


@pytest.mark.parametrize(
    "line",
    [
        "%let PROJECT_ROOT = /workspaces/sas-modernization-lab;",  # two rules, one message
        r"%LET root=C:\projects\lab;",
        '%include "/opt/lab/pipeline_config.sas";',
        r"%include 'D:\lab\pipeline_config.sas';",
        "/* old path: /workspaces/sas-modernization-lab */",
    ],
)
def test_hardcoded_path_is_reported_once_with_its_line(tmp_path: Path, line: str) -> None:
    path = tmp_path / "stage.sas"
    path.write_text(f"data _null_; run;\n{line}\n", encoding="utf-8")
    violations = static.hardcoded_path_violations([path])
    assert len(violations) == 1
    assert "stage.sas:2: hardcoded path" in violations[0]


def test_complete_code_is_not_reported_as_endless(tmp_path: Path) -> None:
    path = tmp_path / "stage.sas"
    path.write_text(
        "%macro m; %if &n. %then %put a; %else %put b; %mend m;\n"
        "%if &n. %then %do; %put a; %end; %else %do; %put b; %end;\n"
        "/* %if &n. %then %put (; */ %put %sysfunc(cats(')', \"(\"));\n",
        encoding="utf-8",
    )
    assert static.endless_code_violations([path]) == []


def test_paths_built_from_the_environment_pass(tmp_path: Path) -> None:
    path = tmp_path / "stage.sas"
    path.write_text(
        '%include "%sysget(PROJECT_ROOT)/src/pipeline/pipeline_config.sas";\n'
        "%let DATA_ROOT = &PROJECT_ROOT./data;\n"
        '%include "src/macros/logging.sas";\n',
        encoding="utf-8",
    )
    assert static.hardcoded_path_violations([path]) == []


def test_plain_and_macro_comments_pass(tmp_path: Path) -> None:
    sas = tmp_path / "ok.sas"
    sas.write_text(
        "* a plain comment;\n"
        "%* a macro comment that names %AUDIT_LOG;\n"
        "/* * &x in a block comment */\n"
        "proc sql; select * from work.a; quit;\n"
        "data b; x = 2 * &n.; run;\n",
        encoding="utf-8",
    )
    assert static.hidden_macro_violations([sas]) == []
