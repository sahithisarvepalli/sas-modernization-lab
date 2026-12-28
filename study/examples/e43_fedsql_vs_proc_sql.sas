/* EXAMPLE  : e43 - Rewrite a PROC SQL summary in PROC FEDSQL
 * SCENARIO : Practice scenario on synthetic data. A paid-by-plan summary is
 *            written in PROC SQL. It has to move to FedSQL, the SQL that SAS
 *            Viya runs in CAS, without any number changing.
 * TOPIC    : PROC FEDSQL vs PROC SQL: quotes and %TSLIT, CASE instead of
 *            true/false sums, no remerge, no INTO, LIMIT, ANSIMODE
 * SKILL    : SAS Base data manipulation (SQL); validation
 * SOURCES  : SAS 9.4 FedSQL Language Reference (SELECT statement, "How
 *            FedSQL Processes Nulls and SAS Missing Values"),
 *            documentation.sas.com.
 *            communities.sas.com, "FEDSQL vs SQL Grouping" (the error in 4a).
 * REVISION : study/revision/10_modernization_integration.md, study/revision/09_validation.md
 *
 * Purpose: Show each PROC SQL habit that FedSQL refuses or treats
 *          differently, with a form that works, and prove the results match.
 * Inputs:  None. Step 1 makes the input.
 * Outputs: WORK.E43_PLANS, WORK.E43_CLAIMS, WORK.E43_SQL, WORK.E43_FED,
 *          WORK.E43_SHARE_SQL, WORK.E43_SHARE_FED, WORK.E43_ONE_PLAN,
 *          WORK.E43_SMALL_SAS, WORK.E43_SMALL_ANSI.
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4) and submit it. It needs no other file:
 *          the SETUP block below holds the options and check macros.
 *
 * EXPECTED LOG: no ERROR, no WARNING; PASS lines from the checks. PROC SQL
 *          notes that it remerges summary statistics (2b).
 *
 * MEASURING: this example makes no speed claims. On local SAS data sets
 *          FedSQL can be slower than PROC SQL. Its reasons are other
 *          databases, ANSI types and CAS.
 */

 *          the SETUP BEGIN and SETUP END lines, so each file runs on its
 *          own. After editing the block here, run
 *            python ci/sync_example_setup.py
 *          to copy it into the examples. The static checker fails if a copy
 *          drifts.
 *
 * Why not pipeline_config.sas? src/pipeline/pipeline_config.sas needs the repo uploaded
 * and the PROJECT_ROOT environment variable set, and %AUDIT_LOG writes a file
 * under it. The examples stay single files that run in SAS OnDemand as they
 * are. %EX_ASSERT_ROWS keeps the same ds=/min=/max=/label= parameters as
 * %ASSERT_ROWCOUNT but only writes to the log and never stops the session.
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
   Claims 9 and 33 have no paid amount yet. Plan BAD is not in the plan table.
   ========================================================================== */
data work.e43_plans;
  infile datalines dsd truncover;
  input plan_cd :$4. plan_desc :$30.;
datalines;
PPO,Preferred Provider Org
HMO,Health Maintenance Org
HDHP,High Deductible Plan
EPO,Exclusive Provider Org
;
run;

data work.e43_claims;
  length claim_id $8 plan_cd $4;
  array codes{5} $4 _temporary_ ('PPO' 'HMO' 'HDHP' 'EPO' 'BAD');
  do i = 1 to 60;
    claim_id = cats('CL', put(i, z6.));
    plan_cd  = codes{mod(i, 5) + 1};
    paid_amt = mod(i * 137, 900) + 0.25 * mod(i, 4);
    if i in (9, 33) then paid_amt = .;
    output;
  end;
  drop i;
run;

%EX_ASSERT_ROWS(ds=work.e43_claims, min=60, max=60, label=e43 claims)

/* The PROC SQL version to match. */
proc sql;
  create table work.e43_sql as
  select p.plan_cd, p.plan_desc,
         count(c.claim_id)            as n_claims,
         sum(c.paid_amt >= 500)       as n_large,
         round(sum(c.paid_amt), 0.01) as paid_total
  from work.e43_claims as c
       inner join work.e43_plans as p
       on c.plan_cd = p.plan_cd
  group by p.plan_cd, p.plan_desc
  order by p.plan_cd;

  create table work.e43_share_sql as
  select plan_cd, round(100 * paid_total / sum(paid_total), 0.01) as pct_paid
  from work.e43_sql
  order by plan_cd;
quit;

/* ==========================================================================
   2. The technique
   REMEMBER: FedSQL in SAS 9.4 does not replace a table that exists. Delete
   the old one first, or a second submit fails.
   ========================================================================== */
proc datasets library=work nolist nowarn;
  delete e43_fed e43_share_fed e43_one_plan e43_small_sas e43_small_ansi;
quit;

%let E43_PLAN = PPO;

title 'e43: top two plans by paid amount';

