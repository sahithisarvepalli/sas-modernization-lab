---
name: verify-in-sas-ondemand
description: Use when SAS code in sas-modernization-lab needs proof that it runs, or when saved SAS OnDemand logs come back. Agents cannot run SAS; this says what to ask the user to run and how to check the logs that come back.
---

# Verify SAS in SAS OnDemand

CI has no SAS and neither do you. A program is verified only by its log from SAS OnDemand,
committed at `results/logs/<program path>.log`. Never write or edit a log yourself. The full
workflow and the verification criteria are in `docs/SAS_ONDEMAND.md`; follow it, don't restate it.

## Ask the User to Run It

Push the branch, then ask the user to run, on that branch:

```bash
make sas-run                                        # everything without a good log
make sas-run PROGRAMS="tests/test_validate_ds.sas"  # or only the changed programs
```

It runs the programs through SASPy, checks the logs, and commits and pushes those that pass. The
first time needs `make sas-setup` and `make sas-login`. If it cannot connect, the SAS Studio
steps are in `docs/SAS_ONDEMAND.md`.

A test that ends with `%abort` (like the last case in `test_validate_ds.sas`) cancels the rest of the
submission. `make sas-run` submits each program on its own; by hand, put it on the last
`%save_log` line. Declare it with `EXPECT-LOG: 1 ERROR ABORT CANCEL`.

## Check the Logs That Come Back

```bash
python ci/check_sas_logs.py --fix   # replaces the SAS user ID, then checks
```

- Undeclared `ERROR:` or `WARNING:`: fix the program, or add `EXPECT-LOG:` if the message is
  the lesson. Then ask for a rerun; never trim the log.
- Stale log: the program or a file it uses changed after the run. Ask for a rerun.
- Problem NOTEs (uninitialized variables, type conversions, missing values generated, MERGE
  repeats of BY values) do not fail CI. The check prints them as `review:` lines; report each one
  unless the program's `EXPECTED LOG:` header names it.
- Read the PASS/FAIL lines of tests and report them to the user as they are.
