# SAS Healthcare Analytics Playground

A SAS portfolio and learning lab: an ACA healthcare payer pipeline, reusable macros, SAS tests,
and the logs from running them in SAS OnDemand for Academics as proof that they work.

[![SAS](https://img.shields.io/badge/SAS-9.4%2B%20%7C%20Viya%204-0275d8?logo=sas)](https://www.sas.com)
[![SAS OnDemand](https://img.shields.io/badge/runs%20in-SAS%20OnDemand%20for%20Academics-0275d8)](docs/SAS_ONDEMAND.md)
[![Dev Containers](https://img.shields.io/badge/Dev%20Container-ready-007ACC?logo=visualstudiocode)](https://containers.dev)

## Repository Map

```text
sas-modernization-lab/
├── src/                 SAS source
│   ├── pipeline/        ACA pipeline; run_pipeline.sas runs it in order
│   ├── macros/          Reusable macros (logging, %validate_ds)
│   └── modules/         Modules A, B and C
├── tests/               SAS test programs
├── results/             What SAS OnDemand produced, committed as proof
│   ├── logs/            One .log per program, at the program's path
│   └── reports/         ODS Excel and PDF reports
├── data/                raw/ CSV inputs; processed/ Bronze, Silver, Gold datasets
├── ondemand/            Submit these in SAS Studio: get_repo, save_logs, zip_results
├── study/               SAS field guide: topics, worked examples e01 to e41, drills, builds
├── docs/                Architecture, SAS OnDemand guide, ACA rules, roadmap, templates
├── ci/                  Python checks that CI runs, and their tests
├── integrations/python/ Optional SASPy and SAS Viya helpers (not used by CI)
├── config/              .env.example (PROJECT_ROOT)
└── CLAUDE.md            Rules for Claude and other agents working in this repo
```

Each main folder has a short README: [`src/`](src/README.md), [`tests/`](tests/README.md),
[`results/`](results/README.md), [`ondemand/`](ondemand/README.md), [`ci/`](ci/README.md).

## SAS OnDemand Workflow

You edit and push in VS Code, run in SAS OnDemand, and bring the logs back to GitHub. Nothing
is pushed from SAS OnDemand.

| Where | What happens there |
| --- | --- |
| VS Code (your clone) | Edit code, commit, push. The only place you push from. |
| GitHub | Holds the code; CI checks every push. |
| SAS OnDemand | Runs the code. `get_repo.sas` pulls from GitHub. |

1. **Push.** Commit your change in VS Code and push the branch.
2. **Pull into SAS OnDemand.** In SAS Studio, submit your saved copy of
   [`ondemand/get_repo.sas`](ondemand/get_repo.sas). It clones the repo into
   `~/sas-modernization-lab` the first time and pulls after that. To test a pull request,
   set `BRANCH` in it ([steps](docs/SAS_ONDEMAND.md#test-an-open-pull-request)).
3. **Run and save logs.** Open [`ondemand/save_logs.sas`](ondemand/save_logs.sas) and submit
   it. By default it runs every study example; change its last line to run something else:

   ```sas
   %save_log(src/pipeline/run_pipeline)
   %save_log(tests/test_validate_ds)
   ```

   Each log is written under `results/logs/` at the program's path.
4. **Zip the results.** Submit [`ondemand/zip_results.sas`](ondemand/zip_results.sas) and
   download `sas-lab-results.zip` from your home folder (right click, **Download**).
5. **Commit the results.** At the top of your clone:

   ```bash
   unzip -o ~/Downloads/sas-lab-results.zip
   git add results/logs
   git commit -m "test: save SAS OnDemand logs"
   git push
   ```

   The pre-commit hook replaces your SAS OnDemand home path in the logs with `~`.
6. **CI verifies.** `ci/check_sas_logs.py` fails when a log has an `ERROR:` or `WARNING:` its
   program does not declare with `EXPECT-LOG:`, is older than its program, or has no program at
   the matching path ([details](results/README.md)).

First-time setup and what to do when a clone or pull fails: [`docs/SAS_ONDEMAND.md`](docs/SAS_ONDEMAND.md).

## The ACA Pipeline

Raw CSV files go to Bronze, Silver and Gold datasets and then to Excel and PDF reports.
[`src/pipeline/run_pipeline.sas`](src/pipeline/run_pipeline.sas) runs the programs in order;
[`src/README.md`](src/README.md) says what each one does. Every program finds the repo through
the `PROJECT_ROOT` environment variable, and
[`pipeline_config.sas`](src/pipeline/pipeline_config.sas) stops with
`ERROR: [PIPELINE_CONFIG] Environment variable PROJECT_ROOT is not set or is empty.` when it is
missing. `save_logs.sas` sets it for you in SAS OnDemand; elsewhere see
[`config/.env.example`](config/.env.example).

The ACA rules the pipeline models (IRC §4980H thresholds, 1095-C offer codes) and the SAS
techniques it uses are in [`docs/ACA_RULES.md`](docs/ACA_RULES.md).

## What Is Built

| Area | Status |
| --- | --- |
| ACA pipeline (config, ingest, clean, ACA rules, reports) | Built |
| `pipeline_config.sas` macros: `%AUDIT_LOG`, `%ASSERT_ROWCOUNT`, `%CHECK_NULLS`, `%PROFILE_DATASET` | Built ([production readiness notes](study/production_notes/production_readiness.md)) |
| `src/macros/` logging and validation helpers | Built (`%validate_ds`, [Build 3](study/exercises/build_3_validation_macro.md)) |
| Modules A, B, C | Stubs ([Build 4 to 6](docs/ROADMAP.md)) |
| SAS tests | [`tests/test_validate_ds.sas`](tests/test_validate_ds.sas) |
| Saved SAS OnDemand logs | Checked in CI; none saved yet |
| SASPy and Viya REST helpers in `integrations/python/` | Built, not tested against a live SAS server |
| Execution notebook | Planned, not in the repo yet |

## Study Guide

[`study/`](study/README.md) is a SAS field guide built on this repo: ten topic pages, 41 worked
examples, debug drills, eight build exercises, and production readiness notes. Each topic page
points at the pipeline code where the technique is used. Useful for revising SAS Base and
Macros or preparing for SAS programming interviews. What changed and when is in
[`docs/PROGRESS_LOG.md`](docs/PROGRESS_LOG.md).

## Local Development and Checks

Open the repo in VS Code and choose **Reopen in Container** (Docker Desktop and the Dev
Containers extension), or use a virtual environment:

```bash
python -m venv .venv
source .venv/bin/activate
make install    # CI tooling only: pip install -r ci/requirements.txt
make lint       # ruff on ci/ and integrations/, markdownlint
make test       # pytest ci/tests
make validate   # SAS static checks, saved-log check, module check, guardrails, pre-commit
```

CI runs the same checks on every push and pull request
([`.github/workflows/`](.github/workflows/)). CI has no SAS: proof that SAS code runs is its
saved log in `results/logs/`.

## More Docs

- [`docs/SAS_ONDEMAND.md`](docs/SAS_ONDEMAND.md): SAS OnDemand setup, pulling, testing a branch
- [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md): how the pieces connect
- [`docs/ACA_RULES.md`](docs/ACA_RULES.md): ACA rules, 1095-C codes, SAS techniques
- [`docs/ROADMAP.md`](docs/ROADMAP.md): the eight build exercises
- [`docs/OPERATIONS_RUNBOOK.md`](docs/OPERATIONS_RUNBOOK.md), [`docs/MIGRATION_GUIDE.md`](docs/MIGRATION_GUIDE.md)
- [`docs/templates/`](docs/templates/): technical spec and test plan templates

## Contributing

See [`CONTRIBUTING.md`](CONTRIBUTING.md) and [`docs/BRANCHING_STRATEGY.md`](docs/BRANCHING_STRATEGY.md).
Claude and other agents follow [`CLAUDE.md`](CLAUDE.md).

## License

MIT. For learning and portfolio purposes only.
