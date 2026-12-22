/* EXAMPLE  : e16 - Coverage on the date of service (range join)
 * SCENARIO : Practice scenario on synthetic data. Each claim must be tied to
 *            the coverage span that was active on its service date. Spans
 *            can be open-ended (no end date yet), and the feed has one
 *            overlap that should not exist.
 * TOPIC    : PROC SQL non-equi (range) join with BETWEEN, open-ended spans,
 *            counting matches per row, finding overlapping spans
 * SKILL    : SAS Base data manipulation (PROC SQL)
 * SOURCES  : SAS 9.4 SQL Procedure User's Guide (joins, BETWEEN, COALESCE),
 *            documentation.sas.com. No paper followed.
 * REVISION : study/revision/03_combining_data.md
 *
 * Purpose: Join on a date range, then prove each claim matched exactly one
 *          span, and find the bad spans that broke that rule.
 * Inputs:  None. Step 1 makes the input.
 * Outputs: WORK.E16_SPANS, WORK.E16_CLAIMS, WORK.E16_JOINED,
 *          WORK.E16_MATCH_COUNTS, WORK.E16_OVERLAPS.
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

/* ==========================================================================
   1. Make the input
   Bad rows on purpose: M01's current span has no end date; M02's two spans
   overlap in June 2025; C5 is before M03's coverage starts; C6 is for a
   member with no coverage; C8 has no service date.
   ========================================================================== */
data work.e16_spans;
  infile datalines dsd truncover;
  input member_id :$4. cov_start :yymmdd10. cov_end :yymmdd10. plan_cd :$4.;
  format cov_start cov_end yymmdd10.;
datalines;
M01,2024-01-01,2024-12-31,PPO
M01,2025-01-01,,HMO
M02,2025-01-01,2025-06-30,HDHP
M02,2025-06-01,2025-12-31,PPO
M03,2025-03-01,2025-12-31,EPO
;
run;

data work.e16_claims;
  infile datalines dsd truncover;
  input claim_id :$3. member_id :$4. svc_dt :yymmdd10.;
  format svc_dt yymmdd10.;
datalines;
C1,M01,2024-06-15
C2,M01,2025-02-10
C3,M02,2025-03-03
C4,M02,2025-06-15
C5,M03,2025-01-20
C6,M04,2025-02-01
C7,M02,2025-12-31
C8,M03,
;
run;

/* ==========================================================================
   2. The technique
   ========================================================================== */
/* REMEMBER: BETWEEN includes both ends. An open-ended span has a missing
   end date, and "svc_dt <= ." is never true, so COALESCE the end to a far
   future date or the current span never matches. */
proc sql;
  create table work.e16_joined as
  select c.claim_id, c.member_id, c.svc_dt,
         s.plan_cd, s.cov_start, s.cov_end
  from work.e16_claims as c
       left join work.e16_spans as s
       on  c.member_id = s.member_id
       and c.svc_dt between s.cov_start and coalesce(s.cov_end, '31DEC9999'd)
  order by c.claim_id, s.cov_start;
quit;

/* REMEMBER: A range join can return 0, 1 or several rows per claim.
   Always count matches per key after the join: 0 = no coverage,
   more than 1 = overlapping spans that will double-count money. */
proc sql;
  create table work.e16_match_counts as
  select claim_id, count(plan_cd) as n_match
  from work.e16_joined
  group by claim_id
  order by claim_id;

  /* Self-join: two spans for the same member where the later one starts
     before the earlier one ends. */
  create table work.e16_overlaps as
  select a.member_id,
         a.plan_cd as plan_a, a.cov_start as start_a, a.cov_end as end_a,
         b.plan_cd as plan_b, b.cov_start as start_b
  from work.e16_spans as a
       inner join work.e16_spans as b
       on  a.member_id = b.member_id
       and a.cov_start < b.cov_start
       and b.cov_start <= coalesce(a.cov_end, '31DEC9999'd);
quit;

/* ==========================================================================
   3. Show the result and check it
   ========================================================================== */
title 'e16: claims with their coverage span';
proc print data=work.e16_joined noobs;
run;

title 'e16: matches per claim';
proc print data=work.e16_match_counts noobs;
run;

title 'e16: overlapping spans';
proc print data=work.e16_overlaps noobs;
run;
title;

/* 8 claims; C4 matches two spans, so 9 rows. */
%EX_ASSERT_ROWS(ds=work.e16_joined, min=9, max=9, label=e16 left range join rows)

data work.e16_no_cover work.e16_multi_cover;
  set work.e16_match_counts;
  if n_match = 0 then output work.e16_no_cover;
  else if n_match > 1 then output work.e16_multi_cover;
run;
/* No coverage: C5 (before start), C6 (no spans), C8 (no date). */
%EX_ASSERT_ROWS(ds=work.e16_no_cover,    min=3, max=3, label=e16 claims with no coverage)
%EX_ASSERT_ROWS(ds=work.e16_multi_cover, min=1, max=1, label=e16 claims matching two spans)
%EX_ASSERT_ROWS(ds=work.e16_overlaps,    min=1, max=1, label=e16 overlapping spans)

/* ==========================================================================
   4. WHAT BREAKS IT
   (a) No COALESCE on the end date:

       and c.svc_dt between s.cov_start and s.cov_end

   Log: clean. C2 (M01, February 2025) loses its HMO span and shows no
   coverage, because the open span's end is missing.

   (b) INNER JOIN instead of LEFT JOIN:
   Log: clean. C5, C6 and C8 disappear from the output, so nobody sees the
   claims that had no coverage. Count rows in and out of every join.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e16.md)
   Q1. Why does a range join need a match count afterwards, and what do 0
       and 2 matches each tell you?
   Q2. How do you handle open-ended spans and missing service dates in the
       join condition?
   Q3. How would you do this lookup in a DATA step, and when would that be
       worth it?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
