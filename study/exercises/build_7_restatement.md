# Build 7: Late-Correction (Restatement) Path With Audit Trail

**Goal:** when a corrected source file arrives for a month already reported, re-run that month,
compare old and new GOLD outputs, and keep both versions with a record of what changed.

**Why it matters:** late corrections are normal in benefits, insurance, and finance reporting.
This shows validation (`PROC COMPARE`) and audit thinking. Revision topic: [09](../revision/09_validation.md).

## Hints

1. Version the output: keep the prior GOLD dataset (for example with a run ID suffix or a
   `VERSION` column) before overwriting.
2. `PROC COMPARE` with `ID` on the key; save differences with `OUT=` and `OUTNOEQUAL`.
3. Record the restatement in the audit log or control table: who, when, which period, how many
   rows changed.
4. Decide what downstream reports should show: latest only, or latest with a "restated" flag.

## Acceptance Criteria

- [ ] A corrected input for one month changes only that month's GOLD rows.
- [ ] The previous version is still available.
- [ ] A differences dataset lists each changed key and field.
- [ ] `&SYSINFO` from `PROC COMPARE` is captured in the audit log.
- [ ] A short README section explains the flow, written as a mini spec (use the
      [spec template](../../docs/templates/technical_spec.md)).

**Suggested commit message:** `gold: restatement path with versioned output and PROC COMPARE audit`
