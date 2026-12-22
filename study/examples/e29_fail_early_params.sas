/* EXAMPLE  : e29 - Fail early: check a macro's parameters before any step
 * SCENARIO : Practice scenario on synthetic data. A shared macro builds a
 *            plan-level paid summary for one month. When someone calls it
 *            with a blank month, a missing table or a bad variable name, it
 *            should stop at once with a clear message, not three steps later
 *            with a confusing one.
 * TOPIC    : Required parameters, %SYSFUNC(EXIST), VARNUM and VARTYPE
 *            to check a column, VERIFY to check a YYYYMM value, %RETURN, a status
 *            the caller can test, %ABORT CANCEL (shown, not run)
 * SKILL    : Macro development; debug and optimize
 * SOURCES  : SAS 9.4 Macro Language: Reference (%RETURN, %ABORT, %SYSFUNC),
 *            SAS 9.4 Functions and CALL Routines (EXIST, OPEN, VARNUM,
 *            VARTYPE, VERIFY, MDY), documentation.sas.com.
 * REVISION : study/revision/05_macro_design_and_scope.md
 *
 * Purpose: Write the guard clauses that make a macro fail early, then call
 *          it once correctly and three times wrongly.
 * Inputs:  None. Step 1 makes the input.
 * Outputs: WORK.E29_CLAIMS, WORK.E29_SUMMARY; macro variable E29_RC.
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4) and submit it. It needs no other file:
 *          the SETUP block below holds the options and check macros.
 *
 * EXPECTED LOG: three "NOTE: [e29_summary]" lines from the
 *          deliberately wrong calls in step 2c, PASS lines. No ERROR, no
 *          WARNING. In real use the same messages are ERRORs.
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
   ========================================================================== */
data work.e29_claims;
  infile datalines dsd truncover;
  input claim_id :$5. plan_cd :$4. paid_month :yymmn6. paid_amt;
  format paid_month yymmn6.;
datalines;
C0001,PPO,202501,120
C0002,HMO,202501,75
C0003,PPO,202501,300
C0004,HDHP,202502,40
C0005,HMO,202502,210
C0006,PPO,202502,95
C0007,HMO,202501,60
C0008,HDHP,202501,180
;
run;

/* ==========================================================================
   2. The technique
   2a. The macro with its guard clauses
   ========================================================================== */
/* E29_FAIL_PREFIX decides how a failure is written. In real use it is
   ERROR. The negative tests below set it to NOTE, so this example's log has
   no ERROR lines while still showing every message. */
%let E29_FAIL_PREFIX = ERROR;

/* REMEMBER: Check every parameter at the top of the macro, before the
   first step runs. A guard clause is: test, write one clear message naming
   the macro and the bad value, set a status, %RETURN. */
/* REMEMBER: %RETURN leaves the current macro only; the program carries on.
   The caller tests the status (here E29_RC). %ABORT CANCEL stops the whole
   submission, for a failure no later step should survive. */
%macro e29_summary(in=, month=, amt_var=paid_amt, out=);
  %local dsid vnum vtype rc mm month_dt;
  %global E29_RC;
  %let E29_RC = 1;

  /* 1. Required parameters */
  %if %length(&in.) = 0 or %length(&month.) = 0 or %length(&out.) = 0 %then %do;
    %put &E29_FAIL_PREFIX.: [e29_summary] in=, month= and out= are all required.;
    %return;
  %end;

  /* 2. The input table exists */
  %if not %sysfunc(exist(&in.)) %then %do;
    %put &E29_FAIL_PREFIX.: [e29_summary] table &in. does not exist.;
    %return;
  %end;

  /* 3. The amount column exists and is numeric */
  %let dsid = %sysfunc(open(&in.));
  %let vnum = %sysfunc(varnum(&dsid., &amt_var.));
  %if &vnum. > 0 %then %let vtype = %sysfunc(vartype(&dsid., &vnum.));
  %let rc = %sysfunc(close(&dsid.));
  %if &vnum. = 0 %then %do;
    %put &E29_FAIL_PREFIX.: [e29_summary] column &amt_var. is not in &in..;
    %return;
  %end;
  %if &vtype. ne N %then %do;
    %put &E29_FAIL_PREFIX.: [e29_summary] column &amt_var. is character, it must be numeric.;
    %return;
  %end;

  /* 4. month= is six digits, YYYYMM, with a month from 01 to 12. Check
        the digits first: %EVAL would fail on a value like 2025.1. */
  %if %length(&month.) ne 6 or %sysfunc(verify(&month., 0123456789)) > 0 %then %do;
    %put &E29_FAIL_PREFIX.: [e29_summary] month=&month. must be six digits, YYYYMM.;
    %return;
  %end;
  %let mm = %substr(&month., 5, 2);
  %if &mm. < 1 or &mm. > 12 %then %do;
    %put &E29_FAIL_PREFIX.: [e29_summary] month=&month. has month &mm., which is not 01 to 12.;
    %return;
  %end;
  %let month_dt = %sysfunc(mdy(&mm., 1, %substr(&month., 1, 4)));

  /* All checks passed: now, and only now, do the work. */
  proc sql;
    create table &out. as
      select plan_cd, count(*) as n_claims, sum(&amt_var.) as total_paid
        from &in.
        where paid_month = &month_dt.
        group by plan_cd;
  quit;
  %let E29_RC = 0;
