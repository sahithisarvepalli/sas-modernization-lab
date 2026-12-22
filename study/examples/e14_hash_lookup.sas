/* EXAMPLE  : e14 - Plan lookup on a large claims table (hash object)
 * SCENARIO : Practice scenario on synthetic data. A claims table needs the
 *            plan description and carrier from a small plan table, plus the
 *            rate tiers for each plan. The claims table is big and unsorted.
 * TOPIC    : Hash FIND(), CHECK(), REF(), MULTIDATA with FIND_NEXT(),
 *            host variables; hash vs format vs SQL join
 * SKILL    : SAS Base data manipulation; debug and optimize
 * SOURCES  : SAS 9.4 Component Objects: Reference (hash object methods FIND,
 *            CHECK, REF, FIND_NEXT, NUM_ITEMS), documentation.sas.com.
 *            No paper followed.
 * REVISION : study/revision/03_combining_data.md, study/revision/08_performance_tuning.md
 *
 * Purpose: Enrich claims without sorting them, and prove the hash result
 *          equals a format lookup and a SQL left join.
 * Inputs:  None. Step 1 makes the input. E14_N_ROWS sets the claims size.
 * Outputs: WORK.E14_PLANS, WORK.E14_RATES, WORK.E14_CLAIMS, WORK.E14_HASH,
 *          WORK.E14_FMT, WORK.E14_SQL, format $E14PLAN.
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4) and submit it. It needs no other file:
 *          the SETUP block below holds the options and check macros.
 *
 * EXPECTED LOG: no ERROR, no WARNING; PASS lines from the checks.
 *
 * MEASURING: this example makes no speed claims. To compare the three
 *          lookups yourself, set E14_N_ROWS to 1000000, add
 *          options fullstimer;  and read "real time", "cpu time" and
 *          "memory" for the hash step, the format step and the SQL step.
 *          The hash step's memory grows with the plan table, not the claims.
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

%let E14_N_ROWS = 200;

/* ==========================================================================
   1. Make the input
   Plan code BAD is not in the plan table, so every 11th claim has no
   match: floor((N + 1) / 11) claims in all.
   ========================================================================== */
data work.e14_plans;
  infile datalines dsd truncover;
  input plan_cd :$4. plan_desc :$30. carrier :$12.;
datalines;
PPO,Preferred Provider Org,CarrierA
HMO,Health Maintenance Org,CarrierB
HDHP,High Deductible Plan,CarrierA
EPO,Exclusive Provider Org,CarrierC
POS,Point of Service,CarrierB
DPPO,Dental PPO,CarrierD
DHMO,Dental HMO,CarrierD
VIS,Vision,CarrierE
STD,Short Term Disability,CarrierF
LTD,Long Term Disability,CarrierF
;
run;

/* Several rows per plan: one per coverage tier. */
data work.e14_rates;
  infile datalines dsd truncover;
  input plan_cd :$4. tier :$4. rate;
datalines;
PPO,EE,210
PPO,ES,380
PPO,FAM,560
HMO,EE,180
HMO,FAM,470
HDHP,EE,120
;
run;

data work.e14_claims;
  call streaminit(2025);
  length claim_id $8 claimant_id $6 plan_cd $4;
  array codes{11} $4 _temporary_
    ('PPO' 'HMO' 'HDHP' 'EPO' 'POS' 'DPPO' 'DHMO' 'VIS' 'STD' 'LTD' 'BAD');
  do i = 1 to &E14_N_ROWS.;
    claim_id    = cats('CL', put(i, z6.));
    claimant_id = cats('C', put(mod(i, 37) + 1, z4.));
    plan_cd     = codes{mod(i, 11) + 1};
    paid_amt    = round(rand('uniform') * 1000, 0.01);
    output;
  end;
  drop i;
run;

%let E14_EXP_BAD = %eval((&E14_N_ROWS. + 1) / 11);

%EX_ASSERT_ROWS(ds=work.e14_claims, min=&E14_N_ROWS., max=&E14_N_ROWS., label=e14 claims)

/* ==========================================================================
   2. The technique
   2a. Hash lookups
   ========================================================================== */
