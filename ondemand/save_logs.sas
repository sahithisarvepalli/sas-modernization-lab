/*
Purpose: Run SAS programs from this repo in SAS OnDemand and save each log
         under results/logs/ at the same path as its program, for the CI
         log check (ci/check_sas_logs.py).
Inputs:  The repo in your SAS OnDemand home folder as
         sas-modernization-lab (put there by get_repo.sas). Change LAB_DIR
         below if it is elsewhere.
Outputs: results/logs/<path of program>.log for each program that was run,
         for example results/logs/study/examples/e17_stack_monthly_files.log.
Usage:   Open this file in SAS Studio and submit it. As written it runs every
         study example (study/examples/eNN_*.sas). To run fewer, or a test,
         replace the last line, for example:
           %save_log(study/examples/e17_stack_monthly_files)
           %save_log(tests/test_validate_ds)
         Then submit zip_results.sas, download the zip and unzip it at the
         top of your clone (steps: README.md). The pre-commit hook replaces
         your home path in the logs with ~.
*/
%let LAB_DIR = %sysget(HOME)/sas-modernization-lab;
/* pipeline_config.sas and the tests find the repo through PROJECT_ROOT. */
options set=PROJECT_ROOT="&LAB_DIR.";

/* Create each missing folder of a path relative to LAB_DIR, like mkdir -p. */
%macro save_logs_mkdirs(path);
  %local i seg parent rc;
  %let parent = &LAB_DIR.;
  %do i = 1 %to %sysfunc(countw(&path., /));
    %let seg = %scan(&path., &i., /);
    %if not %sysfunc(fileexist(&parent./&seg.)) %then
      %let rc = %sysfunc(dcreate(&seg., &parent.));
    %let parent = &parent./&seg.;
  %end;
%mend save_logs_mkdirs;

/* Run one program, path relative to the repo and without .sas. */
%macro save_log(program);
  %local name folder;
  %let name = %scan(&program., -1, /);
  %if %length(&name.) < %length(&program.) %then
    %let folder = %substr(&program., 1, %eval(%length(&program.) - %length(&name.) - 1));
  %save_logs_mkdirs(results/logs/&folder.)
  proc printto log="&LAB_DIR./results/logs/&program..log" new; run;
  %include "&LAB_DIR./&program..sas";
  proc printto; run;
  /* e04 sets MISSING=W; put the default back so the next program starts clean. */
  options missing='.';
%mend save_log;

/* Run every eNN_*.sas program in one folder of the repo. */
%macro save_all_logs(folder=study/examples);
  %local fref rc did i name;
  %let fref = exdir;
  %let rc = %sysfunc(filename(fref, &LAB_DIR./&folder.));
  %let did = %sysfunc(dopen(&fref.));
  %if &did. = 0 %then %do;
    %put %str(E)RROR: [save_logs] Cannot open &LAB_DIR./&folder.. Set LAB_DIR at the top of this file.;
    %return;
  %end;
  %do i = 1 %to %sysfunc(dnum(&did.));
    %let name = %sysfunc(dread(&did., &i.));
    %if %sysfunc(prxmatch(/^e\d\d_\w+\.sas$/, &name.)) %then
      %save_log(&folder./%scan(&name., 1, .));
  %end;
  %let rc = %sysfunc(dclose(&did.));
  %let rc = %sysfunc(filename(fref));
  %put NOTE: [save_logs] Done. Logs are in &LAB_DIR./results/logs/&folder.. Next: zip_results.sas.;
%mend save_all_logs;

%save_all_logs()
