---
name: prepare-pr
description: Use before opening or handing over a pull request in sas-modernization-lab. Runs the repo checks and confirms the branch, commits and PR text follow the repo's rules.
---

# Prepare a PR

## Run the Checks

```bash
make lint
make test
make validate
```

All three must pass. If `markdownlint` is missing locally, say so; CI still runs it.

## Check the Change

- Branch from `main`, named `feat/`, `fix/`, `refactor/`, `docs/`, `test/` or `ci/` plus a topic.
- Rebased on the latest `main`; no merge commits from `main` on the branch.
- Commit subjects `area: what changed`; no `Co-Authored-By` or other AI attribution.
- No new top-level folder and no Python outside `ci/` and `integrations/python/`.
- Moved or renamed files: guardrail lists, `ci/tests/test_structure.py`, `%include` lines,
  READMEs and relative links all updated. Nothing deleted that should have moved.
- No `.log` written by hand; changed SAS either has a fresh log in `results/logs/` or the PR
  says it still needs a SAS OnDemand run.
- `docs/PROGRESS_LOG.md` has a row if the change adds or fixes something real.

## Open It

Fill `.github/pull_request_template.md`: summary, type of change, SAS checklist, the three
`make` results. Leave the merge to the user. After pushing, watch CI and fix failures on the same
branch before handing over.
