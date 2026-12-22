/* EXAMPLE  : e17 - Stacking monthly files
 * SCENARIO : Practice scenario on synthetic data. Premium extracts land as
 *            one table per month. March added a new column. Build one table
 *            for the quarter and keep track of which month each row came from.
 * TOPIC    : SET with several datasets and a name-prefix list, INDSNAME=,
 *            PROC APPEND with and without FORCE
 * SKILL    : SAS Base data manipulation; workflow automation
 * SOURCES  : SAS 9.4 DATA Step Statements reference (SET, INDSNAME=, data set
 *            lists), Base SAS Procedures Guide (PROC APPEND, FORCE),
 *            documentation.sas.com.
 * REVISION : study/revision/03_combining_data.md
 *
 * Purpose: Stack monthly tables two ways, keep row lineage, and see what
 *          PROC APPEND does when the structures differ.
 * Inputs:  None. Step 1 makes three monthly tables in WORK.
 * Outputs: WORK.E17_M2025_01 to _03, WORK.E17_STACKED,
 *          WORK.E17_APPEND_BASE, WORK.E17_ROWS_BY_SOURCE.
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4) and submit it. It needs no other file:
 *          the SETUP block below holds the options and check macros.
 *
 * EXPECTED LOG: one WARNING from the PROC APPEND ... FORCE step, saying
 *          variable adj_reason was not found on the BASE file and will not
 *          be added. That WARNING is part of the lesson. Nothing else.
 * EXPECT-LOG: 1 WARNING adj_reason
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
   Three monthly tables. February has a row with no member_id. March has an
   extra column, adj_reason. Same lengths everywhere on purpose (see WHAT
   BREAKS IT and debug drill 10 for different lengths).
   ========================================================================== */
data work.e17_m2025_01;
  infile datalines dsd truncover;
  input member_id :$4. plan_cd :$4. premium;
datalines;
M01,PPO,210
M02,HMO,180
M03,HDHP,120
M04,PPO,210
M05,HMO,180
;
run;

data work.e17_m2025_02;
  infile datalines dsd truncover;
  input member_id :$4. plan_cd :$4. premium;
datalines;
M01,PPO,210
M02,HMO,180
,PPO,210
M05,HMO,180
;
run;

data work.e17_m2025_03;
  infile datalines dsd truncover;
  input member_id :$4. plan_cd :$4. premium adj_reason :$12.;
datalines;
M01,PPO,215,RATE CHANGE
M02,HMO,180,
M06,EPO,195,NEW HIRE
;
run;

/* ==========================================================================
   2. The technique
   2a. SET with a name-prefix list and INDSNAME=
   ========================================================================== */
/* REMEMBER: work.e17_m2025_: is a data set list: every WORK table whose
   name starts with E17_M2025_, read in name order. INDSNAME= names the
   table each row came from; it is temporary, so copy it to keep it. */
data work.e17_stacked;
  length src_ds $41;
  set work.e17_m2025_: indsname=src;
  src_ds = src;
run;

/* --------------------------------------------------------------------------
   2b. PROC APPEND
   The base is rebuilt from January every run, so a rerun does not double
   the rows (see the REMEMBER below).
   -------------------------------------------------------------------------- */
data work.e17_append_base;
  set work.e17_m2025_01;
run;

/* Same structure: appends cleanly, and only February's rows are read. */
proc append base=work.e17_append_base data=work.e17_m2025_02;
run;

/* REMEMBER: PROC APPEND reads only the DATA= table and adds it to the end
   of BASE= without rewriting it. FORCE lets it run when DATA= has extra
   columns or longer lengths: extra columns are dropped and values can be
   truncated, and the WARNINGs are the only record of that. */
proc append base=work.e17_append_base data=work.e17_m2025_03 force;
run;

/* REMEMBER: PROC APPEND is not rerun-safe. Running it twice adds the rows
   twice. Production loads need a control table or a delete-then-append
   (see e34). */

/* ==========================================================================
   3. Show the result and check it
   ========================================================================== */
proc sql;
  create table work.e17_rows_by_source as
  select src_ds, count(*) as n_rows, sum(premium) as tot_premium
  from work.e17_stacked
  group by src_ds
  order by src_ds;
quit;

title 'e17: rows per source table';
proc print data=work.e17_rows_by_source noobs;
run;
title;

%EX_ASSERT_ROWS(ds=work.e17_stacked,     min=12, max=12, label=e17 stacked via SET)
%EX_ASSERT_ROWS(ds=work.e17_append_base, min=12, max=12, label=e17 stacked via APPEND)
%EX_ASSERT_ROWS(ds=work.e17_rows_by_source, min=3, max=3, label=e17 three source tables)

/* Same rows in the same order; APPEND dropped adj_reason. */
proc compare base=work.e17_stacked(drop=src_ds adj_reason) compare=work.e17_append_base;
run;
%EX_COMPARE_OK(label=e17 SET stack vs APPEND stack)

/* The row with no member_id came through both ways. Stacking does not
   validate; that is the next step's job (see e10). */
data work.e17_no_member;
  set work.e17_stacked;
  where missing(member_id);
run;
%EX_ASSERT_ROWS(ds=work.e17_no_member, min=1, max=1, label=e17 row with no member_id carried through)

/* ==========================================================================
   4. WHAT BREAKS IT
   (a) Append March without FORCE:

     data work.e17_base_b;
       set work.e17_m2025_01;
     run;
     proc append base=work.e17_base_b data=work.e17_m2025_03;
     run;

   Log: WARNING: Variable adj_reason was not found on BASE file. The
        variable will not be added to the BASE file.
        ERROR: No appending done because of anomalies listed above.
        Use FORCE option to append these files.
   Nothing is appended. That stop is useful: it makes someone decide.

   (b) member_id $4 in January but $8 in a later month: SET takes the
   length from the first table that defines it, so longer IDs are cut.
   See debug drill 10.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e17.md)
   Q1. When would you use PROC APPEND instead of a DATA step SET to add a
       month to a history table?
   Q2. What does FORCE do, and what does it hide?
   Q3. How do you record which source file each row came from, and why
       does that matter when a month has to be reloaded?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
