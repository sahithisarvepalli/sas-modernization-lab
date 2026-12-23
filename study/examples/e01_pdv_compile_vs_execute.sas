/* EXAMPLE  : e01 - What the PDV holds at each step (compile vs execute)
 * SCENARIO : Practice scenario on synthetic data. A monthly eligibility file
 *            lists member, month, plan and hours worked. Before writing any
 *            rules on it, trace what the PDV holds row by row.
 * TOPIC    : Compile vs execute, PUT _ALL_, _N_, _ERROR_, IF 0 THEN SET
 * SKILL    : SAS Base data manipulation; debugging
 * SOURCES  : SAS 9.4 Language Reference: Concepts, "How the DATA Step Works";
 *            DATA Step Statements reference (PUT, SET, LENGTH), both on
 *            documentation.sas.com. No paper followed.
 * REVISION : study/revision/01_data_step_pdv.md
 *
 * Purpose: Show which PDV values survive from one loop to the next, which are
 *          reset, and what _N_ and _ERROR_ really count.
 * Inputs:  None. Step 1 makes the input.
 * Outputs: WORK.E01_ELIG_RAW, WORK.E01_SHELL, WORK.E01_TRACE,
 *          WORK.E01_FT_IF, WORK.E01_FT_WHERE; log lines starting with ">>".
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4) and submit it. It needs no other file:
 *          the SETUP block below holds the options and check macros.
 *
 * EXPECTED LOG: one "NOTE: Invalid data for hours" with a dump of the row
 *          (member M0005, hours N/A). That NOTE is part of the lesson.
 * EXPECT-LOG: 1 NOTE Invalid data for hours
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
   Bad rows on purpose: missing member_id, missing hours, text in hours,
   impossible hours (744 = every hour of a 31-day month), an exact duplicate,
   and an unknown plan code.
   ========================================================================== */
data work.e01_elig_raw;
  infile datalines dsd truncover;
  input member_id :$8. elig_month :$7. plan_cd :$4. hours;
  /* _ERROR_ is set to 1 on any loop where INPUT met bad data. It is never
     written to the output, so copy it if you want to keep it. */
  input_error = _error_;
datalines;
M0001,2025-01,PPO,160
M0002,2025-01,HMO,92
M0003,2025-01,PPO,130
,2025-01,HMO,140
M0004,2025-01,HDHP,
M0005,2025-01,PPO,N/A
M0006,2025-01,HMO,744
M0002,2025-01,HMO,92
M0007,2025-01,PPO,129.5
M0008,2025-01,XXX,175
;
run;

%EX_ASSERT_ROWS(ds=work.e01_elig_raw, min=10, max=10, label=e01 raw feed)

/* ==========================================================================
   2. The technique
   2a. Compile time only: IF 0 THEN SET
   ========================================================================== */
/* REMEMBER: IF 0 THEN SET reads the table's structure at compile time
   and never reads a row. Use it to get columns, attributes or NOBS= for free. */
data work.e01_shell;
  /* IF 0 is never true, so SET never reads a row. The compiler still reads
     the descriptor of E01_ELIG_RAW, so every column and attribute lands in
     the PDV and in the new table. */
  if 0 then set work.e01_elig_raw;
  /* STOP ends the step on its first loop. Question 3 asks what happens
     without it. */
  stop;
run;

%EX_ASSERT_ROWS(ds=work.e01_shell, min=0, max=0, label=e01 shell has columns but no rows)

proc contents data=work.e01_shell varnum short;
run;

/* ==========================================================================
   2b. Execution: what is in the PDV at the top and bottom of each loop
   ========================================================================== */
/* REMEMBER: At the top of each loop, variables from SET/MERGE keep the
   last row's values; variables created by assignment or INPUT are reset to
   missing. RETAIN on a SET variable is pointless: the next SET overwrites it. */
/* REMEMBER: Naming a variable before the SET that supplies it makes it
   numeric, even in a PUTLOG. If SET then brings a character column, the log
   says "defined as both character and numeric". IF 0 THEN SET first gives
   the compiler the right types. */
