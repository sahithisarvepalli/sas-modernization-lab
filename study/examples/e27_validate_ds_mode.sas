/* EXAMPLE  : e27 - A reusable validation macro with a WARN or ABORT mode
 * SCENARIO : Practice scenario on synthetic data. Every stage of a monthly
 *            claims job should check its output the same way: does the table
 *            exist, is the row count in range, are keys filled in. Early
 *            stages only warn; the final stage must stop the job.
 * TOPIC    : Keyword parameters with defaults, validating parameters,
 *            %SYSFUNC(EXIST), counting a view, %SYSEVALF for decimals,
 *            %ABORT CANCEL, a global status for the caller
 * SKILL    : Macro development; workflow automation; data quality
 * SOURCES  : SAS 9.4 Macro Language: Reference (%SYSEVALF, %ABORT, %RETURN,
 *            %SYSFUNC), SAS 9.4 Functions and CALL Routines (EXIST),
 *            documentation.sas.com.
 * REVISION : study/revision/05_macro_design_and_scope.md; debug drill 11
 *
 * Purpose: Build one validation macro with clear parameters and two modes,
 *          and see both a pass and a warning.
 * Inputs:  None. Step 1 makes the input.
 * Outputs: WORK.E27_CLAIMS, WORK.E27_CLAIMS_V (a view); macro variable
 *          E27_LAST_STATUS.
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4) and submit it. It needs no other file:
 *          the SETUP block below holds the options and check macros.
 *
 * EXPECTED LOG: two expected WARNING lines from the WARN-mode calls in step
 *          2c (marked ">> e27 expected"), PASS lines. No ERROR.
 * EXPECT-LOG: 2 WARNING [e27_validate_ds]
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
   12 claims. Planted: C0004 and C0009 have no member_id (2 of 12 = 16.7%).
   ========================================================================== */
data work.e27_claims;
  infile datalines dsd truncover;
  input claim_id :$5. member_id :$6. paid_amt;
datalines;
C0001,M00001,120
C0002,M00002,75
C0003,M00003,300
C0004,,40
C0005,M00005,210
C0006,M00006,95
C0007,M00007,60
C0008,M00008,180
C0009,,55
C0010,M00010,400
C0011,M00011,20
C0012,M00012,135
;
run;

/* A view, to show that the macro can count rows behind a view too. */
data work.e27_claims_v / view=work.e27_claims_v;
  set work.e27_claims;
run;

/* ==========================================================================
   2. The technique
   2a. The macro
   ========================================================================== */
/* REMEMBER: Validate a macro's own parameters first and fail with a clear
   message. A typo like mode=WARNN should never silently pass. */
/* REMEMBER: %EVAL is integer-only: %eval(16.7 > 10) is an ERROR. Use
   %SYSEVALF for any decimal comparison. */
%macro e27_validate_ds(ds=, min=1, max=, key=, max_null_pct=, mode=ABORT, label=);
  %local mode_uc nobs nnull null_pct problems msg_type;
  %global E27_LAST_STATUS;
  %let E27_LAST_STATUS = FAIL;
  %let problems = ;
  %let mode_uc = %upcase(&mode.);
  %if %length(&label.) = 0 %then %let label = &ds.;

  /* Parameter checks. These are always errors: the call itself is wrong. */
  %if %length(&ds.) = 0 %then %do;
    %put %str(E)RROR: [e27_validate_ds] ds= is required.;
    %return;
  %end;
  %if &mode_uc. ne WARN and &mode_uc. ne ABORT %then %do;
    %put %str(E)RROR: [e27_validate_ds] mode= must be WARN or ABORT, got [&mode.].;
    %return;
  %end;

  /* EXIST needs the member type: DATA for tables, VIEW for views. */
  %if not %sysfunc(exist(&ds.)) and not %sysfunc(exist(&ds., VIEW)) %then
    %let problems = &ds. does not exist.;
  %else %do;
    /* COUNT(*) works for tables and views; ATTRN(NLOBS) is -1 for a view. */
    proc sql noprint;
      select count(*)
        %if %length(&key.) > 0 %then , sum(missing(&key.));
        into :nobs trimmed
        %if %length(&key.) > 0 %then , :nnull trimmed;
        from &ds.;
    quit;

    %if &nobs. < &min. %then
      %let problems = &problems. &nobs. rows is below min=&min..;
    %if %length(&max.) > 0 %then %do;
      %if &nobs. > &max. %then
        %let problems = &problems. &nobs. rows is above max=&max..;
    %end;

    %if %length(&key.) > 0 and %length(&max_null_pct.) > 0 and &nobs. > 0 %then %do;
      %let null_pct = %sysfunc(putn(%sysevalf(100 * &nnull. / &nobs.), 8.1));
      %let null_pct = %sysfunc(strip(&null_pct.));
      %if %sysevalf(&null_pct. > &max_null_pct.) %then
        %let problems = &problems. &key. is missing in &null_pct.% of rows (limit &max_null_pct.%).;
    %end;
  %end;

  %if %length(&problems.) = 0 %then %do;
    %let E27_LAST_STATUS = PASS;
    %put NOTE: [e27_validate_ds] PASS &label.: &nobs. rows.;
    %return;
  %end;

  %if &mode_uc. = WARN %then %do;
    %let E27_LAST_STATUS = WARN;
    %put %str(W)ARNING: [e27_validate_ds] &label.: &problems.;
  %end;
  %else %do;
    %put %str(E)RROR: [e27_validate_ds] &label.: &problems.;
    /* REMEMBER: %ABORT CANCEL stops the submitted program but keeps the
       SAS session (and SAS Studio) alive. Plain %ABORT in batch can end the
       whole session with a nonzero return code: right for a scheduler,
       painful in an interactive session. */
    %abort cancel;
  %end;
