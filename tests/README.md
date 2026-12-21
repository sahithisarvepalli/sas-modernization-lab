# SAS Tests

SAS test programs. CI has no SAS, so each test is run in SAS OnDemand and its log is committed
under [`../results/logs/tests/`](../results/logs/) as proof; CI then checks that log
(`python ci/check_sas_logs.py`).

| Test | What it checks |
| --- | --- |
| [`test_validate_ds.sas`](test_validate_ds.sas) | `%validate_ds` in [`src/macros/validation.sas`](../src/macros/validation.sas): table, view, missing dataset, bounds, bad `mode=` |

## Writing a Test

- Name it `test_<what>.sas` and give it the `Purpose:`, `Inputs:`, `Outputs:` and `Usage:`
  header that the static checker requires.
- Find code through `%sysget(PROJECT_ROOT)`, never a hardcoded path.
- Print one `PASS` NOTE or `FAIL` ERROR line per case, as `test_validate_ds.sas` does.
- Declare every `WARNING:` or `ERROR:` the test triggers on purpose with an `EXPECT-LOG:` line
  in the header, or the log check fails.
- Run it in SAS OnDemand with `%save_log(tests/test_<what>)` in
  [`ondemand/save_logs.sas`](../ondemand/save_logs.sas), and commit the log.
