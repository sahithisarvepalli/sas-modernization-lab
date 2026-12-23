/******************************************************************************
 * PROGRAM  : clean_bronze_to_silver.sas
 * PURPOSE  : Silver Layer — Standardize casing, enrich via Hash
 *            Object lookups, drop exact duplicates, and stop on hours, keys
 *            or plan dates that would make the ACA results wrong.
 *
 * KEY SAS TECHNIQUES DEMONSTRATED:
 *   • DECLARE HASH / defineKey / defineData / find()  — O(1) lookups
 *   • ARRAY processing with iterative DO loops        — check 12 columns at once
 *   • PROPCASE / UPCASE / STRIP / COMPRESS            — string normalization
 *   • IF 0 THEN SET   — PDV population without reading data
 *   • SELECT DISTINCT *  — exact-duplicate elimination
 *   • Self-join on date ranges  — find overlapping enrollments
 *
 * INPUTS  : BRONZE.hr_payroll_raw, BRONZE.plan_enrollments_raw, BRONZE.plan_offers_raw,
 *            BRONZE.wellness_activity_raw, work.dept_master, work.plan_master
 * OUTPUTS : SILVER.hr_payroll_clean, SILVER.plan_enrollments_clean,
 *            SILVER.plan_offers_clean, SILVER.wellness_activity_clean
 * LAYER   : Silver (cleansed)
 * DEPENDS : ingest_raw_to_bronze.sas must have run first.
 ******************************************************************************/

/* PROJECT_ROOT is set by the launcher; pipeline_config.sas stops with an ERROR if it is not. */
%include "%sysget(PROJECT_ROOT)/src/pipeline/pipeline_config.sas";

%AUDIT_LOG(step=SILVER_STAGE_START, status=START,
           msg=%str(Silver cleaning pipeline started));

/* ============================================================
   2.0  BUILD IN-MEMORY REFERENCE TABLES
        These small lookup datasets will be loaded into Hash
        Objects inside the data steps below.
   ============================================================ */
data work.dept_master;
  infile datalines delimiter='|';
  length DEPT_CODE $20 DEPT_NAME $60  DIVISION $40  COST_CENTER $8;
  input  DEPT_CODE $   DEPT_NAME $    DIVISION $     COST_CENTER $;
datalines;
MED001|Medical Underwriting|Health Operations|CC-4410
MED002|Claims Adjudication|Health Operations|CC-4411
ADM001|Human Resources|Corporate Services|CC-1100
ADM002|Payroll Operations|Corporate Services|CC-1101
IT0001|Data Engineering|Technology|CC-7700
FIN001|Actuarial Services|Finance|CC-2200
COM001|Compliance & Regulatory|Legal|CC-3300
;
run;

data work.plan_master;
  infile datalines delimiter='|';
  length PLAN_CODE $20 PLAN_NAME $80  METAL_TIER $10  PREMIUM_CATEGORY $15;
  input  PLAN_CODE $   PLAN_NAME $    METAL_TIER $     PREMIUM_CATEGORY $;
datalines;
PPO_GOLD|Premier Gold PPO|Gold|High
PPO_SILV|Value Silver PPO|Silver|Mid
HMO_BRNZ|Core Bronze HMO|Bronze|Low
HDHP_HSA|HDHP with HSA|Bronze|Low
EPO_PLAT|Executive Platinum EPO|Platinum|Premium
;
run;

/* ============================================================
   2.1  CLEAN HR PAYROLL  →  SILVER.hr_payroll_clean
   ============================================================ */
%AUDIT_LOG(step=SILVER_CLEAN_PAYROLL, status=START, msg=Cleaning hr_payroll_raw);