%mend e27_validate_ds;

/* --------------------------------------------------------------------------
   2b. A passing ABORT-mode call (the default mode)
   -------------------------------------------------------------------------- */
%e27_validate_ds(ds=work.e27_claims, min=10, max=20, key=member_id,
                 max_null_pct=20, label=e27 claims stage 1)
%let E27_S1 = &E27_LAST_STATUS.;

/* The view: counted with SQL, so it works even though NLOBS would be -1. */
%e27_validate_ds(ds=work.e27_claims_v, min=10, label=e27 claims view)
%let E27_S2 = &E27_LAST_STATUS.;

/* --------------------------------------------------------------------------
   2c. Failing WARN-mode calls: each writes one expected WARNING
   -------------------------------------------------------------------------- */
%put NOTE: >> e27 expected: the next WARNING says 16.7% of member_id is missing (limit 10%).;
%e27_validate_ds(ds=work.e27_claims, key=member_id, max_null_pct=10,
                 mode=warn, label=e27 claims strict nulls)
%let E27_S3 = &E27_LAST_STATUS.;

%put NOTE: >> e27 expected: the next WARNING says the table does not exist.;
%e27_validate_ds(ds=work.e27_no_such_table, mode=WARN, label=e27 missing table)
%let E27_S4 = &E27_LAST_STATUS.;

/* ==========================================================================
   3. Check it
   ========================================================================== */
%EX_ASSERT_EQ(actual=&E27_S1., expected=PASS, label=e27 stage 1 passes)
%EX_ASSERT_EQ(actual=&E27_S2., expected=PASS, label=e27 view counted)
%EX_ASSERT_EQ(actual=&E27_S3., expected=WARN, label=e27 strict null check warns)
%EX_ASSERT_EQ(actual=&E27_S4., expected=WARN, label=e27 missing table warns)

/* ==========================================================================
   4. WHAT BREAKS IT
   4a. A failing ABORT-mode call stops the rest of the submission. Run this
       on its own, last:
         %e27_validate_ds(ds=work.e27_claims, min=50, label=e27 too few)
       Log: ERROR: [e27_validate_ds] e27 too few: 12 rows is below min=50.
            ERROR: Execution canceled by an %ABORT CANCEL statement.
       Nothing after it in the same submission runs.

   4b. A typo in mode= is caught by the parameter check:
         %e27_validate_ds(ds=work.e27_claims, mode=WARNN)
       Log: ERROR: [e27_validate_ds] mode= must be WARN or ABORT, got [WARNN].

   4c. Swap %SYSEVALF for %EVAL in the null check:
         %if %eval(&null_pct. > &max_null_pct.) %then ...
       Log: ERROR: A character operand was found in the %EVAL function or
            %IF condition where a numeric operand is required. The
            condition was: 16.7 > 10
       (debug drill 11). %EVAL only does integer arithmetic.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e27.md)
   Q1. How do you design a validation macro that a whole team can reuse?
   Q2. When should a check warn and when should it stop the job? How do you
       stop it?
   Q3. Why does this macro count rows with PROC SQL and not ATTRN(NLOBS)?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
