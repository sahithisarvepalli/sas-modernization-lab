/* EXAMPLE  : e35 - Restate a published summary and keep an audit trail
 * SCENARIO : Practice scenario on synthetic data. January's paid totals by
 *            plan were published in early February. Then a claim amount is
 *            corrected and two late claims arrive. The client needs the
 *            restated numbers and a record of exactly what changed and why.
 * TOPIC    : Versioned published table (VERSION, CURRENT_FLAG), FULL JOIN
 *            to find new, changed and removed keys, an audit table with old
 *            and new values, SQL UPDATE with a correlated subquery, INSERT
 *            ... SELECT, reconciling the result
 * SKILL    : Data manipulation; integration and documentation
 * SOURCES  : SAS 9.4 SQL Procedure User's Guide (FULL JOIN, COALESCE,
 *            UPDATE, INSERT, correlated subqueries), documentation.sas.com.
 * REVISION : study/revision/09_validation.md; Build 7
 *
 * Purpose: Restate only the numbers that changed, never overwrite the old
 *          ones, and write one audit row per change.
 * Inputs:  None. Step 1 makes the original and corrected claims.
 * Outputs: WORK.E35_CLAIMS_V1, WORK.E35_CLAIMS_V2, WORK.E35_PUBLISHED,
 *          WORK.E35_NEW, WORK.E35_DIFF, WORK.E35_AUDIT.
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4) and submit it. It needs no other file:
 *          the SETUP block below holds the options and check macros.
 *
 * EXPECTED LOG: PASS lines. No ERROR, no WARNING.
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

%let E35_REASON = Claim C02 corrected, late claims C06 and C07;
%let E35_RUN_DT = '20FEB2025'd;

/* ==========================================================================
   1. Make the input
   ========================================================================== */
/* The claims as they were when January was published. */
data work.e35_claims_v1;
  input claim_id $ plan_cd $ paid_amt;
datalines;
C01 PPO 100
C02 PPO 200
C03 HMO 50
C04 HMO 70
C05 HDHP 300
;
run;

/* The corrected source: C02 is 180, not 200; C06 (HDHP) and C07 (a new
   plan, EPO) arrived late. HMO did not change. */
data work.e35_claims_v2;
  set work.e35_claims_v1 end=last;
  if claim_id = 'C02' then paid_amt = 180;
  output;
  if last then do;
    claim_id = 'C06'; plan_cd = 'HDHP'; paid_amt = 40; output;
    claim_id = 'C07'; plan_cd = 'EPO';  paid_amt = 90; output;
  end;
run;

/* What was published: version 1, all current. */
proc sql;
  create table work.e35_published as
    select plan_cd,
           '01JAN2025'd as month format=yymmn6.,
           sum(paid_amt) as total_paid,
           1 as version,
           1 as current_flag,
           '05FEB2025'd as published_on format=yymmdd10.
      from work.e35_claims_v1
      group by plan_cd;
quit;

/* ==========================================================================
   2. The technique
   2a. Recompute from the corrected source
   ========================================================================== */
proc sql;
  create table work.e35_new as
    select plan_cd, '01JAN2025'd as month format=yymmn6.,
           sum(paid_amt) as total_paid
      from work.e35_claims_v2
      group by plan_cd;
quit;

/* --------------------------------------------------------------------------
   2b. Find what changed: new, changed and removed keys
   -------------------------------------------------------------------------- */
/* REMEMBER: A FULL JOIN on the key finds all three kinds of change in one
   step: only on the new side = NEW, only on the old side = REMOVED, on
   both with a different value = CHANGED. COALESCE fills the key from
   whichever side has it. Compare money rounded to the cent, not raw
   floating-point sums. */
