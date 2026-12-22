/* EXAMPLE  : e34 - A load you can safely run twice: a control table
 * SCENARIO : Practice scenario on synthetic data. A daily job appends the
 *            day's claims to a history table. When an operator reruns a
 *            day after a failure, the day's claims are appended twice and
 *            the month's totals double.
 * TOPIC    : Idempotent loads (delete the period, then insert), a control
 *            table with one row per step per run, skip steps that already
 *            succeeded, force a rerun, SYSCC and SYSERR for status
 * SKILL    : Workflow automation; macro development
 * SOURCES  : SAS 9.4 Macro Language: Reference (automatic macro variables
 *            SYSCC, SYSERR), SAS 9.4 SQL Procedure User's Guide (DELETE,
 *            INSERT), Base SAS 9.4 Procedures Guide (PROC APPEND),
 *            documentation.sas.com.
 * REVISION : study/revision/10_modernization_integration.md; Build 5
 *
 * Purpose: Make a daily load safe to rerun, and record every step in a
 *          control table a person can read.
 * Inputs:  None. Step 1 makes the daily feeds.
 * Outputs: WORK.E34_FEED_20250102, WORK.E34_FEED_20250103,
 *          WORK.E34_HISTORY, WORK.E34_CONTROL.
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4) and submit it. It needs no other file:
 *          the SETUP block below holds the options and check macros.
 *
 * EXPECTED LOG: ">> e34" NOTE lines for each run and skip, PASS lines.
 *          No ERROR, no WARNING.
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
   1. Make the input: two daily feeds, and empty history and control tables
   ========================================================================== */
data work.e34_feed_20250102;
  input claim_id $ paid_amt;
  load_dt = '02JAN2025'd;
  format load_dt yymmdd10.;
datalines;
C001 100
C002 250
C003 75
;
run;

data work.e34_feed_20250103;
  input claim_id $ paid_amt;
  load_dt = '03JAN2025'd;
  format load_dt yymmdd10.;
datalines;
C004 40
C005 60
;
run;

/* Empty tables with fixed columns, so every run appends the same shape. */
data work.e34_history;
  length claim_id $8 paid_amt load_dt 8;
  format load_dt yymmdd10.;
  stop;
run;

data work.e34_control;
  length run_id 8 load_dt 8 step $12 status $8 n_rows 8
         started ended 8 message $80;
  format load_dt yymmdd10. started ended datetime19.;
  stop;
run;

/* ==========================================================================
   2. The technique
   ========================================================================== */
/* REMEMBER: Idempotent means running it twice leaves the same result as
   running it once. For a periodic load: DELETE the period's rows, then
   INSERT them, in that order, every time. A plain append is not
   idempotent. */
/* REMEMBER: A control table records, per run and step: business date,
   status, row count, start and end time, message. Before a step runs, the
   job checks it: if this step already SUCCEEDED for this date, skip it,
   unless the operator asks to force a rerun. */

/* Write one control row. */
%macro e34_log(run_id=, load_dt=, step=, status=, n_rows=., started=, message=);
  proc sql;
    insert into work.e34_control
      set run_id = &run_id., load_dt = &load_dt., step = "&step.",
          status = "&status.", n_rows = &n_rows., started = &started.,
          ended = %sysfunc(datetime()), message = "&message.";
  quit;
%mend e34_log;

/* Has this step already succeeded for this date? Returns 1 or 0. */
%macro e34_done(load_dt=, step=);
  %local n;
  proc sql noprint;
    select count(*) into :n trimmed
      from work.e34_control
      where load_dt = &load_dt. and step = "&step." and status = 'SUCCESS';
  quit;
  %global E34_DONE;
  %let E34_DONE = %sysfunc(min(&n., 1));
%mend e34_done;

