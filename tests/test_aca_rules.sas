/*
Purpose: Check the ACA rules in src/macros/aca_rules.sas on ten employees whose
         codes for every month of 2024 were worked out by hand, plus seven
         (C1 to C7) for a month that fails the 95% offer test.
Inputs:  src/macros/aca_rules.sas, found through the PROJECT_ROOT environment
         variable. Makes its own WORK tables.
Outputs: One "NOTE: [test_aca_rules] PASS ..." line per case, or an ERROR line
         with FAIL.
Usage:   make sas-run PROGRAMS=tests/test_aca_rules.sas, on your computer.
         By hand: see tests/test_validate_ds.sas; the steps are the same.
         Add one to the count below with each new case, so a case that is
         dropped or never runs fails the CI log check.
EXPECT-LOG: 26 NOTE [test_aca_rules] PASS
*/
%include "%sysget(PROJECT_ROOT)/src/macros/aca_rules.sas";

/* A4 works 129 hours in February: one short of full-time, and over the 120-hour limit. */
data work.ta_payroll;
  infile datalines dsd truncover;
  length EMPLOYEE_ID $ 20 EMP_STATUS $ 20;
  input EMPLOYEE_ID HIRE_DATE_SAS :date9. EMP_STATUS HOURLY_RATE
        HOURS_JAN HOURS_FEB HOURS_MAR HOURS_APR HOURS_MAY HOURS_JUN
        HOURS_JUL HOURS_AUG HOURS_SEP HOURS_OCT HOURS_NOV HOURS_DEC;
  format HIRE_DATE_SAS date9.;
datalines;
A1,01MAR2020,ACTIVE,40,160,160,160,160,160,160,160,160,160,160,160,160
A2,01MAR2020,ACTIVE,40,160,160,160,160,160,160,160,160,160,160,160,160
A3,01MAR2020,ACTIVE,40,160,160,160,160,160,160,160,160,160,160,160,160
A4,01MAR2020,ACTIVE,25,90,129,90,90,90,90,90,90,90,90,90,90
A5,01MAR2020,TERMINATED,40,160,160,160,160,160,160,160,160,0,0,0,0
A6,10JUL2024,ACTIVE,40,0,0,0,0,0,0,100,160,160,160,160,160
A7,01MAR2020,ACTIVE,40,160,160,160,160,160,160,160,160,160,160,160,160
A8,01MAR2020,ACTIVE,40,160,160,160,160,160,160,160,160,160,160,160,160
A9,01MAR2020,ACTIVE,20,160,160,160,160,160,160,160,160,160,160,160,160
B1,01MAR2020,ACTIVE,40,160,160,160,160,160,160,160,160,160,160,160,160
;
run;

/* A3 has no offer. */
data work.ta_offers;
  infile datalines dsd truncover;
  length EMPLOYEE_ID OFFERED_TIER $ 20 MIN_VALUE_FLAG $ 1;
  input EMPLOYEE_ID OFFER_START_SAS :date9. OFFER_END_SAS :date9. OFFERED_TIER MIN_VALUE_FLAG
        EMPLOYEE_COST_MO;
  format OFFER_START_SAS OFFER_END_SAS date9.;
datalines;
A1,01JAN2021,,EMPLOYEE+FAMILY,Y,95
A2,01JAN2021,,EMPLOYEE+FAMILY,Y,150
A4,01JAN2021,,EMPLOYEE,Y,95
A5,01JAN2021,31AUG2024,EMPLOYEE+FAMILY,Y,150
A6,01OCT2024,,EMPLOYEE+SPOUSE,Y,150
A7,01JAN2021,31JAN2025,EMPLOYEE+FAMILY,Y,150
A8,01JAN2021,,EMPLOYEE+FAMILY,N,50
A9,01JAN2021,,EMPLOYEE+FAMILY,Y,500
B1,01JAN2021,,EMPLOYEE+DEPENDENTS,Y,150
;
run;

data work.ta_enrollments;
  infile datalines dsd truncover;
  length EMPLOYEE_ID PLAN_CODE COVERAGE_TIER $ 20;
  input EMPLOYEE_ID ENROLLMENT_DT_SAS :date9. TERMINATION_DT_SAS :date9. PLAN_CODE COVERAGE_TIER;
  format ENROLLMENT_DT_SAS TERMINATION_DT_SAS date9.;
datalines;
A1,01JAN2021,,P1,EMPLOYEE
A4,01JAN2021,,P1,EMPLOYEE
A5,01JAN2021,30SEP2024,P1,EMPLOYEE+FAMILY
A7,01JAN2021,31JAN2025,P1,EMPLOYEE+FAMILY
B1,15MAR2024,,P1,EMPLOYEE
;
run;

/* The answers, worked out by hand. -- is a blank line 16.
   Rate of pay limit: 8.39% x rate x 130 = 436.28 at 40 an hour, 218.14 at 20. */
