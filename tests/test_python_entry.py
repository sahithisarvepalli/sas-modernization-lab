"""The status payload reports SAS modules found on disk, and fails when one is missing."""

from __future__ import annotations

from pathlib import Path

import pytest

from src.python.interop_entry import EXPECTED_MODULES, build_status_payload, main


def _make_modules(root: Path, names: list[str], with_entry: bool = True) -> Path:
    for name in names:
        folder = root / name
        folder.mkdir(parents=True)
        if with_entry:
            (folder / "main.sas").write_text("/* stub */\n", encoding="utf-8")
    return root


def test_build_status_payload_smoke() -> None:
    """The real repo has every expected module."""
    payload = build_status_payload()
    assert payload["status"] == "ready"
    assert payload["modules"] == sorted(EXPECTED_MODULES)
    assert payload["missing"] == []


def test_missing_module_is_reported(tmp_path: Path) -> None:
    present = [m for m in EXPECTED_MODULES if m != "module_b_modernization_simulation"]
    payload = build_status_payload(_make_modules(tmp_path, present))
    assert payload["status"] == "incomplete"
    assert payload["missing"] == ["module_b_modernization_simulation"]


def test_folder_without_main_sas_counts_as_missing(tmp_path: Path) -> None:
    _make_modules(tmp_path, list(EXPECTED_MODULES[:2]))
    _make_modules(tmp_path, [EXPECTED_MODULES[2]], with_entry=False)
    payload = build_status_payload(tmp_path)
    assert payload["missing"] == [EXPECTED_MODULES[2]]


def test_renamed_module_is_missing_and_unexpected(tmp_path: Path) -> None:
    names = [*EXPECTED_MODULES[1:], "module_a_core"]
    payload = build_status_payload(_make_modules(tmp_path, names))
    assert payload["missing"] == ["module_a_advanced_core"]
    assert payload["unexpected"] == ["module_a_core"]


def test_missing_modules_folder(tmp_path: Path) -> None:
    payload = build_status_payload(tmp_path / "no_such_dir")
    assert payload["status"] == "incomplete"
    assert payload["missing"] == list(EXPECTED_MODULES)


def test_cli_exits_non_zero_when_incomplete(tmp_path: Path) -> None:
    assert main(tmp_path) == 1
    assert main() == 0


def test_works_from_any_directory(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.chdir(tmp_path)
    assert build_status_payload()["status"] == "ready"