proc sql;
  create table work.e35_diff as
    select coalesce(n.plan_cd, p.plan_cd) as plan_cd,
           coalesce(n.month, p.month) as month format=yymmn6.,
           p.total_paid as old_total,
           n.total_paid as new_total,
           p.version as old_version,
           case
             when p.plan_cd is missing then 'NEW'
             when n.plan_cd is missing then 'REMOVED'
             else 'CHANGED'
           end as change_type length=8
      from work.e35_published(where=(current_flag = 1)) as p
           full join work.e35_new as n
           on p.plan_cd = n.plan_cd and p.month = n.month
      where p.plan_cd is missing
         or n.plan_cd is missing
         or round(p.total_paid, 0.01) ne round(n.total_paid, 0.01)
      order by plan_cd;
quit;

/* --------------------------------------------------------------------------
   2c. Write the audit rows
   -------------------------------------------------------------------------- */
/* REMEMBER: Never overwrite a published number without a trace. Each
   audit row says which key, old value, new value, difference, which
   version replaced which, why, who and when. */
data work.e35_audit;
  set work.e35_diff;
  length reason $80 restated_by $32;
  diff        = sum(new_total, 0) - sum(old_total, 0);
  new_version = sum(old_version, 0) + 1;
  reason      = "&E35_REASON.";
  restated_by = "&SYSUSERID.";
  restated_on = &E35_RUN_DT.;
  format restated_on yymmdd10.;
run;

/* --------------------------------------------------------------------------
   2d. Apply: retire the old current rows, add the new versions
   -------------------------------------------------------------------------- */
/* REMEMBER: Keep every version in the published table and flag the
   current one. "As published" and "as restated" are then both a WHERE
   away, and nothing is lost. */
proc sql;
  update work.e35_published as p
    set current_flag = 0
    where current_flag = 1
      and exists (select 1 from work.e35_audit as a
                   where a.plan_cd = p.plan_cd and a.month = p.month);

  insert into work.e35_published
      (plan_cd, month, total_paid, version, current_flag, published_on)
    select plan_cd, month, new_total, new_version, 1, restated_on
      from work.e35_audit
      where change_type ne 'REMOVED';
quit;

/* ==========================================================================
   3. Check it
   ========================================================================== */
title 'e35: audit trail';
proc print data=work.e35_audit noobs;
  var plan_cd month change_type old_total new_total diff new_version reason;
run;
title 'e35: published table, all versions';
proc print data=work.e35_published noobs;
run;
title;

/* PPO 300 -> 280, HDHP 300 -> 340, EPO new 90. HMO unchanged. */
%EX_ASSERT_ROWS(ds=work.e35_audit, min=3, max=3, label=e35 three audit rows)
/* 3 original + 3 new versions. */
%EX_ASSERT_ROWS(ds=work.e35_published, min=6, max=6, label=e35 all versions kept)

proc sql noprint;
  select count(*), sum(total_paid) into :E35_N_CUR trimmed, :E35_CUR_TOTAL trimmed
    from work.e35_published where current_flag = 1;
  select sum(paid_amt) into :E35_SRC_TOTAL trimmed
    from work.e35_claims_v2;
quit;
%EX_ASSERT_EQ(actual=&E35_N_CUR., expected=4, label=e35 one current row per plan)
/* Reconcile: the current published total equals the corrected source. */
%EX_ASSERT_EQ(actual=&E35_CUR_TOTAL., expected=&E35_SRC_TOTAL., label=e35 current total matches source)

/* ==========================================================================
   4. WHAT BREAKS IT
   4a. Use an INNER JOIN in 2b. EPO, which only exists in the new data,
       is not found, so it is never published. 2 audit rows, 3 current
       rows, and the reconcile check fails: 740 against 830.

   4b. Compare raw sums (p.total_paid ne n.total_paid) on real money data
       with many cents. Two totals that print the same can differ in the
       last binary digit, so an unchanged plan shows up as CHANGED with a
       difference of 0.00. Round to the cent first.

   4c. Run section 2 twice. The second run finds no differences (the
       current rows already match), so it writes 0 audit rows and changes
       nothing. That is correct; check it by rerunning 2b to 2d.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e35.md)
   Q1. A published number has to change. How do you restate it so that
       the old number and the reason are not lost?
   Q2. How do you find which keys are new, changed or removed between two
       versions of a summary?
   Q3. How do you prove the restated numbers are right?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