data work.payroll_clean (drop=_i _dept_rc HIRE_DATE HIRE_DATE_TXT);

  /* --- Hash Object setup (must be inside IF _N_=1 block) --------------- */
  /* "IF 0 THEN SET" puts all dept_master variables into the PDV so SAS    */
  /* knows their type/length before the hash is populated at runtime.      */
  if 0 then set work.dept_master;

  if _N_ = 1 then do;
    declare hash h_dept(dataset: 'work.dept_master');
    h_dept.defineKey ('DEPT_CODE');
    h_dept.defineData('DEPT_NAME', 'DIVISION', 'COST_CENTER');
    h_dept.defineDone();
    call missing(DEPT_NAME, DIVISION, COST_CENTER);
  end;

  set BRONZE.hr_payroll_raw;

  /* -------------------------------------------------------------------- */
  /* String standardization                                                */
  /* -------------------------------------------------------------------- */
  /* The same ID must look the same in every feed, or the joins miss it. */
  EMPLOYEE_ID = strip(upcase(EMPLOYEE_ID));
  LAST_NAME  = propcase(strip(LAST_NAME));
  FIRST_NAME = propcase(strip(FIRST_NAME));
  DEPT_CODE  = strip(upcase(DEPT_CODE));
  STATE_CD   = strip(upcase(STATE_CD));
  JOB_CLASS  = strip(upcase(JOB_CLASS));
  EMP_STATUS = strip(upcase(EMP_STATUS));

  format HIRE_DATE_SAS date9.;
  HIRE_DATE_SAS = HIRE_DATE;

  /* -------------------------------------------------------------------- */
  /* ARRAY loop: count months with no usable hours. No month has more than  */
  /* 744 hours (31 days x 24). The value is never filled in or cut: a 0 in */
  /* place of a missing month could make a full-time employee part-time.   */
  /* -------------------------------------------------------------------- */
  array hrs{12} HOURS_JAN HOURS_FEB HOURS_MAR HOURS_APR HOURS_MAY HOURS_JUN
                HOURS_JUL HOURS_AUG HOURS_SEP HOURS_OCT HOURS_NOV HOURS_DEC;

  BAD_HOURS_MONTHS = 0;
  do _i = 1 to 12;
    /* Missing sorts below every number, so it is caught by "< 0" too. */
    if hrs{_i} < 0 or hrs{_i} > 744 then BAD_HOURS_MONTHS + 1;
  end;

  /* -------------------------------------------------------------------- */
  /* Derived column: total hours worked across all 12 months              */
  /* -------------------------------------------------------------------- */
  TOTAL_ANNUAL_HOURS = sum(of hrs{*});

  /* -------------------------------------------------------------------- */
  /* Hash lookup: enrich with department name, division, cost center      */
  /* h_dept.find() sets the hash output variables when RC = 0 (found).   */
  /* -------------------------------------------------------------------- */
  _dept_rc = h_dept.find();

  if _dept_rc ne 0 then do;
    DEPT_NAME   = 'UNKNOWN DEPARTMENT';
    DIVISION    = 'UNKNOWN';
    COST_CENTER = 'UNK';
  end;

run;

%validate_none(ds=work.payroll_clean, where=BAD_HOURS_MONTHS > 0,
  label=Payroll rows with hours missing or not in 0 to 744)

/* REMEMBER: DISTINCT * drops rows that are the same in every column, wherever they
   are. PROC SORT NODUPRECS compares neighbours only. Two different rows for one
   employee are not a duplicate to drop: %validate_key stops the run. */
proc sql;
  create table SILVER.hr_payroll_clean (drop=BAD_HOURS_MONTHS) as
  select distinct * from work.payroll_clean order by EMPLOYEE_ID;
quit;

%ASSERT_ROWCOUNT(ds=SILVER.hr_payroll_clean, min=1, label=Silver Payroll Clean);
%validate_key(ds=SILVER.hr_payroll_clean, key=EMPLOYEE_ID, label=Silver Payroll Clean)
%validate_none(ds=SILVER.hr_payroll_clean, where=DIVISION = 'UNKNOWN', mode=WARN,
  label=Employees whose DEPT_CODE is not in dept_master)

proc contents data=SILVER.hr_payroll_clean varnum;
  title "SILVER.hr_payroll_clean — Variable Inventory";
run;

/* ============================================================
   2.2  CLEAN PLAN ENROLLMENTS  →  SILVER.plan_enrollments_clean
   ============================================================ */
%AUDIT_LOG(step=SILVER_CLEAN_ENROLLMENT, status=START, msg=Cleaning plan_enrollments_raw);

