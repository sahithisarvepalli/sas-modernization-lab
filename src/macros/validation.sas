/*
Purpose: The checks for the whole repo. mode=ABORT stops the program; mode=WARN
         logs a WARNING and carries on.
           %validate_ds         the dataset or view exists, row count inside min/max
           %validate_none       no row meets a condition that marks bad data
           %validate_key        the key is never missing and never repeated
           %validate_header     a CSV file is there and has the expected columns
           %validate_no_errors  SAS has reported no error so far (SYSCC)
Inputs:  ds=     dataset or view name (required)
         min=    lowest allowed row count (default 1)
         max=    highest allowed row count; blank means no upper limit
         where=  %validate_none: the condition, as in a PROC SQL WHERE clause
         key=    %validate_key: one or more variables, separated by blanks
         file=, expected=  %validate_header: the path, and the column names in
                 order, separated by blanks
         mode=   ABORT (default) or WARN, any case; anything else is an error
         label=  name used in messages (default: ds)
Outputs: VALIDATE_DS_STATUS (global): PASS, WARN or FAIL.
         VALIDATE_DS_NOBS (global): the row count, or . when not counted.
         A NOTE on pass; a WARNING (mode=WARN) or an ERROR (mode=ABORT) on a
         problem. When pipeline_config.sas's %AUDIT_LOG exists, one audit record too.
Usage:   %validate_ds(ds=SILVER.hr_payroll_clean, min=1, label=Payroll)
         %validate_ds(ds=work.claims_v, min=10, max=500, mode=WARN)
         %validate_none(ds=work.claims, where=paid_amt < 0, label=Negative claims)
         %validate_key(ds=work.claims, key=claim_id line_no, label=Claims)

What each kind of input does in %validate_ds:
  table          counts with ATTRN(NLOBS), which skips rows marked deleted
  view           NLOBS is -1 for a view, so it counts with PROC SQL COUNT(*);
                 that runs the view's query once
  missing ds     a problem: "does not exist" (FAIL or WARN, by mode)
  locked/unreadable table   a problem: "cannot be opened"
*/
/* A wrong mode= is a bug in the caller, so it always stops. */
%macro _validation_mode(check=, mode=);
  %if %upcase(&mode.) ne ABORT and %upcase(&mode.) ne WARN %then %do;
    %put %str(E)RROR: [&check.] mode= must be ABORT or WARN, got [&mode.].;
    %abort cancel;
  %end;
%mend _validation_mode;

/* Report one check: a blank problem= is a pass. */
%macro _validation_result(check=, label=, problem=, detail=, mode=, records=.);
  %local audit_status;
  %global VALIDATE_DS_STATUS;

  %if %length(%superq(problem)) = 0 %then %do;
    %let VALIDATE_DS_STATUS = PASS;
    %put NOTE: [&check.] PASS &label.: &detail.;
    %if %sysmacexist(AUDIT_LOG) %then
      %AUDIT_LOG(step=%str(VALIDATE: &label.), status=SUCCESS, records=&records.,
                 msg=&detail., echo=NO);
    %return;
  %end;

  %if %upcase(&mode.) = WARN %then %let audit_status = WARN;
  %else %let audit_status = ERROR;
  %if %sysmacexist(AUDIT_LOG) %then
    %AUDIT_LOG(step=%str(VALIDATE: &label.), status=&audit_status.,
               records=&records., msg=%superq(problem), echo=NO);

  %if &audit_status. = WARN %then %do;
    %let VALIDATE_DS_STATUS = WARN;
    %put %str(W)ARNING: [&check.] &label.: &problem.;
  %end;
  %else %do;
    %let VALIDATE_DS_STATUS = FAIL;
    %put %str(E)RROR: [&check.] &label.: &problem.;
    /* CANCEL stops the submitted program and keeps the session (SAS Studio). */
    %abort cancel;
  %end;
%mend _validation_result;

%macro validate_ds(ds=, min=1, max=, mode=ABORT, label=);
  %local dsid nobs rc problem;
  %global VALIDATE_DS_STATUS VALIDATE_DS_NOBS;
  %let VALIDATE_DS_STATUS = FAIL;
  %let VALIDATE_DS_NOBS = .;
  %let problem = ;
  %if %length(&label.) = 0 %then %let label = &ds.;

  /* A wrong call is a bug in the caller, so it always stops, whatever mode=. */
  %if %length(&ds.) = 0 %then %do;
    %put %str(E)RROR: [validate_ds] ds= is required.;
    %abort cancel;
  %end;
  %_validation_mode(check=validate_ds, mode=&mode.)

  %if not %sysfunc(exist(&ds.)) and not %sysfunc(exist(&ds., VIEW)) %then
    %let problem = &ds. does not exist.;
  %else %do;
    %let dsid = %sysfunc(open(&ds.));
    %if &dsid. = 0 %then
      %let problem = &ds. exists but cannot be opened.;
    %else %do;
      %let nobs = %sysfunc(attrn(&dsid., nlobs));
      /* Close before anything else runs, on every path. */
      %let rc = %sysfunc(close(&dsid.));
      %if &nobs. = -1 %then %do;
        proc sql noprint;
          /* format=20.: the default BEST8. turns 100,000,000 into 1E8. */
          select count(*) format=20. into :nobs trimmed from &ds.;
        quit;
      %end;
      %let VALIDATE_DS_NOBS = &nobs.;
      %if &nobs. < &min. %then
        %let problem = &nobs. row(s) is below min=&min..;
      %else %if %length(&max.) > 0 %then %do;
        %if &nobs. > &max. %then
          %let problem = &nobs. row(s) is above max=&max..;
      %end;
    %end;
  %end;

  %_validation_result(check=validate_ds, label=&label., problem=%superq(problem),
                      detail=&nobs. row(s)., mode=&mode., records=&VALIDATE_DS_NOBS.)
