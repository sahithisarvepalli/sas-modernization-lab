/*
Purpose: The ACA rules of the pipeline, month by month. They are macros, so that
         tests/test_aca_rules.sas can run them on a few employees whose codes were
         worked out by hand.
           %aca_monthly  one row per employee and month, with Form 1095-C codes
           %aca_yearly   one row per employee, summed from the months
           %aca_fte      one row per month, with full-time equivalents (FTE)
           %aca_ale      one row: is the employer large enough for the penalty rules
Inputs:  payroll=      EMPLOYEE_ID HIRE_DATE_SAS EMP_STATUS HOURLY_RATE HOURS_JAN to HOURS_DEC
         offers=       EMPLOYEE_ID OFFER_START_SAS OFFER_END_SAS OFFERED_TIER
                       MIN_VALUE_FLAG EMPLOYEE_COST_MO; periods do not overlap
         enrollments=  EMPLOYEE_ID ENROLLMENT_DT_SAS TERMINATION_DT_SAS PLAN_CODE
                       COVERAGE_TIER; periods do not overlap
         year=         the reporting year; no rule reads today's date
         ft_hours=     hours that make a month full-time
         fpl_max=      highest monthly cost under the federal poverty line safe harbor
         pay_pct=      highest share of pay under the rate of pay safe harbor
Outputs: The dataset named in out=.
Usage:   %aca_monthly(payroll=SILVER.hr_payroll_clean, offers=SILVER.plan_offers_clean,
                      enrollments=SILVER.plan_enrollments_clean, out=GOLD.aca_1095c_monthly,
                      year=2024, ft_hours=130, fpl_max=101.94, pay_pct=0.0839)

Line 14, what was offered for the whole month:
  1A  qualifying offer: 1E, to a full-time employee, at or below fpl_max=
  1B  employee only              1C  employee and dependents
  1D  employee and spouse        1E  employee, spouse and dependents
  1F  coverage below minimum value
  1H  no offer, or not employed
Line 16, why no penalty applies. The first that fits:
  2A  not employed               2C  enrolled
  2D  waiting period of a new employee    2B  not full-time
  2G  affordable, federal poverty line    2H  affordable, rate of pay
      2G and 2H only in a month that passes the offer test: coverage for the
      employee and dependents offered to all full-time employees but 5% (or
      but 5, if more). MET_95_OFFER holds the result.
  blank  none of these: the employer is exposed to a penalty for that month
Line 15, the employee's monthly share of the cheapest employee-only plan with
minimum value (EMPLOYEE_COST_MO), only for 1B to 1E; blank for every other code.

Simplified: a terminated employee counts as employed up to the last month with
hours, because payroll has no termination date. Plans are taken as fully insured,
so 1G is not used. Offers that depend on a condition (1J, 1K) are not covered.
*/
%macro aca_monthly(payroll=, offers=, enrollments=, out=, year=, ft_hours=, fpl_max=, pay_pct=);
  data work._aca_hours (keep=EMPLOYEE_ID HIRE_DATE_SAS HOURLY_RATE MONTH_NUM MONTH_LABEL
                             MONTH_START MONTH_END HOURS_WORKED EMPLOYED FULL_TIME);
    set &payroll.;
    array hrs{12} HOURS_JAN HOURS_FEB HOURS_MAR HOURS_APR HOURS_MAY HOURS_JUN
                  HOURS_JUL HOURS_AUG HOURS_SEP HOURS_OCT HOURS_NOV HOURS_DEC;
    length MONTH_LABEL $ 3;
    format MONTH_START MONTH_END date9.;
    LAST_WORKED = 0;
    do MONTH_NUM = 1 to 12;
      if hrs{MONTH_NUM} > 0 then LAST_WORKED = MONTH_NUM;
    end;
    /* One row in, twelve rows out: OUTPUT inside the loop. */
    do MONTH_NUM = 1 to 12;
      MONTH_START  = mdy(MONTH_NUM, 1, &year.);
      MONTH_END    = intnx('month', MONTH_START, 0, 'end');
      MONTH_LABEL  = upcase(put(MONTH_START, monname3.));
      HOURS_WORKED = hrs{MONTH_NUM};
      EMPLOYED     = HIRE_DATE_SAS <= MONTH_END
                     and (EMP_STATUS ne 'TERMINATED' or MONTH_NUM <= LAST_WORKED);
      FULL_TIME    = EMPLOYED and HOURS_WORKED >= &ft_hours.;
      output;
    end;
  run;

  /* REMEMBER: compare coverage with the month it is reported for, never with
     TODAY(). Otherwise the same input gives another answer next year. An offer or
     enrollment counts for a month only if it covers every day of it. */
  proc sql;
    create table work._aca_joined as
    select h.*,
           (o.EMPLOYEE_ID is not null) as OFFERED,
           o.OFFERED_TIER, o.MIN_VALUE_FLAG, o.EMPLOYEE_COST_MO,
           f.FIRST_OFFER_DT format=date9.,
           (e.EMPLOYEE_ID is not null) as ENROLLED,
           e.PLAN_CODE, e.COVERAGE_TIER
    from work._aca_hours h
    left join &offers. o
      on  h.EMPLOYEE_ID = o.EMPLOYEE_ID
      and o.OFFER_START_SAS <= h.MONTH_START
      and coalesce(o.OFFER_END_SAS, '31DEC9999'd) >= h.MONTH_END
    left join (select EMPLOYEE_ID, min(OFFER_START_SAS) as FIRST_OFFER_DT
               from &offers. group by EMPLOYEE_ID) f
      on  h.EMPLOYEE_ID = f.EMPLOYEE_ID
    left join &enrollments. e
      on  h.EMPLOYEE_ID = e.EMPLOYEE_ID
      and e.ENROLLMENT_DT_SAS <= h.MONTH_START
      and coalesce(e.TERMINATION_DT_SAS, '31DEC9999'd) >= h.MONTH_END
    order by h.EMPLOYEE_ID, h.MONTH_NUM;

    /* The offer test is for the whole employer, month by month. An offer counts
       only if it covers dependents (1C, 1E or 1A), with or without minimum value. */
    create table work._aca_offer_test as
    select MONTH_NUM,
           sum(FULL_TIME) as FT_EMPLOYEES,
           sum(case when FULL_TIME and OFFERED
                     and OFFERED_TIER in ('EMPLOYEE+DEPENDENTS', 'EMPLOYEE+FAMILY')
                    then 1 else 0 end) as FT_OFFERED_DEPENDENTS
    from work._aca_joined
    group by MONTH_NUM;

    create table work._aca_tested as
    select j.*,
           (t.FT_EMPLOYEES - t.FT_OFFERED_DEPENDENTS <= max(5, 0.05 * t.FT_EMPLOYEES))
             as MET_95_OFFER
    from work._aca_joined as j
         inner join work._aca_offer_test as t
         on j.MONTH_NUM = t.MONTH_NUM
    order by j.EMPLOYEE_ID, j.MONTH_NUM;
  quit;

  data &out. (drop=WAITING FPL_OK PAY_OK);
    set work._aca_tested;
    length LINE_14_OFFER_CODE LINE_16_SAFE_HBR $ 2 EXPOSED_FLAG $ 1;

    /* An offer must start by the first day of the fourth full calendar month.
       Hired 10 July: August is the first full month, so 1 November. Counting from
       the day before hiring makes a start on the 1st a full month. */
    WAITING = MONTH_START < FIRST_OFFER_DT
              and FIRST_OFFER_DT <= intnx('month', HIRE_DATE_SAS - 1, 4, 'beginning');
    FPL_OK  = OFFERED and MIN_VALUE_FLAG = 'Y' and 0 <= EMPLOYEE_COST_MO <= &fpl_max.;
    /* 130 hours is part of the rate of pay rule, whatever the employee worked. */
    PAY_OK  = OFFERED and MIN_VALUE_FLAG = 'Y'
              and 0 <= EMPLOYEE_COST_MO <= round(&pay_pct. * HOURLY_RATE * 130, 0.01);

    /* REMEMBER: SELECT takes the first WHEN that is true, so the narrow case (1A)
       comes before the wide one (1E). */
    select;
      when (not EMPLOYED or not OFFERED)          LINE_14_OFFER_CODE = '1H';
      when (MIN_VALUE_FLAG ne 'Y')                LINE_14_OFFER_CODE = '1F';
      when (OFFERED_TIER = 'EMPLOYEE+FAMILY' and FULL_TIME and FPL_OK)
                                                  LINE_14_OFFER_CODE = '1A';
      when (OFFERED_TIER = 'EMPLOYEE+FAMILY')     LINE_14_OFFER_CODE = '1E';
      when (OFFERED_TIER = 'EMPLOYEE+SPOUSE')     LINE_14_OFFER_CODE = '1D';
      when (OFFERED_TIER = 'EMPLOYEE+DEPENDENTS') LINE_14_OFFER_CODE = '1C';
      when (OFFERED_TIER = 'EMPLOYEE')            LINE_14_OFFER_CODE = '1B';
      otherwise                                   LINE_14_OFFER_CODE = ' ';
    end;

    select;
      when (not EMPLOYED)  LINE_16_SAFE_HBR = '2A';
      when (ENROLLED)      LINE_16_SAFE_HBR = '2C';
      when (WAITING)       LINE_16_SAFE_HBR = '2D';
      when (not FULL_TIME) LINE_16_SAFE_HBR = '2B';
      /* The IRS instructions allow no affordability code in a month that fails
         the offer test. */
      when (FPL_OK and MET_95_OFFER) LINE_16_SAFE_HBR = '2G';
      when (PAY_OK and MET_95_OFFER) LINE_16_SAFE_HBR = '2H';
      otherwise            LINE_16_SAFE_HBR = ' ';
    end;

    EXPOSED_FLAG = ifc(missing(LINE_16_SAFE_HBR), 'Y', 'N');

    /* The form asks for line 15 with 1B to 1E only; 1A needs none. */
    if LINE_14_OFFER_CODE in ('1B', '1C', '1D', '1E') then LINE_15_CONTRIB = EMPLOYEE_COST_MO;
    else LINE_15_CONTRIB = .;
    format LINE_15_CONTRIB 8.2;
  run;
