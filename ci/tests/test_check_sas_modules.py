"""A module counts only when its folder has a main.sas; a gap fails the check."""

from __future__ import annotations

from pathlib import Path

from check_sas_modules import EXPECTED_MODULES, build_status_payload, main


def _add_module(root: Path, name: str) -> None:
    (root / name).mkdir()
    (root / name / "main.sas").write_text("/* stub */\n", encoding="utf-8")


def test_all_modules_present_passes(tmp_path: Path) -> None:
    for name in EXPECTED_MODULES:
        _add_module(tmp_path, name)
    assert main(tmp_path) == 0


def test_renamed_module_and_folder_without_main_sas_fail(tmp_path: Path) -> None:
    present, renamed, empty = EXPECTED_MODULES
    _add_module(tmp_path, present)
    _add_module(tmp_path, "module_renamed")
    (tmp_path / empty).mkdir()
    payload = build_status_payload(tmp_path)
    assert payload["missing"] == [renamed, empty]
    assert payload["unexpected"] == ["module_renamed"]
    assert main(tmp_path) == 1