data work.ta_expected (keep=EMPLOYEE_ID MONTH_NUM LINE_14 LINE_16);
  infile datalines dsd truncover;
  length EMPLOYEE_ID $ 20 LINE_14 LINE_16 $ 2;
  input EMPLOYEE_ID FROM_MONTH TO_MONTH LINE_14 LINE_16;
  if LINE_16 = '--' then LINE_16 = ' ';
  do MONTH_NUM = FROM_MONTH to TO_MONTH;
    output;
  end;
datalines;
A1,1,12,1A,2C
A2,1,12,1E,2H
A3,1,12,1H,--
A4,1,12,1B,2C
A5,1,8,1E,2C
A5,9,12,1H,2A
A6,1,6,1H,2A
A6,7,9,1H,2D
A6,10,12,1D,2H
A7,1,12,1E,2C
A8,1,12,1F,--
A9,1,12,1E,--
B1,1,3,1C,2H
B1,4,12,1C,2C
;
run;

%aca_monthly(payroll=work.ta_payroll, offers=work.ta_offers, enrollments=work.ta_enrollments,
             out=work.ta_monthly, year=2024, ft_hours=130, fpl_max=101.94, pay_pct=0.0839)
%aca_yearly(monthly=work.ta_monthly, out=work.ta_yearly)
%aca_fte(monthly=work.ta_monthly, out=work.ta_fte)

/* PASS when no row meets where=. */
%macro expect_none(case=, from=, where=);
  %local bad;
  proc sql noprint;
    select count(*) into :bad trimmed from &from. where &where.;
  quit;
  %if &bad. = 0 %then %put NOTE: [test_aca_rules] PASS &case.;
  %else %put %str(E)RROR: [test_aca_rules] FAIL &case.: &bad. row(s) differ.;
%mend expect_none;

%macro expect_codes(id=, case=);
  %expect_none(case=&id. &case.,
    from=work.ta_expected e left join work.ta_monthly m
         on e.EMPLOYEE_ID = m.EMPLOYEE_ID and e.MONTH_NUM = m.MONTH_NUM,
    where=e.EMPLOYEE_ID = "&id." and (e.LINE_14 ne m.LINE_14_OFFER_CODE
          or e.LINE_16 ne m.LINE_16_SAFE_HBR
          or m.EXPOSED_FLAG ne ifc(missing(e.LINE_16), 'Y', 'N')))
%mend expect_codes;

%expect_codes(id=A1, case=chose employee-only but was offered family at low cost)
%expect_codes(id=A2, case=declined an affordable offer)
%expect_codes(id=A3, case=full-time without an offer)
%expect_codes(id=A4, case=part-time and enrolled)
%expect_codes(id=A5, case=left in August with coverage until September)
%expect_codes(id=A6, case=hired in July with a waiting period)
%expect_codes(id=A7, case=coverage that ended after the reporting year)
%expect_codes(id=A8, case=offer below minimum value)
%expect_codes(id=A9, case=offer that costs too much)
%expect_codes(id=B1, case=enrolled in the middle of March)

/* Line 15: the monthly cost with 1B to 1E, blank with any other code. */
%expect_none(case=line 15 only with codes 1B to 1E, from=work.ta_monthly,
  where=(LINE_14_OFFER_CODE in ('1B', '1C', '1D', '1E') and LINE_15_CONTRIB ne EMPLOYEE_COST_MO)
        or (LINE_14_OFFER_CODE not in ('1B', '1C', '1D', '1E') and not missing(LINE_15_CONTRIB)))
%expect_none(case=line 15 of a 1E month is the cost of 150, from=work.ta_monthly,
  where=EMPLOYEE_ID = 'A2' and LINE_15_CONTRIB ne 150)

%expect_none(case=one row per employee and month, from=(select count(*) as n from work.ta_monthly),
  where=n ne 120)

/* Full-time in any month counts: 8 months, then 5. */
%expect_none(case=yearly status of someone who left, from=work.ta_yearly,
  where=EMPLOYEE_ID = 'A5' and not (MONTHS_FULLTIME = 8 and ACA_FULLTIME_EMPLOYEE = 'Y'
        and LINE_14_OFFER_CODE = 'VARIES' and LINE_16_SAFE_HBR = 'VARIES'))
%expect_none(case=yearly status of a new employee, from=work.ta_yearly,
  where=EMPLOYEE_ID = 'A6' and not (MONTHS_FULLTIME = 5 and ACA_FULLTIME_EMPLOYEE = 'Y'))
%expect_none(case=a part-time employee gets no form, from=work.ta_yearly,
  where=EMPLOYEE_ID = 'A4' and ACA_FULLTIME_EMPLOYEE ne 'N')
