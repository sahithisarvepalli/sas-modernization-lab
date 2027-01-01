/******************************************************************************
 * PROGRAM  : apply_aca_rules_to_gold.sas
 * PURPOSE  : Gold Layer — Apply the ACA Employer Mandate rules: full-time
 *            status, Form 1095-C codes per month, employer size and penalty
 *            exposure; and the wellness incentive tiers.
 *
 * The ACA rules themselves are in src/macros/aca_rules.sas, tested by
 * tests/test_aca_rules.sas. docs/ACA_RULES.md explains them.
 *
 * KEY SAS TECHNIQUES DEMONSTRATED:
 *   • INTCK()  — count complete years between two SAS dates
 *   • INTNX()  — shift a date by N intervals (next anniversary date)
 *   • MERGE with BY  — add yearly results to the employee record
 *   • PROC FORMAT  — code descriptions in one place
 *   • SELECT/WHEN  — SAS data step branching (equivalent to switch)
 *
 * FEDERAL REFERENCES:
 *   • IRC §4980H — Employer Shared Responsibility (Play-or-Pay)
 *   • IRS Instructions for Forms 1094-C and 1095-C
 *     https://www.irs.gov/instructions/i109495c
 *
 * INPUTS  : SILVER.hr_payroll_clean, SILVER.plan_enrollments_clean,
 *            SILVER.plan_offers_clean, SILVER.wellness_activity_clean
 * OUTPUTS : GOLD.aca_1095c_monthly, GOLD.org_monthly_fte, GOLD.ale_determination,
 *            GOLD.emp_aca_status, GOLD.aca_1095c_determination,
 *            GOLD.wellness_incentive_summary
 * LAYER   : Gold (domain business logic)
 * DEPENDS : clean_bronze_to_silver.sas must have run first.
 ******************************************************************************/

/* PROJECT_ROOT is set by the launcher; pipeline_config.sas stops with an ERROR if it is not. */
%include "%sysget(PROJECT_ROOT)/src/pipeline/pipeline_config.sas";

%AUDIT_LOG(step=GOLD_STAGE_START, status=START,
           msg=%str(Gold ACA business logic pipeline started));

/* ============================================================
   3.1  FORM 1095-C CODES PER EMPLOYEE AND MONTH
   ============================================================ */
%aca_monthly(payroll=SILVER.hr_payroll_clean, offers=SILVER.plan_offers_clean,
             enrollments=SILVER.plan_enrollments_clean, out=GOLD.aca_1095c_monthly,
             year=&G_ACA_REPORTING_YR., ft_hours=&G_FTE_THRESHOLD_HRS.,
             fpl_max=&G_FPL_COST_MAX., pay_pct=&G_AFFORDABLE_PCT.)

%validate_key(ds=GOLD.aca_1095c_monthly, key=EMPLOYEE_ID MONTH_NUM, label=ACA 1095-C Monthly Gold)
/* Control total: every employee gets exactly 12 months, none lost in the joins. */
proc sql noprint;
  select 12 * count(*) format=20. into :_emp_months trimmed from SILVER.hr_payroll_clean;
quit;
%validate_ds(ds=GOLD.aca_1095c_monthly, min=&_emp_months., max=&_emp_months.,
  label=ACA 1095-C Monthly Gold: 12 months per employee)
/* The feeds contradict each other in these cases, so no code would be right. */
%validate_none(ds=GOLD.aca_1095c_monthly, label=Months with hours before the hire date,
  where=not EMPLOYED and HOURS_WORKED > 0)
%validate_none(ds=GOLD.aca_1095c_monthly, label=Months enrolled without an offer,
  where=EMPLOYED and ENROLLED and not OFFERED)
%validate_none(ds=GOLD.aca_1095c_monthly, label=Months without a line 14 code,
  where=missing(LINE_14_OFFER_CODE))
%validate_none(ds=GOLD.aca_1095c_monthly, label=Months coded 1B to 1E without a line 15 amount,
  where=LINE_14_OFFER_CODE in ('1B', '1C', '1D', '1E') and missing(LINE_15_CONTRIB))

/* ============================================================
   3.2  EMPLOYER SIZE: FTE PER MONTH, THEN THE YEARLY AVERAGE
   ============================================================ */
%aca_fte(monthly=GOLD.aca_1095c_monthly, out=GOLD.org_monthly_fte)
%aca_ale(fte=GOLD.org_monthly_fte, out=GOLD.ale_determination, year=&G_ACA_REPORTING_YR.)

proc sql noprint;
  select put(AVG_FTE_UNITS, 8.2), IS_ALE into :_avg_fte trimmed, :_is_ale trimmed
    from GOLD.ale_determination;
quit;

/* ============================================================
   3.3  EMPLOYEE-LEVEL ACA STATUS FOR THE YEAR
   ============================================================ */