data work.e14_hash;
  if _n_ = 1 then do;
    /* REMEMBER: Every key and data variable of a hash must already exist in
       the PDV. IF 0 THEN SET on the lookup table (or a LENGTH statement)
       creates them with the right type and length at compile time. */
    if 0 then set work.e14_plans work.e14_rates(keep=tier rate);

    declare hash h_plan(dataset: 'work.e14_plans');
    h_plan.defineKey('plan_cd');
    h_plan.defineData('plan_desc', 'carrier');
    h_plan.defineDone();

    /* MULTIDATA keeps every row for a key, not just the first. */
    declare hash h_rate(dataset: 'work.e14_rates', multidata: 'y');
    h_rate.defineKey('plan_cd');
    h_rate.defineData('tier', 'rate');
    h_rate.defineDone();

    /* No dataset: this one is filled as we go. */
    declare hash h_seen();
    h_seen.defineKey('claimant_id');
    h_seen.defineDone();
  end;

  set work.e14_claims end=last;

  /* REMEMBER: Host variables come from a SET statement, so they are NOT
     reset between rows. Clear them before FIND(), or a claim with no match
     keeps the previous claim's plan_desc. */
  call missing(plan_desc, carrier);

  /* FIND copies the data variables into the PDV when the key is found.
     Always capture the return code: 0 means found. */
  rc_find    = h_plan.find();
  plan_found = (rc_find = 0);

  /* CHECK only answers "is the key there?" and copies nothing. */
  has_rates = (h_rate.check() = 0);

  /* With MULTIDATA, FIND gets the first row and FIND_NEXT the rest. */
  n_tiers  = 0;
  max_rate = .;
  rc = h_rate.find();
  do while (rc = 0);
    n_tiers  = n_tiers + 1;
    max_rate = max(max_rate, rate);
    rc = h_rate.find_next();
  end;

  /* REF adds the key if it is missing and does nothing if present: a
     one-call "distinct list". */
  rc_ref = h_seen.ref();
  if last then do;
    n_claimants = h_seen.num_items;
    call symputx('E14_N_CLAIMANTS', n_claimants);
  end;

  drop rc rc_find rc_ref tier rate n_claimants;
run;

/* --------------------------------------------------------------------------
   2b. The same plan lookup as a format
   -------------------------------------------------------------------------- */
data work.e14_fmt_cntlin;
  length fmtname $8 type $1 start $4 label $30 hlo $1;
  set work.e14_plans end=last;
  retain fmtname 'E14PLAN' type 'C';
  start = plan_cd;
  label = plan_desc;
  hlo   = ' ';
  output;
  if last then do;
    start = ' ';
    label = ' ';
    hlo   = 'O';
    output;
  end;
  keep fmtname type start label hlo;
run;

proc format cntlin=work.e14_fmt_cntlin;
run;

data work.e14_fmt;
  set work.e14_claims;
  length plan_desc $30;
  plan_desc = put(plan_cd, $e14plan.);
  keep claim_id plan_desc;
run;

/* --------------------------------------------------------------------------
   2c. The same plan lookup as a SQL left join
   -------------------------------------------------------------------------- */
proc sql;
  create table work.e14_sql as
  select c.claim_id, p.plan_desc
  from work.e14_claims as c
       left join work.e14_plans as p
       on c.plan_cd = p.plan_cd
  order by c.claim_id;
quit;

/* ==========================================================================
   3. Show the result and check it
   ========================================================================== */
title 'e14: first 12 enriched claims';
proc print data=work.e14_hash(obs=12) noobs;
  var claim_id plan_cd plan_desc carrier plan_found has_rates n_tiers max_rate;
run;
title;

data work.e14_unmatched;
  set work.e14_hash;
  where plan_found = 0;
run;
%EX_ASSERT_ROWS(ds=work.e14_unmatched, min=&E14_EXP_BAD., max=&E14_EXP_BAD., label=e14 claims with no plan)

data _null_;
  expected = min(&E14_N_ROWS., 37);
  if &E14_N_CLAIMANTS. = expected then
    putlog 'NOTE: >> e14 PASS distinct claimants via REF(): ' expected=;
  else
    putlog 'ER' 'ROR: >> e14 FAIL distinct claimants: got ' "&E14_N_CLAIMANTS." ' ' expected=;
run;

proc compare base=work.e14_sql compare=work.e14_hash(keep=claim_id plan_desc);
  id claim_id;
run;
%EX_COMPARE_OK(label=e14 hash vs SQL left join)

proc compare base=work.e14_sql compare=work.e14_fmt;
  id claim_id;
run;
%EX_COMPARE_OK(label=e14 format vs SQL left join)

/* ==========================================================================
   4. WHAT BREAKS IT
   (a) Drop the CALL MISSING line. Log: clean. But every BAD claim now
   shows the plan_desc of the claim before it, and plan_found is the only
   honest column. The hash vs SQL compare fails on those rows.

   (b) Call FIND without capturing the return code:

     data work.e14_broken_b;
       if _n_ = 1 then do;
         if 0 then set work.e14_plans;
         declare hash h(dataset: 'work.e14_plans');
         h.defineKey('plan_cd');
         h.defineData('plan_desc');
         h.defineDone();
       end;
       set work.e14_claims;
       h.find();
     run;

   Log: ERROR: Key not found.  on the first BAD claim, with a PDV dump.
   A method call whose return code is not assigned reports any failure as
   an ERROR.

   (c) Leave out IF 0 THEN SET (no host variables):
   Log: ERROR: Undeclared data symbol plan_desc for hash object at line ...
        ERROR: DATA STEP Component Object failure.  Aborted during the
        EXECUTION phase.
   See debug drill 14.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e14.md)
   Q1. When would you use a hash lookup instead of MERGE, a format or a SQL
       join? What limits a hash?
   Q2. Why does the step call CALL MISSING before FIND, and what goes
       wrong without it?
   Q3. What is the difference between FIND, CHECK and REF, and when does
       MULTIDATA matter?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
