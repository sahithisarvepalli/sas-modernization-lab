/* EXAMPLE  : e30 - Read less: WHERE vs IF, KEEP= and DROP=, OBS= and FIRSTOBS=
 * SCENARIO : Practice scenario on synthetic data. A nightly claims step
 *            reads a wide claims table to pick out paid claims for a few
 *            columns. It is slow, and a merge filter gives a different
 *            count than the old program.
 * TOPIC    : WHERE (statement and data set option) vs subsetting IF, and
 *            why they differ in a MERGE; KEEP=/DROP= on input vs the KEEP
 *            statement; OBS= and FIRSTOBS= for testing on a slice
 * SKILL    : Debug and optimize; data manipulation
 * SOURCES  : SAS 9.4 DATA Step Statements: Reference (WHERE, IF subsetting,
 *            KEEP), SAS 9.4 Data Set Options: Reference (WHERE=, KEEP=,
 *            OBS=, FIRSTOBS=), documentation.sas.com.
 * REVISION : study/revision/08_performance_tuning.md
 *
 * Purpose: Filter and trim a table at read time, see when WHERE and IF give
 *          different rows, and test on a slice of the data.
 * Inputs:  None. Step 1 makes the input. E30_N_ROWS sets the size.
 * Outputs: WORK.E30_CLAIMS_WIDE, WORK.E30_MEMBERS, WORK.E30_CLAIMS,
 *          WORK.E30_PAID_WHERE, WORK.E30_PAID_IF, WORK.E30_KEEP_IN,
 *          WORK.E30_KEEP_STMT, WORK.E30_SLICE, WORK.E30_MERGE_WHERE,
 *          WORK.E30_MERGE_IF.
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4) and submit it. It needs no other file:
 *          the SETUP block below holds the options and check macros.
 *          To see time differences, raise E30_N_ROWS (for example to
 *          1000000) and compare the FULLSTIMER lines of each step.
 *
 * EXPECTED LOG: PASS lines; FULLSTIMER lines for each step in section 2.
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

%let E30_N_ROWS = 200;

/* ==========================================================================
   1. Make the input
   1a. A wide claims table: 4 useful columns and 10 wide filler columns
   ========================================================================== */
data work.e30_claims_wide;
  call streaminit(2025);
  length claim_id $8 status $6 note1-note10 $100;
  array notes{10} note1-note10;
  do i = 1 to &E30_N_ROWS.;
    claim_id = cats('CL', put(i, z6.));
    /* Every 4th claim is DENIED, the rest PAID: exactly floor(n/4) denied. */
    if mod(i, 4) = 0 then status = 'DENIED';
    else status = 'PAID';
    paid_amt  = round(rand('uniform') * 1000, 0.01);
    member_no = mod(i, 50) + 1;
    do j = 1 to 10;
      notes{j} = repeat('x', 49);
    end;
    output;
  end;
  drop i j;
run;

/* 1b. A small merge case, typed in so every row can be followed by hand.
   M2 has only a DENIED claim, M4 has no claims, M5 has a claim but is not
   in the member table. */
data work.e30_members;
  input member_id $ plan_cd $;
datalines;
M1 PPO
M2 HMO
M3 PPO
M4 HDHP
;
run;

data work.e30_claims;
  input member_id $ claim_id $ status $ paid_amt;
datalines;
M1 C1 PAID 100
M1 C2 DENIED 50
M2 C3 DENIED 70
M3 C4 PAID 30
M3 C5 PAID 20
M5 C6 PAID 10
;
run;

/* ==========================================================================
   2. The technique
   ========================================================================== */
/* REMEMBER: Measure, do not guess. FULLSTIMER adds real time, CPU time and
   memory to every step's NOTE. Compare steps on the same data, and run
   each twice: the first run can include reading the file from disk. */
options fullstimer;

/* --------------------------------------------------------------------------
   2a. WHERE vs subsetting IF on one table
   -------------------------------------------------------------------------- */
/* REMEMBER: WHERE filters rows before they reach the PDV, so rejected rows
   are never moved into the step. A subsetting IF reads every row into the
   PDV, then throws some away. Same rows here; WHERE does less work.
   WHERE can only use variables already in the input; IF can use
   variables made in the step. */
data work.e30_paid_where;
  set work.e30_claims_wide;
  where status = 'PAID';
run;

data work.e30_paid_if;
  set work.e30_claims_wide;
  if status = 'PAID';
run;

