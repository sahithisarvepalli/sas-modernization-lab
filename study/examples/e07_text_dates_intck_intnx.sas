/* EXAMPLE  : e07 - Dates arriving as text in three formats
 * SCENARIO : Practice scenario on synthetic data. A member file sends date
 *            of birth and hire date as text, in ISO (2025-03-15), US
 *            (03/15/2025) and DATE9 (15MAR2025) styles, with some junk.
 *            Derive age, coverage start and first anniversary.
 * TOPIC    : INPUT with ANYDTDTE. and the ?? modifier, DATESTYLE=,
 *            INTCK discrete vs continuous, INTNX with 'b', 'e' and 's'
 * JD SKILL : SAS Base data manipulation
 * SOURCES  : SAS 9.4 Formats and Informats reference (ANYDTDTE.), System
 *            Options reference (DATESTYLE=), Functions reference (INTCK,
 *            INTNX), documentation.sas.com. No paper followed.
 * REVISION : study/revision/01_data_step_pdv.md
 *
 * Purpose: Turn mixed text dates into SAS dates without log noise, reject
 *          the ones that do not parse, and get interval maths right.
 * Inputs:  None. Step 1 makes the input.
 * Outputs: WORK.E07_DATES_RAW, WORK.E07_DATES, WORK.E07_REJECTS,
 *          WORK.E07_EXPECTED.
 * Usage:   %let PROJECT_ROOT = ~/sas-modernization-lab;   (once per session)
 *          %include "&PROJECT_ROOT./study/examples/e07_text_dates_intck_intnx.sas";
 *
 * EXPECTED LOG: no ERROR, no WARNING, no "Invalid argument" NOTE (the ??
 *          modifier suppresses it); ">> demo" lines; PASS lines.
 */

%include "&PROJECT_ROOT./study/examples/_setup.sas";

/* ANYDTDTE. reads 03/04/1995 as March 4 or April 3 depending on DATESTYLE=.
   The default (LOCALE) follows the session locale, so set it explicitly. */
options datestyle=mdy;

%let E07_ASOF = 30JUN2025;   /* as-of date for age and tenure */

/* ==========================================================================
   1. Make the input
   Bad rows on purpose: an impossible date (Feb 30), the word "unknown",
   blank values, and a hire date after the as-of date. M04 was hired on
   29 Feb, which tests the anniversary logic.
   ========================================================================== */
data work.e07_dates_raw;
  infile datalines dsd truncover;
  input member_id :$4. dob_txt :$12. hire_txt :$12.;
datalines;
M01,1985-06-15,2019-03-01
M02,04/22/1990,03/15/2021
M03,07JAN1978,31JAN2024
M04,1999-12-31,29FEB2024
M05,1992-01-13,2022-08-17
M06,1988-02-30,2020-01-10
M07,unknown,2023-11-01
M08,,2018-05-31
M09,03/04/1995,15NOV2025
M10,2001-07-04,
;
run;

%EX_ASSERT_ROWS(ds=work.e07_dates_raw, min=10, max=10, label=e07 raw feed)

/* ==========================================================================
   2. The technique
   2a. Discrete vs continuous on one pair of dates
   ========================================================================== */
data _null_;
  /* Discrete counts month boundaries crossed: Jan 31 -> Feb 1 crosses one. */
  disc = intck('month', '31JAN2025'd, '01FEB2025'd);
  /* Continuous counts whole months elapsed: one day is not a month. */
  cont = intck('month', '31JAN2025'd, '01FEB2025'd, 'c');
  putlog '>> demo 31JAN2025 to 01FEB2025: ' disc= cont=;
run;

/* --------------------------------------------------------------------------
   2b. Parse and derive
   -------------------------------------------------------------------------- */
