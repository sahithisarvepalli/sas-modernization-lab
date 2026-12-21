/*
Purpose: One dataset check for the whole repo: the dataset (or view) exists and
         its row count is inside min/max. mode=ABORT stops the program;
         mode=WARN logs and carries on. Replaces %validate_dataset and is
         called by %ASSERT_ROWCOUNT in pipeline_config.sas.
Inputs:  ds=     dataset or view name (required)
         min=    lowest allowed row count (default 1)
         max=    highest allowed row count; blank means no upper limit
         mode=   ABORT (default) or WARN, any case; anything else is an error
         label=  name used in messages (default: ds)
Outputs: VALIDATE_DS_STATUS (global): PASS, WARN or FAIL.
         VALIDATE_DS_NOBS (global): the row count, or . when not counted.
         A NOTE on pass; a WARNING (mode=WARN) or an ERROR (mode=ABORT) on a
         problem. When pipeline_config.sas's %AUDIT_LOG exists, one audit record too.
Usage:   %validate_ds(ds=SILVER.hr_payroll_clean, min=1, label=Payroll)
         %validate_ds(ds=work.claims_v, min=10, max=500, mode=WARN)

What each kind of input does:
  table          counts with ATTRN(NLOBS), which skips rows marked deleted
  view           NLOBS is -1 for a view, so it counts with PROC SQL COUNT(*);
                 that runs the view's query once
  missing ds     a problem: "does not exist" (FAIL or WARN, by mode)
  locked/unreadable table   a problem: "cannot be opened"
*/
%macro validate_ds(ds=, min=1, max=, mode=ABORT, label=);
  %local mode_uc dsid nobs rc problem audit_status;
  %global VALIDATE_DS_STATUS VALIDATE_DS_NOBS;
  %let VALIDATE_DS_STATUS = FAIL;
  %let VALIDATE_DS_NOBS = .;
  %let problem = ;
  %let mode_uc = %upcase(&mode.);
  %if %length(&label.) = 0 %then %let label = &ds.;

  /* A wrong call is a bug in the caller, so it always stops, whatever mode=. */
  %if %length(&ds.) = 0 %then %do;
    %put %str(E)RROR: [validate_ds] ds= is required.;
    %abort cancel;
  %end;
  %if &mode_uc. ne ABORT and &mode_uc. ne WARN %then %do;
    %put %str(E)RROR: [validate_ds] mode= must be ABORT or WARN, got [&mode.].;
    %abort cancel;
  %end;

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

  %if %length(&problem.) = 0 %then %do;
    %let VALIDATE_DS_STATUS = PASS;
    %put NOTE: [validate_ds] PASS &label.: &nobs. row(s).;
    %if %sysmacexist(AUDIT_LOG) %then
      %AUDIT_LOG(step=%str(VALIDATE: &label.), status=SUCCESS, records=&nobs.,
                 msg=%str(&nobs. rows within bounds));
    %return;
  %end;

  %if &mode_uc. = WARN %then %let audit_status = WARN;
  %else %let audit_status = ERROR;
  %if %sysmacexist(AUDIT_LOG) %then
    %AUDIT_LOG(step=%str(VALIDATE: &label.), status=&audit_status.,
               records=&VALIDATE_DS_NOBS., msg=%superq(problem));

  %if &mode_uc. = WARN %then %do;
    %let VALIDATE_DS_STATUS = WARN;
    %put %str(W)ARNING: [validate_ds] &label.: &problem.;
  %end;
  %else %do;
    %put %str(E)RROR: [validate_ds] &label.: &problem.;
    /* CANCEL stops the submitted program and keeps the session (SAS Studio). */
    %abort cancel;
  %end;
%mend validate_ds;
