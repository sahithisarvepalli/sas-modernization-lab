/* EXAMPLE  : e05 - Twelve monthly hours columns: impute and cap
 * SCENARIO : Practice scenario on synthetic data. A payroll extract has one
 *            hours column per month for each employee. Negative hours are
 *            errors, some months are blank, and a few values are impossible.
 *            Clean them before any full-time test runs on the data.
 * TOPIC    : ARRAY, DIM(), _TEMPORARY_ arrays, OF array[*] in functions
 * SKILL    : SAS Base data manipulation
 * SOURCES  : SAS 9.4 DATA Step Statements reference (ARRAY, including
 *            _TEMPORARY_) and Functions reference (DIM, MEAN),
 *            documentation.sas.com. No paper followed.
 * REVISION : study/revision/01_data_step_pdv.md
 *
 * Purpose: Clean 12 month columns in one loop: negatives to missing, values
 *          over a monthly cap down to the cap, blanks filled with the
 *          employee's own mean.
 * Inputs:  None. Step 1 makes 20 employees with a seeded RAND loop.
 * Outputs: WORK.E05_HOURS_RAW, WORK.E05_HOURS, WORK.E05_VIOLATIONS,
 *          WORK.E05_COUNTS, WORK.E05_EXPECTED_COUNTS.
 * Usage:   Paste or upload this file into SAS Studio (SAS OnDemand for
 *          Academics or any SAS 9.4) and submit it. It needs no other file:
 *          the SETUP block below holds the options and check macros.
 *
 * EXPECTED LOG: no ERROR, no WARNING; PASS lines from the checks. One NOTE
 *          about missing values: E015 has no hours, so MEAN returns missing.
 * EXPECT-LOG: 1 NOTE Missing values were generated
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

%let E05_FT_HOURS = 130;   /* ACA full-time monthly hours, same as pipeline_config.sas */

/* ==========================================================================
   1. Make the input
   Seeded, so every run gives the same numbers. Bad values are planted on
   fixed employees so the expected counts below never change:
     E003 months 5-6 blank          E007 month 2 = -8
     E011 month 9 = 900 (cap 480)   E015 all months blank
     E018 month 12 = 520 (cap 496)
   ========================================================================== */
data work.e05_hours_raw;
  call streaminit(2025);
  length emp_id $4;
  array hrs{12} hrs1-hrs12;
  do i = 1 to 20;
    emp_id = cats('E', put(i, z3.));
    do m = 1 to dim(hrs);
      hrs{m} = round(rand('normal', 140, 25), 0.5);
    end;
    if i = 3  then call missing(hrs{5}, hrs{6});
    if i = 7  then hrs{2}  = -8;
    if i = 11 then hrs{9}  = 900;
    if i = 15 then call missing(of hrs{*});
    if i = 18 then hrs{12} = 520;
    output;
  end;
  drop i m;
run;

%EX_ASSERT_ROWS(ds=work.e05_hours_raw, min=20, max=20, label=e05 raw extract)

/* ==========================================================================
   2. The technique
   ========================================================================== */
data work.e05_hours;
  set work.e05_hours_raw;
  array hrs{12} hrs1-hrs12;

  /* Monthly cap = days in month x 16 hours (2025 calendar). _TEMPORARY_
     keeps it in memory only: no cap1-cap12 columns in the output, and the
     values stay put from row to row without a RETAIN. */
  /* REMEMBER: _TEMPORARY_ arrays are not written out and are retained
     automatically. Use them for lookup constants indexed by position. */
  array cap{12} _temporary_ (496 448 496 480 496 480 496 496 480 496 480 496);

  n_negative = 0;
  n_capped   = 0;
  n_imputed  = 0;

  /* REMEMBER: Loop with  do i = 1 to dim(arr);  never a hard-coded upper
     bound. Going past the end is "ERROR: Array subscript out of range". */
  /* Pass 1: remove impossible values. DIM() keeps the loop right if the
     array ever changes size. */
  do m = 1 to dim(hrs);
    if not missing(hrs{m}) and hrs{m} < 0 then do;
      hrs{m}     = .;
      n_negative = n_negative + 1;
    end;
    else if hrs{m} > cap{m} then do;
      hrs{m}   = cap{m};
      n_capped = n_capped + 1;
    end;
  end;

  /* REMEMBER: Clean bad values before you compute a fill value from the
     same data, or the bad values leak into every filled cell. */
  /* Pass 2: impute. The mean is taken after pass 1, so a -8 or a 900
     cannot pull it. MEAN(OF hrs{*}) skips missing months. */
  emp_mean = mean(of hrs{*});
  if not missing(emp_mean) then do;
    emp_mean = round(emp_mean, 0.5);
    do m = 1 to dim(hrs);
      if missing(hrs{m}) then do;
        hrs{m}    = emp_mean;
        n_imputed = n_imputed + 1;
      end;
    end;
  end;

  /* An employee with no hours at all cannot be imputed; flag for review. */
  all_missing_flag = missing(emp_mean);

  ft_months = 0;
  do m = 1 to dim(hrs);
    ft_months = ft_months + (hrs{m} >= &E05_FT_HOURS.);
  end;

  drop m;
