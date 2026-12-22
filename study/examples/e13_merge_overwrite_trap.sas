/* EXAMPLE  : e13 - Same-named columns overwriting in a merge
 * SCENARIO : Practice scenario on synthetic data. The benefits member table
 *            and the payroll status table both carry STATUS and UPDATED_DT.
 *            A merge to compare them quietly keeps only one of each.
 * TOPIC    : Non-key variable overwrite in MERGE, RENAME= and DROP= as the
 *            fix, values retained when one side has no row
 * SKILL    : SAS Base data manipulation; debugging
 * SOURCES  : SAS 9.4 Language Reference: Concepts, "Match-Merging" (common
 *            variables), DATA Step data set options RENAME= and DROP=,
 *            documentation.sas.com.
 * REVISION : study/revision/03_combining_data.md (The Trap)
 *
 * Purpose: Show which value survives when both inputs share a non-key
 *          column, and the RENAME= pattern that keeps both.
 * Inputs:  None. Step 1 makes the input.
 * Outputs: WORK.E13_BEN, WORK.E13_PAY, WORK.E13_NAIVE, WORK.E13_FIXED,
 *          WORK.E13_MISMATCH.
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4) and submit it. It needs no other file:
 *          the SETUP block below holds the options and check macros.
 *
 * EXPECTED LOG: no ERROR, no WARNING; PASS lines from the checks.
 */

/* ---- SETUP BEGIN: copied from study/examples/_setup.sas; edit there, then run ci/sync_example_setup.py ---- */
/* pipeline_config.sas turns on MPRINT, MLOGIC and SYMBOLGEN. Here they are off so each
   example's log shows only what that example is about. Examples that teach
   macro debugging turn them on locally. COMPRESS=NO because compressing
   tiny tables only adds "increased size" NOTEs. */
options nomprint nomlogic nosymbolgen nofullstimer
        compress=no msglevel=n validvarname=v7
        nocenter nodate nonumber linesize=132 pagesize=max;
title;
footnote;

/* %str(E)RROR resolves to ERROR when the macro runs, but the source line
   echoed in the log does not contain the word, so only real failures match
   a log search for "ERROR:". pipeline_config.sas does the same with %str(W)ARN. */

/* --------------------------------------------------------------------------
   %EX_ASSERT_ROWS
   Writes PASS as a NOTE or FAIL as an ERROR. Blank max= means no upper limit.
   Usage: %EX_ASSERT_ROWS(ds=work.e01_elig_raw, min=10, max=10, label=e01 raw)
   -------------------------------------------------------------------------- */
%macro EX_ASSERT_ROWS(ds=, min=0, max=, label=);
  %local _dsid _nobs _rc _max_txt;

  %if %length(&ds.) = 0 %then %do;
    %put %str(E)RROR: [EX_ASSERT_ROWS] ds= is required.;
    %return;
  %end;
  %if %length(&label.) = 0 %then %let label = &ds.;

  %let _dsid = %sysfunc(open(&ds.));
  %if &_dsid. = 0 %then %do;
    %put %str(E)RROR: [EX_ASSERT_ROWS] &label.: cannot open &ds..;
    %return;
  %end;

  /* NLOBS counts rows not marked deleted. It is -1 for views. */
  %let _nobs = %sysfunc(attrn(&_dsid., nlobs));
  %let _rc   = %sysfunc(close(&_dsid.));

  %if &_nobs. < 0 %then %do;
    %put %str(E)RROR: [EX_ASSERT_ROWS] &label.: &ds. is a view, so count it into a table first.;
    %return;
  %end;

  /* %EVAL does not short-circuit, so a blank max= must never reach a
     comparison. Swap in the row count itself: "n > n" is always false. */
  %if %length(&max.) = 0 %then %do;
    %let _max_txt = no limit;
    %let max = &_nobs.;
  %end;
  %else %let _max_txt = &max.;

  %if &_nobs. < &min. or &_nobs. > &max. %then
    %put %str(E)RROR: [EX_ASSERT_ROWS] FAIL &label.: &_nobs. rows, expected &min. to &_max_txt..;
  %else
    %put NOTE: [EX_ASSERT_ROWS] PASS &label.: &_nobs. rows (expected &min. to &_max_txt.).;
%mend EX_ASSERT_ROWS;

/* --------------------------------------------------------------------------
   %EX_COMPARE_OK
   Call it straight after PROC COMPARE's RUN, before any other step, because
   the next step overwrites SYSINFO.
   SYSINFO is a sum of bit flags. 1-32 are attribute differences (labels,
   formats, lengths). 64 and up mean rows, variables or values differ.
   Usage: proc compare base=work.expected compare=work.actual; id key; run;
          %EX_COMPARE_OK(label=e02 totals)
   -------------------------------------------------------------------------- */
%macro EX_COMPARE_OK(label=);
  %local _rc _data_bits;
  %let _rc = &sysinfo.;
  /* 65472 = 64+128+...+32768: every flag about rows, variables or values */
  %let _data_bits = %sysfunc(band(&_rc., 65472));

  %if &_data_bits. ne 0 %then
    %put %str(E)RROR: [EX_COMPARE_OK] FAIL &label.: SYSINFO=&_rc.. Rows, variables or values differ.;
  %else %if &_rc. ne 0 %then
    %put NOTE: [EX_COMPARE_OK] PASS &label.: data matches, attribute-only differences (SYSINFO=&_rc.).;
  %else
    %put NOTE: [EX_COMPARE_OK] PASS &label.: datasets match exactly.;
