/* EXAMPLE  : e42 - Price claims in parallel with DS2 packages and threads
 * SCENARIO : Practice scenario on synthetic data. The plan's share of each
 *            claim is worked out by one rule. The same rule must give the
 *            same total when several threads split the claims between them.
 * TOPIC    : PROC DS2: PACKAGE and METHOD, THREAD and SET FROM, partial
 *            totals, BY without a sort, DECIMAL, local variables
 * SKILL    : SAS Base data manipulation; debug and optimize
 * SOURCES  : SAS 9.4 DS2 Language Reference (PACKAGE, METHOD, THREAD, SET
 *            FROM, BY, DECLARE), documentation.sas.com.
 *            blogs.sas.com, "Jedi SAS Tricks: Warp Speed DATA Steps with DS2".
 * REVISION : study/revision/10_modernization_integration.md, study/revision/08_performance_tuning.md
 *
 * Purpose: Write a rule once as a DS2 method, use it in one thread and in
 *          two, and prove both match a DATA step.
 * Inputs:  None. Step 1 makes the input. E42_N_ROWS sets the claims size.
 * Outputs: WORK.E42_CLAIMS, WORK.E42_BASE, WORK.E42_RULES (package),
 *          WORK.E42_DS2, WORK.E42_PRICE (thread), WORK.E42_PARTS,
 *          WORK.E42_BY_PLAN, WORK.E42_EXACT.
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4) and submit it. It needs no other file:
 *          the SETUP block below holds the options and check macros.
 *
 * EXPECTED LOG: no ERROR, no WARNING; PASS lines from the checks.
 *
 * MEASURING: this example makes no speed claims. Threads help when the work
 *          per row is heavy, not when reading the file is the slow part. To
 *          see for yourself, set E42_N_ROWS to 5000000, add
 *          options fullstimer;  and compare "real time" and "cpu time" of
 *          the DS2 steps with the DATA step.
 *
 * ON VIYA: DS2 also runs in CAS, where each thread reads its own part of the
 *          table. Code that adds up partial totals already fits that.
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

%let E42_N_ROWS = 400;

/* ==========================================================================
   1. Make the input
   Rows are not sorted by plan. Every 50th claim has no allowed amount yet.
   ========================================================================== */
data work.e42_claims;
  call streaminit(2026);
  length claim_id $8 plan_cd $4;
  array codes{4} $4 _temporary_ ('PPO' 'HMO' 'HDHP' 'EPO');
  array deds{4} _temporary_ (50 0 200 100);
  do i = 1 to &E42_N_ROWS.;
    claim_id    = cats('CL', put(i, z6.));
    plan_cd     = codes{mod(i, 4) + 1};
    ded_amt     = deds{mod(i, 4) + 1};
    coins_rate  = 0.2;
    allowed_amt = round(rand('uniform') * 1000, 0.01);
    if mod(i, 50) = 0 then allowed_amt = .;
    output;
  end;
  drop i;
run;

%let E42_N_OPEN = %eval(&E42_N_ROWS. / 50);

/* The answer to match, from a DATA step. */
data work.e42_base;
  set work.e42_claims;
  if not missing(allowed_amt) then
    paid_amt = round(max(allowed_amt - ded_amt, 0) * (1 - coins_rate), 0.01);
run;

%EX_ASSERT_ROWS(ds=work.e42_base, min=&E42_N_ROWS., max=&E42_N_ROWS., label=e42 claims)

/* ==========================================================================
   2. The technique
   2a. A package holds the rule, and a data program uses it
   ========================================================================== */
proc ds2;
  /* REMEMBER: DS2 never replaces a table, package or thread unless you say
     OVERWRITE=YES. A DATA step replaces it without asking. */
  package work.e42_rules / overwrite=yes;
    /* Parameters and the variables declared inside a method are local: they
       cannot clash with a column and are never written to the output. */
    method plan_pays(double allowed, double ded, double coins) returns double;
      dcl double pays;
      /* MAX ignores missing values, so without this test a claim with no
         allowed amount would be priced at 0. */
      if not missing(allowed) then
        pays = round(max(allowed - ded, 0) * (1 - coins), 0.01);
      return pays;
    end;
  endpackage;
  run;

  data work.e42_ds2 / overwrite=yes;
    /* REMEMBER: A variable declared outside every method is global, and only
       global variables become columns. */
    dcl double paid_amt;
    dcl package work.e42_rules rules();
    method run();
      set work.e42_claims;
      paid_amt = rules.plan_pays(allowed_amt, ded_amt, coins_rate);
    end;
  enddata;
  run;
quit;

/* --------------------------------------------------------------------------
   2b. The same rule in two threads
   Each thread runs INIT once, RUN for each row it is given, then TERM once.
   -------------------------------------------------------------------------- */
proc ds2;
  thread work.e42_price / overwrite=yes;
    dcl double thread_no n_priced paid_total paid_amt;
    dcl package work.e42_rules rules();
    /* Without RETAIN, a global variable is set to missing before each row. */
    retain n_priced paid_total;
    keep thread_no n_priced paid_total;

    method init();
      n_priced   = 0;
      paid_total = 0;
    end;

    method run();
      set work.e42_claims;
      paid_amt = rules.plan_pays(allowed_amt, ded_amt, coins_rate);
      if not missing(paid_amt) then do;
        n_priced   = n_priced + 1;
        paid_total = paid_total + paid_amt;
      end;
    end;

    /* REMEMBER: Each thread sees only its own rows, so what it has here is a
       partial total. Another step must add the parts. */
    method term();
      thread_no = _threadid_;
      output;
    end;
  endthread;
  run;

  data work.e42_parts / overwrite=yes;
    dcl thread work.e42_price pricer;
    method run();
      set from pricer threads=2;
    end;
  enddata;
  run;
