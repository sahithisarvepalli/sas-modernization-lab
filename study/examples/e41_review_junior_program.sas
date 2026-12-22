/* EXAMPLE  : e41 - Review and document a junior's program
 * SCENARIO : Practice scenario on synthetic data. A new team member wrote a
 *            monthly paid-claims-by-plan program. It runs without an ERROR,
 *            but the totals do not match finance. You review it, list the
 *            findings, rewrite it, and fill in the technical spec.
 * TOPIC    : Code review: what to look for and how to write a finding;
 *            the rewrite (parameters, IN= logic, sum statement vs plus,
 *            CLASS and missing values, checks); the technical spec
 * SKILL    : SME and mentoring; integration and documentation; validation
 * SOURCES  : docs/templates/technical_spec.md (this repo); SAS 9.4 DATA
 *            Step Statements: Reference (MERGE, IN=, sum statement), Base
 *            SAS 9.4 Procedures Guide (PROC MEANS CLASS, MISSING),
 *            documentation.sas.com.
 * REVISION : study/revision/09_validation.md; e04, e11, e18, e29, e38
 *
 * Purpose: Practise a code review end to end: findings, a fixed program
 *          with checks, and a spec. The spec is e41_tech_spec.md.
 * Inputs:  None. Step 1 makes the input.
 * Outputs: WORK.E41_MEMBERS, WORK.E41_CLAIMS, WORK.E41_JAN_DETAIL,
 *          WORK.E41_JAN_ORPHANS, WORK.E41_JAN_SUMMARY.
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4) and submit it. It needs no other file:
 *          the SETUP block below holds the options and check macros.
 *
 * EXPECTED LOG: ">> e41" NOTE lines, PASS lines. No ERROR, no WARNING.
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
   Planted: M4 has no plan; claim C5 belongs to M9, who is not a member;
   C6 is in February.
   ========================================================================== */
data work.e41_members;
  infile datalines dsd truncover;
  input member_id :$4. plan_cd :$4.;
datalines;
M1,PPO
M2,HMO
M3,HDHP
M4,
;
run;

data work.e41_claims;
  infile datalines dsd truncover;
  input claim_id :$4. member_id :$4. paid_dt :yymmdd10. paid_amt;
  format paid_dt yymmdd10.;
datalines;
C1,M1,2025-01-05,100
C2,M2,2025-01-10,50
C3,M3,2025-01-15,300
C4,M4,2025-01-20,20
C5,M9,2025-01-25,40
C6,M1,2025-02-03,70
;
run;

/* ==========================================================================
   2. The technique
   2a. The program under review (kept as a comment; do not run it)

   data claims;
     set e41_claims;
     if paid_dt >= '01JAN2025'd;                              [F1]
     plan = substr(plan_cd, 1, 3);                            [F2]
   run;
   proc sort data=claims; by member_id; run;
   proc sort data=e41_members; by member_id; run;
   data final;                                                [F3]
     merge claims e41_members;                                [F4]
     by member_id;
     total = total + paid_amt;                                [F5]
   run;
   proc means data=final sum;
     class plan_cd;                                           [F6]
     var paid_amt;
   run;

   2b. The findings, most serious first
   REMEMBER: Write each finding as: where, what happens, why it matters,
   the fix. Lead with what changes the numbers. Be specific and kind:
   the aim is a correct program and a colleague who learns the pattern.

   [F1] Wrong rows. The filter has no end date, so February (C6) is
        counted in January, and the month is typed into the code. Fix: a
        month= parameter and a WHERE with a start AND an end date.
   [F4] Wrong rows. MERGE without IN= keeps members with no claims (as
        rows with a missing amount) and claims with no member (C5, which
        no plan should be paid for). Fix: IN= flags, keep matches, and
        write orphans to their own table so someone follows them up.
   [F6] Missing rows in the output. PROC MEANS drops rows whose CLASS
        value is missing, so M4's claim disappears from the totals with
        no message. Fix: the MISSING option, or map a blank plan to
        UNKNOWN before summarising.
   [F5] A column that is always missing. "total = total + paid_amt" is
        missing on every row, because total starts missing and plus
        returns missing. If a running total was meant, the sum statement
        "total + paid_amt;" retains and ignores missing. It is not used
        anyway: remove it.
   [F2] A latent bug. SUBSTR(plan_cd, 1, 3) turns HDHP into HDH. "plan" is
        not used either, but someone will use it. Remove it.
   [F3] Maintainability. Names like CLAIMS and FINAL overwrite other
        WORK tables; there is no header, no parameters, no checks. Fix: a
        macro with a header, keyword parameters, guard clauses and a
        reconciliation check (e29, e38).
   ========================================================================== */

