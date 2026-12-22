/* EXAMPLE  : e24 - Macro scope bug in nested macros
 * SCENARIO : Practice scenario on synthetic data. A monthly driver macro
 *            loops over three months and calls a helper macro for each. It
 *            only ever processes January, and a helper's result vanishes.
 * TOPIC    : %LOCAL and %GLOBAL, how SAS picks a scope, %SYMEXIST,
 *            %SYMLOCAL, %SYMGLOBL, %PUT _LOCAL_ / _USER_, returning a value
 * SKILL    : Macro development; debugging
 * SOURCES  : SAS 9.4 Macro Language: Reference ("Scopes of Macro
 *            Variables", %SYMEXIST, %SYMLOCAL, %SYMGLOBL), documentation.sas.com.
 * REVISION : study/revision/05_macro_design_and_scope.md; debug drill 4
 *
 * Purpose: Reproduce a scope leak, fix it with %LOCAL, and return a value
 *          from a macro to its caller safely.
 * Inputs:  None.
 * Outputs: Macro variables E24_BAD_ITERS, E24_GOOD_ITERS, E24_ROWS.
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4) and submit it. It needs no other file:
 *          the SETUP block below holds the options and check macros.
 *
 * EXPECTED LOG: ">> e24" NOTE lines, a %PUT _LOCAL_ listing, PASS lines.
 *          No ERROR, no WARNING.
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
data work.e24_claims;
  do month = 1 to 3;
    do k = 1 to month + 1;
      claim_amt = 100 * k;
      output;
    end;
  end;
  drop k;
run;

/* ==========================================================================
   2. The technique
   2a. The bug: a helper without %LOCAL reuses its caller's i
   ========================================================================== */
/* REMEMBER: %LET and %DO write to the NEAREST existing variable of that
   name: the current macro's local table, then each caller's, then global.
   Only if none exists is a new one made in the current local table. So a
   helper without %LOCAL can change its caller's variables. */
%macro e24_helper_bad(month=);
  %do i = 1 %to 2;
  %end;
  %put NOTE: >> e24 helper_bad ran for month &month.;
%mend e24_helper_bad;

%macro e24_driver_bad;
  %local i;
  %global E24_BAD_ITERS;
  %let E24_BAD_ITERS = 0;
  %do i = 1 %to 3;
    %let E24_BAD_ITERS = %eval(&E24_BAD_ITERS. + 1);
    %e24_helper_bad(month=&i.)
  %end;
%mend e24_driver_bad;

%e24_driver_bad

/* --------------------------------------------------------------------------
   2b. The fix: every macro declares its own working variables
   -------------------------------------------------------------------------- */
/* REMEMBER: Put %LOCAL for every internal variable at the top of every
   macro, loop counters included. It costs one line and removes a whole
   class of bugs. */
%macro e24_helper_good(month=);
  %local i;
  %do i = 1 %to 2;
  %end;
  %put NOTE: >> e24 helper_good ran for month &month.;
  %put NOTE: >> e24 local table of e24_helper_good:;
  %put _local_;
%mend e24_helper_good;

%macro e24_driver_good;
  %local i;
  %global E24_GOOD_ITERS;
  %let E24_GOOD_ITERS = 0;
  %do i = 1 %to 3;
    %let E24_GOOD_ITERS = %eval(&E24_GOOD_ITERS. + 1);
    %e24_helper_good(month=&i.)
  %end;
%mend e24_driver_good;

%e24_driver_good

/* --------------------------------------------------------------------------
   2c. Returning a value to the caller
   The caller names the variable it wants filled. If the caller already has
   it (local or global), the helper's %LET writes there; if not, the helper
   makes it global so the value survives the helper's exit.
   -------------------------------------------------------------------------- */
/* REMEMBER: %SYMEXIST(name) is true if the variable exists in any scope
   the macro can see. %SYMLOCAL and %SYMGLOBL tell you which. */
%macro e24_count_rows(ds=, outvar=);
  %local dsid rc;
  %if not %symexist(&outvar.) %then %global &outvar.;
  %let dsid = %sysfunc(open(&ds.));
  %let &outvar. = %sysfunc(attrn(&dsid., nlobs));
  %let rc = %sysfunc(close(&dsid.));
%mend e24_count_rows;

%macro e24_caller;
  %local rows_here;
  %e24_count_rows(ds=work.e24_claims, outvar=rows_here)
  %put NOTE: >> e24 caller sees rows_here=&rows_here. (local: %symlocal(rows_here));
  /* Copy to a global for the checks below. */
  %global E24_ROWS;
  %let E24_ROWS = &rows_here.;
%mend e24_caller;

%e24_caller

/* ==========================================================================
   3. Check it
   ========================================================================== */
/* Bad: the helper's loop leaves i=3, the driver adds 1, 4 > 3, loop ends. */
%EX_ASSERT_EQ(actual=&E24_BAD_ITERS.,  expected=1, label=e24 scope leak stops the driver after one month)
%EX_ASSERT_EQ(actual=&E24_GOOD_ITERS., expected=3, label=e24 with LOCAL the driver runs all months)
/* 2 + 3 + 4 claims across the three months. */
%EX_ASSERT_EQ(actual=&E24_ROWS.,       expected=9, label=e24 value returned to the caller)
%EX_ASSERT_EQ(actual=%symexist(rows_here), expected=0, label=e24 caller local is gone after the caller ends)

/* ==========================================================================
   4. WHAT BREAKS IT
   (a) Return a value with a plain %LET inside the helper and no outvar=:

     %macro e24_count_bad(ds=);
       %local dsid rc;
       %let dsid = %sysfunc(open(&ds.));
       %let n_rows = %sysfunc(attrn(&dsid., nlobs));
       %let rc = %sysfunc(close(&dsid.));
     %mend e24_count_bad;
     %e24_count_bad(ds=work.e24_claims)
     %put &n_rows.;

   Log: WARNING: Apparent symbolic reference N_ROWS not resolved.
   n_rows was created in the helper's local table and vanished when the
   helper ended. (If some other code made a global n_rows earlier, there is
   no WARNING and the helper silently overwrites it instead.)

   (b) %GLOBAL for a name that is already local in the calling macro:
   Log: ERROR: Attempt to %GLOBAL a name (X) which exists in a local
        environment.
   That is why e24_count_rows checks %SYMEXIST first.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e24.md)
   Q1. A macro variable is assigned inside a nested macro. How does SAS
       decide which symbol table it goes into?
   Q2. Why did e24_driver_bad stop after one month? How would you have
       found that from the log?
   Q3. What is the safest way for a macro to return a value to its caller?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
