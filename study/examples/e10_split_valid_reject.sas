/* EXAMPLE  : e10 - Splitting one feed into valid and reject datasets
 * SCENARIO : Practice scenario on synthetic data. An enrollment feed must be
 *            loaded only if each row passes basic checks. Failing rows go
 *            to a reject table with a reason, so the sender can fix them.
 * TOPIC    : Multiple OUTPUT targets, SELECT/WHEN/OTHERWISE, a reject-reason
 *            column, collecting every reason with CATX, row reconciliation
 * JD SKILL : SAS Base data manipulation; workflow automation
 * SOURCES  : SAS 9.4 DATA Step Statements reference (SELECT, OUTPUT, DATA
 *            statement), SET statement NOBS= option, documentation.sas.com.
 *            No paper followed.
 * REVISION : study/revision/09_validation.md
 *
 * Purpose: Route every row to exactly one of two tables in one pass and
 *          prove no row was lost.
 * Inputs:  None. Step 1 makes the input.
 * Outputs: WORK.E10_FEED, WORK.E10_VALID, WORK.E10_REJECT.
 * Usage:   %let PROJECT_ROOT = ~/sas-modernization-lab;   (once per session)
 *          %include "&PROJECT_ROOT./study/examples/e10_split_valid_reject.sas";
 *
 * EXPECTED LOG: no ERROR, no WARNING; ">> reconcile" PASS line; PASS lines.
 */

%include "&PROJECT_ROOT./study/examples/_setup.sas";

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
   5. INTERVIEW (answers in answers/e10.md)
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