%macro e34_load_day(yyyymmdd=, force=N);
  %local load_dt run_id started n_rows;
  %let load_dt = %sysfunc(inputn(&yyyymmdd., yymmdd8.));

  /* A new run id: one more than the highest so far. */
  proc sql noprint;
    select coalesce(max(run_id), 0) + 1 into :run_id trimmed
      from work.e34_control;
  quit;

  %e34_done(load_dt=&load_dt., step=LOAD_HIST)
  %if &E34_DONE. = 1 and %upcase(&force.) ne Y %then %do;
    %put NOTE: >> e34 run &run_id.: LOAD_HIST for &yyyymmdd. already succeeded, skipped.;
    %e34_log(run_id=&run_id., load_dt=&load_dt., step=LOAD_HIST, status=SKIPPED,
             started=%sysfunc(datetime()), message=already loaded)
    %return;
  %end;

  %let started = %sysfunc(datetime());
  %let syscc = 0;

  /* Delete the day first, then append it: safe to repeat. */
  proc sql;
    delete from work.e34_history where load_dt = &load_dt.;
  quit;
  proc append base=work.e34_history data=work.e34_feed_&yyyymmdd.;
  run;

  %if &syscc. > 4 %then %do;
    %e34_log(run_id=&run_id., load_dt=&load_dt., step=LOAD_HIST, status=FAILED,
             started=&started., message=see log)
    %put %str(E)RROR: >> e34 run &run_id.: LOAD_HIST for &yyyymmdd. failed.;
    %return;
  %end;

  proc sql noprint;
    select count(*) into :n_rows trimmed
      from work.e34_history where load_dt = &load_dt.;
  quit;
  %e34_log(run_id=&run_id., load_dt=&load_dt., step=LOAD_HIST, status=SUCCESS,
           n_rows=&n_rows., started=&started., message=loaded)
  %put NOTE: >> e34 run &run_id.: LOAD_HIST for &yyyymmdd. loaded &n_rows. rows.;
%mend e34_load_day;

/* --------------------------------------------------------------------------
   2a. A normal week: two days
   -------------------------------------------------------------------------- */
%e34_load_day(yyyymmdd=20250102)
%e34_load_day(yyyymmdd=20250103)

/* --------------------------------------------------------------------------
   2b. The operator reruns 2 January: skipped
   -------------------------------------------------------------------------- */
%e34_load_day(yyyymmdd=20250102)

/* --------------------------------------------------------------------------
   2c. A corrected feed for 2 January arrives; force the reload
   -------------------------------------------------------------------------- */
data work.e34_feed_20250102;
  set work.e34_feed_20250102;
  if claim_id = 'C002' then paid_amt = 205;
run;
%e34_load_day(yyyymmdd=20250102, force=Y)

/* ==========================================================================
   3. Check it
   ========================================================================== */
title 'e34: control table';
proc print data=work.e34_control noobs;
run;
title;

/* 3 + 2 rows, however many times the days were loaded. */
%EX_ASSERT_ROWS(ds=work.e34_history, min=5, max=5, label=e34 history has each claim once)

proc sql noprint;
  select sum(paid_amt) into :E34_TOTAL trimmed from work.e34_history;
  select count(*) into :E34_SKIPS trimmed from work.e34_control where status = 'SKIPPED';
quit;
/* 100 + 205 + 75 + 40 + 60 = 480: the corrected amount, counted once. */
%EX_ASSERT_EQ(actual=&E34_TOTAL., expected=480, label=e34 history total)
%EX_ASSERT_EQ(actual=&E34_SKIPS., expected=1, label=e34 one skipped rerun)
%EX_ASSERT_ROWS(ds=work.e34_control, min=4, max=4, label=e34 control rows)

/* ==========================================================================
   4. WHAT BREAKS IT
   4a. Remove the DELETE step and force a rerun of 2 January. The history
       gets C001-C003 twice: 8 rows, and the total is wrong. No ERROR and
       no WARNING: the check in section 3 is the only thing that catches
       it.

   4b. Delete the day's rows AFTER the append instead of before: the new
       rows are deleted too, and the day ends up empty.

   4c. Two runs for the same day start at the same time. Both see no
       SUCCESS row and both load. The control table does not stop this on
       its own: a scheduler that runs one instance at a time, or a lock
       (LOCK statement, or a lock row checked and written in one step),
       does. Here it is only named, not solved.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e34.md)
   Q1. What makes a load safe to rerun?
   Q2. What would you record in a control table, and who reads it?
   Q3. A job failed halfway through. How do you restart it without
       repeating the steps that worked?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
