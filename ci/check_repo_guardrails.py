"""Repository guardrails: required files are there, and no login is committed."""

from __future__ import annotations

import re
import subprocess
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
    Path("src/macros/aca_rules.sas"),
    Path("src/macros/logging.sas"),
    Path("src/macros/validation.sas"),
    Path("src/modules/module_a_advanced_core"),
    Path("src/modules/module_b_modernization_simulation"),
    Path("src/modules/module_c_api_reporting"),
    Path("src/pipeline/pipeline_config.sas"),
    Path("src/pipeline/ingest_raw_to_bronze.sas"),
    Path("src/pipeline/clean_bronze_to_silver.sas"),
    Path("src/pipeline/apply_aca_rules_to_gold.sas"),
    Path("src/pipeline/publish_ods_reports.sas"),
    Path("src/pipeline/run_pipeline.sas"),
    Path("tests/test_aca_rules.sas"),
    Path("tests/test_log_message.sas"),
    Path("tests/test_validate_ds.sas"),
    Path("tests/test_validation_checks.sas"),
    Path("results/logs"),
    Path("results/reports"),
    Path("ondemand/get_repo.sas"),
    Path("ondemand/check_setup.sas"),
    Path("docs/SAS_ONDEMAND.md"),
    Path("ondemand/save_logs.sas"),
    Path("ondemand/zip_results.sas"),
    Path("integrations/python/run_on_sas.py"),
    Path("integrations/python/sas_login.py"),
    Path("integrations/python/sascfg_oda.py"),
    # Supporting structure
    Path("ci"),
    Path("CLAUDE.md"),
    Path("config/.env.example"),
    Path("data/raw"),
    Path("data/processed"),
    Path("docs/PROGRESS_LOG.md"),
    Path("docs/templates/technical_spec.md"),
    Path("docs/templates/test_plan.md"),
    Path("study/README.md"),
    Path("study/revision"),
    Path("study/exercises"),
    Path("study/production_notes/production_readiness.md"),
    Path("study/debug_drills/drills.md"),
    Path("study/debug_drills/answers.md"),
    Path(".devcontainer/devcontainer.json"),
    Path(".github/workflows/validate.yml"),
]

LOGIN_FILES = {".authinfo", "_authinfo", "sascfg_personal.py"}
SECRET_PATTERNS = {
    "SAS OnDemand login": re.compile(r"\boda user [\w.@+-]+ password \S"),
    "login header": re.compile(r"\b(?:Basic|Bearer) [0-9A-Za-z+/=_.-]{20,}"),
    "GitHub token": re.compile(r"\b(?:gh[pousr]_[0-9A-Za-z]{36}|github_pat_\w{40,})"),
    "AWS key": re.compile(r"\bAKIA[0-9A-Z]{16}\b"),
    "Google API key": re.compile(r"\bAIza[0-9A-Za-z_-]{35}"),
}


def find_secrets(text: str) -> list[str]:
    """Names of the kinds of login found in *text*, never the login itself."""
    return [label for label, pattern in SECRET_PATTERNS.items() if pattern.search(text)]


def committed_logins(root: Path) -> list[str]:
    listed = subprocess.run(
        ["git", "ls-files", "-z"], cwd=root, capture_output=True, text=True, check=True
    )
    problems = []
    for name in filter(None, listed.stdout.split("\0")):
        path = root / name
        if path.name in LOGIN_FILES:
            problems.append(f"{name}: a login file must not be committed")
        if path.is_file():
            text = path.read_text(encoding="utf-8", errors="replace")
            problems += [f"{name}: looks like a {label}" for label in find_secrets(text)]
    return problems


def main() -> int:
    problems = [f"Missing required path: {path}" for path in REQUIRED_PATHS if not path.exists()]
    problems += committed_logins(Path("."))
    if problems:
        print("Repo guardrails failed:", file=sys.stderr)
        for problem in problems:
            print(f"- {problem}", file=sys.stderr)
        return 1

    print(f"Repo guardrails passed for {len(REQUIRED_PATHS)} required paths.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
