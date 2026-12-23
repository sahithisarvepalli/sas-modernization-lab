/******************************************************************************
 * PROGRAM  : pipeline_config.sas
 * PURPOSE  : Global configuration, library assignments (4-layer Medallion
 *            Architecture), and reusable audit/validation macros for the
 *            ACA Healthcare Analytics pipeline.
 * LAYER    : Cross-cutting concern — %include'd by all pipeline stages
 * AUTHOR   : SAS Healthcare Playground
 * VERSION  : 1.0
 * DATE     : 2024
 *
 * MEDALLION LAYERS:
 *   BRONZE  → data/processed/bronze/  (raw SAS datasets from PROC IMPORT)
 *   SILVER  → data/processed/silver/  (cleansed, standardized)
 *   GOLD    → data/processed/gold/    (aggregated, business-ready)
 *   REPORTS → results/reports/ (ODS output artifacts)
 ******************************************************************************/

/* ==========================================================================
   SECTION 1: Global Options
   ========================================================================== */
options
  nomprint nomlogic nosymbolgen  /* Macro tracing; G_LOG_LVL = DEBUG turns it on */
  fullstimer          /* Report full CPU/memory performance metrics          */
  compress    = no     /* Compression makes datasets this small larger      */
  obs         = MAX    /* Always process all records                        */
  errors      = 20     /* Print the first 20 errors only                   */
  fmtsearch   = (work library)
;

/* ==========================================================================
   SECTION 2: Project Root & Library Assignments
   PROJECT_ROOT comes from the environment variable of the same name, set by
   whoever launches the stage (see README "Running The Pipeline"):
     batch / saspy : export PROJECT_ROOT=/path/to/sas-modernization-lab
     SAS Studio    : options set=PROJECT_ROOT="/path/to/sas-modernization-lab";
   No default on purpose: a wrong default writes BRONZE/SILVER/GOLD into
   another folder without a word. Missing or empty stops the run here.
   ========================================================================== */
%macro _set_project_root;
  %global PROJECT_ROOT;
  %let PROJECT_ROOT =;
  /* SYSEXIST first: %SYSGET on an unset variable writes a WARNING. */
  %if %sysfunc(sysexist(PROJECT_ROOT)) %then %let PROJECT_ROOT = %sysget(PROJECT_ROOT);
  %if %length(&PROJECT_ROOT.) = 0 %then %do;
    %put %str(E)RROR: [PIPELINE_CONFIG] Environment variable PROJECT_ROOT is not set or is empty.;
    %put %str(E)RROR: [PIPELINE_CONFIG] Set it to the repo folder before running (see config/.env.example).;
    %abort cancel;
  %end;
  %put NOTE: [PIPELINE_CONFIG] PROJECT_ROOT=&PROJECT_ROOT.;
%mend _set_project_root;
%_set_project_root

%let DATA_ROOT    = &PROJECT_ROOT./data;

/* Create the processed sub-directories if they don't yet exist */
options dlcreatedir;
libname BRONZE  "&DATA_ROOT./processed/bronze";   /* Raw SAS datasets (immutable)  */
libname SILVER  "&DATA_ROOT./processed/silver";   /* Cleansed & standardized       */
libname GOLD    "&DATA_ROOT./processed/gold";     /* Business-ready aggregates      */
libname REPORTS "&PROJECT_ROOT./results/reports"; /* ODS output artifacts           */
options nodlcreatedir;

/* ==========================================================================
   SECTION 3: Global Macro Variables
   ========================================================================== */
%global
  G_PIPELINE_RUN_DT    /* Pipeline execution date (formatted)                */
  G_PIPELINE_RUN_ID    /* Unique run identifier for audit trail               */
  G_ACA_REPORTING_YR   /* Calendar year for ACA 1095-C reporting              */
  G_FTE_THRESHOLD_HRS  /* ACA full-time threshold: 130 hours/month            */
  G_FPL_COST_MAX       /* Highest monthly cost, federal poverty line safe harbor */
  G_AFFORDABLE_PCT     /* Highest share of pay, rate of pay safe harbor        */
  G_WELLNESS_MAX_PTS   /* Annual cap on wellness incentive points              */
  G_LOG_LVL            /* Logging verbosity: DEBUG | INFO | WARN | ERROR      */
;

%let G_PIPELINE_RUN_DT   = %sysfunc(today(), date9.);
/* Every program includes this file, so make the ID once and keep it: one run, one
   ID. run_pipeline.sas clears it at the start. TOD8. writes 05:09:14 where TIME8.
   writes 5:09:14, so the IDs sort in time order. */
%if %length(&G_PIPELINE_RUN_ID.) = 0 %then %do;
  %let G_PIPELINE_RUN_ID = %sysfunc(catx(_,
                             RUN,
                             %sysfunc(today(), yymmddn8.),
                             %sysfunc(compress(%sysfunc(time(), tod8.), :))));
%end;
%let G_ACA_REPORTING_YR  = 2024;
%let G_FTE_THRESHOLD_HRS = 130;   /* ACA: 30 hrs/wk × 4.333 wks/mo ≈ 130 hrs */
/* Affordability limits of plan year 2024. Change them together with the year:
   8.39% of pay, and 8.39% of the 2023 poverty line of $14,580, per month. */
