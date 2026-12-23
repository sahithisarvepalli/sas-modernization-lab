/******************************************************************************
 * PROGRAM  : ingest_raw_to_bronze.sas
 * PURPOSE  : Bronze Layer — Land raw CSV files into SAS datasets with
 *            fixed column types, then check their structure and values. A
 *            broken file stops the run.
 *
 * INPUTS  : data/raw/hr_payroll.csv
 *            data/raw/plan_enrollments.csv
 *            data/raw/plan_offers.csv
 *            data/raw/wellness_activity.csv
 * OUTPUTS : BRONZE.hr_payroll_raw
 *            BRONZE.plan_enrollments_raw
 *            BRONZE.plan_offers_raw
 *            BRONZE.wellness_activity_raw
 *            BRONZE.ingestion_summary
 * LAYER   : Bronze (raw ingestion)
 * DEPENDS : pipeline_config.sas
 ******************************************************************************/

/* PROJECT_ROOT is set by the launcher; pipeline_config.sas stops with an ERROR if it is not. */
%include "%sysget(PROJECT_ROOT)/src/pipeline/pipeline_config.sas";

%AUDIT_LOG(step=BRONZE_STAGE_START, status=START,
           msg=%str(Bronze ingestion pipeline started for run &G_PIPELINE_RUN_ID.));

/* REMEMBER: PROC IMPORT guesses each column's type from the data. One bad date
   turns the whole column into text, and then a comparison such as END < START
   compares text. A DATA step fixes the types. Each date also keeps its text
   (_TXT), so a value that cannot be read is not lost. ?? reads a bad value as
   missing without a note; the checks below report it. */

/* ============================================================
   1.1  HR PAYROLL FEED  (hr_payroll.csv)
   Schema:
     EMPLOYEE_ID    char      — Two-letter prefix + 7 digits (e.g. EM0000001)
     LAST_NAME      char      — Employee surname (raw UPPER case from source)
     FIRST_NAME     char      — Given name
     DEPT_CODE      char      — Maps to department master reference table
     JOB_CLASS      char      — Title/classification code
     HIRE_DATE      num       — MM/DD/YYYY in the file, a SAS date here
     HOURLY_RATE    num       — Base hourly wage (USD)
     STATE_CD       char(2)   — US state code for tax/regulatory jurisdictions
     HOURS_JAN ..
     HOURS_DEC      num       — Actual hours worked per calendar month
     EMP_STATUS     char      — ACTIVE | TERMINATED | LEAVE
   ============================================================ */
%AUDIT_LOG(step=BRONZE_INGEST_PAYROLL, status=START, msg=Reading hr_payroll.csv into BRONZE);

%validate_header(file=&DATA_ROOT./raw/hr_payroll.csv, label=hr_payroll.csv,
  expected=EMPLOYEE_ID LAST_NAME FIRST_NAME DEPT_CODE JOB_CLASS HIRE_DATE HOURLY_RATE STATE_CD
           HOURS_JAN HOURS_FEB HOURS_MAR HOURS_APR HOURS_MAY HOURS_JUN
           HOURS_JUL HOURS_AUG HOURS_SEP HOURS_OCT HOURS_NOV HOURS_DEC EMP_STATUS)

data BRONZE.hr_payroll_raw;
  infile "&DATA_ROOT./raw/hr_payroll.csv" dsd truncover firstobs=2 lrecl=32767;
  /* Codes are longer than they need to be, so a code that is too long fails its
     check. A length of 9 would cut a 10-character ID into a valid one. */
  length EMPLOYEE_ID $ 20 LAST_NAME FIRST_NAME $ 40 DEPT_CODE JOB_CLASS $ 20
         HIRE_DATE_TXT $ 20 HIRE_DATE HOURLY_RATE 8 STATE_CD $ 10
         HOURS_JAN HOURS_FEB HOURS_MAR HOURS_APR HOURS_MAY HOURS_JUN
         HOURS_JUL HOURS_AUG HOURS_SEP HOURS_OCT HOURS_NOV HOURS_DEC 8
         EMP_STATUS $ 20;
  input EMPLOYEE_ID LAST_NAME FIRST_NAME DEPT_CODE JOB_CLASS HIRE_DATE_TXT HOURLY_RATE STATE_CD
        HOURS_JAN HOURS_FEB HOURS_MAR HOURS_APR HOURS_MAY HOURS_JUN
        HOURS_JUL HOURS_AUG HOURS_SEP HOURS_OCT HOURS_NOV HOURS_DEC EMP_STATUS;
  HIRE_DATE = input(HIRE_DATE_TXT, ?? mmddyy10.);
  format HIRE_DATE mmddyy10.;
