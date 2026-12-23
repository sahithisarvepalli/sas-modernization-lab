/* EXAMPLE  : e19 - Enrollment counts with missing tiers (PROC FREQ)
 * SCENARIO : Practice scenario on synthetic data. A monthly enrollment
 *            count by plan and coverage tier goes to the client. Some rows
 *            have no tier, and one plan has no one in one tier.
 * TOPIC    : PROC FREQ one-way and cross-tabs, MISSING vs MISSPRINT,
 *            OUT=, SPARSE, NLEVELS
 * SKILL    : SAS Base data manipulation (summaries); validation
 * SOURCES  : Base SAS Procedures Guide: Statistical Procedures, PROC FREQ
 *            (TABLES options MISSING, MISSPRINT, SPARSE, OUT=; NLEVELS),
 *            documentation.sas.com.
 * REVISION : study/revision/09_validation.md
 *
 * Purpose: Show how PROC FREQ treats missing values in tables, percents
 *          and OUT= datasets, and how to keep empty cells.
 * Inputs:  None. Step 1 makes 40 enrollments with a loop.
 * Outputs: WORK.E19_ENROLL, WORK.E19_TIER_NOMISS, WORK.E19_TIER_MISS,
 *          WORK.E19_CROSS, WORK.E19_CROSS_SPARSE.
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
   Every 8th row has no tier (5 rows). Nobody on HDHP is in tier EC, so
   that cell is empty.
   ========================================================================== */
data work.e19_enroll;
  length member_id $5 plan_cd $4 tier $3;
  array plans{3} $4 _temporary_ ('PPO' 'HMO' 'HDHP');
  array tiers{4} $3 _temporary_ ('EE' 'ES' 'EC' 'FAM');
  do i = 1 to 40;
    member_id = cats('M', put(i, z4.));
    plan_cd   = plans{mod(i, 3) + 1};
    tier      = tiers{mod(int(i / 2), 4) + 1};
    if plan_cd = 'HDHP' and tier = 'EC' then tier = 'FAM';
    if mod(i, 8) = 0 then tier = ' ';
    output;
  end;
  drop i;
run;

%EX_ASSERT_ROWS(ds=work.e19_enroll, min=40, max=40, label=e19 enrollments)

/* ==========================================================================
   2. The technique
   ========================================================================== */
/* REMEMBER: By default PROC FREQ leaves missing values out of the table
   and out of the percents, and only notes "Frequency Missing = n" below
   it. MISSING makes missing a real level (counted in percents). MISSPRINT
   shows it in the table but still leaves it out of the percents. */
/* REMEMBER: OUT= keeps a row for the missing level even without MISSING.
   Its COUNT is filled in and its PERCENT is missing. Add
   WHERE=(PERCENT IS NOT MISSING) to OUT= to save only what the table shows. */
title 'e19: tier, default (missing left out)';
proc freq data=work.e19_enroll;
  tables tier / out=work.e19_tier_nomiss;
run;

title 'e19: tier with MISSING (missing is a level)';
proc freq data=work.e19_enroll;
  tables tier / missing out=work.e19_tier_miss;
run;

title 'e19: tier with MISSPRINT (shown, not in percents)';
proc freq data=work.e19_enroll;
  tables tier / missprint;
run;

/* REMEMBER: OUT= only writes cells that have rows. SPARSE adds the empty
   combinations with COUNT=0, which a client report usually needs. OUT=
   belongs to one TABLES request; use one TABLES statement per OUT=. */
title 'e19: plan by tier, list style';
proc freq data=work.e19_enroll;
  tables plan_cd * tier / missing list out=work.e19_cross;
run;

proc freq data=work.e19_enroll noprint;
  tables plan_cd * tier / missing sparse out=work.e19_cross_sparse;
run;

title 'e19: number of distinct values per column';
proc freq data=work.e19_enroll nlevels;
  tables plan_cd tier / noprint;
run;
title;

/* ==========================================================================
   3. Check it
   ========================================================================== */
/* Both OUT= tables have 5 rows: 4 tiers and the missing level. */
%EX_ASSERT_ROWS(ds=work.e19_tier_nomiss, min=5, max=5, label=e19 OUT rows without MISSING)
%EX_ASSERT_ROWS(ds=work.e19_tier_miss,   min=5, max=5, label=e19 OUT rows with MISSING)

/* SPARSE: 3 plans x 5 tier levels, empty HDHP-EC included. */
%EX_ASSERT_ROWS(ds=work.e19_cross_sparse, min=15, max=15, label=e19 cross-tab cells with SPARSE)

/* Rows with a percent add up to 35 without MISSING and to all 40 with it. */
proc sql noprint;
  select sum(count) into :e19_n_nomiss trimmed from work.e19_tier_nomiss
    where percent is not missing;
  select sum(count) into :e19_n_miss   trimmed from work.e19_tier_miss
    where percent is not missing;
  select max(count) into :e19_hdhp_ec  trimmed from work.e19_cross_sparse
    where plan_cd = 'HDHP' and tier = 'EC';
quit;

data _null_;
  if &e19_n_nomiss. = 35 and &e19_n_miss. = 40 and &e19_hdhp_ec. = 0 then
    putlog 'NOTE: >> e19 PASS counts in the percents: 35 without MISSING, 40 with, HDHP-EC cell present with 0';
  else
    putlog 'ER' 'ROR: >> e19 FAIL counts ' "nomiss=&e19_n_nomiss. miss=&e19_n_miss. hdhp_ec=&e19_hdhp_ec.";
run;

/* ==========================================================================
   4. WHAT BREAKS IT
   Two TABLES requests in one statement with one OUT=:

     proc freq data=work.e19_enroll noprint;
       tables plan_cd tier / out=work.e19_broken;
     run;

   Log: clean. WORK.E19_BROKEN holds only the LAST table (tier). The
   plan_cd counts are silently not saved. Use one TABLES statement per
   OUT=, or ODS OUTPUT OneWayFreqs= to capture every table.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e19.md)
   Q1. What is the difference between MISSING and MISSPRINT, and which
       would you use in a client count report?
   Q2. Why would a report built from PROC FREQ OUT= be missing a row, and
       how do you get zero-count rows?
   Q3. How do you get the number of distinct values of every column in a
       table quickly?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
