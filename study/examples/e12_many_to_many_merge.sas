/* EXAMPLE  : e12 - Dependents to elections where both sides repeat
 * SCENARIO : Practice scenario on synthetic data. Each employee has several
 *            plan elections (medical, dental) and several dependents. The
 *            coverage roster needs every election paired with every
 *            dependent.
 * TOPIC    : Many-to-many MERGE (the NOTE and the wrong result) vs PROC SQL;
 *            detecting repeated keys before a join
 * SKILL    : SAS Base data manipulation; debugging
 * SOURCES  : SAS 9.4 Language Reference: Concepts, "Match-Merging"; SQL
 *            Procedure User's Guide (joins), documentation.sas.com.
 * REVISION : study/revision/03_combining_data.md
 *
 * Purpose: Show what MERGE really does when both sides repeat a key, and
 *          get the intended result with PROC SQL.
 * Inputs:  None. Step 1 makes the input.
 * Outputs: WORK.E12_ELECT, WORK.E12_DEPS, WORK.E12_KEY_REPEATS,
 *          WORK.E12_MERGED, WORK.E12_SQL.
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4) and submit it. It needs no other file:
 *          the SETUP block below holds the options and check macros.
 *
 * EXPECTED LOG: one "NOTE: MERGE statement has more than one data set with
 *          repeats of BY values." That NOTE is the lesson. Nothing else.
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
   E001: 2 elections x 3 dependents    E002: 1 x 2
   E003: 2 elections x 1 dependent     E004: 2 elections, no dependents
   ========================================================================== */
data work.e12_elect;
  infile datalines dsd truncover;
  input emp_id :$4. cov_type :$3. plan_cd :$4.;
datalines;
E001,DEN,DPPO
E001,MED,PPO
E002,MED,HMO
E003,DEN,DHMO
E003,MED,HDHP
E004,DEN,DPPO
E004,MED,PPO
;
run;

data work.e12_deps;
  infile datalines dsd truncover;
  input emp_id :$4. dep_id :$5. relation :$6.;
datalines;
E001,D0011,SPOUSE
E001,D0012,CHILD
E001,D0013,CHILD
E002,D0021,SPOUSE
E002,D0022,CHILD
E003,D0031,CHILD
;
run;

/* ==========================================================================
   2. The technique
   2a. Find repeated keys on both sides before joining.
   ========================================================================== */
/* REMEMBER: Before a MERGE, check that at most one side repeats the BY
   key. Count rows per key on each side; a key repeated on both sides is a
   many-to-many join, and MERGE will not do what you expect. */
proc sql;
  create table work.e12_key_repeats as
  select a.emp_id, a.n_elect, b.n_deps
  from (select emp_id, count(*) as n_elect from work.e12_elect group by emp_id) as a
       inner join
       (select emp_id, count(*) as n_deps  from work.e12_deps  group by emp_id) as b
       on a.emp_id = b.emp_id
  where a.n_elect > 1 and b.n_deps > 1;
quit;

title 'e12: keys repeated on both sides (many-to-many)';
proc print data=work.e12_key_repeats noobs;
run;
title;

/* Only E001 repeats on both sides (2 elections, 3 dependents). */
%EX_ASSERT_ROWS(ds=work.e12_key_repeats, min=1, max=1, label=e12 many-to-many keys found)

/* --------------------------------------------------------------------------
   2b. The MERGE (wrong for this job, shown on purpose)
   Inside a BY group MERGE reads row 1 from each side, then row 2 from each
   side, and so on. When one side runs out, its last values are RETAINED
   for the rest of the group. It never makes all combinations.
   -------------------------------------------------------------------------- */
/* REMEMBER: "NOTE: MERGE statement has more than one data set with repeats
   of BY values" means the output is almost certainly wrong. Treat it as an
   error in every log check. */
data work.e12_merged;
  merge work.e12_elect work.e12_deps;
  by emp_id;
run;

/* --------------------------------------------------------------------------
   2c. PROC SQL: a join pairs every matching row with every matching row
   -------------------------------------------------------------------------- */
proc sql;
  create table work.e12_sql as
  select e.emp_id, e.cov_type, e.plan_cd, d.dep_id, d.relation
  from work.e12_elect as e
       inner join work.e12_deps as d
       on e.emp_id = d.emp_id
  order by e.emp_id, e.cov_type, d.dep_id;
quit;

/* ==========================================================================
   3. Show the result and check it
   ========================================================================== */
title 'e12: MERGE result - look at E001 and E003';
proc print data=work.e12_merged noobs;
run;

title 'e12: SQL result - every election with every dependent';
proc print data=work.e12_sql noobs;
run;
title;

/* MERGE writes max(rows on each side) per group: 3 + 2 + 2 + 2 = 9.
   SQL writes the product per group: 6 + 2 + 2 + 0 = 10 (E004 has no
   dependents, so an inner join drops it). */
%EX_ASSERT_ROWS(ds=work.e12_merged, min=9,  max=9,  label=e12 MERGE rows)
%EX_ASSERT_ROWS(ds=work.e12_sql,    min=10, max=10, label=e12 SQL rows)

/* ==========================================================================
   4. WHAT BREAKS IT
   The live code above is the broken version: read the E001 rows of
   E12_MERGED. They are
     DEN DPPO D0011, MED PPO D0012, MED PPO D0013
   so the dental election appears with one dependent only, and the MED row
   repeats because its values were retained. E003 shows the other side:
   D0031 is repeated on both elections, which happens to look right.
   Log: only the NOTE quoted in the header; no ERROR, no WARNING.
   Fixes: PROC SQL as in 2c; or dedupe one side if the repeat is a data
   error; or a hash with MULTIDATA:'Y' (see e14).
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e12.md)
   Q1. What exactly does MERGE do inside a BY group when both sides have
       more than one row? Walk through E001.
   Q2. How would you detect a many-to-many join before it runs, and how
       would you catch it in a production log?
   Q3. The business says each employee has only one election per coverage
       type. What would you check, and how would you change the join?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
