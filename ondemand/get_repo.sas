/*
Purpose: Put this repo into your SAS OnDemand home folder straight from
         GitHub, or bring an existing copy up to date. Replaces uploading or
         pasting files one by one. Steps: docs/SAS_ONDEMAND.md.
Inputs:  BRANCH and LAB_DIR below. The repo is public, so no GitHub sign-in
         is needed.
Outputs: The repo in LAB_DIR (default ~/sas-modernization-lab), checked out
         on BRANCH. Ends with NOTE: [get_repo] DONE, or an ERROR: line that
         says what to do.
Usage:   Paste this file once into a new SAS Studio program, save it in your
         home folder as get_repo.sas, and submit it whenever you want the
         latest code.
           BRANCH=main      clones the first time, pulls after that.
           BRANCH=<branch>  tests an open pull request. Delete the LAB_DIR
                            folder first (Server Files and Folders, right
                            click, Delete); a branch is always a fresh clone.
         If a pull stops with an ERROR: line, delete the folder and submit
         again; you get a clean copy.
*/
%let BRANCH  = main;
%let LAB_DIR = %sysget(HOME)/sas-modernization-lab;
%let REPO_URL = https://github.com/sahithisarvepalli/sas-modernization-lab.git;

/* True when PATH is a regular file. FILEEXIST is also true for a folder, and
   INFILE on a folder fails with "Invalid file". */
%macro _is_file(path);
  %local fref did ok;
  %let ok = 0;
  %if %sysfunc(fileexist(&path.)) %then %do;
    %let fref = _gr;
    %if %sysfunc(filename(fref, &path.)) = 0 %then %do;
      %let did = %sysfunc(dopen(&fref.));
      %if &did. > 0 %then %let did = %sysfunc(dclose(&did.));
      %else %let ok = 1;
      %let did = %sysfunc(filename(fref));
    %end;
  %end;
  &ok.
%mend _is_file;

/* REMEMBER: A keyword default such as ref=&BRANCH. is stored as the text
   &BRANCH., not its value. %superq(ref) returns that text unresolved, so
   resolve it with &ref. first. It resolves in the local scope, so a local
   named BRANCH (a parameter or %local) would hide the global BRANCH. */
%macro get_repo(url=&REPO_URL., ref=&BRANCH., dir=&LAB_DIR.);
  %local release pfx rc sha;
  /* Resolve &BRANCH. before the local BRANCH exists, or it finds the local. */
  %let ref = &ref.;
  %local branch;
  %let branch = %superq(ref);
  %if %length(%superq(branch)) = 0 %then %let branch = main;

  /* The Git functions are GITFN_* in SAS 9.4M6 and GIT_* from 9.4M7 and in
     Viya. Calling a name this release lacks fails at compile time, so pick
     the prefix from the release before any step runs. */
  %let release = %scan(%scan(&sysvlong., 2, M), 1, P);
  %if %substr(&sysvlong., 1, 1) = V %then %let pfx = git;
  %else %if %sysevalf(&release. >= 7) %then %let pfx = git;
  %else %let pfx = gitfn;
  %put NOTE: [get_repo] SAS &sysvlong., using &pfx._* Git functions.;

  %if %sysfunc(fileexist(&dir./.git)) %then %do;
    %if %superq(branch) ne main %then %do;
      %put %str(E)RROR: [get_repo] &dir. already exists. To test branch &branch., delete that folder and submit again.;
      %return;
    %end;
    data _null_;
      rc = &pfx._pull("&dir.");
      call symputx('rc', rc, 'L');
    run;
    %if &rc. ne 0 %then %do;
      %put %str(E)RROR: [get_repo] Pull failed (rc=&rc.). Usually saved logs changed files the pull also changes. Delete &dir. and submit again.;
      %return;
    %end;
    %put NOTE: [get_repo] DONE. Pulled main into &dir..;
    %return;
  %end;

  %if %sysfunc(fileexist(&dir.)) %then %do;
    %put %str(E)RROR: [get_repo] &dir. exists but is not a Git copy (uploaded by hand?). Rename or delete it and submit again.;
    %return;
  %end;

  options dlcreatedir;
  data _null_;
    rc = &pfx._clone("&url.", "&dir.");
    call symputx('rc', rc, 'L');
  run;
  %if &rc. ne 0 %then %do;
    %put %str(E)RROR: [get_repo] Clone failed (rc=&rc.). Check the URL, or use the upload steps in docs/SAS_ONDEMAND.md.;
    %return;
  %end;

  %if %superq(branch) ne main %then %do;
    %if &pfx. = gitfn %then %do;
      %put %str(E)RROR: [get_repo] Checking out a branch needs SAS 9.4M7 or later. main is in &dir..;
      %return;
    %end;
    /* A clone has a local main only. Make a local branch at the commit
       origin/<branch> points to, then check it out. The ref is a loose file
       or a line in packed-refs. */
    %let sha =;
    %if %_is_file(&dir./.git/refs/remotes/origin/&branch.) %then %do;
      data _null_;
        length line $ 400;
        infile "&dir./.git/refs/remotes/origin/&branch." truncover;
        input line $400.;
        call symputx('sha', strip(line), 'L');
        stop;
      run;
    %end;
    %if %length(%superq(sha)) = 0 and %sysfunc(fileexist(&dir./.git/packed-refs)) %then %do;
      data _null_;
        length line $ 400;
        infile "&dir./.git/packed-refs" truncover;
        input line $400.;
        if scan(line, 2, ' ') = "refs/remotes/origin/&branch." then do;
          call symputx('sha', scan(line, 1, ' '), 'L');
          stop;
        end;
      run;
    %end;
    %if %length(%superq(sha)) = 0 %then %do;
      %put %str(E)RROR: [get_repo] No branch &branch. on GitHub. Check the name on the pull request page.;
      %return;
    %end;
    data _null_;
      rc = git_branch_new("&dir.", "&sha.", "&branch.", 0);
      if rc = 0 then rc = git_branch_chkout("&dir.", "&branch.");
      call symputx('rc', rc, 'L');
    run;
    %if &rc. ne 0 %then %do;
      %put %str(E)RROR: [get_repo] Checkout of &branch. failed (rc=&rc.). main is in &dir..;
      %return;
    %end;
  %end;
  %put NOTE: [get_repo] DONE. &branch. is in &dir..;
%mend get_repo;

%get_repo()
