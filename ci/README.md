# CI Tooling

These scripts check the SAS code and the saved SAS OnDemand logs;
GitHub Actions in [`.github/workflows/`](../.github/workflows/) calls them, and so do
`make test` and `make validate`. They use only the Python standard library.

| Script | What it checks | Run by |
| --- | --- | --- |
| [`check_sas_static.py`](check_sas_static.py) | `.sas` headers, hardcoded paths, absolute libnames, shell execution, code that leaves SAS waiting for more, macro calls inside `*` comments, SETUP block drift | `make validate` |
| [`check_sas_logs.py`](check_sas_logs.py) | Saved logs in `results/logs/`: missing logs of the pipeline and SAS tests, undeclared `ERROR:`/`WARNING:`, logs made from other code or cut off, user IDs, logins | `make validate`, pre-commit |
| [`check_sas_modules.py`](check_sas_modules.py) | Every module in `src/modules/` has a `main.sas` | `make validate` |
| [`check_repo_guardrails.py`](check_repo_guardrails.py) | Required folders and files exist, no login is committed | `make validate` |
| [`sync_example_setup.py`](sync_example_setup.py) | Copies the SETUP block from `study/examples/_setup.sas` into every example | By hand after editing `_setup.sas` |

[`tests/`](tests/) holds pytest tests for these scripts (`make test`, which also
runs the runner's tests in [`integrations/python/tests/`](../integrations/python/tests/)), and
[`requirements.txt`](requirements.txt) is everything CI installs.
