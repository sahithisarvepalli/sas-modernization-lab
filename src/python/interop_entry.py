"""Python interoperability entrypoint for SAS modernization lab.

This module exposes the primary status payload consumed by CI smoke tests and
provides a clear import surface for SASPy and SAS Viya utilities.

See Also
--------
src.python.saspy_session : SASPy session context manager
src.python.viya_client   : SAS Viya REST API client
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

from src.python.saspy_session import is_saspy_available

REPO_ROOT = Path(__file__).resolve().parents[2]

# Modules live in sas_code/modules/<name>/main.sas. A folder without main.sas
# does not count: an empty or half-renamed folder is a missing module.
MODULES_DIR = REPO_ROOT / "sas_code" / "modules"
MODULE_ENTRY = "main.sas"
EXPECTED_MODULES = (
    "module_a_advanced_core",
    "module_b_modernization_simulation",
    "module_c_api_reporting",
)


def discover_modules(modules_dir: Path = MODULES_DIR) -> list[str]:
    """Return the names of module folders under *modules_dir* that have a main.sas."""
    if not modules_dir.is_dir():
        return []
    return sorted(p.parent.name for p in modules_dir.glob(f"*/{MODULE_ENTRY}"))


def build_status_payload(modules_dir: Path = MODULES_DIR) -> dict[str, object]:
    """Build a status payload for SAS-to-Python integration checks.

    Looks for the SAS modules on disk instead of trusting a hardcoded list.
    ``status`` is ``"ready"`` only when every expected module is found;
    otherwise it is ``"incomplete"`` and ``missing`` names the gaps.
    ``unexpected`` lists module folders nobody declared, such as a renamed one.
    """
    found = discover_modules(modules_dir)
    missing = [name for name in EXPECTED_MODULES if name not in found]
    unexpected = [name for name in found if name not in EXPECTED_MODULES]
    return {
        "status": "ready" if not missing else "incomplete",
        "modules": found,
        "missing": missing,
        "unexpected": unexpected,
        "modules_dir": str(modules_dir),
        "workspace": str(Path.cwd()),
        "saspy_available": is_saspy_available(),
    }


def main(modules_dir: Path = MODULES_DIR) -> int:
    """Print the JSON payload; exit 1 when a module is missing, so automation can rely on it."""
    payload = build_status_payload(modules_dir)
    print(json.dumps(payload, indent=2))
    return 0 if payload["status"] == "ready" else 1


if __name__ == "__main__":
    sys.exit(main())
