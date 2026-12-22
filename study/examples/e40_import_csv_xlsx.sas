/* EXAMPLE  : e40 - Read CSV and Excel files: PROC IMPORT, GUESSINGROWS,
 *            LIBNAME XLSX
 * SCENARIO : Practice scenario on synthetic data. A client sends a member
 *            list as CSV and as Excel. Member codes are numbers for the
 *            first rows and letters later, and some members load with a
 *            blank code.
 * TOPIC    : PROC IMPORT for CSV with GUESSINGROWS=, why the type guess
 *            goes wrong, a DATA step with INFILE as the safe alternative;
 *            PROC EXPORT and PROC IMPORT with DBMS=XLSX; LIBNAME XLSX to read
 *            a sheet like a table
 * SKILL    : Integration; data manipulation
 * SOURCES  : Base SAS 9.4 Procedures Guide (PROC IMPORT: GUESSINGROWS=,
 *            PROC EXPORT), SAS/ACCESS 9.4 Interface to PC Files: Reference
 *            (XLSX engine, DBMS=XLSX), documentation.sas.com.
 * REVISION : study/revision/10_modernization_integration.md
 *
 * NEEDS SAS/ACCESS Interface to PC Files for the XLSX parts (SAS OnDemand
 *          has it).
 *
 * Purpose: Import a CSV and an Excel sheet with the right column types,
 *          and know when to stop guessing and write the INPUT yourself.
 * Inputs:  None. Step 1 writes e40_members.csv; step 2c writes
 *          e40_members.xlsx. Both in ODA_HOME (or the WORK folder).
 * Outputs: WORK.E40_CSV_IMP, WORK.E40_CSV_STEP, WORK.E40_XLSX_IMP,
 *          WORK.E40_XLSX_LIB.
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4) and submit it. It needs no other file:
 *          the SETUP block below holds the options and check macros.
 *          ODA_HOME is read from HOME (your SAS OnDemand home folder).
 *
 * EXPECTED LOG: PROC IMPORT's generated DATA step and NOTEs, PROC EXPORT's
 *          NOTE that the file was written, PASS lines. No ERROR, no WARNING.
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

/* Use ODA_HOME when it exists; otherwise the WORK folder. */
%macro e40_pick_dir;
  %global E40_DIR;
  %if %sysfunc(fileexist(&ODA_HOME.)) %then %let E40_DIR = &ODA_HOME.;
  %else %do;
    %let E40_DIR = %sysfunc(pathname(work));
    %put NOTE: >> e40 &ODA_HOME. not found, so writing to the WORK folder.;
  %end;
%mend e40_pick_dir;
%e40_pick_dir

%let E40_CSV  = &E40_DIR./e40_members.csv;
%let E40_XLSX = &E40_DIR./e40_members.xlsx;

/* ==========================================================================
   1. Make the input: a CSV the client might send
   Planted: rows 1-25 have numeric-looking codes (10001...), rows 26-30
   have codes with a letter (A0026...).
   ========================================================================== */
data _null_;
  file "&E40_CSV.";
  length code $5 plan $4 line $60;
  put 'member_code,plan_cd,premium,join_dt';
  do i = 1 to 30;
    if i <= 25 then code = cats('1', put(i, z4.));
    else code = cats('A', put(i, z4.));
    plan = scan('PPO HMO HDHP', mod(i, 3) + 1);
    premium = 100 + i * 2.5;
    join_dt = '01JAN2024'd + i * 7;
    line = catx(',', code, plan, put(premium, best12.), put(join_dt, yymmdd10.));
    put line;
  end;
run;

/* ==========================================================================
   2. The technique
   2a. PROC IMPORT with enough GUESSINGROWS
   ========================================================================== */
/* REMEMBER: PROC IMPORT decides each CSV column's type and length from the
   first GUESSINGROWS rows (20 by default in older releases). If the
   letters only start after that, the column becomes numeric and those
   rows load as missing with "Invalid data" NOTEs. GUESSINGROWS=MAX reads
   the whole file first: slower, but right. */
proc import datafile="&E40_CSV." out=work.e40_csv_imp dbms=csv replace;
  getnames=yes;
  guessingrows=max;
run;