%mend aca_monthly;

/* A code that is the same all year is the form's "All 12 Months" box. */
%macro aca_yearly(monthly=, out=);
  proc sql;
    create table &out. as
    select EMPLOYEE_ID,
           sum(EMPLOYED)  as MONTHS_EMPLOYED,
           sum(FULL_TIME) as MONTHS_FULLTIME,
           /* The form is due for anyone full-time in any month of the year. */
           case when sum(FULL_TIME) > 0 then 'Y' else 'N' end
             as ACA_FULLTIME_EMPLOYEE length=1,
           case when count(distinct LINE_14_OFFER_CODE) > 1 then 'VARIES'
                else max(LINE_14_OFFER_CODE) end
             as LINE_14_OFFER_CODE length=6,
           /* COUNT and MAX skip blanks, so give a blank a value to count it. */
           case when count(distinct coalescec(LINE_16_SAFE_HBR, '--')) > 1 then 'VARIES'
                else max(LINE_16_SAFE_HBR) end
             as LINE_16_SAFE_HBR length=6,
           sum(EXPOSED_FLAG = 'Y') as MONTHS_EXPOSED
    from &monthly.
    group by EMPLOYEE_ID
    order by EMPLOYEE_ID;
  quit;
%mend aca_yearly;

/* Part-time hours count up to 120 per person, then divide by 120. Without the
   limit, 129 hours would make one part-time person 1.08 FTE. */