run;

/* ==========================================================================
   3. Show the result and check it
   ========================================================================== */
title 'e05: employees that needed cleaning';
proc print data=work.e05_hours noobs;
  where n_negative or n_capped or n_imputed or all_missing_flag;
  var emp_id n_negative n_capped n_imputed all_missing_flag emp_mean ft_months;
run;
title;

/* No value may be negative or over its cap, and no month may be blank
   unless the whole employee is blank. */
data work.e05_violations;
  set work.e05_hours;
  array hrs{12} hrs1-hrs12;
  array cap{12} _temporary_ (496 448 496 480 496 480 496 496 480 496 480 496);
  bad = 0;
  do m = 1 to dim(hrs);
    if not missing(hrs{m}) and (hrs{m} < 0 or hrs{m} > cap{m}) then bad = 1;
    if missing(hrs{m}) and not all_missing_flag then bad = 1;
  end;
  if bad;
  drop m;
run;
/* REMEMBER: A comma in a macro call ends the argument. A label with a comma
   needs %STR(), or the call fails and the next statements fail with it. */
%EX_ASSERT_ROWS(ds=work.e05_violations, min=0, max=0, label=%str(e05 no negatives, no over-cap, no gaps))

proc sql;
  create table work.e05_counts as
  select sum(n_negative)       as tot_negative,
         sum(n_capped)         as tot_capped,
         sum(n_imputed)        as tot_imputed,
         sum(all_missing_flag) as tot_all_missing
  from work.e05_hours;
quit;

/* 1 negative (E007), 2 capped (E011, E018), 3 imputed (E003 x2 and E007's
   month 2 after it was cleared), 1 employee with no hours (E015). */
data work.e05_expected_counts;
  tot_negative = 1; tot_capped = 2; tot_imputed = 3; tot_all_missing = 1;
run;

proc compare base=work.e05_expected_counts compare=work.e05_counts;
run;
%EX_COMPARE_OK(label=e05 cleaning counts)

/* ==========================================================================
   4. WHAT BREAKS IT
   (a) Loop past the end of the array:

     data work.e05_broken_a;
       set work.e05_hours_raw;
       array hrs{12} hrs1-hrs12;
       do m = 1 to 13;
         if hrs{m} < 0 then hrs{m} = .;
       end;
     run;

   Log: ERROR: Array subscript out of range at line ... column ...
   then a PDV dump (m=13) and the step stops after the first row.
   Fix: do m = 1 to dim(hrs);

   (b) Leave out _TEMPORARY_:

     array cap{12} (496 448 496 480 496 480 496 496 480 496 480 496);

   Log: clean. But the output now has twelve extra columns, cap1-cap12, and
   an initial-value list on a non-temporary array also RETAINs them.
   ========================================================================== */

/* ==========================================================================
   5. CHECK YOURSELF (answers in answers/e05.md)
   Q1. What is a _TEMPORARY_ array, and why use one for the caps instead of
       a normal array or twelve %LET values?
   Q2. Why does the step clean negatives and caps before it takes the mean?
       What would change if the order were swapped?
   Q3. The data owner says "use the department average, not the employee's
       own average, for blank months". How would you change this step?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
