/* EXAMPLE  : e26 - Debugging a generated program (MPRINT, MLOGIC,
 *            SYMBOLGEN, MFILE)
 * SCENARIO : Practice scenario on synthetic data. A macro writes one
 *            extract step per plan with an optional amount filter. When it
 *            misbehaves, you need to see the code it actually generated.
 * TOPIC    : MPRINT, MLOGIC, SYMBOLGEN; MFILE to save generated code to a
 *            file and rerun it without the macro
 * SKILL    : Macro development; debug and optimize
 * SOURCES  : SAS 9.4 Macro Language: Reference (system options MPRINT,
 *            MLOGIC, SYMBOLGEN, MFILE), documentation.sas.com.
 * REVISION : study/revision/07_log_debugging.md
 *
 * Purpose: Read each macro debugging option's log lines, and capture the
 *          generated code in a file you can open, run and diff.
 * Inputs:  None. Step 1 makes the input.
 * Outputs: WORK.E26_CLAIMS, WORK.E26_PPO, WORK.E26_HMO,
 *          WORK.E26_GEN_LINES; file e26_generated.sas in ODA_HOME (or in
 *          the WORK folder if ODA_HOME does not exist).
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4) and submit it. It needs no other file:
 *          the SETUP block below holds the options and check macros.
 *          ODA_HOME is read from HOME (your SAS OnDemand home folder).
 *
 * EXPECTED LOG: MLOGIC(...), SYMBOLGEN: and MPRINT(...) lines from the
 *          first call; MPRINT lines from the second; the %INCLUDE'd code
 *          echoed with SOURCE2; PASS lines. No ERROR, no WARNING.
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

%let ODA_HOME = %sysget(HOME);   /* your SAS OnDemand home folder (/home/u...), read from the session */

/* Use ODA_HOME when it exists; otherwise the WORK folder, so the example
   still runs on another SAS install. */
%macro e26_pick_dir;
  %global E26_DIR;
  %if %sysfunc(fileexist(&ODA_HOME.)) %then %let E26_DIR = &ODA_HOME.;
  %else %do;
    %let E26_DIR = %sysfunc(pathname(work));
    %put NOTE: >> e26 &ODA_HOME. not found, so writing to the WORK folder.;
  %end;
%mend e26_pick_dir;
%e26_pick_dir

%let E26_GEN_FILE = &E26_DIR./e26_generated.sas;

/* ==========================================================================
   1. Make the input
   ========================================================================== */
data work.e26_claims;
  infile datalines dsd truncover;
  input claim_id :$5. plan_cd :$4. paid_amt;
datalines;
C0001,PPO,250
C0002,HMO,80
C0003,PPO,40
C0004,HDHP,500
C0005,HMO,130
C0006,PPO,100
;
run;

/* ==========================================================================
   2. The technique
   2a. The macro under test
   ========================================================================== */
%macro e26_build(plans=, min_amt=);
  %local i n plan;
  %let n = %sysfunc(countw(&plans.));
  %do i = 1 %to &n.;
    %let plan = %scan(&plans., &i.);
    data work.e26_&plan.;
      set work.e26_claims;
      where plan_cd = "&plan."
      %if %length(&min_amt.) > 0 %then and paid_amt >= &min_amt.;
      ;
    run;
  %end;
%mend e26_build;

/* --------------------------------------------------------------------------
   2b. Watch it run
   -------------------------------------------------------------------------- */
/* REMEMBER: MPRINT shows the SAS statements a macro generated.
   MLOGIC shows the macro's own flow: parameter values, each %IF result,
   each %DO index. SYMBOLGEN shows every &name resolution. Turn MLOGIC and
   SYMBOLGEN on only around the call you are debugging: they are loud. */
options mprint mlogic symbolgen;
%e26_build(plans=PPO HMO, min_amt=100)
options nomlogic nosymbolgen;

/* --------------------------------------------------------------------------
   2c. Save the generated code to a file
   -------------------------------------------------------------------------- */
/* REMEMBER: MFILE writes MPRINT output to the file whose fileref is
   exactly MPRINT. You get plain SAS code you can read, rerun with
   %INCLUDE, or diff between two versions of a macro. */

/* Start from an empty file each run. */
data _null_;
  rc = filename('e26f', "&E26_GEN_FILE.");
  if fexist('e26f') then rc = fdelete('e26f');
  rc = filename('e26f');
run;

filename mprint "&E26_GEN_FILE.";
options mprint mfile;
%e26_build(plans=PPO HMO, min_amt=100)
options nomfile nomprint;
filename mprint clear;

data work.e26_gen_lines;
  infile "&E26_GEN_FILE." truncover;
  input line $char200.;
run;

title "e26: code saved to &E26_GEN_FILE.";
proc print data=work.e26_gen_lines noobs;
run;
title;

/* Rerun the saved code with no macro involved. SOURCE2 echoes it. */
%include "&E26_GEN_FILE." / source2;

/* ==========================================================================
   3. Check it
   ========================================================================== */
%EX_ASSERT_ROWS(ds=work.e26_gen_lines, min=1, label=e26 generated code was saved)
/* PPO >= 100: C0001, C0006. HMO >= 100: C0005. */
%EX_ASSERT_ROWS(ds=work.e26_ppo, min=2, max=2, label=e26 PPO extract)
%EX_ASSERT_ROWS(ds=work.e26_hmo, min=1, max=1, label=e26 HMO extract)

/* ==========================================================================
   4. WHAT BREAKS IT
   Delete the line with the lone semicolon after the %IF in e26_build.
   The semicolon after "&min_amt." ends the %IF statement, so it is never
   generated. The WHERE statement then has no semicolon of its own.

   Log without MPRINT: an ERROR pointing at the line of the macro CALL,
   which says nothing about which generated line is wrong.
   Log with MPRINT: the generated WHERE line appears just above the ERROR,
   and you can see it runs straight into RUN. MFILE lets you open that
   code, fix it by hand, and run it to confirm before fixing the macro.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e26.md)
   Q1. What does each of MPRINT, MLOGIC and SYMBOLGEN show? Which would you
       turn on first, and why?
   Q2. How do you capture the exact code a macro generated?
   Q3. A macro-generated step fails and the log points at the macro call.
       What steps do you take?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
