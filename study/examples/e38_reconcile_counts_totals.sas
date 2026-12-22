/* EXAMPLE  : e38 - Reconcile counts and totals from file to report
 * SCENARIO : Practice scenario on synthetic data. A monthly claims file
 *            arrives with a header and a trailer that states its row count
 *            and total paid. The job rejects bad rows, removes duplicates and
 *            summarises by plan. Finance asks: does every dollar in the file
 *            show up in the report, a reject list or a duplicate list?
 * TOPIC    : Header and trailer records (INPUT with @), control totals,
 *            a reconciliation table with one row per check, rounding money
 *            to the cent before comparing
 * SKILL    : Validation; integration and documentation
 * SOURCES  : SAS 9.4 DATA Step Statements: Reference (INPUT, trailing @),
 *            Base SAS 9.4 Procedures Guide (PROC SORT DUPOUT=),
 *            documentation.sas.com.
 * REVISION : study/revision/09_validation.md
 *
 * Purpose: Prove that rows and amounts balance at every stage:
 *          file = trailer, and file = report + rejects + duplicates.
 * Inputs:  None. Step 1 reads the file from DATALINES.
 * Outputs: WORK.E38_HEADER, WORK.E38_RAW, WORK.E38_TRAILER, WORK.E38_VALID,
 *          WORK.E38_REJECTS, WORK.E38_DETAIL, WORK.E38_DUPS,
 *          WORK.E38_REPORT, WORK.E38_RECON.
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4) and submit it. It needs no other file:
 *          the SETUP block below holds the options and check macros.
 *
 * EXPECTED LOG: the PROC SORT NOTE that 1 duplicate key was removed, PASS
 *          lines. No ERROR, no WARNING.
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
   1. Read the file: header (H), details (D), trailer (T)
   Planted: C003 has no member (reject); C005 appears twice (duplicate).
   ========================================================================== */
/* REMEMBER: A trailing @ holds the line, so you can read the record type
   first and then choose which INPUT reads the rest. */
data work.e38_header(keep=file_dt)
     work.e38_raw(keep=claim_id member_id plan_cd paid_amt)
     work.e38_trailer(keep=trl_count trl_total);
  infile datalines dsd truncover;
  length claim_id $5 member_id $5 plan_cd $4;
  input rec_type :$1. @;
  select (rec_type);
    when ('H') do;
      input file_dt :yymmdd8.;
      format file_dt yymmdd10.;
      output work.e38_header;
    end;
    when ('D') do;
      input claim_id member_id plan_cd paid_amt;
      output work.e38_raw;
    end;
    when ('T') do;
      input trl_count trl_total;
      output work.e38_trailer;
    end;
    otherwise putlog 'WARN' 'ING: >> e38 unknown record type ' rec_type=;
  end;
datalines;
H,20250131
D,C001,M001,PPO,100.00
D,C002,M002,HMO,250.50
D,C003,,PPO,75.25
D,C004,M004,HDHP,300.00
D,C005,M005,HMO,40.10
D,C005,M005,HMO,40.10
D,C006,M006,PPO,60.00
D,C007,M007,HDHP,125.15
T,8,991.10
;
run;

/* ==========================================================================
   2. The technique
   2a. The job: reject, de-duplicate, summarise
   ========================================================================== */
data work.e38_valid work.e38_rejects;
  set work.e38_raw;
  if missing(member_id) then output work.e38_rejects;
  else output work.e38_valid;
run;

proc sort data=work.e38_valid out=work.e38_detail
          dupout=work.e38_dups nodupkey;
  by claim_id;
run;

proc sql;
  create table work.e38_report as
    select plan_cd, count(*) as n_claims, sum(paid_amt) as total_paid
      from work.e38_detail
      group by plan_cd;
quit;

/* --------------------------------------------------------------------------
   2b. Gather the counts and totals of every stage
   -------------------------------------------------------------------------- */
/* REMEMBER: Reconcile both COUNTS and AMOUNTS. Counts alone miss a changed
   amount; amounts alone miss two errors that cancel out. Round money to
   the cent before comparing: binary fractions make 0.1 + 0.2 differ from
   0.3 in the last digit. */
