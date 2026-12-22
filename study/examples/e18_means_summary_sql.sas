/* EXAMPLE  : e18 - Claims by plan and month (PROC MEANS vs SUMMARY vs SQL)
 * SCENARIO : Practice scenario on synthetic data. Finance wants paid claims
 *            by plan and service month, with plan totals and a grand total.
 *            Two claims arrived with no plan code.
 * TOPIC    : PROC MEANS and SUMMARY with CLASS, OUTPUT OUT=, _TYPE_,
 *            NWAY, MISSING; CLASS vs BY; the same numbers from SQL GROUP BY
 * SKILL    : SAS Base data manipulation (summaries)
 * SOURCES  : Base SAS Procedures Guide, PROC MEANS (CLASS, NWAY, MISSING,
 *            CHARTYPE, OUTPUT statement), documentation.sas.com.
 * REVISION : study/revision/08_performance_tuning.md, study/revision/09_validation.md
 *
 * Purpose: Build every level of a summary in one PROC, read _TYPE_, and show
 *          how CLASS without MISSING silently drops rows from every total.
 * Inputs:  None. Step 1 makes 60 claims with a seeded loop.
 * Outputs: WORK.E18_CLAIMS, WORK.E18_MEANS_ALL, WORK.E18_MEANS_NWAY,
 *          WORK.E18_MEANS_MISS, WORK.E18_SQL, WORK.E18_BY.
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
   Claims 7 and 44 have no plan code (the bad rows).
   ========================================================================== */
data work.e18_claims;
  call streaminit(2025);
  length claim_id $6 plan_cd $4;
  array codes{3} $4 _temporary_ ('PPO' 'HMO' 'HDHP');
  do i = 1 to 60;
    claim_id  = cats('CL', put(i, z4.));
    plan_cd   = codes{mod(i, 3) + 1};
    svc_month = mod(int(i / 3), 3) + 1;
    paid_amt  = round(50 + rand('uniform') * 950, 0.01);
    if i in (7, 44) then plan_cd = ' ';
    output;
  end;
  drop i;
run;

%EX_ASSERT_ROWS(ds=work.e18_claims, min=60, max=60, label=e18 claims)

/* ==========================================================================
   2. The technique
   2a. Every combination in one pass
   ========================================================================== */
/* REMEMBER: With CLASS a b, OUTPUT OUT= writes every level: _TYPE_=0 is
   the grand total, 1 is by b only, 2 by a only, 3 by a and b. Read _TYPE_
   as bits, rightmost CLASS variable = lowest bit. NWAY keeps only the
   highest _TYPE_. _FREQ_ is the row count behind each line. */
proc means data=work.e18_claims noprint;
  class plan_cd svc_month;
  var paid_amt;
  output out=work.e18_means_all sum=tot_paid n=n_claims;
run;

proc means data=work.e18_claims noprint nway;
  class plan_cd svc_month;
  var paid_amt;
  output out=work.e18_means_nway sum=tot_paid n=n_claims;
run;

/* REMEMBER: A row with a missing CLASS value is dropped from EVERY level,
   the grand total included, unless you add MISSING. No NOTE says so. */
proc means data=work.e18_claims noprint nway missing;
  class plan_cd svc_month;
  var paid_amt;
  output out=work.e18_means_miss (drop=_type_ _freq_) sum=tot_paid n=n_claims;
run;

/* --------------------------------------------------------------------------
   2b. PROC SUMMARY is PROC MEANS with NOPRINT as the default. Same
   statements, same output dataset.
   -------------------------------------------------------------------------- */
proc summary data=work.e18_claims nway missing;
  class plan_cd svc_month;
  var paid_amt;
  output out=work.e18_summary_miss (drop=_type_ _freq_) sum=tot_paid n=n_claims;
run;

/* --------------------------------------------------------------------------
   2c. SQL GROUP BY treats missing as a group of its own, like MISSING.
   -------------------------------------------------------------------------- */
