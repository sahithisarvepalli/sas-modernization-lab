# Worked SAS Examples

Runnable examples, one technique each, built on benefits and insurance practice scenarios.
Every example makes its own synthetic data (10 to 60 rows, a few bad on purpose), runs the
technique, checks the result, shows a commented-out broken version with its log message, and
ends with three questions to check yourself. Model answers are in [`answers/`](answers/).

All scenarios are practice scenarios on synthetic data. None of this is employer or client
code, layout or numbers.

## How to Run

Each example is a single file. Nothing else is needed: no repo checkout, no `%include`, no
libname, no input files.

1. In SAS OnDemand for Academics, open SAS Studio, then **New SAS Program**.
2. Paste the contents of one `eNN_*.sas` file, or open it from your copy of the repo (see
   [Using this repo in SAS OnDemand](../../docs/SAS_ONDEMAND.md)).
3. Submit the whole program (F3). Everything it makes goes to `WORK`.
4. Read the log against the **EXPECTED LOG** line in the header. Check results appear as
   `NOTE: [EX_ASSERT_ROWS] PASS ...` or `NOTE: [EX_COMPARE_OK] PASS ...`; a failed check is
   an `ERROR:` line with `FAIL`.

The SETUP block near the top of each file sets quiet options and defines three log-only
checks:

- `%EX_ASSERT_ROWS(ds=, min=, max=, label=)`: same parameters as `%ASSERT_ROWCOUNT` in
  `pipeline_config.sas`, but it only writes to the log and never stops the session.
- `%EX_COMPARE_OK(label=)`: call right after `PROC COMPARE`; it reads `SYSINFO`.
- `%EX_ASSERT_EQ(actual=, expected=, label=)`: two short values are equal.

The block is copied from [`_setup.sas`](_setup.sas). To change it, edit `_setup.sas` and run
`python ci/sync_example_setup.py`; the static checker fails if any copy drifts.

`pipeline_config.sas` is not used: it needs the repo uploaded and `PROJECT_ROOT` set, and `%AUDIT_LOG`
writes a file under it. The examples stay single files that run with nothing else.