proc sql noprint;
  select trl_count, trl_total into :E38_TRL_N trimmed, :E38_TRL_AMT trimmed
    from work.e38_trailer;
  select count(*), sum(paid_amt) into :E38_RAW_N trimmed, :E38_RAW_AMT trimmed
    from work.e38_raw;
  select count(*), coalesce(sum(paid_amt), 0) into :E38_REJ_N trimmed, :E38_REJ_AMT trimmed
    from work.e38_rejects;
  select count(*), coalesce(sum(paid_amt), 0) into :E38_DUP_N trimmed, :E38_DUP_AMT trimmed
    from work.e38_dups;
  select count(*), sum(paid_amt) into :E38_DET_N trimmed, :E38_DET_AMT trimmed
    from work.e38_detail;
  select sum(n_claims), sum(total_paid) into :E38_RPT_N trimmed, :E38_RPT_AMT trimmed
    from work.e38_report;
quit;

/* --------------------------------------------------------------------------
   2c. One row per check: expected, actual, difference, status
   -------------------------------------------------------------------------- */
/* REMEMBER: Put the reconciliation in a table, not just in the log. It can
   be printed, kept with the run, and sent to the people who sign off. */
data work.e38_recon;
  length check $48 status $4;
  check = 'File rows = trailer count';
  expected = &E38_TRL_N.;   actual = &E38_RAW_N.;   link finish;
  check = 'File amount = trailer total';
  expected = &E38_TRL_AMT.; actual = &E38_RAW_AMT.; link finish;
  check = 'File rows = detail + rejects + duplicates';
  expected = &E38_RAW_N.;
  actual   = &E38_DET_N. + &E38_REJ_N. + &E38_DUP_N.;   link finish;
  check = 'File amount = detail + rejects + duplicates';
  expected = &E38_RAW_AMT.;
  actual   = &E38_DET_AMT. + &E38_REJ_AMT. + &E38_DUP_AMT.; link finish;
  check = 'Report rows = detail rows';
  expected = &E38_DET_N.;   actual = &E38_RPT_N.;   link finish;
  check = 'Report amount = detail amount';
  expected = &E38_DET_AMT.; actual = &E38_RPT_AMT.; link finish;
  stop;

  finish:
    diff   = round(actual - expected, 0.01);
    status = ifc(diff = 0, 'PASS', 'FAIL');
    output;
  return;
  format expected actual diff comma12.2;
run;

title 'e38: reconciliation';
proc print data=work.e38_recon noobs;
run;
title;

/* ==========================================================================
   3. Check it
   ========================================================================== */
data work.e38_recon_fail;
  set work.e38_recon;
  where status ne 'PASS';
run;
%EX_ASSERT_ROWS(ds=work.e38_recon, min=6, max=6, label=e38 six checks)
%EX_ASSERT_ROWS(ds=work.e38_recon_fail, min=0, max=0, label=e38 every check balances)
/* 8 = 6 detail + 1 reject + 1 duplicate */
%EX_ASSERT_EQ(actual=&E38_DET_N., expected=6, label=e38 detail rows)
%EX_ASSERT_EQ(actual=&E38_REJ_N./&E38_DUP_N., expected=1/1, label=e38 one reject and one duplicate)

/* ==========================================================================
   4. WHAT BREAKS IT
   4a. Change the trailer to T,8,991.11. The second check shows FAIL with
       a difference of -0.01. A file that does not match its own trailer
       was cut short or changed: stop and ask for it again.

   4b. Compare without ROUND: diff = actual - expected. With these values
       it may still pass, but with many amounts a sum can differ from the
       trailer in the 12th decimal place, and the check fails with a
       difference that prints as 0.00. Always round to the cent.

   4c. Drop DUPOUT= from the PROC SORT. The duplicate disappears without
       a trace: the row check becomes 8 against 7 and you cannot show
       which claim it was.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e38.md)
   Q1. How do you prove a job lost no rows and no money between input and
       output?
   Q2. What are a header and trailer record for, and how do you read them?
   Q3. Your reconciliation is off by 0.01. What do you check?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
