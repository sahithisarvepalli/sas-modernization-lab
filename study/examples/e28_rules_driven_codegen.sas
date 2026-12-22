/* EXAMPLE  : e28 - Generate validation code from a rules table
 * SCENARIO : Practice scenario on synthetic data. Business users keep a
 *            small table of data-quality rules for claims (a rule id, a
 *            condition and a message). The job must apply every rule
 *            without anyone editing the program when a rule is added.
 * TOPIC    : Data-driven code generation two ways: CALL EXECUTE from a
 *            DATA step, and a SELECT INTO macro variable series with a %DO
 *            loop. %SUPERQ and %UNQUOTE for values holding quotes.
 * SKILL    : Workflow automation; macro development
 * SOURCES  : SAS 9.4 Macro Language: Reference (CALL EXECUTE, INTO clause,
 *            %SUPERQ, %UNQUOTE), SAS 9.4 SQL Procedure User's Guide (INTO),
 *            documentation.sas.com.
 * REVISION : study/revision/04_macro_variables.md; study/revision/05_macro_design_and_scope.md
 *
 * Purpose: Turn rows of a rules table into IF statements, run them, and
 *          show both generation methods give the same result.
 * Inputs:  None. Step 1 makes the rules table and the claims.
 * Outputs: WORK.E28_RULES, WORK.E28_CLAIMS, WORK.E28_FAILS_CE,
 *          WORK.E28_FAILS_SQL.
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4) and submit it. It needs no other file:
 *          the SETUP block below holds the options and check macros.
 *
 * EXPECTED LOG: the generated DATA step echoed with "+" in front of each
 *          line (CALL EXECUTE), MPRINT lines for the SQL method, PASS
 *          lines. No ERROR, no WARNING.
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
   ========================================================================== */
/* The rules. Conditions are written in SAS syntax and say what is WRONG.
   R03 holds quotes; R04 holds a comparison of two variables. */
data work.e28_rules;
  infile datalines dlm='|' truncover;
  length rule_id $3 condition $80 message $60;
  input rule_id $ condition $ message $;
datalines;
R01|missing(member_id)|member id is missing
R02|paid_amt < 0|negative paid amount
R03|plan_cd not in ('PPO','HMO','HDHP')|unknown plan code
R04|service_dt > paid_dt|service date after paid date
;
run;

/* 10 claims. Planted: C0002 (no member), C0005 (negative), C0007 (plan
   XYZ and service after paid: fails two rules), C0010 (service after paid). */
data work.e28_claims;
  infile datalines dsd truncover;
  input claim_id :$5. member_id :$6. plan_cd :$4. paid_amt
        service_dt :yymmdd10. paid_dt :yymmdd10.;
  format service_dt paid_dt yymmdd10.;
datalines;
C0001,M00001,PPO,120,2025-01-03,2025-01-20
C0002,,HMO,75,2025-01-05,2025-01-22
C0003,M00003,HDHP,300,2025-01-07,2025-01-25
C0004,M00004,PPO,40,2025-01-09,2025-01-21
C0005,M00005,HMO,-55,2025-01-10,2025-01-28
C0006,M00006,PPO,95,2025-01-12,2025-01-30
C0007,M00007,XYZ,60,2025-02-15,2025-02-01
C0008,M00008,HMO,180,2025-01-16,2025-02-02
C0009,M00009,HDHP,210,2025-01-18,2025-02-05
C0010,M00010,PPO,400,2025-02-20,2025-02-10
;
run;

/* ==========================================================================
   2. The technique
   2a. CALL EXECUTE: the DATA step writes code; SAS runs it after this
       step ends
   ========================================================================== */
/* REMEMBER: CALL EXECUTE stacks the text and runs it AFTER the DATA step
   that called it finishes. Macro calls inside it run immediately, so wrap
   them in %NRSTR (see e23). Plain SAS text, as here, is safe. */
/* REMEMBER: Each rule writes one output row per failing claim. One claim
   can fail several rules, so the fails table has a claim-rule key, not a
   claim key. */
