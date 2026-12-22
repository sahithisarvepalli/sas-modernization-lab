/* EXAMPLE  : e22 - Run the same report for each client
 * SCENARIO : Practice scenario on synthetic data. The same claims summary
 *            goes to every client each month. The client list must come
 *            from the data, not from someone editing the program.
 * TOPIC    : %LET vs CALL SYMPUTX vs PROC SQL INTO (a list and a numbered
 *            series); looping with %DO, %SCAN and COUNTW; &&var&i
 * SKILL    : Macro development; workflow automation
 * SOURCES  : SAS 9.4 Macro Language: Reference (%DO, %SCAN, CALL SYMPUTX,
 *            indirect references) and SQL Procedure User's Guide (INTO
 *            clause), documentation.sas.com.
 * REVISION : study/revision/04_macro_variables.md
 *
 * Purpose: Build the client list three ways and drive one report macro
 *          from each, proving the lists match.
 * Inputs:  None. Step 1 makes the input.
 * Outputs: WORK.E22_CLAIMS, WORK.E22_RPT_<client> per client, macro
 *          variables E22_LIST_LET, E22_LIST_SQL, E22_CL1-E22_CLn.
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4) and submit it. It needs no other file:
 *          the SETUP block below holds the options and check macros.
 *
 * EXPECTED LOG: no ERROR, no WARNING; ">> e22 report" NOTE lines; PASS lines.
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
   Bad rows on purpose: a lower-case client code (cla) that is really CLA,
   and a claim with no client.
   ========================================================================== */
data work.e22_claims;
  infile datalines dsd truncover;
  input claim_id :$5. client_cd :$3. paid_amt;
  /* Clean the key once, up front, so every list below agrees. */
  client_cd = upcase(client_cd);
datalines;
C0001,CLA,120
C0002,CLB,80
C0003,CLA,45
C0004,CLC,300
C0005,cla,60
C0006,,99
C0007,CLB,150
C0008,CLC,20
;
run;

/* ==========================================================================
   2. The technique
   2a. The report macro: one client per call
   ========================================================================== */
%macro e22_client_report(client=);
  %local n_rows;
  data work.e22_rpt_&client.;
    set work.e22_claims;
    where client_cd = "&client.";
  run;
  proc sql noprint;
    select count(*) into :n_rows trimmed from work.e22_rpt_&client.;
  quit;
  %put NOTE: >> e22 report for &client.: &n_rows. claims.;
%mend e22_client_report;

/* --------------------------------------------------------------------------
   2b. Three ways to get the list
   -------------------------------------------------------------------------- */
/* (1) %LET: fixed at the time you type it. Fine for constants, wrong for
   anything that comes from data. */
%let E22_LIST_LET = CLA CLB CLC;

/* (2) PROC SQL INTO: a space-separated list, straight from the data. */
/* REMEMBER: SELECT DISTINCT ... INTO :list SEPARATED BY ' ' builds a list;
   INTO :v1- builds a numbered series and SQLOBS holds how many. Read
   SQLOBS right after the query: the next query overwrites it. */
proc sql noprint;
  select distinct client_cd into :E22_LIST_SQL separated by ' '
  from work.e22_claims
  where not missing(client_cd);

  select distinct client_cd into :E22_CL1-
  from work.e22_claims
  where not missing(client_cd);
quit;
%let E22_N_CL = &sqlobs.;

/* (3) CALL SYMPUTX in a DATA step: one macro variable per row. */
/* REMEMBER: CALL SYMPUTX trims blanks and converts numbers without a NOTE;
   the old CALL SYMPUT does neither. The third argument ('G' or 'L') picks
   the scope. */
proc sort data=work.e22_claims(where=(not missing(client_cd)))
          out=work.e22_clients(keep=client_cd) nodupkey;
  by client_cd;
run;

data _null_;
  set work.e22_clients end=last;
  call symputx(cats('E22_SYM', _n_), client_cd, 'G');
  if last then call symputx('E22_N_SYM', _n_, 'G');
run;

/* --------------------------------------------------------------------------
   2c. Drive the report from a list or a series
   %DO loops are not allowed in open code, so each driver is a macro.
   -------------------------------------------------------------------------- */
/* REMEMBER: Loop over a list with COUNTW for the count and %SCAN for the
   i-th word. Give both the same delimiter. */
%macro e22_run_list(list=);
  %local i n client;
  %let n = %sysfunc(countw(&list., %str( )));
  %do i = 1 %to &n.;
    %let client = %scan(&list., &i., %str( ));
    %e22_client_report(client=&client.)
  %end;
%mend e22_run_list;

/* REMEMBER: &&cl&i resolves in two passes: && becomes & and &i becomes 2,
   giving &cl2, which then resolves to its value. When the prefix is itself
   a macro variable, as here, it takes three: &&&prefix.&i. */
%macro e22_run_series(prefix=, n=);
  %local i;
  %do i = 1 %to &n.;
    %e22_client_report(client=&&&prefix.&i.)
  %end;
%mend e22_run_series;

%e22_run_list(list=&E22_LIST_SQL.)
%e22_run_series(prefix=E22_CL, n=&E22_N_CL.)

/* ==========================================================================
   3. Check it
   ========================================================================== */
%EX_ASSERT_EQ(actual=&E22_LIST_SQL., expected=&E22_LIST_LET., label=e22 SQL list matches the typed list)
%EX_ASSERT_EQ(actual=&E22_N_CL.,     expected=3,                label=e22 SQL series count)
%EX_ASSERT_EQ(actual=&E22_N_SYM.,    expected=&E22_N_CL.,      label=e22 SYMPUTX series count)
%EX_ASSERT_EQ(actual=&E22_SYM2.,     expected=&E22_CL2.,       label=e22 second client both ways)

/* CLA has 3 claims once 'cla' is upper-cased. */
%EX_ASSERT_ROWS(ds=work.e22_rpt_cla, min=3, max=3, label=e22 CLA report rows)
%EX_ASSERT_ROWS(ds=work.e22_rpt_clb, min=2, max=2, label=e22 CLB report rows)
%EX_ASSERT_ROWS(ds=work.e22_rpt_clc, min=2, max=2, label=e22 CLC report rows)

/* ==========================================================================
   4. WHAT BREAKS IT
   (a) A %DO loop in open code:

     %do i = 1 %to 3;
       %put &i.;
     %end;

   Log: ERROR: The %DO statement is not valid in open code.
   (SAS 9.4M5 and later allow %IF/%THEN/%DO blocks in open code, but not
   iterative %DO loops.)

   (b) Single & in a series reference:  %e22_client_report(client=&E22_CL&i.)
   inside the loop. Log: WARNING: Apparent symbolic reference E22_CL not
   resolved. SAS tries &E22_CL first, then appends &i.

   (c) Use &sqlobs after another query has run. Log: clean, but the count
   belongs to the last query, not the one you meant.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e22.md)
   Q1. Compare %LET, CALL SYMPUTX and PROC SQL INTO: when does each set its
       value, and when would you use each?
   Q2. How do you loop over a list of values in a macro? Write the loop.
   Q3. What does &&cl&i resolve to, step by step, when i is 2?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
