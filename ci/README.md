# CI Tooling

The only Python CI runs. These scripts check the SAS code and the saved SAS OnDemand logs;
GitHub Actions in [`.github/workflows/`](../.github/workflows/) calls them, and so do
`make test` and `make validate`. They use only the Python standard library.

| Script | What it checks | Run by |
| --- | --- | --- |
| [`check_sas_static.py`](check_sas_static.py) | `.sas` headers, hardcoded paths, absolute libnames, shell execution, SETUP block drift | SAS Static Checks, `make validate` |
| [`check_sas_logs.py`](check_sas_logs.py) | Saved logs in `results/logs/`: undeclared `ERROR:`/`WARNING:`, stale logs, home paths | SAS Static Checks, pre-commit, `make validate` |
| [`check_sas_modules.py`](check_sas_modules.py) | Every module in `src/modules/` has a `main.sas` | CI tests, `make validate` |
| [`check_repo_guardrails.py`](check_repo_guardrails.py) | Required folders and files exist | Repo Guardrails, `make validate` |
| [`sync_example_setup.py`](sync_example_setup.py) | Copies the SETUP block from `study/examples/_setup.sas` into every example | By hand after editing `_setup.sas` |

[`tests/`](tests/) holds pytest tests for these scripts (`make test`), and
[`requirements.txt`](requirements.txt) is everything CI installs.