proc sql;
  create table work.e18_sql as
  select plan_cd, svc_month,
         sum(paid_amt)   as tot_paid,
         count(paid_amt) as n_claims
  from work.e18_claims
  group by plan_cd, svc_month
  order by plan_cd, svc_month;
quit;

/* --------------------------------------------------------------------------
   2d. BY instead of CLASS: needs sorted input and gives one result per BY
   group only (no subtotals across groups).
   -------------------------------------------------------------------------- */
proc sort data=work.e18_claims out=work.e18_sorted;
  by plan_cd;
run;

proc means data=work.e18_sorted noprint;
  by plan_cd;
  var paid_amt;
  output out=work.e18_by (drop=_type_ _freq_) sum=tot_paid n=n_claims;
run;

/* ==========================================================================
   3. Show the result and check it
   ========================================================================== */
title 'e18: every level from one PROC MEANS (no MISSING)';
proc print data=work.e18_means_all noobs;
  where _type_ in (0, 2);
run;

title 'e18: NWAY with MISSING';
proc print data=work.e18_means_miss noobs;
run;
title;

/* SQL and MEANS NWAY MISSING must agree cell by cell. */
proc compare base=work.e18_sql compare=work.e18_means_miss
             method=absolute criterion=0.001;
  id plan_cd svc_month;
run;
%EX_COMPARE_OK(label=e18 SQL GROUP BY vs MEANS NWAY MISSING)

proc compare base=work.e18_means_miss compare=work.e18_summary_miss;
  id plan_cd svc_month;
run;
%EX_COMPARE_OK(label=e18 MEANS vs SUMMARY)

/* The grand total without MISSING is short by exactly the two blank-plan
   claims. */
/* INTO uses BEST8. for numbers unless you give a format, which can round
   a total. FORMAT=16.2 keeps every cent. */
proc sql noprint;
  select sum(paid_amt) format=16.2 into :e18_all_total trimmed from work.e18_claims;
  select sum(paid_amt) format=16.2 into :e18_blank_total trimmed
    from work.e18_claims where missing(plan_cd);
  select tot_paid format=16.2, n_claims into :e18_type0_total trimmed, :e18_type0_n trimmed
    from work.e18_means_all where _type_ = 0;
quit;

data _null_;
  gap = &e18_all_total. - &e18_type0_total.;
  if abs(gap - &e18_blank_total.) < 0.001 and &e18_type0_n. = 58 then
    putlog 'NOTE: >> e18 PASS grand total without MISSING excludes the 2 blank-plan claims: ' gap=;
  else
    putlog 'ER' 'ROR: >> e18 FAIL grand total gap ' gap= " blank=&e18_blank_total. n=&e18_type0_n.";
run;

/* BY plan_cd gives 4 groups: blank, HDHP, HMO, PPO. */
%EX_ASSERT_ROWS(ds=work.e18_by, min=4, max=4, label=e18 BY groups (blank plan included))

/* ==========================================================================
   4. WHAT BREAKS IT
   (a) BY on unsorted data:

     proc means data=work.e18_claims noprint;
       by plan_cd;
       var paid_amt;
       output out=work.e18_broken sum=tot_paid;
     run;

   Log: ERROR: Data set WORK.E18_CLAIMS is not sorted in ascending
        sequence. The current BY group has plan_cd = HMO and the next BY
        group has plan_cd = HDHP.
   (exact wording varies). CLASS needs no sort; BY does.

   (b) Leave out MISSING and report the _TYPE_=0 row as "total paid":
   Log: clean. The total is short by two claims. Reconcile summary totals
   to the detail (step 3) every time.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e18.md)
   Q1. What is _TYPE_ in a PROC MEANS output dataset, and what does NWAY
       do to it?
   Q2. CLASS or BY: what is the difference in input, output and memory?
   Q3. A PROC MEANS grand total does not match the SQL total of the same
       column. What are the likely causes?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