data work.e07_dates;
  set work.e07_dates_raw;
  asof = "&E07_ASOF."d;

  /* ?? stops INPUT from writing "Invalid argument" NOTEs and setting
     _ERROR_ for text that does not parse. The value is still missing, so
     the reject test below catches it. Only use ?? when you check after. */
  dob     = input(dob_txt,  ?? anydtdte12.);
  hire_dt = input(hire_txt, ?? anydtdte12.);

  dob_bad  = (not missing(dob_txt)  and missing(dob));
  hire_bad = (not missing(hire_txt) and missing(hire_dt));

  if not missing(dob) then do;
    /* Continuous years = completed birthdays. Discrete years only counts
       New Years crossed, so someone born 31 Dec is a year "older". */
    age_c    = intck('year', dob, asof, 'c');
    age_disc = intck('year', dob, asof);
  end;

  if not missing(hire_dt) then do;
    hire_after_asof = (hire_dt > asof);
    tenure_months_c = intck('month', hire_dt, asof, 'c');
    /* Coverage starts the first of the month after hire. */
    cov_start       = intnx('month', hire_dt, 1, 'b');
    hire_month_end  = intnx('month', hire_dt, 0, 'e');
    /* 's' keeps the same day; 29 Feb 2024 + 1 year becomes 28 Feb 2025. */
    anniv_1         = intnx('year', hire_dt, 1, 's');
  end;

  format asof dob hire_dt cov_start hire_month_end anniv_1 yymmdd10.;
run;

data work.e07_rejects;
  set work.e07_dates;
  if dob_bad or hire_bad;
  keep member_id dob_txt hire_txt dob_bad hire_bad;
run;

/* ==========================================================================
   3. Show the result and check it
   ========================================================================== */
title 'e07: parsed dates and derived fields';
proc print data=work.e07_dates noobs;
  var member_id dob_txt dob age_c age_disc hire_txt hire_dt hire_after_asof
      tenure_months_c cov_start hire_month_end anniv_1;
run;

title 'e07: rejected rows';
proc print data=work.e07_rejects noobs;
run;
title;

/* M06 (30 Feb) and M07 ("unknown") are rejects. M08 and M10 are blank:
   missing, but not rejects. */
%EX_ASSERT_ROWS(ds=work.e07_rejects, min=2, max=2, label=e07 unparseable dates)

/* Hand-worked values for three members that test the edge cases. */
data work.e07_expected;
  infile datalines dsd truncover;
  input member_id :$4. dob :date9. age_c age_disc cov_start :date9.
        anniv_1 :date9. hire_after_asof;
  format dob cov_start anniv_1 yymmdd10.;
datalines;
M03,07JAN1978,47,47,01FEB2024,31JAN2025,0
M04,31DEC1999,25,26,01MAR2024,28FEB2025,0
M09,04MAR1995,30,30,01DEC2025,15NOV2026,1
;
run;

proc compare base=work.e07_expected
             compare=work.e07_dates(where=(member_id in ('M03' 'M04' 'M09'))
                                    keep=member_id dob age_c age_disc cov_start
                                         anniv_1 hire_after_asof);
  id member_id;
run;
%EX_COMPARE_OK(label=e07 edge cases vs hand-worked values)

/* ==========================================================================
   4. WHAT BREAKS IT
   Read every value with one fixed informat and no ??:

     data work.e07_broken;
       set work.e07_dates_raw;
       hire_dt = input(hire_txt, date9.);
       format hire_dt yymmdd10.;
     run;

   Log: NOTE: Invalid argument to function INPUT at line ... column ...
   once per non-blank row that is not in DATE9 style, each with a PDV dump
   and _ERROR_=1. Only M03, M04 and M09 get a hire date. Blank hire_txt
   (M10) gives missing without a NOTE.
   ========================================================================== */

/* ==========================================================================
   5. INTERVIEW (answers in answers/e07.md)
   Q1. INTCK('MONTH', '31JAN2025'd, '01FEB2025'd) is 1, but with 'C' it is
       0. Which do you use for "months of service" and which for "number of
       monthly files between two dates"?
   Q2. What does the ?? modifier do, and why is it only safe with a check
       after it?
   Q3. The feed sends 13/01/1992. With DATESTYLE=MDY, what do you expect
       ANYDTDTE. to return, and what would you do about ambiguous values
       like 03/04/1995 in a real feed?
   ========================================================================== */

/* ==========================================================================
   6. MY REAL-WORK LINK (fill in yourself, one line):
   ________________________________________________________________________
   ========================================================================== */
