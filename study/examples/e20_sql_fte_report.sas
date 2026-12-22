/* EXAMPLE  : e20 - Employer FTE report (PROC SQL)
 * SCENARIO : Practice scenario on synthetic data. For one month, count each
 *            employer's full-time employees and full-time equivalents, and
 *            list the employers at or over a size threshold. The FTE rule
 *            here is a simplified practice rule, not tax guidance.
 * TOPIC    : SQL CASE, CALCULATED, GROUP BY with HAVING, COALESCE,
 *            correlated and non-correlated subqueries
 * SKILL    : SAS Base data manipulation (PROC SQL)
 * SOURCES  : SAS 9.4 SQL Procedure User's Guide (CASE expression,
 *            CALCULATED, HAVING, subqueries), documentation.sas.com.
 * REVISION : study/revision/03_combining_data.md
 *
 * Purpose: Build an aggregate report in one SQL query and prove it against
 *          a DATA step BY-group version.
 * Inputs:  None. Step 1 makes 125 employee-month rows with a seeded loop.
 * Outputs: WORK.E20_HOURS, WORK.E20_FTE, WORK.E20_ALE, WORK.E20_ALE_FT,
 *          WORK.E20_ABOVE_AVG, WORK.E20_FTE_DS.
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4) and submit it. It needs no other file:
 *          the SETUP block below holds the options and check macros.
 *
 * EXPECTED LOG: no ERROR, no WARNING; PASS lines from the checks.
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

%let E20_FT_HOURS  = 130;   /* full-time if monthly hours >= this         */
%let E20_PT_CAP    = 120;   /* part-time hours counted per person, at most */
%let E20_THRESHOLD = 50;    /* size threshold for the employer list        */

/* ==========================================================================
   1. Make the input
   Bad rows on purpose: two ER2 employees with no hours, and one ER3 row
   with no employer_id.
   ========================================================================== */
data work.e20_hours;
  call streaminit(2025);
  length employer_id $3 emp_id $6;
  do e = 1 to 3;
    employer_id = choosec(e, 'ER1', 'ER2', 'ER3');
    n_emp       = choosen(e, 60, 45, 20);
    do k = 1 to n_emp;
      emp_id = cats(employer_id, put(k, z3.));
      hours  = round(rand('normal', choosen(e, 125, 110, 150), 35), 0.5);
      if hours < 0 then hours = 0;
      if e = 2 and k in (5, 9) then hours = .;
      if e = 3 and k = 20 then employer_id = ' ';
      output;
    end;
  end;
  drop e k n_emp;
run;

%EX_ASSERT_ROWS(ds=work.e20_hours, min=125, max=125, label=e20 employee-month rows)

/* ==========================================================================
   2. The technique
   ========================================================================== */
/* REMEMBER: CALCULATED lets a later expression in the same SELECT (or
   HAVING) reuse a column you just derived. Without it SQL looks for a
   column of that name in the input tables and fails. */
/* REMEMBER: WHERE filters rows before grouping; HAVING filters groups
   after. Aggregates can only appear in HAVING. */
