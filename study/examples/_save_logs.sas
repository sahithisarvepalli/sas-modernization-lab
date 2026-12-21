/*
Purpose: Run SAS programs from this repo in SAS OnDemand and save each log
         next to its program, with the same name and a .log extension, for
         the CI log check (scripts/check_sas_logs.py).
Inputs:  The repo in your SAS OnDemand home folder as
         sas-modernization-lab (put there by _get_repo.sas). Change LAB_DIR
         below if it is elsewhere.
Outputs: <program>.log beside each <program>.sas that was run.
Usage:   Open this file in SAS Studio and submit it. As written it runs every
         study example (study/examples/eNN_*.sas). To run fewer, replace the
         last line, for example:
           %save_log(study/examples/e17_stack_monthly_files)
           %save_log(tests/sas/test_validate_ds)
         Then download the new .log files into the same folders in your clone
         and commit each one with its .sas file. The pre-commit hook replaces
         your home path in the logs with ~.
*/
%let LAB_DIR = %sysget(HOME)/sas-modernization-lab;
/* Stage 00 and tests/sas find the repo through PROJECT_ROOT. */
options set=PROJECT_ROOT="&LAB_DIR.";

/* Run one program, path relative to the repo and without .sas. */
%macro save_log(program);
  proc printto log="&LAB_DIR./&program..log" new; run;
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
  %put NOTE: [save_logs] Done. Download the .log files from &LAB_DIR./&folder..;
%mend save_all_logs;

%save_all_logs()
