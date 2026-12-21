# Production Readiness Notes

This is a practice pipeline on simulated data. This page lists, honestly, what the built macros
and stages would need before they could run in production. It answers the common review
question: "How is this different from a production macro library?"

## `%ASSERT_ROWCOUNT` (stage 00)

What it does: opens a dataset with `%SYSFUNC(OPEN)`, reads the row count with `ATTRN`, writes
SUCCESS or ERROR to `%AUDIT_LOG`, and stops with `%ABORT CANCEL` when the count is outside
`min`/`max`.

| Gap | Why it matters | Production version |
| --- | --- | --- |
| Uses `ATTRN(..., NOBS)` | Counts rows marked deleted; returns -1 for views and some engines | `NLOBS` (as `validation.sas` does), with a fallback `PROC SQL count(*)` when it is -1 |
| `max=99999999` default | A magic number | Leave `max` empty and skip the upper check when blank |
| Always aborts | Some checks should warn, not stop | `mode=ABORT\|WARN` ([Build 3](../exercises/build_3_validation_macro.md)) |
| Overlaps `%validate_dataset` | Two macros, two behaviours for one job | One macro ([Build 3](../exercises/build_3_validation_macro.md)) |
| Not tested | No SAS runtime in CI | A small test harness run on a SAS server, or a saspy test outside CI |

## `%AUDIT_LOG` (stage 00)

| Gap | Production version |
| --- | --- |
| Pipe-delimited text file only | Also append to a control table (run ID, step, status, counts), see [Build 5](../exercises/build_5_module_b_control_table.md) |
| A `msg` containing `\|` breaks the format | Replace or quote the delimiter before writing |
| `%put %str(W)ARN:` prints `WARN:`, which log scanners and the SAS log colours do not treat as a warning | Use `WARNING:` for real warnings |
| No job-level return code | Set `&SYSCC` on ERROR so the scheduler sees the failure |

## Pipeline-Level Findings

- Open-code `%IF ... %THEN` without `%DO`/`%END` in stage 01 (several places) and stage 02
  (`%else`). See [drill 7](../debug_drills/answers.md#7-open-code-if-without-do).
- `PROJECT_ROOT` and the `%include` paths in stages 01 to 04 come from the `PROJECT_ROOT`
  environment variable, and the static checker fails on a hardcoded root
  ([Build 1](../exercises/build_1_project_root.md)).
- `proc sort ... noduprecs` on enrollments removes only adjacent exact duplicates. Decide whether
  that is the intent ([topic 02](../revision/02_by_group_processing.md)).
- No test runs SAS code.