CI has no SAS. The static checker (`python ci/check_sas_static.py`) covers this
folder for header tags, absolute libnames, shell-execution patterns and SETUP block drift
only. Proof that an example runs is its saved log; see [Saved logs](#saved-logs).

## Saved Logs

A program's log is saved under `results/logs/` at the same path as the program:
`study/examples/e17_stack_monthly_files.sas` has its log at
`results/logs/study/examples/e17_stack_monthly_files.log`. Commit the log with the program it
belongs to. This works for any `.sas` file in the repo, not only the examples. CI
(`python ci/check_sas_logs.py`) fails when a saved log:

- has an `ERROR:` or `WARNING:` line that the program does not declare;
- was made from other code, or stops before its `END` line;
- still has your SAS OnDemand user ID in it;
- has no program at the matching path;
- sits beside its program instead of under `results/logs/`.

An example with no log fails the check too, so an example that never ran cannot merge. Echoed source lines start with a line number, so
`%put %str(E)RROR: ...;` in the code never counts; only real output does.

**Saving logs.** Run `make sas-run`
([steps](../../docs/SAS_ONDEMAND.md#run-from-your-computer)); it runs every example without a good
log and commits the logs. By hand: put the repo in your SAS OnDemand home with
[`get_repo.sas`](../../ondemand/get_repo.sas) ([steps](../../docs/SAS_ONDEMAND.md)), open
[`save_logs.sas`](../../ondemand/save_logs.sas) in SAS Studio and submit it. It runs every
example and writes each log under `results/logs/`. To run one program, change its last line
to, for example, `%save_log(study/examples/e17_stack_monthly_files)`. Then submit
[`zip_results.sas`](../../ondemand/zip_results.sas), download `sas-lab-results.zip` from your
home folder and run `unzip -o sas-lab-results.zip` at the top of your clone; every log lands
under `results/logs/`. Commit them. The pre-commit hook replaces your user ID;
without the hook, run `python ci/check_sas_logs.py --fix`.

**Declaring a lesson's warning.** When an example teaches a warning or error on purpose, add a
line to its header with how many times it appears and text from the message's first line:

```text
 * EXPECT-LOG: 1 WARNING adj_reason
 * EXPECT-LOG: 2 WARNING [e27_validate_ds]
```

e17 and e27 declare theirs from their `EXPECTED LOG` notes; check the text against their first
real logs.

## Exploring

Once an example runs clean, change it and predict the log before you submit:

- Edit the DATALINES or the planted bad values in step 1. The checks in step 3 should catch
  it; if they do not, work out why.
- Uncomment the WHAT BREAKS IT block and submit just that part (highlight it, then F3).
  Compare the real log message with the one in the comment.
- Turn on `options mprint mlogic symbolgen;` and rerun a check macro to see how it resolves.
- Examples only write `WORK` tables named `eNN_...` (plus e09's formats in `WORK.FORMATS`), so you can run several in one session
  without clashes. `e04` sets `missing W;`, which stays on for the rest of the session.

## File Layout

```text
1. Make the input (DATA step, with bad rows)
2. The technique, with short "why" comments
3. Show the result (small PROC PRINT) and a check (%EX_ASSERT_ROWS or PROC COMPARE)
4. WHAT BREAKS IT: a commented-out broken version and the log message it gives
5. CHECK YOURSELF: 3 questions (answers in answers/eNN.md)
6. MY REAL-WORK LINK: one line for you to fill in
```

Points worth memorising are marked `REMEMBER:` in a comment next to the code
they explain. To revise just those, search the folder:

```sh
grep -n "REMEMBER:" study/examples/*.sas
```

In SAS Studio, use **Edit > Find** on `REMEMBER:` inside an open example.

## Index

### Group A: DATA Step Core

| # | Title | Topic | Scenario | Skill | Questions |
| --- | --- | --- | --- | --- | --- |
| e01 | [What the PDV holds at each step](e01_pdv_compile_vs_execute.sas) | Compile vs execute, `PUT _ALL_`, `_N_`, `_ERROR_`, `IF 0 THEN SET` | Monthly eligibility file | Data manipulation; debugging | [answers](answers/e01.md) |
| e02 | [Running paid-to-date per claimant](e02_running_paid_to_date.sas) | `RETAIN`, sum statement, `FIRST.` reset | Claims payments with reversals | Data manipulation | [answers](answers/e02.md) |
| e03 | [Latest coverage record per member](e03_latest_coverage_record.sas) | `LAST.` vs `NODUPKEY` + `DUPOUT=` vs `NODUPRECS`, tie-breaks | Coverage feed with resends | Data manipulation | [answers](answers/e03.md) |
| e04 | [Premiums with missing months](e04_missing_values_premiums.sas) | Missing propagation, `SUM()` vs `+`, `COALESCE`/`COALESCEC`, `.W`, `CALL MISSING` | Quarterly premiums | Data manipulation | [answers](answers/e04.md) |
| e05 | [Twelve monthly hours: impute and cap](e05_arrays_impute_and_cap.sas) | Arrays, `DIM()`, `_TEMPORARY_` | Payroll hours extract | Data manipulation | [answers](answers/e05.md) |
| e06 | [Wide monthly hours to long and back](e06_transpose_wide_long.sas) | `PROC TRANSPOSE` both ways vs array + `OUTPUT` and `DO UNTIL(LAST.)` | Hours file for a client deliverable | Data manipulation | [answers](answers/e06.md) |
| e07 | [Dates arriving as text](e07_text_dates_intck_intnx.sas) | `ANYDTDTE.`, `??`, `DATESTYLE=`, `INTCK` discrete vs `'C'`, `INTNX` `'b'`/`'e'`/`'s'` | Member DOB and hire dates | Data manipulation | [answers](answers/e07.md) |
| e08 | [Character cleanup of names and IDs](e08_character_cleanup.sas) | `STRIP`, `COMPBL`, `COMPRESS` modifiers, `PRXMATCH`, `PROPCASE`, `CATX` | Member roster | Data manipulation | [answers](answers/e08.md) |
| e09 | [Plan codes to descriptions and age bands](e09_formats_cntlin.sas) | `PROC FORMAT` `VALUE`/`INVALUE`, `CNTLIN=` with OTHER, `PUT` vs `INPUT` | Enrollment decode | Data manipulation; workflow automation | [answers](answers/e09.md) |
| e10 | [Split one feed into valid and reject](e10_split_valid_reject.sas) | Multiple `OUTPUT`, `SELECT`/`WHEN`, reject reasons, `NOBS=` reconcile | Enrollment load | Data manipulation; workflow automation | [answers](answers/e10.md) |

### Group B: Combining Data

| # | Title | Topic | Scenario | Skill | Questions |
| --- | --- | --- | --- | --- | --- |
| e11 | [Members to enrollments](e11_merge_in_flags.sas) | `MERGE` with `IN=`: inner, left and anti joins in one pass | Member master and enrollment feed | Data manipulation | [answers](answers/e11.md) |
| e12 | [Dependents to elections, both sides repeat](e12_many_to_many_merge.sas) | Many-to-many `MERGE` (the NOTE, wrong result) vs `PROC SQL` | Coverage roster | Data manipulation; debugging | [answers](answers/e12.md) |
| e13 | [Same-named columns overwriting in a merge](e13_merge_overwrite_trap.sas) | Overwrite trap, `RENAME=`, BY-variable length WARNING | Benefits vs payroll status | Data manipulation; debugging | [answers](answers/e13.md) |
| e14 | [Plan lookup on a large claims table](e14_hash_lookup.sas) | Hash `FIND`/`CHECK`/`REF`, `MULTIDATA`; hash vs format vs SQL | Claims enrichment | Data manipulation; optimize | [answers](answers/e14.md) |
| e15 | [Dedup claims in one pass without sorting](e15_hash_dedup_hiter.sas) | Hash `ADD`/`REPLACE`/`OUTPUT`, `HITER` | Claims resends | Data manipulation; optimize | [answers](answers/e15.md) |
| e16 | [Coverage on the date of service](e16_sql_range_join.sas) | `PROC SQL` range join, open-ended spans, match counts, overlaps | Claims to coverage spans | Data manipulation | [answers](answers/e16.md) |
| e17 | [Stacking monthly files](e17_stack_monthly_files.sas) | `SET` data set lists, `INDSNAME=`, `PROC APPEND` and `FORCE` | Monthly premium extracts | Data manipulation; workflow automation | [answers](answers/e17.md) |

### Group C: PROC SQL and Summaries

| # | Title | Topic | Scenario | Skill | Questions |
| --- | --- | --- | --- | --- | --- |
| e18 | [Claims by plan and month](e18_means_summary_sql.sas) | `PROC MEANS`/`SUMMARY` vs SQL `GROUP BY`; `CLASS` vs `BY`; `NWAY`, `_TYPE_`, `MISSING` | Claims by plan and month | Data manipulation (summaries) | [answers](answers/e18.md) |
| e19 | [Enrollment counts with missing tiers](e19_freq_missing_levels.sas) | `PROC FREQ` `MISSING` vs `MISSPRINT`, `OUT=`, `SPARSE`, `NLEVELS` | Enrollment counts | Data manipulation; validation | [answers](answers/e19.md) |
| e20 | [Employer FTE report](e20_sql_fte_report.sas) | SQL `CASE`, `CALCULATED`, `HAVING`, subqueries, `COALESCE` | Employer FTE count | Data manipulation (SQL) | [answers](answers/e20.md) |
| e21 | [Why is this join slow?](e21_sql_method_indexes.sas) | `_METHOD`, `MSGLEVEL=I`, indexes, Cartesian NOTE | Nightly join tuning | Debug and optimize | [answers](answers/e21.md) |

### Group D: Macros

| # | Title | Topic | Scenario | Skill | Questions |
| --- | --- | --- | --- | --- | --- |
| e22 | [Same report for each client](e22_macro_lists_loops.sas) | `%LET` vs `SYMPUTX` vs `INTO`; lists, `%DO`, `%SCAN`, `&&` | Report per client | Macro development; automation | [answers](answers/e22.md) |
| e23 | [Unresolved or stale after SYMPUTX](e23_symputx_timing_call_execute.sas) | Compile vs run time; `SYMGET`; `CALL EXECUTE` with `%NRSTR` | Count then reuse | Macro development; debugging | [answers](answers/e23.md) |
| e24 | [Scope bug in nested macros](e24_macro_scope.sas) | `%LOCAL`/`%GLOBAL`, `%SYMEXIST`, returning a value | Monthly driver loop | Macro development; debugging | [answers](answers/e24.md) |
| e25 | [Names with &, %, commas, quotes](e25_macro_quoting.sas) | `%STR`, `%NRSTR`, `%BQUOTE`, `%SUPERQ`, `SYMGET` | Client names in titles | Macro development | [answers](answers/e25.md) |
| e26 | [Debug a generated program](e26_debug_generated_code.sas) | `MPRINT`, `MLOGIC`, `SYMBOLGEN`, `MFILE` (writes to `ODA_HOME`) | Per-plan extracts | Debug and optimize | [answers](answers/e26.md) |
| e27 | [Validation macro, WARN or ABORT](e27_validate_ds_mode.sas) | Parameter checks, views, `%SYSEVALF`, `%ABORT CANCEL` | Stage output checks | Macro development; validation | [answers](answers/e27.md) |
| e28 | [Code from a rules table](e28_rules_driven_codegen.sas) | `CALL EXECUTE` vs `INTO` + `%DO`; `%SUPERQ`, `%UNQUOTE` | Data-quality rules | Workflow automation | [answers](answers/e28.md) |
| e29 | [Fail early on bad parameters](e29_fail_early_params.sas) | Guard clauses, `EXIST`, `VARNUM`, `%RETURN`, status variable | Shared summary macro | Macro development | [answers](answers/e29.md) |

### Group E: Performance and Production

| # | Title | Topic | Scenario | Skill | Questions |
| --- | --- | --- | --- | --- | --- |
| e30 | [Read less](e30_where_if_keep_obs.sas) | `WHERE` vs `IF` (and in a `MERGE`), `KEEP=`, `OBS=`/`FIRSTOBS=`, `FULLSTIMER` | Nightly paid-claims extract | Debug and optimize | [answers](answers/e30.md) |
| e31 | [Table size and sort settings](e31_compress_buffers_sort.sas) | `COMPRESS=`, `BUFSIZE=`, `BUFNO=`, `SORTSIZE=`, `TAGSORT` | Wide member table | Debug and optimize | [answers](answers/e31.md) |
| e32 | [Indexes](e32_indexes_idxwhere.sas) | Simple and composite indexes, `IDXWHERE=`, `IDXNAME=`, lost on rebuild | Member lookups | Debug and optimize | [answers](answers/e32.md) |
| e33 | [Pass-through to a database](e33_pass_through_pattern.sas) | Explicit and implicit pass-through, `SASTRACE` (pattern only; needs a database) | Monthly database summary | Integration | [answers](answers/e33.md) |
| e34 | [A load you can run twice](e34_rerun_safe_control_table.sas) | Delete-then-insert, control table, skip and force | Daily claims load | Workflow automation | [answers](answers/e34.md) |
| e35 | [Restatement with audit trail](e35_restatement_audit.sas) | Versions and current flag, `FULL JOIN` diff, audit rows | Restating January totals | Data manipulation; documentation | [answers](answers/e35.md) |
| e36 | [Call a REST API safely](e36_proc_http_json.sas) | JSON libname; `PROC HTTP` `TIMEOUT=`, status check (live call needs internet; writes to `ODA_HOME`) | Claims feed from a service | Integration | [answers](answers/e36.md) |

### Group F: Validation, Reporting and Review

| # | Title | Topic | Scenario | Skill | Questions |
| --- | --- | --- | --- | --- | --- |
| e37 | [Prove the new program matches](e37_proc_compare_parity.sas) | `PROC COMPARE` `ID`, `CRITERION=`, `OUT=`, decoding `SYSINFO` | Legacy vs rewritten report | Validation | [answers](answers/e37.md) |
| e38 | [Reconcile counts and totals](e38_reconcile_counts_totals.sas) | Header and trailer records, control totals, reconciliation table | Monthly claims file | Validation | [answers](answers/e38.md) |
| e39 | [Formatted Excel report](e39_ods_excel_report.sas) | `ODS EXCEL`, `PROC REPORT` `COMPUTE`, `CALL DEFINE`, `OUT=` (writes to `ODA_HOME`) | Paid claims workbook | Reporting; documentation | [answers](answers/e39.md) |
| e40 | [Read CSV and Excel files](e40_import_csv_xlsx.sas) | `PROC IMPORT` `GUESSINGROWS=`, DATA step `INFILE`, `DBMS=XLSX`, `LIBNAME XLSX` (writes to `ODA_HOME`) | Client member list | Integration | [answers](answers/e40.md) |
| e41 | [Review a junior's program](e41_review_junior_program.sas) | Code review findings, rewrite with checks, [filled tech spec](e41_tech_spec.md) | Monthly paid by plan | SME and mentoring; documentation | [answers](answers/e41.md) |

### Group G: SAS 9.4 Languages That Also Run on Viya

DS2 and FedSQL are part of Base SAS 9.4 and also run in CAS. Neither replaces the DATA step or
`PROC SQL` for everyday work.

| # | Title | Topic | Scenario | Skill | Questions |
| --- | --- | --- | --- | --- | --- |
| e42 | [Price claims in parallel](e42_ds2_packages_threads.sas) | `PROC DS2` packages, methods and threads; partial totals; `BY` without a sort; `DECIMAL` | Plan share of each claim | Data manipulation; optimize | [answers](answers/e42.md) |
| e43 | [Rewrite a PROC SQL summary in FedSQL](e43_fedsql_vs_proc_sql.sas) | `PROC FEDSQL` quotes and `%TSLIT`, no remerge, `LIMIT`, `ANSIMODE` and missing values | Paid by plan | Data manipulation (SQL); validation | [answers](answers/e43.md) |

### Group H: Debug Drills

Short broken snippets in [`../debug_drills/drills.md`](../debug_drills/drills.md), with answers in
[`../debug_drills/answers.md`](../debug_drills/answers.md). Predict the log first, then run.

| Drill | Bug | Log clue | Related example |
| --- | --- | --- | --- |
| 1 | Accumulator without `RETAIN` | Missing values generated | [e02](e02_running_paid_to_date.sas) |
| 2 | Many-to-many `MERGE` | Repeats of BY values | [e12](e12_many_to_many_merge.sas) |
| 3 | `WHERE` on a new variable | Variable is not on file | [e30](e30_where_if_keep_obs.sas) |
| 8 | `BY` without a sort | BY variables are not properly sorted | [e32](e32_indexes_idxwhere.sas) |
| 9 | Numeric to character | Numeric values have been converted | [e08](e08_character_cleanup.sas) |
| 10 | Length from the first `SET` | Multiple lengths were specified | [e17](e17_stack_monthly_files.sas) |
| 11 | `%EVAL` with decimals | A character operand was found | [e27](e27_validate_ds_mode.sas) |
| 12 | Unresolved macro reference | Apparent symbolic reference | [e22](e22_macro_lists_loops.sas) |
| 13 | Unbalanced quote in a macro call | None: the session stops answering | [e25](e25_macro_quoting.sas) |
| 14 | Hash data variable not in the PDV | Undeclared data symbol | [e14](e14_hash_lookup.sas) |

Drills 4 to 6 (macro scope, quoting, timing) go with e24, e25 and e23; drill 7 is a finding in
this repo's `ingest_raw_to_bronze.sas`.

## Related

- Topic notes: [`../revision/`](../revision/). Each example header links its revision page.
- Build exercises: [`../exercises/`](../exercises/). Examples show a pattern in WORK; the
  builds wire it into the pipeline and are yours to write.
