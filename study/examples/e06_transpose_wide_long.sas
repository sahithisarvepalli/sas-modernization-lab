/* EXAMPLE  : e06 - Wide monthly hours to long and back
 * SCENARIO : Practice scenario on synthetic data. An hours file arrives wide
 *            (one column per month). Rules are easier on a long table (one
 *            row per employee-month), but the client deliverable is wide
 *            again.
 * TOPIC    : PROC TRANSPOSE both ways vs an ARRAY + OUTPUT loop and a
 *            DO UNTIL(LAST.) loop; checking keys before transposing
 * SKILL    : SAS Base data manipulation
 * SOURCES  : Base SAS Procedures Guide, PROC TRANSPOSE (BY, ID, VAR, PREFIX=,
 *            NAME=), documentation.sas.com. No paper followed.
 * REVISION : study/revision/02_by_group_processing.md
 *
 * Purpose: Reshape both ways with PROC TRANSPOSE and with DATA step arrays,
 *          and prove each pair gives the same table.
 * Inputs:  None. Step 1 makes the input.
 * Outputs: WORK.E06_WIDE_RAW, WORK.E06_WIDE, WORK.E06_WIDE_DUPS,
 *          WORK.E06_LONG_T, WORK.E06_LONG_A, WORK.E06_WIDE_T, WORK.E06_WIDE_A.
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4) and submit it. It needs no other file:
 *          the SETUP block below holds the options and check macros.
 *
 * EXPECTED LOG: no ERROR, no WARNING. A PROC SORT NOTE about one deleted
 *          duplicate observation is expected.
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
   Bad rows on purpose: E01 sent twice, a row with no emp_id, and blank
   months for E02 and E04 (those stay blank; blanks are data, not errors).
   ========================================================================== */
data work.e06_wide_raw;
  input emp_id :$4. hrs1-hrs12;
datalines;
E01 160 158 162 155 170 165 160 150 158 161 159 166
E02 120 118 . 125 130 128 122 119 121 124 126 120
E03 140 140 140 140 140 140 140 140 140 140 140 140
E01 160 158 162 155 170 165 160 150 158 161 159 166
E04 95 100 . . 110 105 98 102 99 101 97 104
. 130 130 130 130 130 130 130 130 130 130 130 130
E05 175 172 180 168 171 177 174 169 173 176 170 178
;
run;

%EX_ASSERT_ROWS(ds=work.e06_wide_raw, min=7, max=7, label=e06 raw wide feed)

/* ==========================================================================
   2. The technique
   2a. Check keys first. A duplicate employee becomes a duplicate
   employee-month in the long table, and the transpose back then fails.
   ========================================================================== */
/* REMEMBER: Check the key is unique before PROC TRANSPOSE. Long to wide
   with a repeated ID value in a BY group is an ERROR; wide to long with a
   repeated BY group silently makes COL2, COL3. */
proc sort data=work.e06_wide_raw out=work.e06_wide nodupkey dupout=work.e06_wide_dups;
  where not missing(emp_id);
  by emp_id;
run;

%EX_ASSERT_ROWS(ds=work.e06_wide,      min=5, max=5, label=e06 clean wide)
%EX_ASSERT_ROWS(ds=work.e06_wide_dups, min=1, max=1, label=e06 duplicate employee rows)

/* --------------------------------------------------------------------------
   2b. Wide to long with PROC TRANSPOSE
   One output row per BY group per VAR column. NAME= names the column that
   holds the old column name ('hrs1' ... 'hrs12'); the value lands in COL1.
   -------------------------------------------------------------------------- */
proc transpose data=work.e06_wide out=work.e06_long_t0 name=month_col;
  by emp_id;
  var hrs1-hrs12;
run;

data work.e06_long_t;
  set work.e06_long_t0(rename=(col1=hours));
  /* 'hrs12' -> 12: the month number starts at character 4. */
  month_num = input(substr(month_col, 4), 2.);
  keep emp_id month_num hours;
run;

/* --------------------------------------------------------------------------
   2c. Wide to long with an ARRAY and an explicit OUTPUT
   One pass, no intermediate table, and the month number comes straight
   from the loop index.
   -------------------------------------------------------------------------- */
