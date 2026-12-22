/* EXAMPLE  : e04 - Premiums with missing months
 * SCENARIO : Practice scenario on synthetic data. A quarterly premium file
 *            has one column per month. Some months are blank, some are
 *            coded W (waived), and one plan code is blank.
 * TOPIC    : Missing-value propagation, SUM() vs +, N/NMISS, COALESCE and
 *            COALESCEC, MISSING(), special missing values, CALL MISSING
 * SKILL    : SAS Base data manipulation
 * SOURCES  : SAS 9.4 Language Reference: Concepts, "Missing Values";
 *            Functions reference (SUM, COALESCE, MISSING, CALL MISSING),
 *            documentation.sas.com. No paper followed.
 * REVISION : study/revision/01_data_step_pdv.md
 *
 * Purpose: Show how each operator and function treats missing values, and
 *          the comparisons that silently go wrong.
 * Inputs:  None. Step 1 makes the input.
 * Outputs: WORK.E04_PREM_RAW, WORK.E04_PREM, WORK.E04_EXPECTED.
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4) and submit it. It needs no other file:
 *          the SETUP block below holds the options and check macros.
 *
 * EXPECTED LOG: one "NOTE: Missing values were generated as a result of
 *          performing an operation on missing values", pointing at the
 *          q_total_plus line. That NOTE is the lesson. Nothing else.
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
   MISSING W tells INPUT that a W in a numeric field means the special
   missing value .W (waived), not bad data.
   Bad rows on purpose: blank months, all months waived, all months blank,
   a blank plan code, and a negative premium.
   ========================================================================== */
missing W;

data work.e04_prem_raw;
  infile datalines dsd truncover;
  input member_id :$6. plan_cd :$4. prem_m1 prem_m2 prem_m3;
datalines;
M001,PPO,210,210,210
M002,HMO,180,,180
M003,,150,150,
M004,PPO,W,W,W
M005,HDHP,,,
M006,HMO,95,95,-95
M007,PPO,220,W,220
;
run;

%EX_ASSERT_ROWS(ds=work.e04_prem_raw, min=7, max=7, label=e04 raw feed)

/* ==========================================================================
   2. The technique
   ========================================================================== */
data work.e04_prem;
  set work.e04_prem_raw;
  length plan_cd_fix $4;

  /* + gives missing if any term is missing, and writes the NOTE. */
  /* REMEMBER: Operators (+ - * /) propagate missing; SUM(), MEAN(), N()
     skip it. SUM(0, ...) turns "nothing" into 0. */
  q_total_plus = prem_m1 + prem_m2 + prem_m3;

  /* SUM() skips missing terms; it is missing only when every term is. */
  q_total_sum = sum(prem_m1, prem_m2, prem_m3);

  /* A leading 0 makes "nothing paid" come out as 0, not missing. */
  q_total_0 = sum(0, of prem_m1-prem_m3);

  /* N counts non-missing; NMISS counts every kind of missing, .W included. */
  n_months  = n(of prem_m1-prem_m3);
  n_missing = nmiss(of prem_m1-prem_m3);

  /* COALESCE returns the first non-missing argument. A waived month counts
     as missing here too, so M007's month 2 gets month 1's value. Is that
     what the business wants? Question 3. */
  prem_m2_fill = coalesce(prem_m2, prem_m1);

  /* COALESCEC is the character version. */
  plan_cd_fix = coalescec(plan_cd, 'UNK');

  /* "= ." matches only the ordinary missing value, not .W. MISSING()
     matches every missing value of either type. */
  /* REMEMBER: Use MISSING(x): it works for character and numeric and
     catches special missing values (.A-.Z, ._) that "= ." misses. */
  m1_is_dot  = (prem_m1 = .);
  m1_missing = missing(prem_m1);
  m1_waived  = (prem_m1 = .W);

  /* Missing sorts below every number, so "< 100" is true for missing. */
  /* REMEMBER: Missing sorts below every number. Any "<" or "<=" test
     needs  not missing(x) and  in front of it, in IF, WHERE and SQL alike. */
  low_naive = (prem_m1 < 100);
  low_safe  = (not missing(prem_m1) and prem_m1 < 100);

  /* Same trap with MIN(): all missing gives missing, and missing < 0 is
     true. Test for missing first. */
  neg_flag = (not missing(min(of prem_m1-prem_m3)) and min(of prem_m1-prem_m3) < 0);

  /* A row that fails a check should not carry totals forward. CALL MISSING
     clears several variables of any type in one call. */
  if neg_flag then call missing(q_total_plus, q_total_sum, q_total_0);
run;

/* ==========================================================================
   3. Show the result and check it
   ========================================================================== */
title 'e04: totals and flags';
proc print data=work.e04_prem noobs;
  var member_id plan_cd_fix prem_m1-prem_m3 q_total_plus q_total_sum q_total_0
      n_months n_missing m1_is_dot m1_missing m1_waived low_naive low_safe neg_flag;
run;
title;

/* Hand-worked expected values. M006 is cleared because of the -95. */
data work.e04_expected;
  infile datalines dsd truncover;
  input member_id :$6. q_total_0 n_months n_missing low_naive low_safe;
datalines;
M001,630,3,0,0,0
M002,360,2,1,0,0
M003,300,2,1,0,0
M004,0,0,3,1,0
M005,0,0,3,1,0
M006,,3,0,1,1
M007,440,2,1,0,0
;
run;

proc compare base=work.e04_expected
             compare=work.e04_prem(keep=member_id q_total_0 n_months n_missing
                                        low_naive low_safe);
  id member_id;
run;
%EX_COMPARE_OK(label=e04 totals and flags vs hand-worked values)

/* ==========================================================================
   4. WHAT BREAKS IT
   (a) Testing a character variable against numeric missing:

     data work.e04_broken_a;
       set work.e04_prem_raw;
       if plan_cd = . then plan_cd = 'UNK';
     run;

   Log: NOTE: Character values have been converted to numeric values at the
        places given by: (Line):(Column).
        NOTE: Invalid numeric data, plan_cd='PPO' , at line ... column ...
   and a PDV dump with _ERROR_=1 for every row with a real plan code.
   Fix: if missing(plan_cd)  or  if plan_cd = ' '.

   (b) Filtering on = . :

     proc print data=work.e04_prem_raw;
       where prem_m1 = .;
     run;

   Log: clean. M005 is listed, M004 (all .W) is not. Use
        where missing(prem_m1);  to get both.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e04.md)
   Q1. For M002, why is q_total_plus missing but q_total_sum 360? When is
       each the right choice?
   Q2. Why is low_naive 1 for M004 and M005? Name two other places where
       "missing is smaller than any number" bites.
   Q3. M007's waived month 2 was filled with 220 by COALESCE. Was that
       right? How would you fill blank months but leave waived ones alone?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
