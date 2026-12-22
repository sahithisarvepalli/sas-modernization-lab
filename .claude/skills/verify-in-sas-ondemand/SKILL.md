---
name: verify-in-sas-ondemand
description: Use when SAS code in sas-modernization-lab needs proof that it runs, or when saved SAS OnDemand logs come back. Agents cannot run SAS; this says what to ask Kris to run and how to check the logs that come back.
---

# Verify SAS in SAS OnDemand

CI has no SAS and neither do you. A program is verified only by its log from SAS OnDemand,
committed at `results/logs/<program path>.log`. Never write or edit a log yourself. The full
workflow and the verification criteria are in `docs/SAS_ONDEMAND.md`; follow it, don't restate it.

## Ask Kris to Run It

Push the branch, then give Kris these steps with the exact `%save_log` lines:

1. In SAS Studio, set `BRANCH` in the saved `get_repo.sas` to the branch name and submit it
   (delete `~/sas-modernization-lab` first when switching branches), then submit
   `ondemand/check_setup.sas` and look for `NOTE: [check_setup] DONE`.
2. In `ondemand/save_logs.sas`, replace the last line with one line per program, for example
   `%save_log(src/pipeline/run_pipeline)` or `%save_log(tests/test_validate_ds)`, and submit.
3. Submit `ondemand/zip_results.sas` and download `sas-lab-results.zip`.
4. In the clone: `unzip -o ~/Downloads/sas-lab-results.zip`, then commit `results/logs` to the
   same branch.

A test that ends with `%abort` (like the last case in `test_validate_ds.sas`) cancels the rest of the
submission: put it on the last `%save_log` line.

## Check the Logs That Come Back

```bash
python ci/check_sas_logs.py --fix   # replaces /home/uNNNN with ~, then checks
```

- Undeclared `ERROR:` or `WARNING:`: fix the program, or add `EXPECT-LOG:` if the message is
  the lesson. Then ask for a rerun; never trim the log.
- Stale log: the program changed after the run. Ask for a rerun.
- Problem NOTEs (uninitialized variables, type conversions, missing values generated, MERGE
  repeats of BY values) are not checked by CI. Search the log for them and report each one
  unless the program's `EXPECTED LOG:` header names it.
- Read the PASS/FAIL lines of tests and report them to Kris as they are.
