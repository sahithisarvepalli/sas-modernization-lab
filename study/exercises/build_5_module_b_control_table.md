# Build 5: Module B, Trigger File and Control Table With Safe Rerun

**Goal:** simulate a scheduled batch job: it starts only when a trigger file exists, records
each run in a control table, and on rerun skips steps that already succeeded for the same
business date.

**Why it matters:** this is how production batch jobs (JCL, Control-M, or any scheduler) stay
safe to rerun. Revision topic: [10](../revision/10_modernization_integration.md).

## Where

- [`sas_code/modules/module_b_modernization_simulation/main.sas`](../../sas_code/modules/module_b_modernization_simulation/main.sas)

## Hints

1. `%SYSFUNC(FILEEXIST(path))` checks for the trigger.
2. Control table columns to consider: run ID, business date, step, status, row count, start
   and end datetime, message.
3. Before each step, look up the control table: if this step already succeeded for this
   business date, skip it and log that.
4. On failure, write status FAILED and set `&SYSCC` so a scheduler would see a non-zero code.
5. Update rows with `PROC SQL UPDATE` or a `MODIFY` step; think about what happens if two runs
   start at once (say it in the README; you do not need to solve it).

## Acceptance Criteria

- [ ] No trigger file: the job logs a clear message and ends without running steps.
- [ ] First run: every step recorded as SUCCESS with counts.
- [ ] Forced failure in step 2, then rerun: step 1 is skipped, step 2 and later run.
- [ ] The control table can be read by a person: one row per step per run.
- [ ] Module README explains the rerun rule in plain words.

**Suggested commit message:** `module-b: trigger file, control table, and safe rerun`