data work.enrollments_clean (drop=_plan_rc);

  if 0 then set work.plan_master;

  if _N_ = 1 then do;
    declare hash h_plan(dataset: 'work.plan_master');
    h_plan.defineKey ('PLAN_CODE');
    h_plan.defineData('PLAN_NAME', 'METAL_TIER', 'PREMIUM_CATEGORY');
    h_plan.defineDone();
    call missing(PLAN_NAME, METAL_TIER, PREMIUM_CATEGORY);
  end;

  set BRONZE.plan_enrollments_raw;

  /* --- Key standardization -------------------------------------------- */
  EMPLOYEE_ID      = strip(upcase(EMPLOYEE_ID));
  PLAN_CODE        = strip(upcase(PLAN_CODE));
  COVERAGE_TIER    = strip(upcase(COVERAGE_TIER));
  SUBSIDY_ELIGIBLE = strip(upcase(SUBSIDY_ELIGIBLE));

  /* --- Dates: a missing TERMINATION_DT means still enrolled ------------- */
  format ENROLLMENT_DT_SAS TERMINATION_DT_SAS date9.;
  ENROLLMENT_DT_SAS  = ENROLLMENT_DT;
  TERMINATION_DT_SAS = TERMINATION_DT;

  /* --- Hash lookup: enrich with plan metadata -------------------------- */
  _plan_rc = h_plan.find();

  if _plan_rc ne 0 then do;
    PLAN_NAME        = 'UNKNOWN PLAN';
    METAL_TIER       = 'UNK';
    PREMIUM_CATEGORY = 'UNK';
  end;

  drop ENROLLMENT_DT TERMINATION_DT ENROLLMENT_DT_TXT TERMINATION_DT_TXT;
run;

proc sql;
  create table SILVER.plan_enrollments_clean as
  select distinct * from work.enrollments_clean
  order by EMPLOYEE_ID, ENROLLMENT_DT_SAS;

  /* An employee can change plans, but cannot be in two at once. */
  create table work.overlapping_plans as
  select distinct a.EMPLOYEE_ID
  from SILVER.plan_enrollments_clean a
  inner join SILVER.plan_enrollments_clean b
    on  a.EMPLOYEE_ID = b.EMPLOYEE_ID
    and a.ENROLLMENT_DT_SAS < b.ENROLLMENT_DT_SAS
    and coalesce(a.TERMINATION_DT_SAS, '31DEC9999'd) >= b.ENROLLMENT_DT_SAS;
quit;

%ASSERT_ROWCOUNT(ds=SILVER.plan_enrollments_clean, min=1, label=Silver Enrollments Clean);
%validate_key(ds=SILVER.plan_enrollments_clean, key=EMPLOYEE_ID ENROLLMENT_DT_SAS,
  label=Silver Enrollments Clean)
%validate_none(ds=work.overlapping_plans, where=not missing(EMPLOYEE_ID),
  label=Employees in two plans at once)
%validate_none(ds=SILVER.plan_enrollments_clean, where=METAL_TIER = 'UNK', mode=WARN,
  label=Enrollments whose PLAN_CODE is not in plan_master)

/* ============================================================
   2.3  CLEAN PLAN OFFERS  →  SILVER.plan_offers_clean
   ============================================================ */
%AUDIT_LOG(step=SILVER_CLEAN_OFFERS, status=START, msg=Cleaning plan_offers_raw);

data work.offers_clean;
  set BRONZE.plan_offers_raw;
  EMPLOYEE_ID    = strip(upcase(EMPLOYEE_ID));
  OFFERED_TIER   = strip(upcase(OFFERED_TIER));
  MIN_VALUE_FLAG = upcase(MIN_VALUE_FLAG);
  format OFFER_START_SAS OFFER_END_SAS date9.;
  OFFER_START_SAS = OFFER_START_DT;
  OFFER_END_SAS   = OFFER_END_DT;
  drop OFFER_START_DT OFFER_END_DT OFFER_START_DT_TXT OFFER_END_DT_TXT;
run;