%mend EX_COMPARE_OK;

/* --------------------------------------------------------------------------
   %EX_ASSERT_EQ
   Compares two short values (counts, codes, macro results) as text, or as
   integers when both are integers.
   Usage: %EX_ASSERT_EQ(actual=&n_clients., expected=3, label=e22 clients)
   -------------------------------------------------------------------------- */
%macro EX_ASSERT_EQ(actual=, expected=, label=);
  %if %superq(actual) = %superq(expected) %then
    %put NOTE: [EX_ASSERT_EQ] PASS &label.: %superq(actual);
  %else
    %put %str(E)RROR: [EX_ASSERT_EQ] FAIL &label.: got [%superq(actual)], expected [%superq(expected)];
%mend EX_ASSERT_EQ;

%put NOTE: study/examples setup loaded.;
/* ---- SETUP END ---- */

/* ==========================================================================
   1. Make the input
   Both tables have status and updated_dt, with the same lengths (see WHAT
   BREAKS IT for different lengths). M03 has no payroll row; M05 has no
   benefits row. M02 and M04 disagree on status.
   ========================================================================== */
data work.e13_ben;
  infile datalines dsd truncover;
  input member_id :$4. status :$10. updated_dt :yymmdd10.;
  format updated_dt yymmdd10.;
datalines;
M01,ACTIVE,2025-01-05
M02,ACTIVE,2025-01-05
M03,ACTIVE,2025-02-01
M04,LEAVE,2025-02-10
;
run;

data work.e13_pay;
  infile datalines dsd truncover;
  input member_id :$4. status :$10. updated_dt :yymmdd10.;
  format updated_dt yymmdd10.;
datalines;
M01,ACTIVE,2025-03-01
M02,TERMINATED,2025-03-15
M04,ACTIVE,2025-03-01
M05,ACTIVE,2025-03-20
;
run;

/* ==========================================================================
   2. The technique
   2a. Naive merge: status and updated_dt exist on both sides.
   ========================================================================== */
/* REMEMBER: In a MERGE, a non-BY column present in both datasets holds the
   value from the LAST dataset listed that has a row for that BY group. No
   NOTE, no WARNING. Rename or drop shared columns before every merge. */
data work.e13_naive;
  merge work.e13_ben work.e13_pay;
  by member_id;
run;

/* --------------------------------------------------------------------------
   2b. Fixed: rename each side's copy so both survive, then compare
   -------------------------------------------------------------------------- */
data work.e13_fixed;
  merge work.e13_ben (in=in_ben rename=(status=ben_status updated_dt=ben_upd_dt))
        work.e13_pay (in=in_pay rename=(status=pay_status updated_dt=pay_upd_dt));
  by member_id;
  length compare_result $14;
  if not in_pay then compare_result = 'NO PAYROLL';
  else if not in_ben then compare_result = 'NO BENEFITS';
  else if ben_status = pay_status then compare_result = 'MATCH';
  else compare_result = 'STATUS DIFFERS';
run;

data work.e13_mismatch;
  set work.e13_fixed;
  where compare_result ne 'MATCH';
run;

/* ==========================================================================
   3. Show the result and check it
   ========================================================================== */
title 'e13: naive merge - whose status is this?';
proc print data=work.e13_naive noobs;
run;

title 'e13: fixed merge with both sides kept';
proc print data=work.e13_fixed noobs;
run;
title;

/* In the naive table: M02 shows TERMINATED (payroll won), M03 shows ACTIVE
   (benefits only, nothing to overwrite it), M04 shows ACTIVE (payroll won
   over LEAVE). Check the two overwritten values explicitly. */
data work.e13_overwritten;
  set work.e13_naive;
  where (member_id = 'M02' and status = 'TERMINATED')
     or (member_id = 'M04' and status = 'ACTIVE');
run;
%EX_ASSERT_ROWS(ds=work.e13_overwritten, min=2, max=2, label=e13 payroll values overwrote benefits values)

/* Mismatches: M02 and M04 differ, M03 has no payroll, M05 no benefits. */
%EX_ASSERT_ROWS(ds=work.e13_mismatch, min=4, max=4, label=e13 rows needing review)

/* ==========================================================================
   4. WHAT BREAKS IT
   (a) Swap the order: merge work.e13_pay work.e13_ben; and the benefits
   values win instead. Same log, different answer. Order in the MERGE
   statement is business logic.

   (b) Different lengths for the BY variable:

     data work.e13_pay_long;
       length member_id $8;
       set work.e13_pay;
     run;
     data work.e13_broken_b;
       merge work.e13_ben work.e13_pay_long;
       by member_id;
     run;

   Log: WARNING: Multiple lengths were specified for the BY variable
        member_id by input data sets. This might cause unexpected results.
   Fix: give the key the same length on both sides first (a LENGTH
   statement in a step that rebuilds the shorter side).

   (c) Different lengths for a shared non-key column (status $6 on one
   side, $10 on the other): the length comes from the first dataset that
   defines it, so 'TERMINATED' can be cut to 'TERMIN'. Newer releases warn
   about multiple lengths; older ones may not. See debug drill 10.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e13.md)
   Q1. Both inputs to a MERGE have a column named status. Which value ends
       up in the output, and does it depend on the row?
   Q2. M03 has no payroll row. Why does the naive merge still show the
       benefits status for M03?
   Q3. How do you merge two tables to compare them column by column, and
       what other tool would you consider for that job?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