%expect_none(case=a blank line 16 all year stays blank, from=work.ta_yearly,
  where=EMPLOYEE_ID = 'A3' and not (missing(LINE_16_SAFE_HBR) and MONTHS_EXPOSED = 12))

/* January: 8 full-time + 90/120. February: 8 + 1, because 129 hours count as 120. */
%expect_none(case=FTE in January, from=work.ta_fte,
  where=MONTH_NUM = 1 and round(TOTAL_FTE_UNITS, 0.01) ne 8.75)
%expect_none(case=FTE in February, from=work.ta_fte,
  where=MONTH_NUM = 2 and round(TOTAL_FTE_UNITS, 0.01) ne 9)

/* Every month above passes the offer test: at most two full-time employees
   go without an offer that covers dependents (A3, and A6 with 1D). */
%expect_none(case=the ten employees pass the offer test every month, from=work.ta_monthly,
  where=not MET_95_OFFER)

/* Seven full-time employees, and only C7 is offered coverage for dependents:
   six go without, more than 5, so the offer test fails. C7's offer is
   affordable (1A), but line 16 must stay blank. */
data work.tb_payroll;
  length EMPLOYEE_ID $ 20 EMP_STATUS $ 20;
  array hrs{12} HOURS_JAN HOURS_FEB HOURS_MAR HOURS_APR HOURS_MAY HOURS_JUN
                HOURS_JUL HOURS_AUG HOURS_SEP HOURS_OCT HOURS_NOV HOURS_DEC;
  HIRE_DATE_SAS = '01MAR2020'd;
  EMP_STATUS    = 'ACTIVE';
  HOURLY_RATE   = 40;
  do _n = 1 to 7;
    EMPLOYEE_ID = cats('C', _n);
    do _m = 1 to 12;
      hrs{_m} = 160;
    end;
    output;
  end;
  format HIRE_DATE_SAS date9.;
  drop _n _m;
run;

data work.tb_offers;
  length EMPLOYEE_ID OFFERED_TIER $ 20 MIN_VALUE_FLAG $ 1;
  EMPLOYEE_ID      = 'C7';
  OFFER_START_SAS  = '01JAN2021'd;
  OFFER_END_SAS    = .;
  OFFERED_TIER     = 'EMPLOYEE+FAMILY';
  MIN_VALUE_FLAG   = 'Y';
  EMPLOYEE_COST_MO = 50;
  format OFFER_START_SAS OFFER_END_SAS date9.;
run;

/* No enrollments: the table exists with its columns and no rows. */
data work.tb_enrollments;
  length EMPLOYEE_ID PLAN_CODE COVERAGE_TIER $ 20;
  format ENROLLMENT_DT_SAS TERMINATION_DT_SAS date9.;
  call missing(EMPLOYEE_ID, PLAN_CODE, COVERAGE_TIER, ENROLLMENT_DT_SAS, TERMINATION_DT_SAS);
  stop;
run;

%aca_monthly(payroll=work.tb_payroll, offers=work.tb_offers, enrollments=work.tb_enrollments,
             out=work.tb_monthly, year=2024, ft_hours=130, fpl_max=101.94, pay_pct=0.0839)

%expect_none(case=six of seven without an offer fails the offer test, from=work.tb_monthly,
  where=MET_95_OFFER)
%expect_none(case=no affordability code in a month that fails the offer test, from=work.tb_monthly,
  where=EMPLOYEE_ID = 'C7' and not (LINE_14_OFFER_CODE = '1A' and missing(LINE_16_SAFE_HBR)))
%expect_none(case=no offer and no safe harbor, from=work.tb_monthly,
  where=EMPLOYEE_ID ne 'C7' and not (LINE_14_OFFER_CODE = '1H' and missing(LINE_16_SAFE_HBR)))

/* The average decides: half the months at 49 and half at 51 is large. 49.99 is
   not, and neither is 49.995, which rounding to cents first would make 50. */
data work.ta_large work.ta_small work.ta_edge;
  do MONTH_NUM = 1 to 12;
    TOTAL_FTE_UNITS = 49 + 2 * (MONTH_NUM > 6);
    output work.ta_large;
    TOTAL_FTE_UNITS = 49.99;
    output work.ta_small;
    TOTAL_FTE_UNITS = 49.995;
    output work.ta_edge;
  end;
run;
%aca_ale(fte=work.ta_large, out=work.ta_large_ale, year=2024)
%aca_ale(fte=work.ta_small, out=work.ta_small_ale, year=2024)
%aca_ale(fte=work.ta_edge, out=work.ta_edge_ale, year=2024)
%expect_none(case=average of 50 is a large employer, from=work.ta_large_ale, where=IS_ALE ne 'Y')
%expect_none(case=average of 49.99 is not, from=work.ta_small_ale, where=IS_ALE ne 'N')
%expect_none(case=average of 49.995 is not, from=work.ta_edge_ale, where=IS_ALE ne 'N')
