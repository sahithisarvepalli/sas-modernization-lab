# SAS OnDemand Runners

SAS programs that run in SAS OnDemand for Academics. `make sas-run` uses `save_logs.sas` for you;
submit them yourself in SAS Studio when you work without it. Full steps: [`docs/SAS_ONDEMAND.md`](../docs/SAS_ONDEMAND.md).

| Program | When to submit it |
| --- | --- |
| [`get_repo.sas`](get_repo.sas) | First, every time: clones the repo into your home folder, or pulls the latest |
| [`check_setup.sas`](check_setup.sas) | After every pull: checks the folders, input files and `PROJECT_ROOT` |
| [`save_logs.sas`](save_logs.sas) | Runs programs and saves each log under `results/logs/` |
| [`zip_results.sas`](zip_results.sas) | Packs `results/` into `~/sas-lab-results.zip` to download |
