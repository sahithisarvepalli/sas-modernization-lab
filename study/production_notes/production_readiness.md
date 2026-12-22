# Production Readiness Notes

This is a practice pipeline on simulated data. This page lists, honestly, what the built macros
and stages would need before they could run in production. It answers the common review
question: "How is this different from a production macro library?"

## `%validate_ds` and `%ASSERT_ROWCOUNT`

What it does: `%validate_ds` in [`macros/validation.sas`](../../src/macros/validation.sas)
checks that a dataset or view exists and that its row count is inside `min`/`max`. It counts with
`ATTRN(NLOBS)`, or `PROC SQL count(*)` for a view, writes to `%AUDIT_LOG` when `pipeline_config.sas` is loaded,
and either warns (`mode=WARN`) or stops with `%ABORT CANCEL` (`mode=ABORT`). `%ASSERT_ROWCOUNT` in
`pipeline_config.sas` is now a thin wrapper that calls it with `mode=ABORT` ([Build 3](../exercises/build_3_validation_macro.md)).

| Gap | Why it matters | Production version |
| --- | --- | --- |
| Not run in CI | No SAS runtime in CI | [`tests/test_validate_ds.sas`](../../tests/test_validate_ds.sas) is run by hand in SAS OnDemand; a saved log would make it reviewable |
| Counts only | Row counts miss bad keys and nulls | Add `key=` and a null limit, as example [e27](../examples/e27_validate_ds_mode.sas) does |
| `%AUDIT_LOG` prints `WARN:` for errors and warnings | Log scanners only see `ERROR:` and `WARNING:` | `%validate_ds` also writes its own `ERROR:` or `WARNING:` line; fixing `%AUDIT_LOG` is below |

## `%AUDIT_LOG` (`pipeline_config.sas`)

| Gap | Production version |
| --- | --- |
| Pipe-delimited text file only | Also append to a control table (run ID, step, status, counts), see [Build 5](../exercises/build_5_module_b_control_table.md) |
| A `msg` containing `\|` breaks the format | Replace or quote the delimiter before writing |
| `%put %str(W)ARN:` prints `WARN:`, which log scanners and the SAS log colours do not treat as a warning | Use `WARNING:` for real warnings |
| No job-level return code | Set `&SYSCC` on ERROR so the scheduler sees the failure |

## Pipeline-Level Findings

- Fixed: open-code `%IF ... %THEN` without `%DO`/`%END` in `ingest_raw_to_bronze.sas` and
  `clean_bronze_to_silver.sas` hung the first run through SASPy. The static check now fails on it.
  See [drill 7](../debug_drills/answers.md#7-open-code-if-without-do).
- `PROJECT_ROOT` and the `%include` paths in the pipeline programs come from the `PROJECT_ROOT`
  environment variable, and the static checker fails on a hardcoded root
  ([Build 1](../exercises/build_1_project_root.md)).
- `proc sort ... noduprecs` on enrollments removes only adjacent exact duplicates. Decide whether
  that is the intent ([topic 02](../revision/02_by_group_processing.md)).
- No test runs SAS code.