run;

%validate_no_errors(label=Read hr_payroll.csv)
%ASSERT_ROWCOUNT(ds=BRONZE.hr_payroll_raw, min=1, max=100000, label=HR Payroll Raw);

/* EMPLOYEE_ID must be two letters and seven digits, in either case. */
%validate_none(ds=BRONZE.hr_payroll_raw, label=Payroll rows with a malformed EMPLOYEE_ID,
  where=not prxmatch('/^[A-Z]{2}[0-9]{7}$/', strip(upcase(EMPLOYEE_ID))))
%validate_none(ds=BRONZE.hr_payroll_raw, label=Payroll rows without a readable HIRE_DATE,
  where=missing(HIRE_DATE))
%validate_none(ds=BRONZE.hr_payroll_raw, label=Payroll rows with HOURLY_RATE not in 0 to 500,
  where=missing(HOURLY_RATE) or HOURLY_RATE <= 0 or HOURLY_RATE > 500)
%validate_none(ds=BRONZE.hr_payroll_raw, label=Payroll rows with an unknown EMP_STATUS,
  where=upcase(strip(EMP_STATUS)) not in ('ACTIVE', 'TERMINATED', 'LEAVE'))

/* ============================================================
   1.2  PLAN ENROLLMENT FEED  (plan_enrollments.csv)
   Schema:
     EMPLOYEE_ID      char    — Foreign key to hr_payroll
     PLAN_CODE        char    — Maps to plan master reference table
     COVERAGE_TIER    char    — EMPLOYEE | EMPLOYEE+SPOUSE | EMPLOYEE+FAMILY
     ENROLLMENT_DT    num     — MM/DD/YYYY enrollment effective date (a SAS date)
     TERMINATION_DT   num     — MM/DD/YYYY, a SAS date (blank = still-active enrollment)
     SUBSIDY_ELIGIBLE char(1) — Y/N — Qualified for ACA premium tax credit
   ============================================================ */
%AUDIT_LOG(step=BRONZE_INGEST_ENROLLMENT, status=START, msg=Reading plan_enrollments.csv into BRONZE);

%validate_header(file=&DATA_ROOT./raw/plan_enrollments.csv, label=plan_enrollments.csv,
  expected=EMPLOYEE_ID PLAN_CODE COVERAGE_TIER ENROLLMENT_DT TERMINATION_DT SUBSIDY_ELIGIBLE)

data BRONZE.plan_enrollments_raw;
  infile "&DATA_ROOT./raw/plan_enrollments.csv" dsd truncover firstobs=2 lrecl=32767;
  length EMPLOYEE_ID PLAN_CODE COVERAGE_TIER ENROLLMENT_DT_TXT TERMINATION_DT_TXT $ 20
         ENROLLMENT_DT TERMINATION_DT 8 SUBSIDY_ELIGIBLE $ 1;
  input EMPLOYEE_ID PLAN_CODE COVERAGE_TIER ENROLLMENT_DT_TXT TERMINATION_DT_TXT SUBSIDY_ELIGIBLE;
  ENROLLMENT_DT  = input(ENROLLMENT_DT_TXT,  ?? mmddyy10.);
  TERMINATION_DT = input(TERMINATION_DT_TXT, ?? mmddyy10.);
  format ENROLLMENT_DT TERMINATION_DT mmddyy10.;
run;

%validate_no_errors(label=Read plan_enrollments.csv)
%ASSERT_ROWCOUNT(ds=BRONZE.plan_enrollments_raw, min=1, max=200000, label=Plan Enrollments Raw);

%validate_none(ds=BRONZE.plan_enrollments_raw, label=Enrollments without a PLAN_CODE,
  where=missing(PLAN_CODE))
%validate_none(ds=BRONZE.plan_enrollments_raw, label=Enrollments with an unknown COVERAGE_TIER,
  where=upcase(strip(COVERAGE_TIER)) not in ('EMPLOYEE', 'EMPLOYEE+SPOUSE', 'EMPLOYEE+FAMILY'))
