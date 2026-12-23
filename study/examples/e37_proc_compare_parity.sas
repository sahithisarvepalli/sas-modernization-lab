/* EXAMPLE  : e37 - Prove the new program matches the old: PROC COMPARE
 * SCENARIO : Practice scenario on synthetic data. A plan totals report is
 *            being moved from a legacy program to a rewritten one. Before
 *            the switch, the two outputs must be shown to match, and every
 *            difference explained.
 * TOPIC    : PROC COMPARE with ID, CRITERION= and METHOD=, OUT= with
 *            OUTNOEQUAL and OUTDIF, LISTALL, and decoding SYSINFO bit by bit
 * SKILL    : Validation; debug and optimize
 * SOURCES  : Base SAS 9.4 Procedures Guide (PROC COMPARE: ID statement,
 *            CRITERION=, METHOD=, OUT= options, "Macro Return Codes
 *            (SYSINFO)"), documentation.sas.com.
 * REVISION : study/revision/09_validation.md; Build 8
 *
 * Purpose: Compare two outputs by key, separate rounding noise from real
 *          differences, and read SYSINFO to decide pass or fail in code.
 * Inputs:  None. Step 1 makes both outputs.
 * Outputs: WORK.E37_LEGACY, WORK.E37_NEW, WORK.E37_DIFF_EXACT,
 *          WORK.E37_DIFF_TOL, WORK.E37_SYSINFO_BITS.
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4) and submit it. It needs no other file:
 *          the SETUP block below holds the options and check macros.
 *
 * EXPECTED LOG: PROC COMPARE prints its report (the differences there are
 *          planted); PASS lines. No ERROR, no WARNING.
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
   Planted, in the new output:
     P02 total is 251.00, not 250.00          (a real difference)
     P03 total is 75.3334, not 75.333         (rounding noise)
     P04 is missing; P05 is new               (keys in one side only)
     total_paid has a different label         (attribute only)
   ========================================================================== */
data work.e37_legacy;
  input plan_id $ n_claims total_paid;
  label total_paid = 'Total paid';
datalines;
P01 10 100.00
P02 12 250.00
P03 7 75.333
P04 3 40.00
;
run;

data work.e37_new;
  input plan_id $ n_claims total_paid;
  label total_paid = 'Total paid amount';
datalines;
P01 10 100.00
P02 12 251.00
P03 7 75.3334
P05 5 60.00
;
run;

/* ==========================================================================
   2. The technique
   2a. Exact compare by key
   ========================================================================== */
/* REMEMBER: Always use an ID statement (both tables sorted by it). Without
   ID, PROC COMPARE matches row 1 to row 1, row 2 to row 2: one missing
   row makes every row after it look different. */
/* REMEMBER: Read SYSINFO straight after the RUN: the next step resets it.
   It is a sum of bits. 1-32 are attribute differences (labels, formats,
   lengths). 64 = rows only in BASE, 128 = rows only in COMPARE, 4096 =
   unequal values, 1024/2048 = variables only in one side. */
/* REMEMBER: LISTALL only adds to the printed report, so with NOPRINT it is
   ignored and logs a WARNING. Use one or the other. */
proc compare base=work.e37_legacy compare=work.e37_new
             out=work.e37_diff_exact outnoequal outdif noprint;
  id plan_id;
run;
%let E37_RC_EXACT = &sysinfo.;

/* --------------------------------------------------------------------------
   2b. Allow rounding noise: CRITERION= with METHOD=ABSOLUTE
   -------------------------------------------------------------------------- */
/* REMEMBER: METHOD=ABSOLUTE CRITERION=0.001 treats values within 0.001 as
   equal. Agree the tolerance with the business before the comparison, and
   write it in the test plan: a tolerance chosen after seeing the
   differences hides real ones. */
title 'e37: compare with a tolerance of 0.001';
proc compare base=work.e37_legacy compare=work.e37_new
             out=work.e37_diff_tol outnoequal outdif
             method=absolute criterion=0.001
             listall;
  id plan_id;
run;
%let E37_RC_TOL = &sysinfo.;
title;

/* --------------------------------------------------------------------------
   2c. Decode SYSINFO into named flags
   -------------------------------------------------------------------------- */
data work.e37_sysinfo_bits;
  length flag $10 meaning $45;
  array bitv{8} _temporary_ (32 64 128 1024 2048 4096 8192 32768);
  array names{8} $10 _temporary_ ('LABEL' 'BASEOBS' 'COMPOBS' 'BASEVAR'
                                  'COMPVAR' 'VALUE' 'TYPE' 'FATAL');
  array texts{8} $45 _temporary_ ('variable labels differ'
                                  'rows only in BASE'
                                  'rows only in COMPARE'
                                  'variables only in BASE'
                                  'variables only in COMPARE'
                                  'values differ'
                                  'variable types differ'
                                  'PROC COMPARE could not run');
  sysinfo = &E37_RC_TOL.;
  do k = 1 to 8;
    if band(sysinfo, bitv{k}) then do;
      bit = bitv{k};
      flag = names{k};
      meaning = texts{k};
      output;
    end;
  end;
  keep sysinfo bit flag meaning;
run;

title "e37: what SYSINFO=&E37_RC_TOL. means";
proc print data=work.e37_sysinfo_bits noobs;
run;
title;

/* ==========================================================================
   3. Check it
   ========================================================================== */
/* Exact: P02 and P03 differ. With the tolerance: only P02. */
%EX_ASSERT_ROWS(ds=work.e37_diff_exact, min=2, max=2, label=e37 exact differences)
%EX_ASSERT_ROWS(ds=work.e37_diff_tol,   min=1, max=1, label=e37 differences above tolerance)
/* 32 label + 64 base-only + 128 compare-only + 4096 values = 4320, both
   times: the tolerance removes P03 but P02 still differs. */
%EX_ASSERT_EQ(actual=&E37_RC_EXACT., expected=4320, label=e37 SYSINFO exact)
%EX_ASSERT_EQ(actual=&E37_RC_TOL.,   expected=4320, label=e37 SYSINFO with tolerance)
%EX_ASSERT_ROWS(ds=work.e37_sysinfo_bits, min=4, max=4, label=e37 four flags decoded)

/* ==========================================================================
   4. WHAT BREAKS IT
   4a. Drop the ID statement. Rows are matched by position: P04 in the
       legacy output is compared with P05 in the new one, and the report
       shows plan_id itself as a differing value. The SYSINFO VALUE bit is
       set for the wrong reason.

   4b. Use ID on unsorted data. Make e37_new unsorted (put P05 first) and
       rerun 2a. The log says WORK.E37_NEW is not sorted in ascending
       sequence, and the comparison is not completed. Sort both by the ID
       variables first.

   4c. Check only "SYSINFO = 0". Here a label change alone (bit 32) would
       fail the parity test. Decide which bits matter (usually 64 and up)
       and test those with BAND, as %EX_COMPARE_OK does.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e37.md)
   Q1. How do you prove a rewritten program gives the same output as the
       old one?
   Q2. How do you stop rounding noise from failing the comparison without
       hiding real differences?
   Q3. How do you use PROC COMPARE's result in code, to pass or fail a job?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
