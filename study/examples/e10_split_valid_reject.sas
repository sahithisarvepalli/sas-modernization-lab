/* EXAMPLE  : e10 - Splitting one feed into valid and reject datasets
 * SCENARIO : Practice scenario on synthetic data. An enrollment feed must be
 *            loaded only if each row passes basic checks. Failing rows go
 *            to a reject table with a reason, so the sender can fix them.
 * TOPIC    : Multiple OUTPUT targets, SELECT/WHEN/OTHERWISE, a reject-reason
 *            column, collecting every reason with CATX, row reconciliation
 * SKILL    : SAS Base data manipulation; workflow automation
 * SOURCES  : SAS 9.4 DATA Step Statements reference (SELECT, OUTPUT, DATA
 *            statement), SET statement NOBS= option, documentation.sas.com.
 *            No paper followed.
 * REVISION : study/revision/09_validation.md
 *
 * Purpose: Route every row to exactly one of two tables in one pass and
 *          prove no row was lost.
 * Inputs:  None. Step 1 makes the input.
 * Outputs: WORK.E10_FEED, WORK.E10_VALID, WORK.E10_REJECT.
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4) and submit it. It needs no other file:
 *          the SETUP block below holds the options and check macros.
 *
 * EXPECTED LOG: no ERROR, no WARNING; ">> reconcile" PASS line; PASS lines.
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
   Bad rows on purpose, one problem each, plus rec 11 with four problems:
     3 missing member_id   4 unknown plan      5 month 13 in the date
     6 negative premium    7 duplicate of 2    8 missing premium
     9 premium 99,000
   ========================================================================== */
data work.e10_feed;
  infile datalines dsd truncover;
  input rec_seq member_id :$4. plan_cd :$4. eff_dt_txt :$10. tier :$4. premium;
datalines;
1,M01,PPO,2025-01-01,EE,210
2,M02,HMO,2025-01-01,ES,380
3,,PPO,2025-01-01,EE,210
4,M03,XYZ,2025-01-01,EC,300
5,M04,HDHP,2025-13-01,FAM,520
6,M05,PPO,2025-02-01,EE,-50
7,M02,HMO,2025-01-01,ES,380
8,M06,HMO,2025-03-01,EE,
9,M07,PPO,2025-02-01,FAM,99000
10,M08,HDHP,2025-01-15,ES,410
11,,XYZ,bad,EE,-1
;
run;

%EX_ASSERT_ROWS(ds=work.e10_feed, min=11, max=11, label=e10 raw feed)

/* ==========================================================================
   2. The technique
   Sort so the duplicate test can use FIRST.; rec_seq keeps the first-sent
   row as the one that loads.
   ========================================================================== */
proc sort data=work.e10_feed out=work.e10_feed_sorted;
  by member_id rec_seq;
run;

/* Each table on the DATA statement gets its own KEEP/DROP. */
/* REMEMBER: Any explicit OUTPUT turns off the implicit one. Dataset
   options on the DATA statement give each output its own columns; a KEEP or
   DROP statement applies to all of them. */
data work.e10_valid  (drop=reject_reason all_reasons)
     work.e10_reject;
  set work.e10_feed_sorted;
  by member_id;
  length reject_reason $30 all_reasons $200;
  format eff_dt yymmdd10.;

  /* ?? because the reject reason below reports bad dates; no NOTE needed. */
  eff_dt = input(eff_dt_txt, ?? yymmdd10.);

  /* SELECT stops at the first true WHEN, so the order is the priority of
     the reasons. OTHERWISE is required: without it, a row that matches no
     WHEN stops the step with an ERROR. */
  /* REMEMBER: SELECT runs the FIRST true WHEN only. Without OTHERWISE, a
     row that matches no WHEN stops the step with an ERROR. */
  select;
    when (missing(member_id))                   reject_reason = 'Missing member_id';
    when (not first.member_id)                  reject_reason = 'Duplicate member_id';
    when (plan_cd not in ('PPO' 'HMO' 'HDHP'))  reject_reason = 'Unknown plan_cd';
    when (missing(eff_dt))                      reject_reason = 'Bad eff date';
    when (missing(premium))                     reject_reason = 'Missing premium';
    when (premium < 0 or premium > 5000)        reject_reason = 'Premium out of range';
    otherwise;
  end;

  /* The sender fixes faster with every problem listed, not just the first.
     all_reasons is reset each row because it is assigned, not retained. */
  if missing(member_id)                then all_reasons = catx('; ', all_reasons, 'Missing member_id');
  if not missing(member_id) and not first.member_id
                                       then all_reasons = catx('; ', all_reasons, 'Duplicate member_id');
  if plan_cd not in ('PPO' 'HMO' 'HDHP') then all_reasons = catx('; ', all_reasons, 'Unknown plan_cd');
  if missing(eff_dt)                   then all_reasons = catx('; ', all_reasons, 'Bad eff date');
  if missing(premium)                  then all_reasons = catx('; ', all_reasons, 'Missing premium');
  else if premium < 0 or premium > 5000 then all_reasons = catx('; ', all_reasons, 'Premium out of range');

  if missing(reject_reason) then output work.e10_valid;
  else output work.e10_reject;
run;

/* ==========================================================================
   3. Show the result and check it
   ========================================================================== */
title 'e10: rejects with reasons';
proc print data=work.e10_reject noobs;
  var rec_seq member_id plan_cd eff_dt_txt premium reject_reason all_reasons;
run;

title 'e10: valid rows';
proc print data=work.e10_valid noobs;
run;
title;

/* Valid: M01, M02 (rec 2), M08. Everything else is a reject. */
%EX_ASSERT_ROWS(ds=work.e10_valid,  min=3, max=3, label=e10 valid rows)
%EX_ASSERT_ROWS(ds=work.e10_reject, min=8, max=8, label=e10 reject rows)

/* Reconcile: rows in = valid + reject. NOBS= is filled at compile time, so
   IF 0 THEN SET reads no data, and STOP ends the step after one loop. */
/* REMEMBER: Reconcile every split: rows in = rows out across all
   outputs. NOBS= is known at compile time, so no data is read. */
data _null_;
  if 0 then set work.e10_feed  (keep=rec_seq) nobs=n_in;
  if 0 then set work.e10_valid (keep=rec_seq) nobs=n_valid;
  if 0 then set work.e10_reject(keep=rec_seq) nobs=n_reject;
  if n_in = n_valid + n_reject then
    putlog 'NOTE: >> reconcile PASS e10: ' n_in= n_valid= n_reject=;
  /* Split literal: a log scanner then flags the real message, not this
     line of source when the program is echoed. */
  else
    putlog 'ER' 'ROR: >> reconcile FAIL e10: ' n_in= n_valid= n_reject=;
  stop;
run;

/* ==========================================================================
   4. WHAT BREAKS IT
   Leave out OTHERWISE:

     data work.e10_broken;
       set work.e10_feed;
       length reject_reason $30;
       select;
         when (missing(member_id)) reject_reason = 'Missing member_id';
       end;
     run;

   Log: ERROR: Unsatisfied WHEN clause and no OTHERWISE statement at line
        ... column ...
   with a PDV dump for rec 1, and the step stops there. A SELECT with no
   OTHERWISE is an assertion that some WHEN is always true.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e10.md)
   Q1. Rec 11 has four problems but reject_reason shows one. Why, and when
       is one reason enough?
   Q2. How do you write rows to two tables in one DATA step, and how do you
       give each table different columns?
   Q3. How would you prove that no row was lost or written twice between
       the feed and the two output tables?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