/* An unreadable end date must not look like a blank one, which means still enrolled. */
%validate_none(ds=BRONZE.plan_enrollments_raw, label=Enrollments with an unreadable date,
  where=missing(ENROLLMENT_DT) or (missing(TERMINATION_DT) and not missing(TERMINATION_DT_TXT)))
%validate_none(ds=BRONZE.plan_enrollments_raw, label=Enrollments that end before they start,
  where=not missing(TERMINATION_DT) and TERMINATION_DT < ENROLLMENT_DT)

/* ============================================================
   1.3  PLAN OFFER FEED  (plan_offers.csv)
   What the employer offered, whether or not the employee enrolled. Form 1095-C
   line 14 asks for the offer. The values are made up, like all data here.
   Schema:
     EMPLOYEE_ID      char    — Foreign key to hr_payroll
     OFFER_START_DT   num     — MM/DD/YYYY first day the offered coverage applies
     OFFER_END_DT     num     — MM/DD/YYYY last day (blank = still offered)
     OFFERED_TIER     char    — EMPLOYEE | EMPLOYEE+SPOUSE | EMPLOYEE+DEPENDENTS | EMPLOYEE+FAMILY
     MIN_VALUE_FLAG   char(1) — Y = the plan provides minimum value
     EMPLOYEE_COST_MO num     — Employee share per month of the cheapest
                                employee-only plan with minimum value (USD)
   ============================================================ */
%AUDIT_LOG(step=BRONZE_INGEST_OFFERS, status=START, msg=Reading plan_offers.csv into BRONZE);

%validate_header(file=&DATA_ROOT./raw/plan_offers.csv, label=plan_offers.csv,
  expected=EMPLOYEE_ID OFFER_START_DT OFFER_END_DT OFFERED_TIER MIN_VALUE_FLAG EMPLOYEE_COST_MO)

data BRONZE.plan_offers_raw;
  infile "&DATA_ROOT./raw/plan_offers.csv" dsd truncover firstobs=2 lrecl=32767;
  length EMPLOYEE_ID OFFER_START_DT_TXT OFFER_END_DT_TXT $ 20 OFFER_START_DT OFFER_END_DT 8
         OFFERED_TIER $ 20 MIN_VALUE_FLAG $ 1 EMPLOYEE_COST_MO 8;
  input EMPLOYEE_ID OFFER_START_DT_TXT OFFER_END_DT_TXT OFFERED_TIER MIN_VALUE_FLAG EMPLOYEE_COST_MO;
  OFFER_START_DT = input(OFFER_START_DT_TXT, ?? mmddyy10.);
  OFFER_END_DT   = input(OFFER_END_DT_TXT,   ?? mmddyy10.);
  format OFFER_START_DT OFFER_END_DT mmddyy10.;
run;

%validate_no_errors(label=Read plan_offers.csv)
%ASSERT_ROWCOUNT(ds=BRONZE.plan_offers_raw, min=1, max=200000, label=Plan Offers Raw);

%validate_none(ds=BRONZE.plan_offers_raw, label=Offers with an unknown OFFERED_TIER,
  where=upcase(strip(OFFERED_TIER)) not in
        ('EMPLOYEE', 'EMPLOYEE+SPOUSE', 'EMPLOYEE+DEPENDENTS', 'EMPLOYEE+FAMILY'))
%validate_none(ds=BRONZE.plan_offers_raw, label=Offers with an unreadable date,
  where=missing(OFFER_START_DT) or (missing(OFFER_END_DT) and not missing(OFFER_END_DT_TXT)))
%validate_none(ds=BRONZE.plan_offers_raw, label=Offers that end before they start,
  where=not missing(OFFER_END_DT) and OFFER_END_DT < OFFER_START_DT)
%validate_none(ds=BRONZE.plan_offers_raw, label=Offers without a MIN_VALUE_FLAG of Y or N,
  where=upcase(MIN_VALUE_FLAG) not in ('Y', 'N'))
%validate_none(ds=BRONZE.plan_offers_raw, label=Offers without a cost of 0 or more,
  where=missing(EMPLOYEE_COST_MO) or EMPLOYEE_COST_MO < 0)

