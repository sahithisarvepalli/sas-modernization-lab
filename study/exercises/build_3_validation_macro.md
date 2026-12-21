# Build 3: One Validation Macro With mode=ABORT|WARN

**Goal:** replace `%ASSERT_ROWCOUNT` (`pipeline_config.sas`) and `%validate_dataset`
(`src/macros/validation.sas`) with one macro that checks existence and row count and either
stops or warns.

**Why it matters:** two macros that do almost the same thing drift apart and confuse callers.
One well-parameterized macro is the core skill of a shared macro library. Revision topics:
[05](../revision/05_macro_design_and_scope.md), [09](../revision/09_validation.md). Read
[production readiness notes](../production_notes/production_readiness.md) first.

## Hints

1. Keyword parameters: `ds=`, `min=`, `max=` (blank means no upper limit), `mode=ABORT`,
   `label=`. Validate `mode` itself.
2. Use `NLOBS`. Handle `-1` (views) with a fallback count.
3. Close what you open on every path.
4. Keep `%AUDIT_LOG` as the single place that writes results.
5. Keep a thin `%ASSERT_ROWCOUNT` wrapper that calls the new macro, so the ingest, clean and ACA-rules programs do not
   change in the same commit. Or change the callers in a separate commit.

## Acceptance Criteria

- [ ] One macro, documented with the `Purpose:`, `Inputs:`, `Outputs:`, `Usage:` header.
- [ ] All internal macro variables are `%local`.
- [ ] `mode=WARN` logs and continues; `mode=ABORT` logs and stops; any other value is an error.
- [ ] Works on a dataset, a view, and a missing dataset (write down what each should do).
- [ ] No duplicate validation macro left.
- [ ] `python ci/check_sas_static.py` passes.

**Suggested commit message:** `macros: merge row-count validators into %validate_ds with mode=ABORT|WARN`
