from pathlib import Path

REQUIRED_PATHS = [
    "README.md",
    "CONTRIBUTING.md",
    ".devcontainer/devcontainer.json",
    ".github/workflows/ci.yml",
    ".github/workflows/sas-static-checks.yml",
    ".github/workflows/repo-guardrails.yml",
    "docs/ARCHITECTURE.md",
    "docs/MIGRATION_GUIDE.md",
    "docs/OPERATIONS_RUNBOOK.md",
    "docs/ROADMAP.md",
    "docs/BRANCHING_STRATEGY.md",
    # SAS library files — reusable macros and module examples
    "src/macros/logging.sas",
    "src/macros/validation.sas",
    "src/modules/module_a_advanced_core/main.sas",
    "src/modules/module_b_modernization_simulation/main.sas",
    "src/modules/module_c_api_reporting/main.sas",
    # Healthcare ACA pipeline, run in order by run_pipeline.sas
    "src/pipeline/run_pipeline.sas",
    "src/pipeline/pipeline_config.sas",
    "src/pipeline/ingest_raw_to_bronze.sas",
    "src/pipeline/clean_bronze_to_silver.sas",
    "src/pipeline/apply_aca_rules_to_gold.sas",
    "src/pipeline/publish_ods_reports.sas",
    # SAS tests, SAS OnDemand runners, saved results
    "tests/test_validate_ds.sas",
    "ondemand/get_repo.sas",
    "ondemand/check_setup.sas",
    "docs/SAS_ONDEMAND.md",
    "ondemand/save_logs.sas",
    "ondemand/zip_results.sas",
    "integrations/python/run_on_sas.py",
    "integrations/python/sas_login.py",
    "integrations/python/sascfg_oda.py",
    "results/logs",
    "results/reports",
    # CI tooling (the only Python CI runs) and config
    "ci/check_sas_modules.py",
    "config/.env.example",
    "CLAUDE.md",
    # Study guide and doc templates
    "study/README.md",
    "study/production_notes/production_readiness.md",
    "study/debug_drills/drills.md",
    "study/debug_drills/answers.md",
    "docs/templates/technical_spec.md",
    "docs/templates/test_plan.md",
    "docs/PROGRESS_LOG.md",
]

REVISION_TOPICS = 10
BUILD_EXERCISES = 8


def test_study_guide_is_complete() -> None:
    revision = sorted(Path("study/revision").glob("[0-9][0-9]_*.md"))
    exercises = sorted(Path("study/exercises").glob("build_[0-9]_*.md"))
    assert len(revision) == REVISION_TOPICS, [p.name for p in revision]
    assert len(exercises) == BUILD_EXERCISES, [p.name for p in exercises]


def test_required_paths_exist() -> None:
    missing = [path for path in REQUIRED_PATHS if not Path(path).exists()]
    assert not missing, f"Missing required paths: {missing}"