%let G_AFFORDABLE_PCT    = 0.0839;
%let G_FPL_COST_MAX      = 101.94;
%let G_WELLNESS_MAX_PTS  = 500;
%let G_LOG_LVL           = INFO;
/* REMEMBER: MPRINT shows the code a macro wrote, MLOGIC its decisions and SYMBOLGEN
   its values. Turn them on to find a bug, not for every run: they hide the lines
   that matter. */
%if &G_LOG_LVL. = DEBUG %then %do;
  options mprint mlogic symbolgen;
%end;

/* Forget errors from before this program, so %validate_no_errors sees only its own. */
%let syscc = 0;

/* ==========================================================================
   SECTION 4: Audit Logging Macro — %AUDIT_LOG
   Writes a pipe-delimited record to pipeline_audit.log and echoes to SAS log.
   WARN and ERROR are echoed as real WARNING: and ERROR: lines, so SAS and the CI log
   check see them. echo=NO writes the record only, for a caller with its own message.
   Usage: %AUDIT_LOG(step=BRONZE_INGEST, status=SUCCESS, msg=Loaded 500 rows, records=500)
   ========================================================================== */
%macro AUDIT_LOG(step=, status=SUCCESS, msg=, records=., echo=YES);
  %local _dt _tm _log_path;
  %let _dt       = %sysfunc(today(), date9.);
  %let _tm       = %sysfunc(time(),  time8.);
  %let _log_path = &PROJECT_ROOT./results/reports/pipeline_audit.log;

  data _null_;
    file "&_log_path." mod;  /* MOD = append mode */
    put "|&_dt.|&_tm.|&G_PIPELINE_RUN_ID.|&step.|&status.|&records.|&msg.|";
  run;

  %if %upcase(&echo.) = NO %then %return;

  /* Always print ERRORs/WARNs; print the rest when G_LOG_LVL is DEBUG or INFO */
  %if %upcase(&status.) = ERROR %then %do;
    %put %str(E)RROR: [PIPELINE][&status.][&_dt. &_tm.] Step=&step. Rec=&records. &msg.;
  %end;
  %else %if %upcase(&status.) = WARN %then %do;
    %put %str(W)ARNING: [PIPELINE][&status.][&_dt. &_tm.] Step=&step. Rec=&records. &msg.;
  %end;
  %else %if %upcase(&G_LOG_LVL.) = DEBUG or %upcase(&G_LOG_LVL.) = INFO %then %do;
    %put NOTE: [PIPELINE][&status.][&_dt. &_tm.] Step=&step. Rec=&records. &msg.;
  %end;
%mend AUDIT_LOG;

/* ==========================================================================
   SECTION 5: Row-Count Assertion Macro — %ASSERT_ROWCOUNT
   Kept as a thin wrapper so the ingest, clean and ACA-rules programs do not change. The check itself
   is %validate_ds in src/macros/validation.sas (one macro for the repo).
   Usage: %ASSERT_ROWCOUNT(ds=SILVER.hr_payroll_clean, min=1, label=Payroll)
   ========================================================================== */
%include "&PROJECT_ROOT./src/macros/validation.sas";
%include "&PROJECT_ROOT./src/macros/aca_rules.sas";

%macro ASSERT_ROWCOUNT(ds=, min=0, max=, label=);
  %validate_ds(ds=&ds., min=&min., max=&max., mode=ABORT, label=&label.)
%mend ASSERT_ROWCOUNT;

/* ==========================================================================
   SECTION 6: Column-Level Null Check Macro — %CHECK_NULLS
   Emits a WARNING if the null % for a column exceeds threshold.
   Usage: %CHECK_NULLS(ds=SILVER.hr_payroll_clean, var=HIRE_DATE_SAS, threshold_pct=2)
   ========================================================================== */
%macro CHECK_NULLS(ds=, var=, threshold_pct=5);
  %local _miss_pct;

  proc sql noprint;
    select (sum(missing(&var.)) / max(count(*), 1)) * 100
    into   :_miss_pct trimmed
    from   &ds.;
  quit;

  %if %sysevalf(&_miss_pct. > &threshold_pct.) %then %do;
    %AUDIT_LOG(
      step     = %str(NULL CHECK: &ds..&var.),
      status   = WARN,
      msg      = %str(&var. is &_miss_pct.%% missing — threshold is &threshold_pct.%%)
    );
  %end;
  %else %do;
    %AUDIT_LOG(
      step   = %str(NULL CHECK: &ds..&var.),
      status = SUCCESS,
      msg    = %str(&var. null rate &_miss_pct.%% is within acceptable threshold)
    );
  %end;
%mend CHECK_NULLS;

/* ==========================================================================
   SECTION 7: Dataset Profile Macro — %PROFILE_DATASET
   Prints a quick variable-level summary (type, n, nmiss, min, max, mean).
   Usage: %PROFILE_DATASET(ds=BRONZE.hr_payroll_raw)
   ========================================================================== */
%macro PROFILE_DATASET(ds=);
  proc means data=&ds. n nmiss min max mean stackodsoutput;
    title "Data Profile: &ds.";
  run;
  proc contents data=&ds. short;
    title "Contents: &ds.";
  run;
  title;
%mend PROFILE_DATASET;

/* Initialization confirmation */
%put NOTE: *** CONFIG LOADED — Pipeline &G_PIPELINE_RUN_ID. | Date: &G_PIPELINE_RUN_DT. ***;
