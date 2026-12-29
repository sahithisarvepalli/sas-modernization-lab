# CLAUDE.md

SAS-first repo: an ACA pipeline, macros, SAS tests, and the SAS OnDemand logs that prove they
run. CI has no SAS. Python exists only to check the SAS.

## Where Things Go

| Path | Holds | Rule |
| --- | --- | --- |
| `src/pipeline/` | ACA pipeline programs | Named by intent; run order lives in `run_pipeline.sas`, never in a number prefix |
| `src/macros/`, `src/modules/` | Reusable macros; modules with `main.sas` | Macros grouped by purpose (`logging.sas`, `validation.sas`) |
| `tests/` | SAS tests `test_<what>.sas` | PASS NOTE / FAIL ERROR line per case |
| `results/logs/` | Saved SAS OnDemand logs | Same path as the program: `results/logs/<program path>.log` |
| `results/reports/` | ODS output | Written by the pipeline; git-ignored, never committed |
| `ondemand/` | SAS programs that run in SAS OnDemand | `get_repo`, `check_setup`, `save_logs`, `zip_results` |
| `study/` | Field guide and examples e01 to e43 | Each example runs as one file |
| `ci/` | Python CI checks and their pytest tests | Standard library only |
| `integrations/python/` | `make sas-run`, `sas-login` and `sas-check`; Viya helpers | CI tests it without SAS and never connects; add nothing here unasked |

No new top-level folders, and no Python outside `ci/` and `integrations/python/`.

`docs/SAS_ONDEMAND.md` is the source of truth for the SAS OnDemand workflow and for what
counts as verified. The README only links to it; keep detail out of the README.

## SAS Rules

- Find the repo with `%sysget(PROJECT_ROOT)`. Never hardcode `/home/u...`, `/workspaces/` or a
  drive letter; `ci/check_sas_static.py` fails on them.
- Every `.sas` outside `src/pipeline/` starts with `Purpose:`, `Inputs:`, `Outputs:`, `Usage:`.
- Declare each `WARNING:` or `ERROR:` a program triggers on purpose with `EXPECT-LOG:` in its
  header.
- Edit the examples' SETUP block only in `study/examples/_setup.sas`, then run
  `python ci/sync_example_setup.py`.
- You cannot run SAS. Never write, edit or fake a `.log`; ask the user to run `make sas-run`
  (skill `verify-in-sas-ondemand`).
- CI fails until the pipeline, every SAS test and every study example have a log of the current
  code. After changing `src/`, `tests/`, `data/raw/` or an example it stays red until the user
  runs `make sas-run`.
- A SAS login never goes in the repo, GitHub or CI. Only the user runs `make sas-login` and
  `make sas-run`.

## Git and PRs

- Branch from `main`: `feat/`, `fix/`, `refactor/`, `docs/`, `test/`, `ci/` plus a short topic.
- Commit subjects as in history: `area: what changed` (`macros:`, `ci:`, `docs:`, `study:`).
- No AI attribution: no `Co-Authored-By` trailers, no "Generated with" lines in commits or PRs.
- No personal names in files, commits or PRs; write "the user".
- Never push to `main`. Open a PR with `.github/pull_request_template.md`; the user reviews and
  merges.
- Rebase on `main`; never merge `main` into a branch.
- Hand over only when `make lint`, `make test`, `make validate` and CI are green.

## Moving or Renaming

Update `ci/check_repo_guardrails.py`, every `%include`, the folder READMEs and relative links
in the same PR. Never delete content; move it.

## Public Repo

No employer or client names, code or data; no personal or job-search notes
([CONTRIBUTING.md](CONTRIBUTING.md)).

## Skills

- `add-sas-program`: add a pipeline program, macro, module, test or example.
- `verify-in-sas-ondemand`: get SAS verified and the logs back into the repo.
- `prepare-pr`: checks before handing a PR to the user.