/* --------------------------------------------------------------------------
   2b. KEEP= on the input vs a KEEP statement
   -------------------------------------------------------------------------- */
/* REMEMBER: KEEP= (or DROP=) on the SET table limits which columns are
   read into the PDV. A KEEP statement only limits what is written out:
   every column is still read. On a wide table, trim at the input. */
data work.e30_keep_in;
  set work.e30_claims_wide(keep=claim_id status paid_amt
                           where=(status = 'PAID'));
run;

data work.e30_keep_stmt;
  set work.e30_claims_wide;
  where status = 'PAID';
  keep claim_id status paid_amt;
run;

/* --------------------------------------------------------------------------
   2c. Testing on a slice: FIRSTOBS= and OBS=
   -------------------------------------------------------------------------- */
/* REMEMBER: OBS= is the number of the LAST row to read, not a count.
   FIRSTOBS=11 OBS=20 reads rows 11 to 20: 10 rows. With a WHERE, both
   count the rows that pass the WHERE, not the rows in the file. */
data work.e30_slice;
  set work.e30_claims_wide(firstobs=11 obs=20 keep=claim_id);
run;

options nofullstimer;

/* --------------------------------------------------------------------------
   2d. WHERE= vs IF in a MERGE: different answers
   -------------------------------------------------------------------------- */
/* REMEMBER: In a MERGE, WHERE= on one input filters that table BEFORE the
   rows are matched. A subsetting IF filters the matched rows AFTER. So
   WHERE= keeps members with no paid claims (they still match from the
   member side); IF drops them. Decide which question you are answering. */
data work.e30_merge_where;
  merge work.e30_members
        work.e30_claims(where=(status = 'PAID'));
  by member_id;
run;

data work.e30_merge_if;
  merge work.e30_members
        work.e30_claims;
  by member_id;
  if status = 'PAID';
run;

/* ==========================================================================
   3. Check it
   ========================================================================== */
/* %EVAL division drops the remainder, like FLOOR for positive numbers. */
%let E30_N_PAID = %eval(&E30_N_ROWS. - &E30_N_ROWS. / 4);

%EX_ASSERT_ROWS(ds=work.e30_paid_where, min=&E30_N_PAID., max=&E30_N_PAID., label=e30 WHERE paid rows)
%EX_ASSERT_ROWS(ds=work.e30_paid_if,    min=&E30_N_PAID., max=&E30_N_PAID., label=e30 IF paid rows)

proc compare base=work.e30_keep_in compare=work.e30_keep_stmt noprint;
run;
%EX_COMPARE_OK(label=e30 KEEP= and KEEP statement give the same table)

%EX_ASSERT_ROWS(ds=work.e30_slice, min=10, max=10, label=e30 FIRSTOBS=11 OBS=20)

/* WHERE=: M1/C1, M2 (no paid claim), M3/C4, M3/C5, M4 (no claims), M5/C6. */
%EX_ASSERT_ROWS(ds=work.e30_merge_where, min=6, max=6, label=e30 MERGE with WHERE=)
/* IF: only the matched rows with PAID: C1, C4, C5, C6. */
%EX_ASSERT_ROWS(ds=work.e30_merge_if, min=4, max=4, label=e30 MERGE with IF)

title 'e30: MERGE with WHERE= keeps members without a paid claim';
proc print data=work.e30_merge_where noobs;
run;
title;

/* ==========================================================================
   4. WHAT BREAKS IT
   4a. WHERE on a variable made in the step:
         data work.e30_bad;
           set work.e30_claims_wide;
           amt_band = ifc(paid_amt > 500, 'HIGH', 'LOW');
           where amt_band = 'HIGH';
         run;
       Log: ERROR: Variable amt_band is not on file WORK.E30_CLAIMS_WIDE.
       Use IF for variables made in the step.

   4b. Expect OBS= to be a count:
         set work.e30_claims_wide(firstobs=11 obs=10);
       Log: ERROR: FIRSTOBS option > OBS option - no data to read from
            file WORK.E30_CLAIMS_WIDE.

   4c. Leave OPTIONS OBS=10 on after testing. Every later step quietly
       reads 10 rows, and the job "works" on a fraction of the data. Reset
       with OPTIONS OBS=MAX.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e30.md)
   Q1. WHERE or subsetting IF: what is the difference, and when must you use
       IF?
   Q2. Why can WHERE= and IF give different rows in a MERGE?
   Q3. A step reading a wide table is slow. What do you try first, and how
       do you prove it helped?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
