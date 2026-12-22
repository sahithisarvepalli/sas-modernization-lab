/* EXAMPLE  : e21 - Why is this join slow? (_METHOD, MSGLEVEL=I, indexes)
 * SCENARIO : Practice scenario on synthetic data. A claims-to-members join
 *            and a claims-to-amount-band join run slowly in a nightly job.
 *            Before changing anything, read what SAS chose to do.
 * TOPIC    : PROC SQL _METHOD codes, OPTIONS MSGLEVEL=I, simple index,
 *            WHERE optimization, the Cartesian-product NOTE
 * SKILL    : Debug and optimize SAS code
 * SOURCES  : SAS 9.4 SQL Procedure User's Guide ("Using the _METHOD
 *            Option", indexes) and System Options reference (MSGLEVEL=),
 *            documentation.sas.com; Lavery, "The SQL Optimizer Project:
 *            _Method and _Tree in SAS 9.1", SUGI 30, paper 101-30, for the
 *            code list.
 * REVISION : study/revision/08_performance_tuning.md
 *
 * Purpose: Read the query plan and index messages in the log, so tuning
 *          starts from evidence. A standalone pattern; wiring it into
 *          Module A is Build 4.
 * Inputs:  None. Step 1 makes members and claims. E21_N_CLAIMS sets size.
 * Outputs: WORK.E21_MEMBERS (indexed), WORK.E21_CLAIMS, WORK.E21_BANDS,
 *          WORK.E21_JOIN_1, WORK.E21_JOIN_2, WORK.E21_BANDED, WORK.E21_ONE.
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4) and submit it. It needs no other file:
 *          the SETUP block below holds the options and check macros.
 *
 * EXPECTED LOG: _METHOD trees (lines starting "NOTE: SQL execution
 *          methods chosen are:"), INFO: lines from MSGLEVEL=I, one
 *          "Cartesian product joins" NOTE from the band join, PASS lines.
 *          No ERROR, no WARNING.
 *
 * MEASURING: no timings are claimed here. Set E21_N_CLAIMS to 2000000,
 *          add  options fullstimer;  and compare real time and memory of
 *          JOIN_1 (no index) and JOIN_2 (index). Note which method code
 *          each one used; the optimizer may not pick the index at all.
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

%let E21_N_MEMBERS = 500;
%let E21_N_CLAIMS  = 5000;

/* ==========================================================================
   1. Make the input
   Some claims point at member numbers above E21_N_MEMBERS: orphans that
   an inner join drops.
   ========================================================================== */
data work.e21_members;
  call streaminit(2025);
  length member_id $6 state_cd $2;
  array states{5} $2 _temporary_ ('NJ' 'NY' 'TX' 'CA' 'FL');
  do i = 1 to &E21_N_MEMBERS.;
    member_id = cats('M', put(i, z5.));
    state_cd  = states{mod(i, 5) + 1};
    output;
  end;
  drop i;
run;

data work.e21_claims;
  call streaminit(2026);
  length claim_id $8 member_id $6;
  do i = 1 to &E21_N_CLAIMS.;
    claim_id   = cats('CL', put(i, z6.));
    member_num = mod(i * 7, &E21_N_MEMBERS. + 10) + 1;
    member_id  = cats('M', put(member_num, z5.));
    has_member = (member_num <= &E21_N_MEMBERS.);
    paid_amt   = round(rand('uniform') * 2000, 0.01);
    output;
  end;
  drop i member_num;
run;

data work.e21_bands;
  infile datalines dsd truncover;
  input band_low band_high band_name :$6.;
datalines;
0,100,SMALL
100,500,MEDIUM
500,1000000,LARGE
;
run;

/* ==========================================================================
   2. The technique
   2a. Read the plan
   ========================================================================== */
/* REMEMBER: _METHOD prints the plan PROC SQL chose. Common codes:
     sqxcrta  create table as select     sqxsrc  read a table
     sqxsort  sort                       sqxjm   sort-merge join
     sqxjhsh  hash join                  sqxjndx index join
     sqxjsl   step loop (nested loop / Cartesian)
     sqxsumg  summary with GROUP BY      sqxfil  filter
   Read it bottom-up: the innermost lines run first. */
