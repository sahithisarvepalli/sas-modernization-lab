"""Repository guardrail checks for bootstrap structure and docs."""

from __future__ import annotations

import sys
from pathlib import Path

REQUIRED_PATHS = [
    Path("README.md"),
    Path("CONTRIBUTING.md"),
    Path("docs/ARCHITECTURE.md"),
    Path("docs/MIGRATION_GUIDE.md"),
    Path("docs/OPERATIONS_RUNBOOK.md"),
    Path("docs/ROADMAP.md"),
    Path("docs/BRANCHING_STRATEGY.md"),
    # SAS source, tests and results; Python is CI tooling in ci/ only
    Path("src/macros"),
    Path("src/modules/module_a_advanced_core"),
    Path("src/modules/module_b_modernization_simulation"),
    Path("src/modules/module_c_api_reporting"),
    Path("src/pipeline/pipeline_config.sas"),
    Path("src/pipeline/ingest_raw_to_bronze.sas"),
    Path("src/pipeline/clean_bronze_to_silver.sas"),
    Path("src/pipeline/apply_aca_rules_to_gold.sas"),
    Path("src/pipeline/publish_ods_reports.sas"),
    Path("src/pipeline/run_pipeline.sas"),
    Path("tests"),
    Path("results/logs"),
    Path("results/reports"),
    Path("ondemand/get_repo.sas"),
    Path("ondemand/check_setup.sas"),
    Path("docs/SAS_ONDEMAND.md"),
    Path("ondemand/save_logs.sas"),
    Path("ondemand/zip_results.sas"),
    # Supporting structure
    Path("ci"),
    Path("CLAUDE.md"),
    Path("config"),
    Path("data/raw"),
    Path("data/processed"),
    Path(".github/workflows/ci.yml"),
    Path(".github/workflows/sas-static-checks.yml"),
    Path(".github/workflows/repo-guardrails.yml"),
]


def main() -> int:
    missing = [str(path) for path in REQUIRED_PATHS if not path.exists()]
    if missing:
        print("Repo guardrails failed:", file=sys.stderr)
        for path in missing:
            print(f"- Missing required path: {path}", file=sys.stderr)
        return 1

    print(f"Repo guardrails passed for {len(REQUIRED_PATHS)} required paths.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