proc sql;
  create table SILVER.plan_offers_clean as
  select distinct * from work.offers_clean
  order by EMPLOYEE_ID, OFFER_START_SAS;

  create table work.overlapping_offers as
  select distinct a.EMPLOYEE_ID
  from SILVER.plan_offers_clean a
  inner join SILVER.plan_offers_clean b
    on  a.EMPLOYEE_ID = b.EMPLOYEE_ID
    and a.OFFER_START_SAS < b.OFFER_START_SAS
    and coalesce(a.OFFER_END_SAS, '31DEC9999'd) >= b.OFFER_START_SAS;
quit;

%ASSERT_ROWCOUNT(ds=SILVER.plan_offers_clean, min=1, label=Silver Offers Clean);
%validate_key(ds=SILVER.plan_offers_clean, key=EMPLOYEE_ID OFFER_START_SAS, label=Silver Offers Clean)
%validate_none(ds=work.overlapping_offers, where=not missing(EMPLOYEE_ID),
  label=Employees with two offers at once)

/* ============================================================
   2.4  CLEAN WELLNESS ACTIVITY  →  SILVER.wellness_activity_clean
   ============================================================ */
%AUDIT_LOG(step=SILVER_CLEAN_WELLNESS, status=START, msg=Cleaning wellness_activity_raw);

data SILVER.wellness_activity_clean;
  set BRONZE.wellness_activity_raw;

  /* --- Keep only employer-verified activity records ------------------- */
  where strip(upcase(VERIFIED_FLAG)) = 'Y';

  /* --- String standardization ----------------------------------------- */
  EMPLOYEE_ID   = strip(upcase(EMPLOYEE_ID));
  ACTIVITY_TYPE = strip(upcase(ACTIVITY_TYPE));
  VENDOR_CODE   = strip(upcase(VENDOR_CODE));

  format ACTIVITY_DATE_SAS date9.;
  ACTIVITY_DATE_SAS = ACTIVITY_DATE;

  /* --- Cap points per event to business maximum (100 pts) ------------- */
  POINTS_EARNED = max(0, min(100, coalesce(POINTS_EARNED, 0)));

  /* --- Restrict to the ACA reporting year ----------------------------- */
  if year(ACTIVITY_DATE_SAS) = &G_ACA_REPORTING_YR.;

  drop ACTIVITY_DATE ACTIVITY_DATE_TXT VERIFIED_FLAG;
run;

%ASSERT_ROWCOUNT(ds=SILVER.wellness_activity_clean, min=1, label=Silver Wellness Clean);

/* ============================================================
   2.5  CROSS-DATASET REFERENTIAL INTEGRITY CHECK
        Ensure every employee in plan enrollment, offer and wellness
        records exists in the payroll master.
   ============================================================ */
proc sql;
  /* Employees in enrollment but not in payroll */
  create table work.orphan_enrollments as
  select e.EMPLOYEE_ID, 'ENROLLMENT' as SOURCE
  from   SILVER.plan_enrollments_clean e
  where  e.EMPLOYEE_ID not in (select EMPLOYEE_ID from SILVER.hr_payroll_clean);

  /* Employees with an offer but not in payroll */
  insert into work.orphan_enrollments
  select o.EMPLOYEE_ID, 'OFFER'
  from   SILVER.plan_offers_clean o
  where  o.EMPLOYEE_ID not in (select EMPLOYEE_ID from SILVER.hr_payroll_clean);

  /* Employees in wellness but not in payroll */
  insert into work.orphan_enrollments
  select w.EMPLOYEE_ID, 'WELLNESS'
  from   SILVER.wellness_activity_clean w
  where  w.EMPLOYEE_ID not in (select EMPLOYEE_ID from SILVER.hr_payroll_clean);
quit;

%validate_none(ds=work.orphan_enrollments, where=not missing(SOURCE),
  label=Enrollment or offer or wellness rows whose employee is not in payroll)

%validate_no_errors(label=Silver stage)
%AUDIT_LOG(step=SILVER_STAGE_COMPLETE, status=SUCCESS,
           msg=%str(All 4 Silver datasets created and validated));