/* --------------------------------------------------------------------------
   2c. The rewrite
   -------------------------------------------------------------------------- */
/* REMEMBER: A review is not finished until the fix is shown to give the
   right numbers. Reconcile: every claim in the month is either in the
   summary or in the orphan table, and the amounts add up. */
%macro e41_monthly_paid(month=, prefix=);
  %local mm start_dt end_dt n_month amt_month amt_sum amt_orph;
  %global E41_RC;
  %let E41_RC = 1;

  %if %length(&month.) ne 6 or %sysfunc(verify(&month., 0123456789)) > 0 %then %do;
    %put %str(E)RROR: [e41_monthly_paid] month=&month. must be YYYYMM.;
    %return;
  %end;
  %let mm = %substr(&month., 5, 2);
  %if &mm. < 1 or &mm. > 12 %then %do;
    %put %str(E)RROR: [e41_monthly_paid] month=&month. has no month &mm..;
    %return;
  %end;
  %if %length(&prefix.) = 0 %then %do;
    %put %str(E)RROR: [e41_monthly_paid] prefix= is required.;
    %return;
  %end;

  %let start_dt = %sysfunc(mdy(&mm., 1, %substr(&month., 1, 4)));
  %let end_dt   = %sysfunc(intnx(month, &start_dt., 0, e));

  proc sort data=work.e41_claims(where=(paid_dt between &start_dt. and &end_dt.))
            out=work._e41_claims_m;
    by member_id;
  run;
  proc sort data=work.e41_members out=work._e41_members;
    by member_id;
  run;

  data &prefix._detail &prefix._orphans;
    merge work._e41_claims_m(in=in_claim) work._e41_members(in=in_member);
    by member_id;
    if in_claim and in_member then do;
      if missing(plan_cd) then plan_cd = 'UNKN';
      output &prefix._detail;
    end;
    else if in_claim then output &prefix._orphans;
  run;

  proc sql;
    create table &prefix._summary as
      select plan_cd, count(*) as n_claims, sum(paid_amt) as total_paid
        from &prefix._detail
        group by plan_cd;
  quit;

  /* Reconcile: month's claims = summary + orphans, rows and amount. */
  proc sql noprint;
    select count(*), sum(paid_amt) format=16.2 into :n_month trimmed, :amt_month trimmed
      from work._e41_claims_m;
    select sum(total_paid) format=16.2 into :amt_sum trimmed from &prefix._summary;
    select coalesce(sum(paid_amt), 0) format=16.2 into :amt_orph trimmed from &prefix._orphans;
  quit;
  %if %sysevalf(&amt_month. ne &amt_sum. + &amt_orph.) %then %do;
    %put %str(E)RROR: [e41_monthly_paid] month total &amt_month. is not summary &amt_sum. + orphans &amt_orph..;
    %return;
  %end;
  %put NOTE: >> e41 &month.: &n_month. claims, &amt_month. paid = &amt_sum. in plans + &amt_orph. orphaned.;

  proc datasets library=work nolist;
    delete _e41_claims_m _e41_members;
  quit;
  %let E41_RC = 0;
%mend e41_monthly_paid;

%e41_monthly_paid(month=202501, prefix=work.e41_jan)

/* ==========================================================================
   3. Check it
   ========================================================================== */
title 'e41: January paid by plan (after review)';
proc print data=work.e41_jan_summary noobs;
run;
title;

%EX_ASSERT_EQ(actual=&E41_RC., expected=0, label=e41 rewrite ran)
/* PPO 100, HMO 50, HDHP 300, UNKN 20. C6 (February) is out. */
%EX_ASSERT_ROWS(ds=work.e41_jan_summary, min=4, max=4, label=e41 four plans incl. UNKN)
%EX_ASSERT_ROWS(ds=work.e41_jan_orphans, min=1, max=1, label=e41 C5 is an orphan)

data work.e41_hdhp;
  set work.e41_jan_summary;
  where plan_cd = 'HDHP' and total_paid = 300;
run;
%EX_ASSERT_ROWS(ds=work.e41_hdhp, min=1, max=1, label=e41 HDHP kept whole)

/* ==========================================================================
   4. WHAT BREAKS IT
   Run the program in 2a as written (copy it out of the comment). It ends
   with no ERROR, which is the problem. Its log has one clue:
     NOTE: Missing values were generated as a result of performing an
           operation on missing values.
   from [F5]. Its PROC MEANS output mixes January and February, and
   leaves out both M4's claim and M9's (their plan_cd is missing, so CLASS
   drops them). The review finds what the log does not.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e41.md)
   Q1. You are asked to review a junior colleague's SAS program. What do
       you look for, in what order?
   Q2. How do you give the feedback?
   Q3. What goes in a technical spec for a SAS program, and who uses it?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