%aca_yearly(monthly=GOLD.aca_1095c_monthly, out=work.aca_yearly)

data GOLD.emp_aca_status;
  merge SILVER.hr_payroll_clean work.aca_yearly;
  by EMPLOYEE_ID;

  AVG_MONTHLY_HOURS = TOTAL_ANNUAL_HOURS / 12;

  /* First service anniversary after the reporting year. INTCK with 'C' counts
     complete years; INTNX with 'same' keeps the day and month. */
  YEAR_END_DT      = mdy(12, 31, &G_ACA_REPORTING_YR.);
  NEXT_ANNIVERSARY = intnx('year', HIRE_DATE_SAS,
                           intck('year', HIRE_DATE_SAS, YEAR_END_DT, 'C') + 1, 'same');
  format AVG_MONTHLY_HOURS 8.1 NEXT_ANNIVERSARY date9.;
  drop YEAR_END_DT;
run;

%ASSERT_ROWCOUNT(ds=GOLD.emp_aca_status, min=1, label=Employee ACA Status Gold);

/* ============================================================
   3.4  FORM 1095-C SUMMARY, ONE ROW PER EMPLOYEE
        VARIES means the code changes during the year; the months are in
        GOLD.aca_1095c_monthly.
   ============================================================ */
proc format;
  value $line14d
    '1A' = 'Qualifying offer: family coverage at or below the poverty line limit'
    '1B' = 'Offer to employee only'
    '1C' = 'Offer to employee and dependents'
    '1D' = 'Offer to employee and spouse'
    '1E' = 'Offer to employee, spouse and dependents'
    '1F' = 'Offer below minimum value'
    '1H' = 'No offer of coverage'
    'VARIES' = 'Changes during the year';
  value $line16d
    '2A' = 'Not employed'
    '2B' = 'Not full-time'
    '2C' = 'Enrolled in the coverage offered'
    '2D' = 'Waiting period of a new employee'
    '2G' = 'Affordable: federal poverty line'
    '2H' = 'Affordable: rate of pay'
    ' '  = 'No safe harbor'
    'VARIES' = 'Changes during the year';
run;

proc sql;
  /* The plan of the last month enrolled in the reporting year. */
  create table work.last_plan as
  select m.EMPLOYEE_ID, m.PLAN_CODE, m.COVERAGE_TIER
  from GOLD.aca_1095c_monthly m
  inner join (select EMPLOYEE_ID, max(MONTH_NUM) as LAST_MONTH
              from GOLD.aca_1095c_monthly where ENROLLED group by EMPLOYEE_ID) x
    on m.EMPLOYEE_ID = x.EMPLOYEE_ID and m.MONTH_NUM = x.LAST_MONTH;

  create table GOLD.aca_1095c_determination as
  select e.EMPLOYEE_ID, e.LAST_NAME, e.FIRST_NAME, e.JOB_CLASS, e.EMP_STATUS, e.STATE_CD,
         e.DEPT_CODE, e.DEPT_NAME, e.HIRE_DATE_SAS, e.NEXT_ANNIVERSARY,
         e.MONTHS_EMPLOYED, e.MONTHS_FULLTIME, e.AVG_MONTHLY_HOURS, e.ACA_FULLTIME_EMPLOYEE,
         p.PLAN_CODE, p.COVERAGE_TIER,
         e.LINE_14_OFFER_CODE, put(e.LINE_14_OFFER_CODE, $line14d.) as LINE_14_DESC length=80,
         e.LINE_16_SAFE_HBR,   put(e.LINE_16_SAFE_HBR,   $line16d.) as LINE_16_DESC length=60,
         e.MONTHS_EXPOSED,
         /* Only a large employer (ALE) files Form 1095-C. */
         case when "&_is_ale." = 'Y' and e.ACA_FULLTIME_EMPLOYEE = 'Y' then 'Y' else 'N' end
           as FORM_1095C_DUE length=1,
         /* Only a large employer can owe a penalty (IRC 4980H). */
         case when "&_is_ale." = 'Y' and e.MONTHS_EXPOSED > 0 then 'Y' else 'N' end
           as PENALTY_RISK_FLAG length=1
  from GOLD.emp_aca_status e
  left join work.last_plan p on e.EMPLOYEE_ID = p.EMPLOYEE_ID
  order by e.EMPLOYEE_ID;
quit;

%ASSERT_ROWCOUNT(ds=GOLD.aca_1095c_determination, min=1, label=ACA 1095-C Gold);
%validate_key(ds=GOLD.aca_1095c_determination, key=EMPLOYEE_ID, label=ACA 1095-C Gold)

/* ============================================================
   3.5  WELLNESS INCENTIVE AGGREGATION
        Points per employee, capped per year, and a tier. Tiers and
        dollar values are made up. The legal limit on incentives is a
        share of the cost of coverage; the files hold no premiums, so
        it is not tested.
   ============================================================ */