%mend validate_ds;

/* Bad rows, found by a condition. Several conditions make several calls, so
   that each message says which rule failed.
   REMEMBER: commas inside brackets do not end a macro argument, so
   where=missing(A) or B not in (1, 2) needs no %STR. */
%macro validate_none(ds=, where=, mode=ABORT, label=);
  %local bad problem;
  %_validation_mode(check=validate_none, mode=&mode.)
  proc sql noprint;
    select count(*) format=20. into :bad trimmed from &ds. where &where.;
  quit;
  /* Still blank when the query itself failed: that must not pass. */
  %if %length(&bad.) = 0 %then %let problem = could not be checked, see the messages above.;
  %else %if &bad. > 0 %then %let problem = &bad. row(s).;
  %_validation_result(check=validate_none, label=&label., problem=%superq(problem),
                      detail=none found., mode=&mode., records=&bad.)
%mend validate_none;

%macro validate_key(ds=, key=, mode=ABORT, label=);
  %local key_sql missing_n repeated_n problem;
  %_validation_mode(check=validate_key, mode=&mode.)
  %if %length(&label.) = 0 %then %let label = &ds.;
  %let key_sql = %sysfunc(translate(%sysfunc(compbl(&key.)), %str(,), %str( )));
  /* REMEMBER: in PROC SQL, CMISS with one argument writes a WARNING, because it
     looks like a summary function. The constant 1 is never missing; it is only
     there as a second argument. */
  proc sql noprint;
    select count(*) format=20. into :missing_n trimmed
      from &ds. where cmiss(&key_sql., 1) > 0;
    select count(*) format=20. into :repeated_n trimmed
      from (select &key_sql., count(*) as key_rows from &ds. group by &key_sql.)
      where key_rows > 1;
  quit;
  %if %length(&missing_n.) = 0 or %length(&repeated_n.) = 0 %then
    %let problem = key &key. could not be checked, see the messages above.;
  %else %if &missing_n. > 0 or &repeated_n. > 0 %then
    %let problem = key &key. is missing in &missing_n. row(s) and repeated for &repeated_n. value(s).;
  %_validation_result(check=validate_key, label=&label., problem=%superq(problem),
                      detail=key &key. is unique., mode=&mode., records=&repeated_n.)
%mend validate_key;

/* A DATA step reads a CSV by position. This check stops a file whose columns
   were added, dropped or moved, before values land in the wrong variable. */
%macro validate_header(file=, expected=, mode=ABORT, label=);
  %local header_ok problem;
  %_validation_mode(check=validate_header, mode=&mode.)
  %let header_ok = 0;
  %if not %sysfunc(fileexist(&file.)) %then %let problem = the file does not exist.;
  %else %do;
    data _null_;
      length line expected $ 2000;
      infile "&file." obs=1 truncover lrecl=32767;
      input line $char2000.;
      line     = compbl(translate(upcase(compress(line, '0D'x)), ' ', ','));
      /* SYMGET, because a quoted "&expected." over 262 characters gives a WARNING. */
      expected = symget('expected');
      expected = compbl(upcase(expected));
      call symputx('header_ok', left(line) = left(expected), 'L');
    run;
    %if &header_ok. = 0 %then %let problem = the columns are not the expected ones.;
  %end;
  %_validation_result(check=validate_header, label=&label., problem=%superq(problem),
                      detail=columns as expected., mode=&mode.)
%mend validate_header;

/* REMEMBER: SAS carries on with the next step after an ERROR, and an old copy of
   the dataset may still be there. SYSCC keeps the worst return code of the
   session: 0 is clean, 4 is a warning, more is an error. */
%macro validate_no_errors(mode=ABORT, label=);
  %local problem;
  %_validation_mode(check=validate_no_errors, mode=&mode.)
  %if &syscc. > 4 %then %let problem = SAS reported an error earlier (SYSCC=&syscc.).;
  %_validation_result(check=validate_no_errors, label=&label., problem=%superq(problem),
                      detail=no SAS errors., mode=&mode.)
%mend validate_no_errors;