data work.e06_long_a;
  set work.e06_wide;
  array h{12} hrs1-hrs12;
  do month_num = 1 to dim(h);
    hours = h{month_num};
    output;
  end;
  keep emp_id month_num hours;
run;

/* --------------------------------------------------------------------------
   2d. Long to wide with PROC TRANSPOSE
   ID month_num plus PREFIX=hrs gives columns hrs1 ... hrs12. Each
   ID value must appear once per BY group.
   -------------------------------------------------------------------------- */
proc transpose data=work.e06_long_a out=work.e06_wide_t(drop=_name_) prefix=hrs;
  by emp_id;
  id month_num;
  var hours;
run;

/* --------------------------------------------------------------------------
   2e. Long to wide with DO UNTIL(LAST.)
   One loop of the DATA step per employee: the inner loop reads all of that
   employee's rows, and the implicit OUTPUT at the bottom writes one row.
   hrs1-hrs12 are not RETAINed, so they reset to missing for each employee.
   The ARRAY comes first, so hrs1-hrs12 sit before emp_id in the column
   order; PROC COMPARE does not care about order.
   -------------------------------------------------------------------------- */
/* REMEMBER: DO UNTIL(LAST.key) around SET reads one whole group per
   DATA step loop, so the implicit OUTPUT writes one row per group and
   assigned variables reset between groups. */
data work.e06_wide_a;
  array h{12} hrs1-hrs12;
  do until (last.emp_id);
    set work.e06_long_a;
    by emp_id;
    h{month_num} = hours;
  end;
  drop month_num hours;
run;

/* ==========================================================================
   3. Show the result and check it
   ========================================================================== */
title 'e06: long table, first 14 rows';
proc print data=work.e06_long_a(obs=14) noobs;
run;
title;

%EX_ASSERT_ROWS(ds=work.e06_long_t, min=60, max=60, label=e06 long via TRANSPOSE (5 x 12))
%EX_ASSERT_ROWS(ds=work.e06_long_a, min=60, max=60, label=e06 long via ARRAY (5 x 12))

proc compare base=work.e06_long_t compare=work.e06_long_a;
  id emp_id month_num;
run;
%EX_COMPARE_OK(label=e06 long: TRANSPOSE vs ARRAY)

/* Round trip: both wide results must match the cleaned input. */
proc compare base=work.e06_wide compare=work.e06_wide_t;
  id emp_id;
run;
%EX_COMPARE_OK(label=e06 round trip via TRANSPOSE)

proc compare base=work.e06_wide compare=work.e06_wide_a;
  id emp_id;
run;
%EX_COMPARE_OK(label=e06 round trip via DO UNTIL)

/* ==========================================================================
   4. WHAT BREAKS IT
   Skip step 2a and reshape the raw feed. E01 is in twice, so the long
   table gets two rows for every E01 month, and the transpose back fails:

     proc sort data=work.e06_wide_raw out=work.e06_raw_sorted;
       where not missing(emp_id);
       by emp_id;
     run;
     data work.e06_long_bad;
       set work.e06_raw_sorted;
       array h{12} hrs1-hrs12;
       do month_num = 1 to dim(h);
         hours = h{month_num};
         output;
       end;
       keep emp_id month_num hours;
     run;
     proc transpose data=work.e06_long_bad out=work.e06_wide_bad prefix=hrs;
       by emp_id;
       id month_num;
       var hours;
     run;

   Log: ERROR: The ID value ... occurs twice in the same BY group.
   (exact value text varies by release). The LET option makes it keep the
   last row instead, which hides the real problem: fix the key.
   Related trap: PROC TRANSPOSE wide to long on the raw feed does not fail.
   It quietly makes COL1 and COL2 for E01, one per source row.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e06.md)
   Q1. When would you pick PROC TRANSPOSE over an ARRAY loop, and the other
       way round?
   Q2. In the DO UNTIL(LAST.emp_id) step, why do hrs1-hrs12 start missing
       for each employee, and what would go wrong if you RETAINed them?
   Q3. A long table has a duplicate employee-month. What does PROC
       TRANSPOSE do, and how do you find the duplicates before it runs?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