/* --------------------------------------------------------------------------
   2b. The safe alternative: write the DATA step yourself
   -------------------------------------------------------------------------- */
/* REMEMBER: For a feed that arrives every month, do not guess at all. A
   DATA step with INFILE and INPUT fixes every name, type, length and
   informat, and a changed file then fails loudly instead of loading
   wrong. PROC IMPORT writes such a step to the log: copy it and fix it. */
data work.e40_csv_step;
  infile "&E40_CSV." dsd firstobs=2 truncover;
  length member_code $8 plan_cd $4;
  input member_code plan_cd premium join_dt :yymmdd10.;
  format join_dt yymmdd10.;
run;

/* --------------------------------------------------------------------------
   2c. Excel: write a sheet, then read it two ways
   -------------------------------------------------------------------------- */
proc export data=work.e40_csv_step outfile="&E40_XLSX." dbms=xlsx replace;
  sheet='Members';
run;

/* PROC IMPORT copies the sheet into a SAS table. */
proc import datafile="&E40_XLSX." out=work.e40_xlsx_imp dbms=xlsx replace;
  sheet='Members';
  getnames=yes;
run;

/* REMEMBER: LIBNAME XLSX treats the workbook as a library and each sheet
   as a table, so a DATA step or PROC SQL can read it directly. Excel
   cells carry their own type, so there is no GUESSINGROWS for XLSX; a
   column with mixed cell types is the Excel version of the same problem. */
libname E40X xlsx "&E40_XLSX.";

data work.e40_xlsx_lib;
  set E40X.Members;
run;

libname E40X clear;

/* ==========================================================================
   3. Check it
   ========================================================================== */
%macro e40_vartype(ds=, var=);
  %local dsid vt rc;
  %let dsid = %sysfunc(open(&ds.));
  %let vt = %sysfunc(vartype(&dsid., %sysfunc(varnum(&dsid., &var.))));
  %let rc = %sysfunc(close(&dsid.));
  &vt.
%mend e40_vartype;

%EX_ASSERT_EQ(actual=%e40_vartype(ds=work.e40_csv_imp, var=member_code), expected=C,
              label=e40 GUESSINGROWS=MAX reads member_code as text)

data work.e40_blank_code;
  set work.e40_csv_imp;
  where missing(member_code);
run;
%EX_ASSERT_ROWS(ds=work.e40_blank_code, min=0, max=0, label=e40 no blank member codes)
%EX_ASSERT_ROWS(ds=work.e40_csv_step, min=30, max=30, label=e40 DATA step rows)
%EX_ASSERT_ROWS(ds=work.e40_xlsx_imp, min=30, max=30, label=e40 PROC IMPORT XLSX rows)
%EX_ASSERT_ROWS(ds=work.e40_xlsx_lib, min=30, max=30, label=e40 LIBNAME XLSX rows)

/* Same codes and premiums either way. Lengths may differ: that is an
   attribute difference only. */
proc compare base=work.e40_xlsx_imp compare=work.e40_xlsx_lib noprint;
  var member_code premium;
run;
%EX_COMPARE_OK(label=e40 PROC IMPORT and LIBNAME XLSX agree)

/* ==========================================================================
   4. WHAT BREAKS IT
   4a. Change 2a to guessingrows=20. member_code is guessed numeric from
       rows 1-20, and rows 26-30 load as missing. Log:
         NOTE: Invalid data for member_code in line 27 1-5.
       (five times, each with a dump of the line and _ERROR_=1), and the
       "no blank member codes" check fails with 5 rows.

   4b. Give a sheet name that does not exist (sheet='Member'). PROC IMPORT
       stops with an ERROR that the sheet or range could not be found.
       With LIBNAME XLSX, E40X.Member does not exist: "File E40X.MEMBER.DATA
       does not exist."

   4c. Leave the workbook open in Excel on a shared drive and rerun the
       export: the file is locked, and the export fails. Close it first.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e40.md)
   Q1. PROC IMPORT loaded a column as numeric and some rows are blank. Why,
       and how do you fix it?
   Q2. PROC IMPORT or a hand-written DATA step: which do you use for a
       monthly feed?
   Q3. How do you read an Excel sheet into SAS, and what can go wrong?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
