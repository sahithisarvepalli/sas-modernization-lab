# What to Check When You Run Each Example

Run the example, then compare its log and output with these points. How to run one:
[README.md](README.md#how-to-run).

## e01

[What the PDV holds at each step](e01_pdv_compile_vs_execute.sas)

- One `Invalid data for hours` NOTE for M0005 with a dump that shows `input_error=1 _ERROR_=1`.
- Eleven `>> top` lines and ten `>> bottom` lines.
- The PROC COMPARE shows `loop_n` unequal and no other differences.

## e02

[Running paid-to-date per claimant](e02_running_paid_to_date.sas)

- C100 runs 250, 174.5, 250, 370; C200 ends at 101599 with `suspect_amt=1` on 99,999.
- `EX_COMPARE_OK` passes. If you see a format or length note there, read which attribute differs.

## e03

[Latest coverage record per member](e03_latest_coverage_record.sas)

- Way A and Way B both keep recs 2, 5, 9 and 8.
- PROC SORT NOTEs: 5 duplicate-key rows deleted for Way B, 1 and 2 duplicate rows for the
  two `NODUPRECS` sorts.

## e04

[Premiums with missing months](e04_missing_values_premiums.sas)

- One "Missing values were generated" NOTE pointing at the `q_total_plus` line. If it also
  points at another line, find out which function produced it.
- `m1_is_dot` is 0 and `m1_missing` is 1 for M004.

## e05

[Twelve monthly hours: impute and cap](e05_arrays_impute_and_cap.sas)

- The printed rows are E003, E007, E011, E015 and E018.
- The counts compare passes: 1 negative, 2 capped, 3 imputed, 1 all-missing.

## e06

[Wide monthly hours to long and back](e06_transpose_wide_long.sas)

- Long tables have 60 rows; all three PROC COMPAREs pass.
- The column order of `E06_WIDE_A` puts `hrs1`-`hrs12` before `emp_id`. That is expected.

## e07

[Dates arriving as text](e07_text_dates_intck_intnx.sas)

- `>> demo ... disc=1 cont=0`.
- Two rejects (M06, M07). If M06 (`1988-02-30`) parses to a date in your release, the reject
  check fails: note what `ANYDTDTE.` returned and tell me.
- M04's `anniv_1` is 2025-02-28 and `age_disc` is one more than `age_c`.

## e08

[Character cleanup of names and IDs](e08_character_cleanup.sas)

- Rec 3's last name is "Smith", with no trailing tab.
- One duplicate ID (EM0000123, two rows).

## e09

[Plan codes to descriptions and age bands](e09_formats_cntlin.sas)

- The CNTLIN `PROC FORMAT` writes "Format $PLANDS has been output."
- M02 shows "Health Maintenance Org" in the decoded table but "Unknown plan" in the
  print-time version, because the print-time format sees `hmo`.

## e10

[Split one feed into valid and reject](e10_split_valid_reject.sas)

- Valid: M01, M02 (rec 2), M08. Rejects: 8 rows, one per planted problem.
- `>> reconcile PASS e10: n_in=11 n_valid=3 n_reject=8`.

## e11

[Members to enrollments](e11_merge_in_flags.sas)

- 5 matched, 2 with no enrollment, 2 orphans; the SQL compare passes.

## e12

[Dependents to elections, both sides repeat](e12_many_to_many_merge.sas)

- One many-to-many NOTE; MERGE gives 9 rows and SQL 10.

## e13

[Same-named columns overwriting in a merge](e13_merge_overwrite_trap.sas)

- The naive table shows TERMINATED for M02 and ACTIVE for M04.
- 4 rows need review in the fixed table.

## e14

[Plan lookup on a large claims table](e14_hash_lookup.sas)

- 18 unmatched claims at 200 rows; 37 distinct claimants; both compares pass.
- Set `E14_N_ROWS` to 1000000 with `options fullstimer;` and compare the three lookup steps.

## e15

[Dedup claims in one pass without sorting](e15_hash_dedup_hiter.sas)

- 6 first, 6 last, 3 open; both compares pass.

## e16

[Coverage on the date of service](e16_sql_range_join.sas)

- 9 joined rows; C4 has 2 matches; C5, C6 and C8 have 0; one overlap (M02).

## e17

[Stacking monthly files](e17_stack_monthly_files.sas)

- One WARNING from the FORCE step, naming adj_reason.
- 12 rows both ways; the compare passes.

## e18

[Claims by plan and month](e18_means_summary_sql.sas)

- The `_TYPE_=0` row shows `n_claims=58`; the e18 PASS line confirms the gap equals the two
  blank-plan claims.

## e19

[Enrollment counts with missing tiers](e19_freq_missing_levels.sas)

- Without MISSING: 4 levels, 35 rows counted. With MISSING: 5 levels, 40 rows.
- 15 cells with SPARSE, including HDHP-EC with COUNT=0.

## e20

[Employer FTE report](e20_sql_fte_report.sas)

- Both compares pass. Look at which employers pass the threshold and check one by hand from
  the printed FTE table.

## e21

[Why is this join slow?](e21_sql_method_indexes.sas)

- The `_METHOD` trees for JOIN_1 and JOIN_2. Write down what each chose.
- The INFO line for the indexed WHERE (raise `E21_N_MEMBERS` if it does not appear).

## e22

[Same report for each client](e22_macro_lists_loops.sas)

- The list built by `INTO ... SEPARATED BY` and the `SQLOBS` count in the log.
- One report table per client (3, 2 and 2 rows), and PASS lines showing the SQL list, the
  SQL series and the SYMPUTX series agree.

## e23

[Unresolved or stale after SYMPUTX](e23_symputx_timing_call_execute.sas)

- The SYMGET NOTE in step 2a shows the count in the same step.
- The `+` lines after each CALL EXECUTE step, and EARLY rows with a blank count.

## e24

[Scope bug in nested macros](e24_macro_scope.sas)

- The bad driver logs one month; the good driver logs three.
- The `%PUT _LOCAL_` listing and the `local: 1` note in the caller.

## e25

[Names with &, %, commas, quotes](e25_macro_quoting.sas)

- Every `>> e25` line shows the name exactly, with no WARNING above it.
- The four length checks pass.

## e26

[Debug a generated program](e26_debug_generated_code.sas)

- The saved file path printed in the title, and its lines in the PROC PRINT.
- The `%INCLUDE` rerun gives the same row counts.

## e27

[Validation macro, WARN or ABORT](e27_validate_ds_mode.sas)

- Two `>> e27 expected` NOTEs, each followed by one WARNING.
- Four PASS lines in step 3.
- Try WHAT BREAKS IT 4a last, on its own.

## e28

[Code from a rules table](e28_rules_driven_codegen.sas)

- The `+` lines after the CALL EXECUTE step show the generated DATA step.
- MPRINT shows the same IF statements from the SQL method.
- Five failure rows, and PROC COMPARE PASS.

## e29

[Fail early on bad parameters](e29_fail_early_params.sas)

- The January summary has three plans.
- Three `NOTE: [e29_summary]` lines, one for each wrong call, and no ERROR.
- Five PASS lines in step 3.

## e30

[Read less](e30_where_if_keep_obs.sas)

- The FULLSTIMER lines for the WHERE and IF steps, and for KEEP= vs the KEEP statement (raise
  `E30_N_ROWS` to see a difference).
- The MERGE with WHERE= printout shows M2 and M4 with blank claim columns.

## e31

[Table size and sort settings](e31_compress_buffers_sort.sas)

- The compression NOTE for `E31_CHAR` and the printed size table.
- Both PROC COMPARE checks pass.

## e32

[Indexes](e32_indexes_idxwhere.sas)

- The INFO lines for the IDXWHERE=YES step and the BY step.
- The last PASS line: the rebuilt table has 0 indexes.

## e33

[Pass-through to a database](e33_pass_through_pattern.sas)

- The `>> e33 database part skipped` NOTE and the reference result of 3 plans.
- If you have a database: fill in the connection, set `E33_HAVE_DB=1`, and read the SASTRACE
  lines.

## e34

[A load you can run twice](e34_rerun_safe_control_table.sas)

- The control table printout: three SUCCESS rows and one SKIPPED row.
- The history total is 480 after the forced reload.

## e35

[Restatement with audit trail](e35_restatement_audit.sas)

- The audit printout: PPO and HDHP CHANGED, EPO NEW, HMO absent.
- The published table has 6 rows, 4 of them current.

## e36

[Call a REST API safely](e36_proc_http_json.sas)

- The JSON libname contents list shows `ROOT` and `ALLDATA`.
- The PROC HTTP NOTE shows status 200, and the echo check finds `plan=PPO`.

## e37

[Prove the new program matches](e37_proc_compare_parity.sas)

- The second PROC COMPARE report lists P04 and P05 and only P02 as a value difference.
- SYSINFO=4320 decoded into four flags.

## e38

[Reconcile counts and totals](e38_reconcile_counts_totals.sas)

- The reconciliation printout: six checks, all PASS.
- The PROC SORT NOTE about one duplicate.

## e39

[Formatted Excel report](e39_ods_excel_report.sas)

- Download the workbook from the Server Files panel: bold plan totals, grey grand total,
  highlighted months, frozen header row, filters.
- The grand total PASS lines.

## e40

[Read CSV and Excel files](e40_import_csv_xlsx.sas)

- PROC IMPORT's generated DATA step in the log: `member_code` read with `$` and a length of 5.
- The two XLSX reads give 30 rows each and agree.

## e41

[Review a junior's program](e41_review_junior_program.sas)

- Four plans in the January summary, including `UNKN`, and C5 in the orphan table.
- The `>> e41` reconciliation NOTE: 5 claims, 510.00 paid = 470.00 + 40.00.