data _null_;
  set work.e28_rules end=last;
  if _n_ = 1 then do;
    call execute('data work.e28_fails_ce;');
    call execute('  set work.e28_claims;');
    call execute('  length rule_id $3 message $60;');
  end;
  /* quote() wraps the message in double quotes and doubles any inside.
     Not CATS here: CATS strips the blank after "if" and glues the words. */
  call execute('  if ' || strip(condition) || ' then do; rule_id="'
               || strip(rule_id) || '"; message=' || strip(quote(strip(message)))
               || '; output; end;');
  if last then do;
    call execute('  keep claim_id rule_id message;');
    call execute('run;');
  end;
run;

/* --------------------------------------------------------------------------
   2b. SELECT INTO a numbered series, then a %DO loop
   -------------------------------------------------------------------------- */
/* REMEMBER: INTO :name1- (no upper bound) makes as many variables as rows,
   and SQLOBS says how many. Read a value holding quotes with %SUPERQ so
   the macro processor does not choke on them; %UNQUOTE then hands normal
   text back to the SAS compiler. */
proc sql noprint;
  select rule_id, condition, message
    into :e28_id1-, :e28_cond1-, :e28_msg1-
    from work.e28_rules
    order by rule_id;
quit;
%let E28_N_RULES = &sqlobs.;

%macro e28_apply_rules(in=, out=);
  %local i;
  data &out.;
    set &in.;
    length rule_id $3 message $60;
    %do i = 1 %to &E28_N_RULES.;
      if %unquote(%superq(e28_cond&i.)) then do;
        rule_id = "&&e28_id&i.";
        message = "%superq(e28_msg&i.)";
        output;
      end;
    %end;
    keep claim_id rule_id message;
  run;
%mend e28_apply_rules;

options mprint;
%e28_apply_rules(in=work.e28_claims, out=work.e28_fails_sql)
options nomprint;

/* ==========================================================================
   3. Check it
   ========================================================================== */
title "e28: rule failures (CALL EXECUTE method)";
proc print data=work.e28_fails_ce noobs;
run;
title;

/* C0002 R01, C0005 R02, C0007 R03 and R04, C0010 R04 = 5 rows. */
%EX_ASSERT_ROWS(ds=work.e28_fails_ce, min=5, max=5, label=e28 CALL EXECUTE fails)
%EX_ASSERT_EQ(actual=&E28_N_RULES., expected=4, label=e28 rules read)

proc sort data=work.e28_fails_ce;
  by claim_id rule_id;
run;
proc sort data=work.e28_fails_sql;
  by claim_id rule_id;
run;
proc compare base=work.e28_fails_ce compare=work.e28_fails_sql noprint;
  id claim_id rule_id;
run;
%EX_COMPARE_OK(label=e28 both methods agree)

/* ==========================================================================
   4. WHAT BREAKS IT
   4a. Change R02's message to: negative paid amount (R&D check)
       and in e28_apply_rules resolve it with "&&e28_msg&i." instead of
       "%superq(e28_msg&i.)". The resolved text is scanned again, sees &D,
       and the log shows:
         WARNING: Apparent symbolic reference D not resolved.
       %SUPERQ reads the value without scanning it, so no warning.
       CALL EXECUTE would warn too, because its text also passes through
       the macro processor.

   4b. Add a rule with a typo, a missing closing bracket:
         R05|missing(plan_cd|plan code is missing
       Both methods generate a broken IF, and the log shows an error such
       as "ERROR 79-322: Expecting a )." on the generated line, and the
       fails table is not built. A real job checks each rule first, for
       example by compiling it in a test step on zero rows (OBS=0).

   4c. Users can type anything into the rules table, and it runs as code.
       Keep the table under change control and review it like code.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e28.md)
   Q1. How would you apply a list of rules that changes each month without
       editing the program?
   Q2. CALL EXECUTE or SELECT INTO with a %DO loop: which do you prefer, and
       when does the difference matter?
   Q3. What can go wrong when code is generated from data, and how do you
       guard against it?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