%mend e29_summary;

/* --------------------------------------------------------------------------
   2b. A correct call
   -------------------------------------------------------------------------- */
%e29_summary(in=work.e29_claims, month=202501, out=work.e29_summary)
%let E29_RC_GOOD = &E29_RC.;

title "e29: January 2025 summary";
proc print data=work.e29_summary noobs;
run;
title;

/* --------------------------------------------------------------------------
   2c. Three wrong calls (negative tests). Each stops before any step.
   -------------------------------------------------------------------------- */
%let E29_FAIL_PREFIX = NOTE;

%e29_summary(in=work.e29_claims, out=work.e29_bad1)
%let E29_RC_BLANK = &E29_RC.;

%e29_summary(in=work.e29_claims, month=202513, out=work.e29_bad2)
%let E29_RC_MONTH = &E29_RC.;

%e29_summary(in=work.e29_claims, month=202501, amt_var=paid, out=work.e29_bad3)
%let E29_RC_COL = &E29_RC.;

%let E29_FAIL_PREFIX = ERROR;

/* ==========================================================================
   3. Check it
   ========================================================================== */
%EX_ASSERT_EQ(actual=&E29_RC_GOOD., expected=0, label=e29 good call)
/* January: PPO C0001 C0003, HMO C0002 C0007, HDHP C0008 = 3 plans. */
%EX_ASSERT_ROWS(ds=work.e29_summary, min=3, max=3, label=e29 January plans)
%EX_ASSERT_EQ(actual=&E29_RC_BLANK., expected=1, label=e29 blank month stopped)
%EX_ASSERT_EQ(actual=&E29_RC_MONTH., expected=1, label=e29 month 13 stopped)
%EX_ASSERT_EQ(actual=&E29_RC_COL., expected=1, label=e29 bad column stopped)
%EX_ASSERT_EQ(actual=%sysfunc(exist(work.e29_bad3)), expected=0,
              label=e29 no output from a failed call)

/* ==========================================================================
   4. WHAT BREAKS IT
   4a. Remove guard 4 and call with month=202513. MDY cannot build a
       date for month 13, so month_dt is missing (the log may show a
       message about the MDY argument). The WHERE becomes
       "paid_month = .", and the step runs cleanly with 0 rows: an empty
       report and no ERROR, the worst kind of failure, because nobody
       notices.

   4b. Remove guard 3 and call with amt_var=paid. The SQL step fails:
         ERROR: The following columns were not found in the contributing
                tables: paid.
       The message is about the generated SQL, not the parameter, and any
       steps after it still run on whatever &out. held before.

   4c. Make a failure stop everything: replace %return with %abort cancel;
       in a guard. Run one wrong call on its own. Log:
         ERROR: Execution canceled by an %ABORT CANCEL statement.
       Use it in a scheduled job where nothing after a bad call is safe.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e29.md)
   Q1. What do you check at the start of a shared macro, and why there?
   Q2. %RETURN or %ABORT CANCEL: when do you use each?
   Q3. How does the caller know the macro failed?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
