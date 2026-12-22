# Architecture

## Overview

The lab follows a layered architecture that mirrors real SAS production
environments while keeping the open-source toolchain self-contained.

```text
┌─────────────────────────────────────────────────────────┐
│                  VS Code Dev Container                   │
│  ┌─────────────┐  ┌───────────────┐  ┌───────────────┐  │
│  │  SAS files  │  │ SASPy (IOM /  │  │  SAS Viya     │  │
│  │  src/       │  │ HTTP bridge)  │  │  python-swat  │  │
│  │             │  │               │  │  REST client  │  │
│  └─────────────┘  └───────┬───────┘  └───────┬───────┘  │
└──────────────────────────┬┴──────────────────┴──────────┘
                           │                   │
          ┌────────────────▼──────┐   ┌────────▼──────────┐
          │  SAS Workspace Server  │   │  SAS Viya / CAS   │
          │  (IOM — on-prem/Grid) │   │  (HTTP / REST)    │
          └───────────────────────┘   └───────────────────┘
```

## Connection modes

| Mode | Package | Use case |
| ---- | ------- | -------- |
| IOM | `saspy` | Traditional SAS Workspace Server, on-prem or SAS Grid |
| HTTP | `saspy` | SAS Viya Compute Service over HTTPS |
| CAS | `python-swat` | SAS Viya in-memory analytics (Cloud Analytic Services) |
| REST | `requests` | SAS Viya micro-services (Folders, Jobs, Reports) |

Connection profiles are declared in `integrations/python/sascfg_personal.py` (gitignored).
See `integrations/python/sascfg_personal.py.example` for the full template.

## Source layout

- `src/pipeline/` — the ACA pipeline (BRONZE → SILVER → GOLD → REPORTS);
  `run_pipeline.sas` runs `ingest_raw_to_bronze.sas`, `clean_bronze_to_silver.sas`,
  `apply_aca_rules_to_gold.sas` and `publish_ods_reports.sas` in order, and each
  `%include`s `pipeline_config.sas`
- `src/modules/` — SAS module programs; one subdirectory per module, each
  with a `main.sas` and a required header block
- `src/macros/` — shared SAS macros (logging, dataset validation); included
  by modules via `%include`
- `tests/` — SAS test programs, run in SAS OnDemand
- `results/logs/` — saved SAS OnDemand logs, checked in CI; `results/reports/` — ODS output
- `ondemand/` — programs submitted in SAS Studio to pull the repo, save logs and zip results
- `ci/` — the Python CI checks and their tests; `check_sas_modules.py` checks
  that every module has its `main.sas`
- `integrations/python/` — optional Python interop layer, not used by CI:
  - `saspy_session.py` — context manager for SASPy sessions
  - `viya_client.py` — SAS Viya REST API client scaffold
- `config/` — `.env.example` with `PROJECT_ROOT`; never commit real credentials

## Quality gates

One GitHub Actions workflow, [`validate.yml`](../.github/workflows/validate.yml), runs on every
pull request and on `main`:

| Step | What it checks |
| -------- | -------------- |
| `make lint` | Python (Ruff) and Markdown |
| `make test` | The CI checks and the SAS OnDemand runner (pytest) |
| `make validate` | SAS headers, paths and shell patterns; modules; repo structure and secrets; pre-commit hooks; a passing log for the pipeline and every SAS test |