%AUDIT_LOG(step=GOLD_WELLNESS_AGG, status=START,
           msg=%str(Aggregating wellness points for year &G_ACA_REPORTING_YR.));

proc sql;
  create table work.wellness_raw_agg as
  select
    EMPLOYEE_ID,
    sum(case when ACTIVITY_TYPE = 'TOBACCO_CESSATION'
            then POINTS_EARNED else 0 end)    as TOBACCO_CESSATION_PTS,
    sum(case when ACTIVITY_TYPE ne 'TOBACCO_CESSATION'
            then POINTS_EARNED else 0 end)    as OTHER_WELLNESS_PTS,
    sum(POINTS_EARNED)                        as TOTAL_RAW_PTS,
    count(distinct ACTIVITY_TYPE)             as DISTINCT_ACTIVITIES,
    count(*)                                  as TOTAL_EVENTS
  from SILVER.wellness_activity_clean
  group by EMPLOYEE_ID;
quit;

data GOLD.wellness_incentive_summary;
  set work.wellness_raw_agg;

  /* --- Apply annual wellness points cap ------------------------------- */
  TOTAL_CAPPED_PTS = min(TOTAL_RAW_PTS, &G_WELLNESS_MAX_PTS.);

  /* --- Derive incentive tier via SELECT/WHEN -------------------------- */
  length INCENTIVE_TIER $10  TIER_DESCRIPTION $80;

  select;
    when (TOTAL_CAPPED_PTS >= 450) do;
      INCENTIVE_TIER   = 'PLATINUM';
      TIER_DESCRIPTION = 'Maximum engagement — eligible for premium reduction';
    end;
    when (TOTAL_CAPPED_PTS >= 300) do;
      INCENTIVE_TIER   = 'GOLD';
      TIER_DESCRIPTION = 'High engagement — eligible for HRA employer contribution';
    end;
    when (TOTAL_CAPPED_PTS >= 150) do;
      INCENTIVE_TIER   = 'SILVER';
      TIER_DESCRIPTION = 'Moderate engagement — gift card reward eligible';
    end;
    otherwise do;
      INCENTIVE_TIER   = 'BRONZE';
      TIER_DESCRIPTION = 'Entry-level participation in wellness program';
    end;
  end;

  /* --- Monetary incentive value (illustrative mapping) ---------------- */
  /* Platinum = $300 premium reduction, Gold = $150 HRA, Silver = $75 GC */
  /* REMEMBER: CASE is PROC SQL only; a DATA step uses SELECT.            */
  select (INCENTIVE_TIER);
    when ('PLATINUM') INCENTIVE_VALUE_USD = 300;
    when ('GOLD')     INCENTIVE_VALUE_USD = 150;
    when ('SILVER')   INCENTIVE_VALUE_USD = 75;
    otherwise         INCENTIVE_VALUE_USD = 0;
  end;

run;

%ASSERT_ROWCOUNT(ds=GOLD.wellness_incentive_summary, min=1, label=Wellness Gold);

/* ============================================================
   3.6  GOLD LAYER SUMMARY  (written to the SAS log)
   ============================================================ */
proc sql noprint;
  select sum(ACA_FULLTIME_EMPLOYEE = 'Y'), sum(FORM_1095C_DUE = 'Y'),
         sum(MONTHS_EXPOSED > 0), sum(PENALTY_RISK_FLAG = 'Y')
    into :_fulltime trimmed, :_forms trimmed, :_exposed trimmed, :_penalty trimmed
    from GOLD.aca_1095c_determination;
quit;

/* Codes and employee-months, such as 1A 72. */
proc sql noprint;
  select catx(' ', LINE_14_OFFER_CODE, N_MONTHS) into :_codes separated by ' / '
    from (select LINE_14_OFFER_CODE, count(*) as N_MONTHS
          from GOLD.aca_1095c_monthly group by LINE_14_OFFER_CODE)
    order by 1;
quit;

%AUDIT_LOG(step=GOLD_SUMMARY, status=SUCCESS,
           msg=%str(Average FTE &_avg_fte., large employer &_is_ale., full-time in a month &_fulltime., forms due &_forms., employees exposed &_exposed., at penalty risk &_penalty., line 14 months: &_codes.));

/* The same totals on a line of their own, printed whatever G_LOG_LVL is.
   run_pipeline.sas declares this line with EXPECT-LOG, so CI fails if they move. */
%put NOTE: [GOLD_CONTROL] large employer &_is_ale., full-time in a month &_fulltime., forms due &_forms., employees exposed &_exposed., at penalty risk &_penalty., line 14 months: &_codes.;

%validate_no_errors(label=Gold stage)
%AUDIT_LOG(step=GOLD_STAGE_COMPLETE, status=SUCCESS,
           msg=%str(All 6 Gold datasets created));
