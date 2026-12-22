/* EXAMPLE  : e11 - Members to enrollments (MERGE with IN=)
 * SCENARIO : Practice scenario on synthetic data. A member master and an
 *            enrollment feed must be joined. Downstream wants matched rows,
 *            members with no enrollment, and enrollments with no member.
 * TOPIC    : MERGE with BY and IN=: inner, left and anti joins in one pass
 * SKILL    : SAS Base data manipulation
 * SOURCES  : SAS 9.4 DATA Step Statements reference (MERGE, IN= data set
 *            option), documentation.sas.com. No paper followed.
 * REVISION : study/revision/03_combining_data.md
 *
 * Purpose: Produce inner, left-only and right-only results from one MERGE
 *          and prove the inner join against PROC SQL.
 * Inputs:  None. Step 1 makes the input.
 * Outputs: WORK.E11_MEMBERS, WORK.E11_ENROLL, WORK.E11_MATCHED,
 *          WORK.E11_NO_ENROLL, WORK.E11_ORPHAN_ENROLL, WORK.E11_SQL_INNER.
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
   Bad rows on purpose: an enrollment for a member who is not on the master
   (M08), an enrollment with no member_id, and members with no enrollment.
   M02 has two enrollments (medical and dental): one-to-many is fine.
   ========================================================================== */
data work.e11_members;
  infile datalines dsd truncover;
  input member_id :$4. member_name :$20. state_cd :$2.;
datalines;
M01,Asha Rao,NJ
M02,Ben Ortiz,TX
M03,Chen Li,CA
M04,Dana Kim,NY
M05,Eli Shaw,TX
M06,Fay Moss,FL
;
run;

data work.e11_enroll;
  infile datalines dsd truncover;
  input member_id :$4. cov_type :$3. plan_cd :$4.;
datalines;
M02,MED,HMO
M01,MED,PPO
M02,DEN,DPPO
M04,MED,HDHP
M08,MED,HMO
,MED,PPO
M06,MED,PPO
;
run;

%EX_ASSERT_ROWS(ds=work.e11_members, min=6, max=6, label=e11 members)
%EX_ASSERT_ROWS(ds=work.e11_enroll,  min=7, max=7, label=e11 enrollments)

/* ==========================================================================
   2. The technique
   ========================================================================== */
proc sort data=work.e11_members;
  by member_id;
run;

proc sort data=work.e11_enroll;
  by member_id cov_type;
run;

/* REMEMBER: IN= variables are 1 when that dataset contributed to the
   current BY group. They are temporary (never written out), so copy them if
   you need them later. */
data work.e11_matched
     work.e11_no_enroll  (keep=member_id member_name state_cd)
     work.e11_orphan_enroll (keep=member_id cov_type plan_cd);
  merge work.e11_members (in=in_mem)
        work.e11_enroll  (in=in_enr);
  by member_id;

  /* One pass, three answers. Each row goes to exactly one table. */
  if in_mem and in_enr then output work.e11_matched;   /* inner join      */
  else if in_mem       then output work.e11_no_enroll;  /* left anti join  */
  else                      output work.e11_orphan_enroll; /* right anti */
run;

/* ==========================================================================
   3. Show the result and check it
   ========================================================================== */
title 'e11: matched members and enrollments';
proc print data=work.e11_matched noobs;
run;

title 'e11: enrollments with no member on the master';
proc print data=work.e11_orphan_enroll noobs;
run;
title;

/* Matched: M01, M02 x2, M04, M06. No enrollment: M03, M05.
   Orphans: M08 and the blank member_id. 5 + 2 + 2 = 9 BY-group rows. */
%EX_ASSERT_ROWS(ds=work.e11_matched,        min=5, max=5, label=e11 inner join rows)
%EX_ASSERT_ROWS(ds=work.e11_no_enroll,      min=2, max=2, label=e11 members with no enrollment)
%EX_ASSERT_ROWS(ds=work.e11_orphan_enroll,  min=2, max=2, label=e11 orphan enrollments)

/* The same inner join in SQL. ORDER BY makes the row order match. */
proc sql;
  create table work.e11_sql_inner as
  select m.member_id, m.member_name, m.state_cd, e.cov_type, e.plan_cd
  from work.e11_members as m
       inner join work.e11_enroll as e
       on m.member_id = e.member_id
  order by m.member_id, e.cov_type;
quit;

proc compare base=work.e11_sql_inner compare=work.e11_matched;
  id member_id cov_type;
run;
%EX_COMPARE_OK(label=e11 MERGE inner vs SQL inner)

/* ==========================================================================
   4. WHAT BREAKS IT
   (a) MERGE without BY:

     data work.e11_broken_a;
       merge work.e11_members work.e11_enroll;
     run;

   Log: no ERROR and, with the default MERGENOBY=NOWARN, no WARNING either.
   SAS pairs row 1 with row 1, row 2 with row 2, so member names land on
   other members' enrollments. Set  options mergenoby=error;  in batch jobs
   so this can never pass silently.

   (b) Forget to sort one side:

     proc sort data=work.e11_enroll out=work.e11_enroll_unsorted;
       by descending member_id;
     run;
     data work.e11_broken_b;
       merge work.e11_members work.e11_enroll_unsorted;
       by member_id;
     run;

   Log: ERROR: BY variables are not properly sorted on data set
        WORK.E11_ENROLL_UNSORTED.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e11.md)
   Q1. Write the IF conditions for inner, left, right, full and both anti
       joins using IN= flags.
   Q2. What does MERGE do without a BY statement, and how do you stop it
       from ever happening silently?
   Q3. When would you use MERGE instead of a PROC SQL join, and the other
       way round?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