/* ============================================================
   1.4  WELLNESS ACTIVITY FEED  (wellness_activity.csv)
   Schema:
     EMPLOYEE_ID    char    — Foreign key to hr_payroll
     ACTIVITY_DATE  num     — MM/DD/YYYY event date (a SAS date)
     ACTIVITY_TYPE  char    — Wellness program event category
     POINTS_EARNED  num     — Points for this event [0, 100]
     VENDOR_CODE    char    — Third-party vendor identifier
     VERIFIED_FLAG  char(1) — Y = employer-verified; N = pending/rejected
   ============================================================ */
%AUDIT_LOG(step=BRONZE_INGEST_WELLNESS, status=START, msg=Reading wellness_activity.csv into BRONZE);

%validate_header(file=&DATA_ROOT./raw/wellness_activity.csv, label=wellness_activity.csv,
  expected=EMPLOYEE_ID ACTIVITY_DATE ACTIVITY_TYPE POINTS_EARNED VENDOR_CODE VERIFIED_FLAG)

data BRONZE.wellness_activity_raw;
  infile "&DATA_ROOT./raw/wellness_activity.csv" dsd truncover firstobs=2 lrecl=32767;
  length EMPLOYEE_ID ACTIVITY_DATE_TXT $ 20 ACTIVITY_DATE 8 ACTIVITY_TYPE $ 40
         POINTS_EARNED 8 VENDOR_CODE $ 20 VERIFIED_FLAG $ 1;
  input EMPLOYEE_ID ACTIVITY_DATE_TXT ACTIVITY_TYPE POINTS_EARNED VENDOR_CODE VERIFIED_FLAG;
  ACTIVITY_DATE = input(ACTIVITY_DATE_TXT, ?? mmddyy10.);
  format ACTIVITY_DATE mmddyy10.;
run;

%validate_no_errors(label=Read wellness_activity.csv)
%ASSERT_ROWCOUNT(ds=BRONZE.wellness_activity_raw, min=1, max=500000, label=Wellness Activity Raw);

%validate_none(ds=BRONZE.wellness_activity_raw, label=Wellness rows without an EMPLOYEE_ID,
  where=missing(EMPLOYEE_ID))
/* Silver leaves unverified rows out, so a bad date there only warns. */
%validate_none(ds=BRONZE.wellness_activity_raw, label=Verified wellness rows with an unreadable date,
  where=upcase(VERIFIED_FLAG) = 'Y' and missing(ACTIVITY_DATE))
%validate_none(ds=BRONZE.wellness_activity_raw, label=Unverified wellness rows with an unreadable date,
  where=upcase(VERIFIED_FLAG) ne 'Y' and missing(ACTIVITY_DATE), mode=WARN)
/* Silver counts missing points as 0 and holds the rest to 0 to 100. */
%validate_none(ds=BRONZE.wellness_activity_raw, label=Wellness rows with POINTS_EARNED not in 0 to 100,
  where=missing(POINTS_EARNED) or POINTS_EARNED < 0 or POINTS_EARNED > 100, mode=WARN)

/* ============================================================
   1.5  PIPELINE LANDING-ZONE SUMMARY
        Creates a metadata dataset recording record counts and
        run details — the start of the data lineage trail.
   ============================================================ */
proc sql;
  create table BRONZE.ingestion_summary as
  select
    "&G_PIPELINE_RUN_ID."  as RUN_ID          length=40,
    today()                as RUN_DATE         format=date9.,
    'hr_payroll_raw'       as DATASET          length=40,
    count(*)               as RECORD_COUNT
  from BRONZE.hr_payroll_raw

  union all
  select "&G_PIPELINE_RUN_ID.", today(), 'plan_enrollments_raw',  count(*)
  from BRONZE.plan_enrollments_raw

  union all
  select "&G_PIPELINE_RUN_ID.", today(), 'plan_offers_raw',       count(*)
  from BRONZE.plan_offers_raw

  union all
  select "&G_PIPELINE_RUN_ID.", today(), 'wellness_activity_raw', count(*)
  from BRONZE.wellness_activity_raw;
quit;

proc print data=BRONZE.ingestion_summary noobs label;
  title "Bronze Layer Ingestion Summary | Run: &G_PIPELINE_RUN_ID.";
  var RUN_DATE DATASET RECORD_COUNT;
  label RECORD_COUNT = 'Records Landed';
run;

title;

%validate_no_errors(label=Bronze stage)
%AUDIT_LOG(step=BRONZE_STAGE_COMPLETE, status=SUCCESS,
           msg=%str(All 4 feeds landed to BRONZE libref — see BRONZE.ingestion_summary));