proc sql;
  create table work.e20_fte as
  select employer_id,
         count(*) as n_emp,
         /* Missing hours count as 0 hours, so the person is part-time. */
         sum(case when coalesce(hours, 0) >= &E20_FT_HOURS. then 1 else 0 end)
           as n_ft,
         /* MIN with two arguments is the row-level minimum: the cap. */
         sum(case when coalesce(hours, 0) >= &E20_FT_HOURS. then 0
                  else min(coalesce(hours, 0), &E20_PT_CAP.) end)
           as pt_hours,
         calculated n_ft + floor(calculated pt_hours / &E20_PT_CAP.)
           as fte_count
  from work.e20_hours
  where not missing(employer_id)
  group by employer_id
  order by employer_id;

  create table work.e20_ale as
  select employer_id,
         sum(case when coalesce(hours, 0) >= &E20_FT_HOURS. then 1 else 0 end)
           as n_ft,
         sum(case when coalesce(hours, 0) >= &E20_FT_HOURS. then 0
                  else min(coalesce(hours, 0), &E20_PT_CAP.) end)
           as pt_hours,
         calculated n_ft + floor(calculated pt_hours / &E20_PT_CAP.)
           as fte_count
  from work.e20_hours
  where not missing(employer_id)
  group by employer_id
  having calculated fte_count >= &E20_THRESHOLD.
  order by employer_id;

  /* Non-correlated subquery: runs once, gives a list for IN. */
  create table work.e20_ale_ft as
  select employer_id, emp_id, hours
  from work.e20_hours
  where employer_id in (select employer_id from work.e20_ale)
    and hours >= &E20_FT_HOURS.
  order by employer_id, emp_id;

  /* Correlated subquery: runs per outer row, using that row's employer. */
  create table work.e20_above_avg as
  select h.employer_id, h.emp_id, h.hours
  from work.e20_hours as h
  where not missing(h.employer_id)
    and h.hours > (select avg(i.hours)
                   from work.e20_hours as i
                   where i.employer_id = h.employer_id)
  order by h.employer_id, h.emp_id;
quit;

/* ==========================================================================
   3. Show the result and check it
   ========================================================================== */
title 'e20: FTE by employer';
proc print data=work.e20_fte noobs;
run;

title "e20: employers with FTE >= &E20_THRESHOLD.";
proc print data=work.e20_ale noobs;
run;
title;

%EX_ASSERT_ROWS(ds=work.e20_fte, min=3, max=3, label=e20 one row per employer)

/* Independent version: DATA step BY groups. */
proc sort data=work.e20_hours(where=(not missing(employer_id))) out=work.e20_sorted;
  by employer_id;
run;

data work.e20_fte_ds (keep=employer_id n_emp n_ft pt_hours fte_count);
  set work.e20_sorted;
  by employer_id;
  if first.employer_id then do;
    n_emp    = 0;
    n_ft     = 0;
    pt_hours = 0;
  end;
  h = coalesce(hours, 0);
  n_emp + 1;
  if h >= &E20_FT_HOURS. then n_ft + 1;
  else pt_hours + min(h, &E20_PT_CAP.);
  if last.employer_id then do;
    fte_count = n_ft + floor(pt_hours / &E20_PT_CAP.);
    output;
  end;
run;

proc compare base=work.e20_fte_ds compare=work.e20_fte method=absolute criterion=0.001;
  id employer_id;
run;
%EX_COMPARE_OK(label=e20 SQL vs DATA step FTE)

data work.e20_ale_ds;
  set work.e20_fte_ds;
  where fte_count >= &E20_THRESHOLD.;
  keep employer_id fte_count;
run;

proc compare base=work.e20_ale_ds compare=work.e20_ale(keep=employer_id fte_count);
  id employer_id;
run;
%EX_COMPARE_OK(label=e20 HAVING list vs DATA step filter)

/* ==========================================================================
   4. WHAT BREAKS IT
   (a) Reuse an alias without CALCULATED:

     proc sql;
       select employer_id,
              sum(case when hours >= 130 then 1 else 0 end) as n_ft,
              n_ft * 2 as twice
       from work.e20_hours
       group by employer_id;
     quit;

   Log: ERROR: The following columns were not found in the contributing
        tables: n_ft.

   (b) Put a non-grouped column in the SELECT of a GROUP BY query, for
   example  select employer_id, emp_id, count(*) ... group by employer_id
   Log: NOTE: The query requires remerging summary statistics back with
        the original data.
   Not an error, but almost always a mistake: every detail row gets the
   group total.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e20.md)
   Q1. What does CALCULATED do, and where can you use it?
   Q2. WHERE vs HAVING: which rows does each one see, and can you use an
       aggregate in WHERE?
   Q3. What is a correlated subquery, and how else could you find the
       employees above their employer's average?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