data work.e01_trace;
  if 0 then set work.e01_elig_raw;

  /* Top of the loop. Columns read by SET still hold the PREVIOUS row,
     because SAS does not reset them. ft_flag is made by an assignment, so
     SAS has already reset it to missing. */
  putlog '>> top    ' _n_= member_id= hours= ft_flag=;

  set work.e01_elig_raw;

  /* A comparison with missing hours is false (missing sorts below every
     number), so ft_flag is 0 there, not missing. */
  ft_flag = (hours >= 130);

  /* PUT _ALL_ writes every PDV variable, including _N_ and _ERROR_. */
  if _n_ <= 2 then put '>> all    ' _all_;

  putlog '>> bottom ' _n_= member_id= hours= ft_flag= _error_=;
run;

/* Count the ">> top" lines in the log: there is one more than there are
   rows. The last loop starts, SET finds no row left, and the step ends right
   there, before the ">> bottom" line. */

/* ==========================================================================
   2c. _N_ counts loops, not output rows
   ========================================================================== */
/* REMEMBER: _N_ counts DATA step loops, not output rows. WHERE filters
   before the PDV (fewer loops); a subsetting IF filters after (every row
   still loops). */
data work.e01_ft_if;
  set work.e01_elig_raw;
  /* Subsetting IF: every row still enters the PDV and still bumps _N_.
     Rows that fail the test are simply not written. */
  if hours >= 130;
  loop_n = _n_;
run;

data work.e01_ft_where;
  set work.e01_elig_raw;
  /* WHERE filters before rows reach the PDV, so dropped rows never start
     a loop and _N_ runs 1, 2, 3 ... */
  where hours >= 130;
  loop_n = _n_;
run;

/* ==========================================================================
   3. Show the result and check it
   ========================================================================== */
title 'e01: subsetting IF keeps the gaps in _N_';
proc print data=work.e01_ft_if noobs;
  var member_id hours loop_n;
run;

title 'e01: WHERE gives _N_ without gaps';
proc print data=work.e01_ft_where noobs;
  var member_id hours loop_n;
run;
title;

/* Five rows have hours >= 130: 160, 130, 140 (no member_id), 744, 175. */
%EX_ASSERT_ROWS(ds=work.e01_ft_if,    min=5, max=5, label=e01 subsetting IF rows)
%EX_ASSERT_ROWS(ds=work.e01_ft_where, min=5, max=5, label=e01 WHERE rows)

/* The two tables hold the same rows; only loop_n differs. Expect PROC
   COMPARE to report unequal values for loop_n and nothing else, so it is
   printed here without the pass/fail macro. */
proc compare base=work.e01_ft_if compare=work.e01_ft_where brief;
  var loop_n;
run;

proc sql;
  create table work.e01_input_errors as
  select member_id, hours, input_error
  from work.e01_elig_raw
  where input_error = 1;
quit;

%EX_ASSERT_ROWS(ds=work.e01_input_errors, min=1, max=1, label=e01 rows with INPUT errors)

/* ==========================================================================
   4. WHAT BREAKS IT
   REMEMBER: The first mention of a variable fixes its type and length at
   compile time. Put LENGTH before any assignment to a new character variable.

   Below, hours_band first appears with 'FT' (2 characters), so 'PART'
   is stored as 'PA'.

     data work.e01_broken;
       set work.e01_elig_raw;
       if hours >= 130 then hours_band = 'FT';
       else hours_band = 'PART';
     run;

   Log: no ERROR, no WARNING, no NOTE. PROC FREQ on hours_band shows FT
   and PA. That silence is the danger.
   Fix: put  length hours_band $4;  before the IF.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e01.md)
   Q1. In the trace, the ">> top" line for _N_=2 shows member_id=M0001 but
       ft_flag=. (missing). Why do the two behave differently?
   Q2. E01_FT_IF and E01_FT_WHERE keep the same rows, but loop_n differs.
       Explain why, and say which one you would use and when.
   Q3. What does IF 0 THEN SET do at compile time and at execution time?
       What would the shell step do without STOP? Give one real use.
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
