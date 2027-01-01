/******************************************************************************
 * PROGRAM  : run_pipeline.sas
 * PURPOSE  : Run the ACA pipeline end to end, in order. The run order lives
 *            here, in code, so the program names can say what each one does.
 * INPUTS   : data/raw/*.csv, PROJECT_ROOT environment variable
 * OUTPUTS  : BRONZE, SILVER and GOLD datasets under data/processed/;
 *            Excel and PDF reports and pipeline_audit.log in results/reports/
 * LAYER    : Orchestration
 * DEPENDS  : pipeline_config.sas (each program includes it itself)
 * USAGE    : SAS Studio : submit options set=PROJECT_ROOT="/path/to/sas-modernization-lab";
 *                         then open this file and submit it.
 *            Batch      : export PROJECT_ROOT=/path/to/sas-modernization-lab
 *                         sas src/pipeline/run_pipeline.sas
 *            To keep the log for CI, run it through ondemand/save_logs.sas:
 *                         %save_log(src/pipeline/run_pipeline)
 * NOTES    : A failed check stops the run, so nothing is published from bad data.
 *            wellness_activity.csv has one unverified row dated "07", so expect:
 * EXPECT-LOG: 1 WARNING Unverified wellness rows with an unreadable date
 *            Control totals of the Gold stage on data/raw/, all on one log line.
 *            CI fails if a change moves them; update them only when it is meant to.
 * EXPECT-LOG: 1 NOTE [GOLD_CONTROL] large employer N, full-time in a month 17, forms due 0, employees exposed 0, at penalty risk 0, line 14 months: 1A 54 / 1B 36 / 1E 146 / 1H 4
 ******************************************************************************/

/* A new run gets a new run ID; pipeline_config.sas makes it. */
%global G_PIPELINE_RUN_ID;
%let G_PIPELINE_RUN_ID =;

/* 1. Bronze: land the raw CSV files as SAS datasets and check their structure. */
%include "%sysget(PROJECT_ROOT)/src/pipeline/ingest_raw_to_bronze.sas";

/* 2. Silver: clean, standardize, deduplicate and check reference integrity. */
%include "%sysget(PROJECT_ROOT)/src/pipeline/clean_bronze_to_silver.sas";

/* 3. Gold: apply the ACA rules (FTE, employer size, 1095-C codes per month). */
%include "%sysget(PROJECT_ROOT)/src/pipeline/apply_aca_rules_to_gold.sas";

/* 4. Reports: publish the ODS Excel and PDF reports. */
%include "%sysget(PROJECT_ROOT)/src/pipeline/publish_ods_reports.sas";
