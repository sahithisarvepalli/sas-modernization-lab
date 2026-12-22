/* EXAMPLE  : e23 - Why &x is unresolved (or stale) right after CALL SYMPUTX
 * SCENARIO : Practice scenario on synthetic data. A job counts claims, saves
 *            the count to a macro variable, and calls a per-client macro
 *            from a DATA step. The counts come out blank or from last run.
 * TOPIC    : Macro compile time vs DATA step execution time, SYMGET,
 *            CALL EXECUTE timing and %NRSTR
 * SKILL    : Macro development; debugging
 * SOURCES  : SAS 9.4 Macro Language: Reference ("Timing Issues", CALL
 *            EXECUTE routine, SYMGET function), documentation.sas.com.
 * REVISION : study/revision/04_macro_variables.md; debug drill 6
 *
 * Purpose: Show when a macro variable set in a DATA step can be used, and
 *          why CALL EXECUTE needs %NRSTR around a macro call.
 * Inputs:  None. Step 1 makes the input.
 * Outputs: WORK.E23_CLAIMS, WORK.E23_CLIENTS, WORK.E23_RESULTS; macro
 *          variable E23_N_ROWS.
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4) and submit it. It needs no other file:
 *          the SETUP block below holds the options and check macros.
 *
 * EXPECTED LOG: "CALL EXECUTE generated line" NOTEs, ">> e23" NOTE lines,
 *          PASS lines. No ERROR, no WARNING.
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
data work.e23_claims;
  infile datalines dsd truncover;
  input claim_id :$5. client_cd :$3.;
datalines;
C0001,CLA
C0002,CLB
C0003,CLA
C0004,CLA
C0005,CLB
;
run;

proc sort data=work.e23_claims(keep=client_cd) out=work.e23_clients nodupkey;
  by client_cd;
run;

/* ==========================================================================
   2. The technique
   2a. Using a value in the same step and in the next step
   ========================================================================== */
/* REMEMBER: &name in a DATA step is resolved when the step is compiled,
   before any row is read. A value set by CALL SYMPUTX during execution is
   there for the NEXT step. Inside the same step, read it with SYMGET. */
data _null_;
  set work.e23_claims end=last;
  if last then do;
    call symputx('E23_N_ROWS', _n_, 'G');
    n_now = symget('E23_N_ROWS');
    putlog 'NOTE: >> e23 SYMGET in the same step sees ' n_now=;
  end;
run;
%put NOTE: >> e23 the next step sees E23_N_ROWS=&E23_N_ROWS.;

/* --------------------------------------------------------------------------
   2b. CALL EXECUTE and macro timing
   The macro counts one client's claims into a %LOCAL and appends a result
   row that quotes the count.
   -------------------------------------------------------------------------- */
%macro e23_count(client=, mode=);
  %local n;
  proc sql noprint;
    select count(*) into :n trimmed
    from work.e23_claims
    where client_cd = "&client.";
  quit;
  data work.e23_one;
    length client_cd $3 mode $5 n_txt $8;
    client_cd = "&client.";
    mode      = "&mode.";
    n_txt     = "&n.";
  run;
  proc append base=work.e23_results data=work.e23_one;
  run;
%mend e23_count;

/* Empty results table each run, so reruns do not pile up rows. */
data work.e23_results;
  length client_cd $3 mode $5 n_txt $8;
  stop;
run;

/* REMEMBER: CALL EXECUTE runs a macro's own logic (%LET, %IF, &n)
   immediately, inside the DATA step, but only queues the SAS code the
   macro generates to run after the step. So &n is resolved before the
   PROC SQL that sets it has run. Wrap the call in %NRSTR to queue the
   whole macro call instead. */

/* EARLY: no %NRSTR. &n resolves while the DATA step runs: blank. */
data _null_;
  set work.e23_clients;
  call execute(cats('%e23_count(client=', client_cd, ', mode=EARLY)'));
run;

/* LATE: %NRSTR delays the call itself until after the step. */
data _null_;
  set work.e23_clients;
  call execute(cats('%nrstr(%e23_count(client=', client_cd, ', mode=LATE))'));
run;

/* The EARLY run's PROC SQL ran later with no macro active, so its INTO
   created a GLOBAL macro variable n. Clean it up. */
%symdel n / nowarn;

/* ==========================================================================
   3. Show the result and check it
   ========================================================================== */
title 'e23: counts by call style';
proc print data=work.e23_results noobs;
run;
title;

%EX_ASSERT_EQ(actual=&E23_N_ROWS., expected=5, label=e23 count available in the next step)

data work.e23_early_blank;
  set work.e23_results;
  where mode = 'EARLY' and missing(n_txt);
run;
%EX_ASSERT_ROWS(ds=work.e23_early_blank, min=2, max=2, label=e23 EARLY calls saw a blank count)

data work.e23_late_ok;
  set work.e23_results;
  where mode = 'LATE'
    and ((client_cd = 'CLA' and n_txt = '3') or (client_cd = 'CLB' and n_txt = '2'));
run;
%EX_ASSERT_ROWS(ds=work.e23_late_ok, min=2, max=2, label=e23 LATE calls saw the right count)

/* ==========================================================================
   4. WHAT BREAKS IT
   Use the value in the same step:

     data _null_;
       set work.e23_claims end=last;
       if last then do;
         call symputx('E23_FRESH', _n_);
         put "Rows: &E23_FRESH.";
       end;
     run;

   Log, first run in a session:
        WARNING: Apparent symbolic reference E23_FRESH not resolved.
   and the PUT writes "Rows: &E23_FRESH.". Second run: no WARNING, but it
   prints the value from the FIRST run, because &E23_FRESH resolved at
   compile time to whatever was already there. Stale values are worse
   than warnings: nothing tells you.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e23.md)
   Q1. Why can't you use &x in the same DATA step that runs CALL SYMPUTX
       for x? Give two ways around it.
   Q2. What runs when, with CALL EXECUTE('%mymacro(...)')? Why does %NRSTR
       fix the timing?
   Q3. After the EARLY run, a global macro variable n exists. Where did it
       come from, and why is that a risk?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
