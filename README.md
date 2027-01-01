# SAS Modernization Lab

A SAS portfolio and learning lab: an ACA employer reporting pipeline (Form 1095-C), reusable
macros, SAS tests, and the logs from running them in SAS OnDemand for Academics as evidence that
they ran.

[![SAS](https://img.shields.io/badge/SAS-9.4-0275d8?logo=sas)](https://www.sas.com)
[![SAS OnDemand](https://img.shields.io/badge/runs%20in-SAS%20OnDemand%20for%20Academics-0275d8)](docs/SAS_ONDEMAND.md)
[![Dev Containers](https://img.shields.io/badge/Dev%20Container-ready-007ACC?logo=visualstudiocode)](https://containers.dev)

> **Running code in SAS OnDemand?** Start with the
> [SAS OnDemand workflow guide](docs/SAS_ONDEMAND.md): setup after a clone, running a
> program, what counts as verified, and which logs to commit.

## Repository Map

```text
sas-modernization-lab/
├── src/                 SAS source: pipeline/, macros/, modules/
├── tests/               SAS test programs
├── results/             logs/ from SAS OnDemand runs (committed); reports/ (ignored)
├── data/                raw/ CSV inputs; processed/ Bronze, Silver, Gold datasets
├── ondemand/            SAS programs that run there: get_repo, check_setup, save_logs, zip_results
├── study/               SAS field guide: topics, examples e01 to e43, drills, builds
├── docs/                Guides and reference
├── ci/                  Python checks that CI runs, and their tests
├── integrations/python/ SASPy runner for SAS OnDemand; SAS Viya helpers
├── config/              .env.example (PROJECT_ROOT)
└── CLAUDE.md            Rules for Claude and other agents
```

Folder READMEs: [`src/`](src/README.md), [`tests/`](tests/README.md),
[`results/`](results/README.md), [`ondemand/`](ondemand/README.md), [`ci/`](ci/README.md),
[`integrations/python/`](integrations/python/README.md).

## Workflow in Brief

1. Edit in VS Code and commit on a branch.
2. Run `make sas-run`: SASPy runs the programs in SAS OnDemand, checks the logs, commits the ones
   that pass and pushes. The first time, run `make sas-setup` and `make sas-login`.
3. Check the logs against [When Is It Verified?](docs/SAS_ONDEMAND.md#when-is-it-verified).
4. CI checks every saved log against its program.

The same works by hand in SAS Studio, without SASPy.
Every step in detail: [`docs/SAS_ONDEMAND.md`](docs/SAS_ONDEMAND.md).

## The ACA Pipeline

Raw CSVs become Bronze, Silver and Gold datasets and then Excel and PDF reports.
[`src/pipeline/run_pipeline.sas`](src/pipeline/run_pipeline.sas) runs the programs in order;
[`src/README.md`](src/README.md) says what each one does, and
[`docs/ACA_RULES.md`](docs/ACA_RULES.md) has the ACA rules and SAS techniques behind them.

## What Is Built

| Area | Status |
| --- | --- |
| ACA pipeline (config, ingest, clean, ACA rules, reports) | Built |
| `pipeline_config.sas` macros: `%AUDIT_LOG`, `%ASSERT_ROWCOUNT` | Built and used ([production readiness notes](study/production_notes/production_readiness.md)); `%CHECK_NULLS` and `%PROFILE_DATASET` are there but not called |
| `src/macros/` logging and validation helpers | Built (`%validate_ds`, [Build 3](study/exercises/build_3_validation_macro.md)) |
| Modules A, B, C | Stubs ([Build 4 to 6](docs/ROADMAP.md)) |
| SAS tests | [`tests/`](tests/README.md): the data checks and the ACA rules in `src/macros/` |
| Saved SAS OnDemand logs | Pipeline, SAS tests and study examples, checked in CI |
| SASPy and Viya REST helpers | Built, not tested against a live SAS server |
| `make sas-run`: SASPy runs programs in SAS OnDemand and saves their logs | Built and used for the saved logs |
| Execution notebook | Planned, not in the repo yet |

## Study Guide

[`study/`](study/README.md) is a SAS field guide built on this repo: ten topic pages, 43 worked
examples, debug drills, eight build exercises, and production readiness notes. Useful for
learning or revising SAS Base and Macros.

## Local Checks

```bash
make install    # CI tooling only: pip install -r ci/requirements.txt
make lint
make test
make validate
```

CI runs the same checks on every push. What each check does: [`ci/README.md`](ci/README.md).
The dev container sets everything up: open the repo in VS Code and choose **Reopen in Container**.
On Windows, or to set up without the container, see
[`docs/DEV_ENVIRONMENT.md`](docs/DEV_ENVIRONMENT.md).

## Docs

- [`docs/beginner-guide.md`](docs/beginner-guide.md): new here? The whole project from the basics
- [`docs/SAS_ONDEMAND.md`](docs/SAS_ONDEMAND.md): the SAS OnDemand workflow, end to end
- [`docs/DEBUG_LOGGING.md`](docs/DEBUG_LOGGING.md): turn on macro tracing to find a bug
- [`docs/DEV_ENVIRONMENT.md`](docs/DEV_ENVIRONMENT.md): dev container, Windows and WSL, local setup
- [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md): how the pieces connect
- [`docs/ACA_RULES.md`](docs/ACA_RULES.md): ACA rules, 1095-C codes, SAS techniques
- [`docs/ROADMAP.md`](docs/ROADMAP.md): the eight build exercises
- [`docs/PROGRESS_LOG.md`](docs/PROGRESS_LOG.md): what changed and when
- [`docs/OPERATIONS_RUNBOOK.md`](docs/OPERATIONS_RUNBOOK.md), [`docs/MIGRATION_GUIDE.md`](docs/MIGRATION_GUIDE.md), [`docs/templates/`](docs/templates/)

## Contributing

See [`CONTRIBUTING.md`](CONTRIBUTING.md) and [`docs/BRANCHING_STRATEGY.md`](docs/BRANCHING_STRATEGY.md).
Claude and other agents follow [`CLAUDE.md`](CLAUDE.md).

## License

MIT. For learning and portfolio purposes only.
