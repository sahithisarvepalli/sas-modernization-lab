# SAS Tests

SAS test programs. CI has no SAS, so each test is run in SAS OnDemand and its log is committed
under [`../results/logs/tests/`](../results/logs/) as proof; CI then checks that log
(`python ci/check_sas_logs.py`).

| Test | What it checks |
| --- | --- |
| [`test_aca_rules.sas`](test_aca_rules.sas) | [`src/macros/aca_rules.sas`](../src/macros/aca_rules.sas): line 14 and 16 codes of ten employees for each month, worked out by hand; FTE, and the average of 50 |
| [`test_log_message.sas`](test_log_message.sas) | `%log_message` in [`src/macros/logging.sas`](../src/macros/logging.sas) writes real `WARNING:` and `ERROR:` lines |
| [`test_validate_ds.sas`](test_validate_ds.sas) | `%validate_ds` in [`src/macros/validation.sas`](../src/macros/validation.sas): table, view, missing dataset, bounds, bad `mode=` |
| [`test_validation_checks.sas`](test_validation_checks.sas) | `%validate_none`, `%validate_key`, `%validate_header` and `%validate_no_errors`: bad hours, a rehired employee, moved CSV columns, an earlier SAS error |

## Writing a Test

- Name it `test_<what>.sas` and give it the `Purpose:`, `Inputs:`, `Outputs:` and `Usage:`
  header that the static checker requires.
- Find code through `%sysget(PROJECT_ROOT)`, never a hardcoded path.
- Print one `PASS` NOTE or `FAIL` ERROR line per case, as `test_validate_ds.sas` does.
- Declare the number of `PASS` lines with `EXPECT-LOG: <n> NOTE [test_<what>] PASS`, so a
  case that is dropped or never runs fails the log check.
- Declare every `WARNING:` or `ERROR:` the test triggers on purpose with an `EXPECT-LOG:` line
  in the header, or the log check fails.
- Commit it, then run `make sas-run`, which saves and commits the log
  ([steps](../docs/SAS_ONDEMAND.md#run-from-your-computer)).
