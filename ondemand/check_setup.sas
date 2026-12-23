/*
Purpose: Check a fresh clone or pull in SAS OnDemand before running anything:
         the repo is where the programs expect it, PROJECT_ROOT is set, and
         the code, data and results folders are all there.
Inputs:  The repo in LAB_DIR (put there by get_repo.sas). Change LAB_DIR
         below if it is elsewhere.
Outputs: One "NOTE: [check_setup] OK <path>" line per path, or an ERROR line
         naming what is missing. Ends with NOTE: [check_setup] DONE when all
         paths are found. Writes no files.
Usage:   Open this file in SAS Studio and submit it after every get_repo.sas.
         Steps: docs/SAS_ONDEMAND.md, "After Every Clone or Pull".
*/
%let LAB_DIR = %sysget(HOME)/sas-modernization-lab;
/* The pipeline and the tests find the repo through PROJECT_ROOT. */
options set=PROJECT_ROOT="&LAB_DIR.";

%macro check_setup;
  %local paths i path missing;
  %let paths = src/pipeline/pipeline_config.sas src/pipeline/run_pipeline.sas
               src/macros/validation.sas src/macros/logging.sas
               src/macros/aca_rules.sas tests/test_validate_ds.sas
               data/raw/hr_payroll.csv data/raw/plan_enrollments.csv
               data/raw/plan_offers.csv data/raw/wellness_activity.csv data/processed/bronze data/processed/silver
               data/processed/gold results/logs results/reports;
  %let missing = 0;
  %do i = 1 %to %sysfunc(countw(&paths., %str( )));
    %let path = %scan(&paths., &i., %str( ));
    %if %sysfunc(fileexist(&LAB_DIR./&path.)) %then
      %put NOTE: [check_setup] OK &path.;
    %else %do;
      %put %str(E)RROR: [check_setup] Missing &LAB_DIR./&path.. Submit get_repo.sas again, or fix LAB_DIR.;
      %let missing = %eval(&missing. + 1);
    %end;
  %end;
  %if &missing. = 0 %then
    %put NOTE: [check_setup] DONE. PROJECT_ROOT=%sysget(PROJECT_ROOT). Ready to run.;
  %else
    %put %str(E)RROR: [check_setup] &missing. path(s) missing. Nothing will run until they are there.;
%mend check_setup;

%check_setup()
