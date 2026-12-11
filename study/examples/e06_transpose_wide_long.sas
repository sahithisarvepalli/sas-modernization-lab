/* EXAMPLE  : e06 - Wide monthly hours to long and back
 * SCENARIO : Practice scenario on synthetic data. An hours file arrives wide
 *            (one column per month). Rules are easier on a long table (one
 *            row per employee-month), but the client deliverable is wide
 *            again.
 * TOPIC    : PROC TRANSPOSE both ways vs an ARRAY + OUTPUT loop and a
 *            DO UNTIL(LAST.) loop; checking keys before transposing
 * JD SKILL : SAS Base data manipulation
 * SOURCES  : Base SAS Procedures Guide, PROC TRANSPOSE (BY, ID, VAR, PREFIX=,
 *            NAME=), documentation.sas.com. No paper followed.
 * REVISION : study/revision/02_by_group_processing.md
 *
 * Purpose: Reshape both ways with PROC TRANSPOSE and with DATA step arrays,
 *          and prove each pair gives the same table.
 * Inputs:  None. Step 1 makes the input.
 * Outputs: WORK.E06_WIDE_RAW, WORK.E06_WIDE, WORK.E06_WIDE_DUPS,
 *          WORK.E06_LONG_T, WORK.E06_LONG_A, WORK.E06_WIDE_T, WORK.E06_WIDE_A.
 * Usage:   %let PROJECT_ROOT = ~/sas-modernization-lab;   (once per session)
 *          %include "&PROJECT_ROOT./study/examples/e06_transpose_wide_long.sas";
 *
 * EXPECTED LOG: no ERROR, no WARNING. A PROC SORT NOTE about one deleted
 *          duplicate observation is expected.
 */

%include "&PROJECT_ROOT./study/examples/_setup.sas";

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
   5. INTERVIEW (answers in answers/e06.md)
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