options msglevel=i;

proc sql _method;
  create table work.e21_join_1 as
  select c.claim_id, c.member_id, m.state_cd, c.paid_amt
  from work.e21_claims as c
       inner join work.e21_members as m
       on c.member_id = m.member_id;
quit;

/* --------------------------------------------------------------------------
   2b. Add a simple index (named like its column) and look again
   -------------------------------------------------------------------------- */
proc sql;
  create index member_id on work.e21_members(member_id);
quit;

proc sql _method;
  create table work.e21_join_2 as
  select c.claim_id, c.member_id, m.state_cd, c.paid_amt
  from work.e21_claims as c
       inner join work.e21_members as m
       on c.member_id = m.member_id;
quit;

/* REMEMBER: With MSGLEVEL=I the log says when an index is used:
   "INFO: Index member_id selected for WHERE clause optimization."
   An index pays off when a WHERE keeps a small share of a big table. For
   a join or a WHERE that keeps most rows, SAS often ignores it. */
/* On a table this small SAS may decide a straight read is cheaper and
   print no INFO line. If so, raise E21_N_MEMBERS to 200000 and rerun. */
data work.e21_one;
  set work.e21_members;
  where member_id = 'M00042';
run;

/* --------------------------------------------------------------------------
   2c. A join with no equality condition
   -------------------------------------------------------------------------- */
/* REMEMBER: "The execution of this query involves performing one or more
   Cartesian product joins that can not be optimized" means every row of
   one table is tested against every row of the other. Fine for a 3-row
   band table; a problem when both sides are big. */
proc sql _method;
  create table work.e21_banded as
  select c.claim_id, c.paid_amt, b.band_name
  from work.e21_claims as c
       inner join work.e21_bands as b
       on c.paid_amt >= b.band_low and c.paid_amt < b.band_high;
quit;

options msglevel=n;

/* ==========================================================================
   3. Check it
   ========================================================================== */
proc sql noprint;
  select count(*) into :e21_expected trimmed from work.e21_claims where has_member = 1;
  select count(*) into :e21_n_index  trimmed from dictionary.indexes
    where libname = 'WORK' and memname = 'E21_MEMBERS';
quit;

%EX_ASSERT_ROWS(ds=work.e21_join_1, min=&e21_expected., max=&e21_expected., label=e21 join without index)
%EX_ASSERT_ROWS(ds=work.e21_join_2, min=&e21_expected., max=&e21_expected., label=e21 join with index)
%EX_ASSERT_ROWS(ds=work.e21_banded, min=&E21_N_CLAIMS., max=&E21_N_CLAIMS., label=e21 every claim in one band)
%EX_ASSERT_ROWS(ds=work.e21_one,    min=1, max=1, label=e21 indexed WHERE finds one member)

data _null_;
  if &e21_n_index. = 1 then putlog 'NOTE: >> e21 PASS index member_id exists on E21_MEMBERS';
  else putlog 'ER' 'ROR: >> e21 FAIL expected 1 index, found ' "&e21_n_index.";
run;

/* ==========================================================================
   4. WHAT BREAKS IT
   (a) Rebuild the indexed table with a DATA step:

     data work.e21_members;
       set work.e21_members;
     run;

   Log: clean. The index is gone: a DATA step that replaces a table does
   not carry its indexes over. Rerun the WHERE step and the INFO line about
   the index no longer appears. Rebuild indexes after every full rewrite,
   or update in place (PROC APPEND, MODIFY) where that fits.

   (b) A function on the indexed column:  where upcase(member_id) = 'M00042';
   Log: no INFO line. Wrapping the column in a function stops SAS from
   using the index.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e21.md)
   Q1. A PROC SQL join is slow. What do you look at first, and what do the
       _METHOD codes tell you?
   Q2. When does an index help, and when does SAS ignore it?
   Q3. What does the Cartesian product NOTE mean, and how would you speed
       up a band lookup on a big table?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
