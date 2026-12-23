/* EXAMPLE  : e25 - Client names with &, %, commas and quotes
 * SCENARIO : Practice scenario on synthetic data. Report titles and file
 *            names are built from client names held in macro variables.
 *            Some names contain characters the macro language treats as
 *            syntax: a comma, an ampersand, a percent sign, an apostrophe.
 * TOPIC    : %STR, %NRSTR, %BQUOTE, %SUPERQ, SYMGET; one test case each
 * SKILL    : Macro development; debugging
 * SOURCES  : SAS 9.4 Macro Language: Reference ("Macro Quoting", %SUPERQ,
 *            %BQUOTE); Ian Whitlock, "A Serious Look at Macro Quoting"
 *            (conference paper), for the compile vs execution split.
 * REVISION : study/revision/06_macro_quoting.md; debug drill 5
 *
 * Purpose: Pick the right quoting function for where the special
 *          character comes from: typed in the program, or arriving in data.
 * Inputs:  None. Step 1 makes the input.
 * Outputs: WORK.E25_CLIENTS, WORK.E25_BACK; macro variables E25_NAME1-4,
 *          E25_ATT.
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4) and submit it. It needs no other file:
 *          the SETUP block below holds the options and check macros.
 *
 * EXPECTED LOG: ">> e25" NOTE lines and PASS lines. No ERROR, no WARNING.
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
   DATALINES are not macro-processed, so the names arrive untouched.
   ========================================================================== */
data work.e25_clients;
  infile datalines dlm='|' truncover;
  input client_cd :$3. client_name :$40.;
datalines;
C01|Smith, Jones Benefits
C02|AT&T Retiree Plan
C03|R&D Health 20%OFF
C04|O'Brien Group
;
run;

/* CALL SYMPUTX stores the text as-is; nothing is resolved when storing. */
data _null_;
  set work.e25_clients;
  call symputx(cats('E25_NAME', _n_), client_name, 'G');
run;

%macro e25_show(text=);
  %put NOTE: >> e25 [%superq(text)] length=%length(%superq(text));
%mend e25_show;

/* ==========================================================================
   2. The technique
   ========================================================================== */
/* REMEMBER: Pick the quoting function by WHEN the special character shows
   up. Typed in your program: %STR (commas, quotes in pairs, blanks,
   semicolons) or %NRSTR (also & and %). Arriving in a macro variable's
   value at run time: %SUPERQ(name), which does not resolve anything inside.
   %BQUOTE also works at run time, but it still resolves & and % first. */

/* Case 1 - %STR: a comma typed in a parameter value. */
%e25_show(text=%str(Smith, Jones Benefits))

/* Case 2 - %NRSTR: an ampersand typed in a %LET. */
%let E25_ATT = %nrstr(AT&T Retiree Plan);
%put NOTE: >> e25 typed with NRSTR: &E25_ATT.;

/* Case 3 - %SUPERQ: & and % that came from data. %SUPERQ takes the NAME
   of the variable, with no ampersand. */
%put NOTE: >> e25 from data with SUPERQ: %superq(E25_NAME3);
%e25_show(text=%superq(E25_NAME1))

/* Case 4 - %BQUOTE: an unmatched apostrophe that came from data. Without
   quoting, the apostrophe opens a string that never closes. */
%macro e25_bquote_demo;
  %if %bquote(&E25_NAME4.) = %bquote(&E25_NAME4.) %then
    %put NOTE: >> e25 BQUOTE masked the apostrophe in: %bquote(&E25_NAME4.);
%mend e25_bquote_demo;
%e25_bquote_demo

/* Case 5 - SYMGET in a DATA step: no macro resolution at all. */
/* REMEMBER: To get a macro value with special characters into a DATA
   step, use SYMGET('name'). It reads the value at execution time and the
   macro processor never rescans it. */
/* REMEMBER: Do not name a variable SAME. In a WHERE statement SAME is an
   operator (SAME AND adds a condition), so WHERE SAME = 0 is a syntax error. */
data work.e25_back;
  set work.e25_clients;
  length back $40;
  back = symget(cats('E25_NAME', _n_));
  is_same = (back = client_name);
run;

/* ==========================================================================
   3. Check it
   ========================================================================== */
%EX_ASSERT_EQ(actual=%length(%superq(E25_NAME1)), expected=21, label=e25 comma name length)
%EX_ASSERT_EQ(actual=%length(&E25_ATT.),          expected=17, label=e25 NRSTR name length)
%EX_ASSERT_EQ(actual=%length(%superq(E25_NAME3)), expected=17, label=e25 SUPERQ name length)
%EX_ASSERT_EQ(actual=%length(%superq(E25_NAME4)), expected=13, label=e25 apostrophe name length)

data work.e25_not_same;
  set work.e25_back;
  where is_same = 0;
run;
%EX_ASSERT_ROWS(ds=work.e25_not_same, min=0, max=0, label=e25 SYMGET returns every name unchanged)

/* ==========================================================================
   4. WHAT BREAKS IT
   (a) Comma without %STR:      %e25_show(text=Smith, Jones Benefits)
   Log: ERROR: More positional parameters found than defined.

   (b) Ampersand without %NRSTR: %let x = AT&T Retiree Plan;
   Log: WARNING: Apparent symbolic reference T not resolved.

   (c) Data value used with a plain &:  %put &E25_NAME3.;
   Log: WARNING: Apparent symbolic reference D not resolved.
        WARNING: Apparent invocation of macro OFF not resolved.
   %BQUOTE(&E25_NAME3.) gives the same WARNINGs, because it resolves the
   value before masking it. Only %SUPERQ is silent.

   (d) Unmatched apostrophe without quoting:  %put %length(&E25_NAME4.);
   Log: no clear message at first. The apostrophe opens a string, the rest
   of the program becomes part of it, and later steps fail or never run.
   You may see a NOTE that a quoted string has become more than 262
   characters long. In SAS Studio, restart the session to recover.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e25.md)
   Q1. What is the difference between %STR and %NRSTR, and between
       %BQUOTE and %SUPERQ?
   Q2. A client name from a table contains & and %. How do you put it in a
       TITLE statement without warnings?
   Q3. Why does a comma in a parameter value break a macro call, and what
       are two ways to fix it?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
