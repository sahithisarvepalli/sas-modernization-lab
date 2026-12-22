/* EXAMPLE  : e39 - A formatted Excel report: ODS EXCEL and PROC REPORT
 * SCENARIO : Practice scenario on synthetic data. Account managers want a
 *            monthly paid-claims workbook by plan and month, with plan
 *            subtotals in bold, a grand total, and any month above a
 *            threshold highlighted.
 * TOPIC    : ODS EXCEL options (SHEET_NAME, FROZEN_HEADERS, AUTOFILTER,
 *            EMBEDDED_TITLES); PROC REPORT GROUP and ANALYSIS columns,
 *            BREAK and RBREAK, COMPUTE blocks, CALL DEFINE for cell and row
 *            styles, _BREAK_, OUT= to check the numbers
 * SKILL    : Integration and documentation (reporting)
 * SOURCES  : SAS 9.4 Output Delivery System: User's Guide (ODS EXCEL
 *            statement), Base SAS 9.4 Procedures Guide (PROC REPORT: COMPUTE,
 *            CALL DEFINE, BREAK, RBREAK), documentation.sas.com.
 * REVISION : study/revision/10_modernization_integration.md
 *
 * Purpose: Write a styled Excel report and check its numbers from the
 *          same PROC REPORT.
 * Inputs:  None. Step 1 makes the input (seeded, 60 claims).
 * Outputs: File e39_claims_report.xlsx in ODA_HOME (or the WORK folder);
 *          WORK.E39_CLAIMS, WORK.E39_REPORT_OUT.
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4M3 or later) and submit it. It needs no
 *          other file: the SETUP block below holds the options and check
 *          macros. ODA_HOME is read from HOME (your SAS OnDemand home folder);
 *          then download the .xlsx from the Server Files panel.
 *
 * EXPECTED LOG: "NOTE: Writing EXCEL file: ..." and PASS lines. No ERROR,
 *          no WARNING.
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

%let E39_HIGHLIGHT = 4000;   /* highlight a plan-month above this total */

/* Use ODA_HOME when it exists; otherwise the WORK folder. */
%macro e39_pick_dir;
  %global E39_DIR;
  %if %sysfunc(fileexist(&ODA_HOME.)) %then %let E39_DIR = &ODA_HOME.;
  %else %do;
    %let E39_DIR = %sysfunc(pathname(work));
    %put NOTE: >> e39 &ODA_HOME. not found, so writing to the WORK folder.;
  %end;
%mend e39_pick_dir;
%e39_pick_dir

%let E39_FILE = &E39_DIR./e39_claims_report.xlsx;

/* ==========================================================================
   1. Make the input: 60 claims, 3 plans x 3 months, every pair present
   ========================================================================== */
data work.e39_claims;
  call streaminit(2025);
  length plan_cd $4;
  array plans{3} $4 _temporary_ ('PPO' 'HMO' 'HDHP');
  do i = 1 to 60;
    plan_cd  = plans{mod(i, 3) + 1};
    month    = intnx('month', '01JAN2025'd, mod(int((i - 1) / 3), 3));
    paid_amt = round(rand('uniform') * 1000, 0.01);
    output;
  end;
  format month yymmn6.;
  drop i;
run;

/* ==========================================================================
   2. The technique
   ========================================================================== */
/* REMEMBER: ODS EXCEL writes a real .xlsx (SAS 9.4M3 and later), with
   styles, several sheets and Excel formats. Every output between ODS
   EXCEL FILE= and ODS EXCEL CLOSE goes into the workbook. Forgetting
   CLOSE leaves the file incomplete. */
ods excel file="&E39_FILE."
          options(sheet_name='Claims by plan'
                  frozen_headers='on'
                  autofilter='1-4'
                  embedded_titles='yes');

title 'Paid claims by plan and month (practice data)';

/* REMEMBER: In PROC REPORT, a COMPUTE block for a column runs once per row
   as that column is filled in, left to right. Refer to an analysis
   column by name.statistic (paid_amt.sum), and an alias by its name. CALL DEFINE(_COL_, ...)
   styles the current cell; CALL DEFINE(_ROW_, ...) the whole row. _BREAK_
   is blank on detail rows and names the break variable on summary rows. */
proc report data=work.e39_claims nowd out=work.e39_report_out;
  /* paid_amt=n_claims is an alias: the same column again, with the N
     statistic, so one variable gives both the count and the sum. */
  column plan_cd month paid_amt=n_claims paid_amt avg_paid;
  define plan_cd  / group 'Plan';
  define month    / group order=internal format=yymmn6. 'Month';
  define n_claims / analysis n 'Claims' format=comma8.;
  define paid_amt / analysis sum 'Total paid' format=dollar12.2;
  define avg_paid / computed 'Average paid' format=dollar10.2;

  compute paid_amt;
    if _break_ = ' ' and paid_amt.sum > &E39_HIGHLIGHT. then
      call define(_col_, 'style', 'style={background=lightyellow}');
  endcomp;

  compute avg_paid;
    if n_claims > 0 then avg_paid = paid_amt.sum / n_claims;
  endcomp;

  break after plan_cd / summarize;
  compute after plan_cd;
    call define(_row_, 'style', 'style={font_weight=bold}');
  endcomp;

  rbreak after / summarize;
  compute after;
    plan_cd = 'All';
    call define(_row_, 'style', 'style={font_weight=bold background=lightgray}');
    line 'Practice scenario on synthetic data.';
  endcomp;
run;

title;
ods excel close;

/* ==========================================================================
   3. Check it
   ========================================================================== */
/* 9 plan-month rows + 3 plan totals + 1 grand total. */
%EX_ASSERT_ROWS(ds=work.e39_report_out, min=13, max=13, label=e39 report rows)
%EX_ASSERT_EQ(actual=%sysfunc(fileexist(&E39_FILE.)), expected=1, label=e39 workbook written)

proc sql noprint;
  select count(*) format=8., sum(paid_amt) format=16.2
    into :E39_SRC_N trimmed, :E39_SRC_AMT trimmed
    from work.e39_claims;
  select n_claims format=8., paid_amt format=16.2
    into :E39_RPT_N trimmed, :E39_RPT_AMT trimmed
    from work.e39_report_out
    where _break_ = '_RBREAK_';
quit;
%EX_ASSERT_EQ(actual=&E39_RPT_N., expected=&E39_SRC_N., label=e39 grand total claims)
%EX_ASSERT_EQ(actual=&E39_RPT_AMT., expected=&E39_SRC_AMT., label=e39 grand total paid)

/* ==========================================================================
   4. WHAT BREAKS IT
   4a. Refer to the analysis column without its statistic:
         if paid_amt > &E39_HIGHLIGHT. then ...
       The log has a NOTE that paid_amt is uninitialized. Inside COMPUTE,
       the value is paid_amt.sum. Nothing is highlighted.

   4b. Move the avg_paid column before paid_amt in the COLUMN statement.
       COMPUTE blocks run left to right, so when avg_paid is computed,
       paid_amt.sum and n_claims for this row are not filled in yet. The average comes
       out missing or wrong, with no ERROR.

   4c. Leave out ODS EXCEL CLOSE and open the file: Excel says it is
       damaged or empty. Close it, or the next ODS EXCEL FILE= closes the
       first one.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e39.md)
   Q1. How do you produce a formatted Excel report from SAS?
   Q2. How do you highlight cells or rows that meet a condition in PROC
       REPORT?
   Q3. How do you make sure the numbers in a report are right?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