%macro aca_fte(monthly=, out=);
  proc sql;
    create table &out. as
    select MONTH_NUM, MONTH_LABEL,
           sum(EMPLOYED)  as EMPLOYEE_COUNT,
           sum(FULL_TIME) as FULLTIME_HEADCOUNT,
           sum(case when FULL_TIME then 1
                    when EMPLOYED  then min(HOURS_WORKED, 120) / 120
                    else 0 end) as TOTAL_FTE_UNITS format=8.2
    from &monthly.
    group by MONTH_NUM, MONTH_LABEL
    order by MONTH_NUM;
  quit;
%mend aca_fte;

/* The average of the 12 months decides, not any single month, and a fraction is
   dropped: 49.995 is not 50. The 1E-9 only absorbs floating-point error, so an
   average that is 50 on paper is not read as 49.99999999. The law looks at the year before the reporting year; the files hold one
   year only, so this uses the reporting year. */
%macro aca_ale(fte=, out=, year=);
  proc sql;
    create table &out. as
    select &year. as REPORTING_YEAR,
           mean(TOTAL_FTE_UNITS) as AVG_FTE_UNITS format=8.2,
           case when floor(mean(TOTAL_FTE_UNITS) + 1e-9) >= 50 then 'Y' else 'N' end
             as IS_ALE length=1
    from &fte.;
  quit;
%mend aca_ale;