proc fedsql;
  /* 2a. PROC SQL adds up a comparison because true is 1. FedSQL follows the
     ANSI standard, so say it with CASE. CASE works in both. */
  create table work.e43_fed as
  select p.plan_cd, p.plan_desc,
         count(c.claim_id)                                    as n_claims,
         sum(case when c.paid_amt >= 500 then 1 else 0 end)   as n_large,
         round(sum(c.paid_amt), 0.01)                         as paid_total
  from work.e43_claims as c
       inner join work.e43_plans as p
       on c.plan_cd = p.plan_cd
  group by p.plan_cd, p.plan_desc;

  /* 2b. REMEMBER: FedSQL never remerges. PROC SQL lets a row use the total
     of all rows (sum(paid_total) above) and writes a NOTE. In FedSQL, work
     out the total in its own query and join it back. */
  create table work.e43_share_fed as
  select s.plan_cd, round(100 * s.paid_total / a.all_paid, 0.01) as pct_paid
  from work.e43_fed as s
       cross join (select sum(paid_total) as all_paid from work.e43_fed) as a;

  /* 2c. REMEMBER: In FedSQL double quotes hold a column name and single
     quotes hold text. A macro variable does not resolve inside single
     quotes, so %TSLIT resolves it and puts the single quotes on. */
  create table work.e43_one_plan as
  select claim_id, paid_amt
  from work.e43_claims
  where plan_cd = %tslit(&E43_PLAN.);

  /* 2d. LIMIT replaces the OUTOBS= option of PROC SQL. Always give it an
     ORDER BY, or any rows may come back. */
  select plan_cd, paid_total
  from work.e43_fed
  order by paid_total desc
  limit 2;

  /* 2e. Which claims are under 100? In SAS mode, the default here, a missing
     amount is the smallest value, so it counts as in PROC SQL. */
  create table work.e43_small_sas as
  select count(*) as n_small from work.e43_claims where paid_amt < 100;
quit;
title;

/* REMEMBER: With ANSIMODE a missing amount is a null, and "null < 100" is
   unknown, not true. The same WHERE leaves those rows out, as most databases
   do. Write  paid_amt is not null and paid_amt < 100  to mean one thing
   everywhere. */
proc fedsql ansimode;
  create table work.e43_small_ansi as
  select count(*) as n_small from work.e43_claims where paid_amt < 100;
quit;

/* FedSQL has no INTO, so PROC SQL reads its results into macro variables. */
proc sql noprint;
  select n_small into :E43_SMALL_SAS trimmed from work.e43_small_sas;
  select n_small into :E43_SMALL_ANSI trimmed from work.e43_small_ansi;
  select count(*) into :E43_EXP_SAS trimmed
    from work.e43_claims where paid_amt < 100;
  select count(*) into :E43_EXP_ANSI trimmed
    from work.e43_claims where paid_amt < 100 and not missing(paid_amt);
quit;

/* ==========================================================================
   3. Show the result and check it
   GROUP BY promises no row order, so sort before comparing.
   ========================================================================== */
proc sort data=work.e43_fed;
  by plan_cd;
run;
proc sort data=work.e43_share_fed;
  by plan_cd;
run;

title 'e43: paid by plan from FedSQL';
proc print data=work.e43_fed noobs;
run;
title;

proc compare base=work.e43_sql compare=work.e43_fed noprint criterion=1e-9;
  id plan_cd;
run;
%EX_COMPARE_OK(label=e43 FedSQL summary vs PROC SQL)

proc compare base=work.e43_share_sql compare=work.e43_share_fed noprint criterion=1e-9;
  id plan_cd;
run;
%EX_COMPARE_OK(label=e43 share of total vs PROC SQL remerge)

%EX_ASSERT_ROWS(ds=work.e43_one_plan, min=12, max=12, label=e43 TSLIT filter)
%EX_ASSERT_EQ(actual=&E43_SMALL_SAS., expected=&E43_EXP_SAS., label=e43 SAS mode counts missing as small)
%EX_ASSERT_EQ(actual=&E43_SMALL_ANSI., expected=&E43_EXP_ANSI., label=e43 ANSI mode leaves missing out)

/* ==========================================================================
   4. WHAT BREAKS IT
   (a) Let FedSQL remerge:

     proc fedsql;
       select plan_cd, plan_desc, sum(paid_total) as paid
       from work.e43_fed
       group by plan_cd;
     quit;

   Log: ERROR: Column "E43_FED.PLAN_DESC" must be GROUPed or used in an
        aggregate function
   PROC SQL runs this and remerges. Group by every plain column.

   (b) Double quotes around the macro variable:

     where plan_cd = "&E43_PLAN."

   Log: an ERROR that column "PPO" does not exist or cannot be accessed.

   (c) CALCULATED, as in  having calculated paid_total > 100 : FedSQL does not
   have the keyword. Repeat the expression, or put the query in a subquery
   and filter outside it.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e43.md)
   Q1. Which PROC SQL habits have to change in FedSQL?
   Q2. The same WHERE paid_amt < 100 gives two different counts. Why, and how
       do you write it so that it cannot?
   Q3. How would you prove that a rewritten query is safe to switch to?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
