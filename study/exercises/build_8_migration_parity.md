# Build 8: Healthcare Flow in SAS Then Python, With a Parity Check

**Goal:** in the separate `sas-python-migration-project` repo (currently stubs only), build one
small healthcare flow in SAS, rebuild it in Python, and prove the outputs match.

**Why it matters:** "migrated" means nothing without a parity check. Revision topics: [09](../revision/09_validation.md),
[10](../revision/10_modernization_integration.md).

## Hints

1. Pick a flow you can explain: for example, stage 02 cleaning of `plan_enrollments.csv`.
2. Map each SAS step to pandas using
   [my-learning-hub `sas/data_cleaning.md`](https://github.com/sahithisarvepalli/my-learning-hub/blob/HEAD/sas/data_cleaning.md).
   Watch the `NODUPRECS` vs. `NODUPKEY` mapping ([topic 02](../revision/02_by_group_processing.md)).
3. Parity: export both outputs to CSV with the same sort and column order, then compare in Python
   (`pandas.testing.assert_frame_equal`) or in SAS (`PROC COMPARE`).
4. Watch types: SAS dates are days since 1960-01-01; missing numeric `.` vs. `NaN`; trailing blanks
   in SAS character values.

## Acceptance Criteria

- [ ] Both versions run from a README command.
- [ ] A parity check that fails if any value differs beyond a stated tolerance.
- [ ] A table in the README mapping each SAS step to its Python equivalent.
- [ ] The repo README says what is built and what is not.

**Suggested commit message:** `parity: SAS and pandas enrollment cleaning with automated comparison`
