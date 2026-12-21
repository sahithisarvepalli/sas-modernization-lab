# Contributing

## Workflow

1. Create a feature branch from `main`.
2. Run `make lint`, `make test`, and `make validate` before opening a PR.
3. Update docs when behavior or operating steps change.
4. Keep SAS examples free of secrets and absolute local paths.
5. Run changed SAS programs in SAS OnDemand and commit their logs under `results/logs/`
   ([workflow](README.md#sas-ondemand-workflow)).
6. Add a row to [`docs/PROGRESS_LOG.md`](docs/PROGRESS_LOG.md) when a change adds or fixes
   something real.

Claude and other agents also follow [`CLAUDE.md`](CLAUDE.md).

## What Belongs in This Public Repo

This repo is public and generic, written so any SAS developer can learn from it.

- Yes: generic SAS patterns, simulated data, public references, honest notes on what is and is
  not built.
- No: employer or client names, code, or data; job applications, job descriptions, or
  company-specific interview prep; personal career notes. Those live in a private repo.

## Development environment

- Preferred setup: open the repository in the included dev container.
- Install hooks with `pre-commit install --install-hooks` if you are not using
  the dev container.

## Pull requests

Use the PR template and capture:

- what was replicated from the reference repo
- what was adapted for SAS modernization lab
- command results for lint/test/validate
- follow-up backlog items
