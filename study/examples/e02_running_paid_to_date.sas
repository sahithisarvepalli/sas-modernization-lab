/* EXAMPLE  : e02 - Running paid-to-date per claimant
 * SCENARIO : Practice scenario on synthetic data. A claims payment feed has
 *            one row per payment, including reversals. Each claimant needs
 *            a running paid-to-date and a final total.
 * TOPIC    : RETAIN, sum statement, BY-group FIRST. reset
 * SKILL    : SAS Base data manipulation
 * SOURCES  : SAS 9.4 DATA Step Statements reference (Sum statement, RETAIN,
 *            BY) on documentation.sas.com. No paper followed.
 * REVISION : study/revision/01_data_step_pdv.md, study/revision/02_by_group_processing.md
 *
 * Purpose: Build a running total that resets per claimant, two ways, and
 *          prove the final totals against PROC SQL.
 * Inputs:  None. Step 1 makes the input.
 * Outputs: WORK.E02_CLAIMS_RAW, WORK.E02_PTD, WORK.E02_PTD_FINAL,
 *          WORK.E02_SQL_FINAL.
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
   Bad rows on purpose: rows out of date order, a missing claimant_id, a
   missing paid_amt, and one implausible amount (99,999). The -75.50 row is a
   real reversal and must count.
   ========================================================================== */
data work.e02_claims_raw;
  infile datalines dsd truncover;
  input claimant_id :$5. paid_dt :yymmdd10. paid_amt;
  format paid_dt yymmdd10.;
datalines;
C100,2025-01-10,250.00
C200,2025-01-12,1200.00
C100,2025-02-03,75.50
C300,2025-01-20,
C100,2025-01-25,-75.50
,2025-02-01,300.00
C200,2025-03-01,400.00
C300,2025-02-14,60.00
C200,2025-02-11,99999.00
C400,2025-03-05,500.00
C100,2025-03-15,120.00
;
run;

%EX_ASSERT_ROWS(ds=work.e02_claims_raw, min=11, max=11, label=e02 raw feed)

/* ==========================================================================
   2. The technique
   ========================================================================== */
/* BY needs sorted input. Sort by date inside claimant too, or "running"
   means "in whatever order the feed arrived". */
/* REMEMBER: BY needs data sorted (or indexed) on the BY variables. Reset
   accumulators on FIRST., output totals on LAST. */
proc sort data=work.e02_claims_raw out=work.e02_claims_sorted;
  by claimant_id paid_dt;
run;

data work.e02_ptd (keep=claimant_id paid_dt paid_amt ptd ptd_retain n_pay suspect_amt)
     work.e02_ptd_final (keep=claimant_id ptd n_pay);
  set work.e02_claims_sorted;
  by claimant_id;
  /* A payment with no claimant cannot be posted to anyone. */
  where not missing(claimant_id);

  /* Way 1: sum statement. "ptd + paid_amt;" implies RETAIN, starts at 0,
     and treats a missing paid_amt as 0. */
  if first.claimant_id then do;
    ptd   = 0;
    n_pay = 0;
  end;
  /* REMEMBER: The sum statement  var + expr;  implies RETAIN, starts at 0
     and treats missing as 0.  var = var + expr;  does none of that. */
  ptd + paid_amt;
  n_pay + 1;

  /* Way 2: explicit RETAIN plus SUM(). Same result, more typing; useful
     when the start value is not 0 or the update is not a plain add. */
  retain ptd_retain;
  if first.claimant_id then ptd_retain = 0;
  ptd_retain = sum(ptd_retain, paid_amt);

  /* Flag, do not drop: a reviewer decides whether 99,999 is real. */
  suspect_amt = (paid_amt > 50000);

  output work.e02_ptd;
  if last.claimant_id then output work.e02_ptd_final;
run;

/* ==========================================================================
   3. Show the result and check it
   ========================================================================== */
title 'e02: running paid-to-date';
proc print data=work.e02_ptd noobs;
run;
title;

/* 10 rows with a claimant; 4 claimants. */
%EX_ASSERT_ROWS(ds=work.e02_ptd,       min=10, max=10, label=e02 running rows)
%EX_ASSERT_ROWS(ds=work.e02_ptd_final, min=4,  max=4,  label=e02 one row per claimant)

/* Way 1 and Way 2 must agree on every row. */
data work.e02_way_diff;
  set work.e02_ptd;
  if ptd ne ptd_retain;
run;
%EX_ASSERT_ROWS(ds=work.e02_way_diff, min=0, max=0, label=e02 sum statement equals RETAIN+SUM)

/* Independent check: totals from SQL must match the DATA step's last rows.
   SQL's SUM() also ignores missing, so C300 should be 60 in both. */
proc sql;
  create table work.e02_sql_final as
  select claimant_id,
         sum(paid_amt) as ptd,
         count(*)      as n_pay
  from work.e02_claims_raw
  where not missing(claimant_id)
  group by claimant_id
  order by claimant_id;
quit;

/* REMEMBER: A silent wrong total (missing FIRST. reset) gives a clean
   log. Only an independent reconciliation catches it. */
proc compare base=work.e02_sql_final compare=work.e02_ptd_final
             method=absolute criterion=0.005;
  id claimant_id;
run;
%EX_COMPARE_OK(label=e02 DATA step totals vs SQL)

/* ==========================================================================
   4. WHAT BREAKS IT
   (a) BY on the unsorted feed:

     data work.e02_broken_a;
       set work.e02_claims_raw;
       by claimant_id;
       if first.claimant_id then ptd = 0;
       ptd + paid_amt;
     run;

   Log: ERROR: BY variables are not properly sorted on data set
        WORK.E02_CLAIMS_RAW.
   followed by the PDV dump and a WARNING that the output may be incomplete.

   (b) Sorted, but no reset on FIRST.:

     data work.e02_broken_b;
       set work.e02_claims_sorted;
       by claimant_id;
       ptd + paid_amt;
     run;

   Log: clean. The total simply carries from one claimant into the next.
   Only a reconciliation like the PROC COMPARE above catches it.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e02.md)
   Q1. Why does "ptd + paid_amt;" keep its value across rows without a
       RETAIN statement, while "ptd = ptd + paid_amt;" does not?
   Q2. C300 has one payment with a missing amount. What do the sum statement,
       SUM() and the + operator each give for C300, and why?
   Q3. The feed is 40 million rows and already grouped by claimant but not
       sorted. How would you get the running total without a full sort?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
