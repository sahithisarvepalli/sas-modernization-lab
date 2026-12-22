/*
Purpose: Run SAS programs from this repo in SAS OnDemand and save each log
         under results/logs/ at the same path as its program, for the CI
         log check (ci/check_sas_logs.py).
Inputs:  The repo in your SAS OnDemand home folder as
         sas-modernization-lab (put there by get_repo.sas). Change LAB_DIR
         below if it is elsewhere.
Outputs: results/logs/<path of program>.log for each program that was run,
         for example results/logs/study/examples/e17_stack_monthly_files.log.
Usage:   "make sas-run" on your computer runs programs through this file and
         brings the logs back. By hand, open it in SAS Studio and submit it.
         As written it runs every study example (study/examples/eNN_*.sas). To
         run fewer, or a test, replace the last line, for example:
           %save_log(study/examples/e17_stack_monthly_files)
           %save_log(tests/test_validate_ds)
         Then submit zip_results.sas, download the zip and unzip it at the
         top of your clone (steps: docs/SAS_ONDEMAND.md). The pre-commit hook
         replaces your user ID in the logs.
*/
/* run_on_sas.py sets LAB_DIR and RUN_COMMIT before it includes this file. */
%if not %symexist(LAB_DIR) %then %do;
  %let LAB_DIR = %sysget(HOME)/sas-modernization-lab;
%end;
/* pipeline_config.sas and the tests find the repo through PROJECT_ROOT. */
options set=PROJECT_ROOT="&LAB_DIR.";
/* REMEMBER: NONOTES also hides lines our own code writes with PUT or %PUT if
   they start with NOTE:. A SASPy session may start with it on. */
options notes source;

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

/* Start the log with what ran: the commit, the SAS release and the SHA-256 of
   each file it uses. CI compares the hashes with the files in the repo. Study
   examples use no other file; tests use src/macros/; the pipeline also uses
   src/pipeline/ and data/raw/.
   REMEMBER: a commit ID alone does not prove what ran, because a file edited
   in SAS Studio keeps the same commit. A hash of the file does. */
%macro save_logs_run_info(program);
  data _null_;
    length file line $ 400 commit $ 40;
    commit = 'unknown';
    if symexist('RUN_COMMIT') then commit = symget('RUN_COMMIT');
    file = "&LAB_DIR./.git/HEAD";
    if commit = 'unknown' and fileexist(file) then do;
      /* FILEVAR= opens the file named in FILE, and the next one when it changes. */
      infile git filevar=file truncover;
      input line $400.;
      if line =: 'ref: ' then do;
        file = cats("&LAB_DIR./.git/", substr(line, 6));
        if fileexist(file) then input line $400.;
      end;
      if prxmatch('/^[0-9a-f]{40}\s*$/', line) then commit = line;
    end;
    put "NOTE: [save_log] START &program. commit=" commit "sas=&sysvlong.";
    stop;
  run;
  data _null_;
    length folder $ 40 path path0 $ 400 sha256 $ 64;
    path = "&program..sas";
    path0 = path;
    link print_hash;
    do folder = 'src/macros', 'src/pipeline', 'data/raw';
      if path0 =: 'study/' then leave;
      if folder ne 'src/macros' and not (path0 =: 'src/pipeline/') then continue;
      rc = filename('_src', cats("&LAB_DIR./", folder));
      did = dopen('_src');
      if did > 0 then do;
        do i = 1 to dnum(did);
          path = catx('/', folder, dread(did, i));
          if scan(path, -1, '.') in ('sas', 'csv') and path ne "&program..sas" then link print_hash;
        end;
        rc = dclose(did);
      end;
      rc = filename('_src');
    end;
    stop;
    print_hash:
      sha256 = lowcase(hashing_file('sha256', cats("&LAB_DIR./", path)));
      put 'NOTE: [save_log] SOURCE ' path 'sha256=' sha256;
    return;
  run;
%mend save_logs_run_info;

/* Run one program, path relative to the repo and without .sas. */
%macro save_log(program);
  %local name folder;
  %let name = %scan(&program., -1, /);
  %if %length(&name.) < %length(&program.) %then
    %let folder = %substr(&program., 1, %eval(%length(&program.) - %length(&name.) - 1));
  %save_logs_mkdirs(results/logs/&folder.)
  /* 256 is the widest log line, so long messages are not split over lines. */
  options linesize=256;
  proc printto log="&LAB_DIR./results/logs/&program..log" new; run;
  %save_logs_run_info(&program.)
  %include "&LAB_DIR./&program..sas";
  /* Ends a statement the program left open, or it would swallow PRINTTO. */
  ;
  /* CI fails without this line: the log was cut off. */
  %put NOTE: [save_log] END &program.;
  proc printto; run;
  /* e04 sets MISSING=W; put the default back so the next program starts clean. */
  options missing='.';
%mend save_log;

/* Run every eNN_*.sas program in one folder of the repo. */
%macro save_all_logs(folder=study/examples);
  %local fref rc did i name;
  /* run_on_sas.py calls %save_log itself, one program per submission. */
  %if %symexist(RUN_COMMIT) %then %return;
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
