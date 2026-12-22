# Results From SAS OnDemand

What SAS produced when the code ran in SAS OnDemand for Academics. CI has no SAS, so these
files are the proof that the programs and tests run.

| Folder | What is in it |
| --- | --- |
| `logs/` | One `.log` per program run, at the same path as the program: `src/pipeline/run_pipeline.sas` has its log at `logs/src/pipeline/run_pipeline.log` |
| `reports/` | ODS Excel and PDF reports and `pipeline_audit.log` written by the pipeline; git-ignored, so they stay out of commits |

`make sas-run` brings both here. By hand,
[`ondemand/save_logs.sas`](../ondemand/save_logs.sas) writes the logs and
[`ondemand/zip_results.sas`](../ondemand/zip_results.sas) packs this whole folder into one zip
to download. What to commit and what proves a run worked:
[`docs/SAS_ONDEMAND.md`](../docs/SAS_ONDEMAND.md#saving-logs-and-outputs).

CI (`python ci/check_sas_logs.py`) fails when a saved log has an `ERROR:` or `WARNING:` line
its program does not declare with `EXPECT-LOG:`, was made from other code, was cut off, still has
a SAS OnDemand user ID, or has no program at the matching path. Never edit a log by hand; rerun
the program and save it again.