quit;

proc sql noprint;
  select sum(n_priced), sum(paid_total) format=20.2
    into :E42_N_THREADS trimmed, :E42_PAID_THREADS trimmed
    from work.e42_parts;
  select count(paid_amt), sum(paid_amt) format=20.2
    into :E42_N_BASE trimmed, :E42_PAID_BASE trimmed
    from work.e42_base;
quit;

/* --------------------------------------------------------------------------
   2c. Totals by plan without PROC SORT
   REMEMBER: DS2 puts the rows in BY order itself, so the input need not be
   sorted. BY must come straight after the SET it belongs to.
   -------------------------------------------------------------------------- */
proc ds2;
  data work.e42_by_plan / overwrite=yes;
    dcl double n_priced paid_total;
    retain n_priced paid_total;
    keep plan_cd n_priced paid_total;
    method run();
      set work.e42_ds2;
      by plan_cd;
      if first.plan_cd then do;
        n_priced   = 0;
        paid_total = 0;
      end;
      if not missing(paid_amt) then do;
        n_priced   = n_priced + 1;
        paid_total = paid_total + paid_amt;
      end;
      if last.plan_cd then do;
        paid_total = round(paid_total, 0.01);
        output;
      end;
    end;
  enddata;
  run;
quit;

/* --------------------------------------------------------------------------
   2d. Money that adds up exactly
   A SAS number (DOUBLE) cannot hold 0.1 exactly, so ten of them do not make
   1. DECIMAL can, and the letter n marks a decimal constant.
   REMEMBER: A SAS data set stores only DOUBLE and CHAR. DECIMAL is exact
   while DS2 works on it, and becomes a DOUBLE when it is saved.
   -------------------------------------------------------------------------- */
proc ds2;
  data work.e42_exact / overwrite=yes;
    dcl double double_ok decimal_ok;
    method init();
      dcl double dime sum_double;
      dcl decimal(12,2) sum_decimal;
      dcl int i;
      dime        = 0.1;
      sum_double  = 0;
      sum_decimal = 0.00n;
      do i = 1 to 10;
        sum_double  = sum_double + dime;
        sum_decimal = sum_decimal + 0.10n;
      end;
      double_ok  = 0;
      decimal_ok = 0;
      if sum_double = 1 then double_ok = 1;
      if sum_decimal = 1.00n then decimal_ok = 1;
      output;
    end;
  enddata;
  run;
quit;

proc sql noprint;
  select double_ok, decimal_ok
    into :E42_DOUBLE_OK trimmed, :E42_DECIMAL_OK trimmed
    from work.e42_exact;
quit;

/* ==========================================================================
   3. Show the result and check it
   ========================================================================== */
title 'e42: one partial total per thread';
proc print data=work.e42_parts noobs;
run;
title 'e42: totals by plan';
proc print data=work.e42_by_plan noobs;
run;
title;

proc sort data=work.e42_ds2 out=work.e42_ds2_sorted;
  by claim_id;
run;
proc compare base=work.e42_base compare=work.e42_ds2_sorted noprint criterion=1e-9;
  id claim_id;
run;
%EX_COMPARE_OK(label=e42 DS2 package vs DATA step)

%EX_ASSERT_EQ(actual=&E42_N_BASE., expected=%eval(&E42_N_ROWS. - &E42_N_OPEN.),
              label=e42 claims with no amount are not priced)
%EX_ASSERT_EQ(actual=&E42_N_THREADS., expected=&E42_N_BASE., label=e42 threads priced every claim once)
%EX_ASSERT_EQ(actual=&E42_PAID_THREADS., expected=&E42_PAID_BASE., label=e42 thread parts add up to the total)

proc sql;
  create table work.e42_by_plan_sql as
  select plan_cd, count(paid_amt) as n_priced, round(sum(paid_amt), 0.01) as paid_total
  from work.e42_base
  group by plan_cd
  order by plan_cd;
quit;
proc compare base=work.e42_by_plan_sql compare=work.e42_by_plan noprint criterion=1e-9;
  id plan_cd;
run;
%EX_COMPARE_OK(label=e42 DS2 BY totals vs PROC SQL)

%EX_ASSERT_EQ(actual=&E42_DOUBLE_OK., expected=0, label=e42 ten DOUBLE dimes are not exactly 1)
%EX_ASSERT_EQ(actual=&E42_DECIMAL_OK., expected=1, label=e42 ten DECIMAL dimes are exactly 1)

/* ==========================================================================
   4. WHAT BREAKS IT
   (a) Use the thread output as if it were the answer:

     data _null_;
       set work.e42_parts;
       call symputx('paid', paid_total);
     run;

   Log: clean. But paid holds the part of whichever thread came last. With a
   small table one thread may read every row, so a test can pass and the
   full file still be wrong. Add up the parts, always.

   (b) Double quotes around text:

     proc ds2;
       data _null_;
         method run();
           set work.e42_claims;
           if plan_cd = "PPO" then put claim_id;
         end;
       enddata;
       run;
     quit;

   DS2 reads "PPO" as the name of a variable, not as text, so the test never
   compares with the plan code. Write 'PPO'.

   (c) Leave out OVERWRITE=YES and submit the step twice.
   Log: an ERROR the second time, because the table already exists.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e42.md)
   Q1. Why does the thread program write its totals in TERM, and why is a
       second step needed?
   Q2. What does a DS2 package give you that a macro or a copied formula
       does not?
   Q3. When is DS2 worth using instead of a DATA step, and when is it not?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
