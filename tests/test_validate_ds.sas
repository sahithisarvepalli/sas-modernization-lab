/*
Purpose: Exercise %validate_ds on a table, a view, a missing dataset, the
         bounds and a bad mode=, and print PASS or FAIL for each case.
Inputs:  src/macros/validation.sas, found through the PROJECT_ROOT
         environment variable. Makes its own WORK tables.
Outputs: One "NOTE: [test_validate_ds] PASS ..." line per case, or an ERROR
         line with FAIL. Three WARNING lines are expected (cases 4, 5 and 6,
         all mode=WARN). Case 8 is last on purpose: it stops the program.
Usage:   make sas-run PROGRAMS=tests/test_validate_ds.sas, on your computer.
         By hand: pull the repo into SAS OnDemand (get_repo.sas), open
         ondemand/save_logs.sas, replace its last line with
           %save_log(tests/test_validate_ds)
         and submit. The log is saved as
         results/logs/tests/test_validate_ds.log; commit it as proof. Case 8 cancels the rest of
         the submission, so submit "proc printto; run;" afterwards to get the
         log back in SAS Studio. Not run in CI: CI has no SAS.
EXPECT-LOG: 3 WARNING [validate_ds]
EXPECT-LOG: 1 ERROR [validate_ds] mode= must be ABORT or WARN
EXPECT-LOG: 1 ERROR ABORT CANCEL
*/
%include "%sysget(PROJECT_ROOT)/src/macros/validation.sas";

%macro expect(case=, status=, nobs=);
  %if &VALIDATE_DS_STATUS. = &status. and &VALIDATE_DS_NOBS. = &nobs. %then
    %put NOTE: [test_validate_ds] PASS &case.: status=&status. nobs=&nobs.;
  %else
    %put %str(E)RROR: [test_validate_ds] FAIL &case.: expected &status./&nobs., got &VALIDATE_DS_STATUS./&VALIDATE_DS_NOBS.;
%mend expect;

data work.tv_claims;
  do claim_id = 1 to 12; output; end;
run;
data work.tv_claims_v / view=work.tv_claims_v;
  set work.tv_claims;
run;
/* Mark 2 rows deleted: NLOBS must not count them. */
data work.tv_claims;
  modify work.tv_claims;
  if claim_id in (11, 12) then remove;
run;

/* 1. Table inside bounds. */
%validate_ds(ds=work.tv_claims, min=10, max=10, label=case 1 table)
%expect(case=1 table counts 10 live rows, status=PASS, nobs=10)

/* 2. View: NLOBS is -1, so the macro counts with PROC SQL. */
%validate_ds(ds=work.tv_claims_v, min=1, label=case 2 view)
%expect(case=2 view, status=PASS, nobs=10)

/* 3. Blank max= means no upper limit. */
%validate_ds(ds=work.tv_claims, min=1, max=, label=case 3 no max)
%expect(case=3 no upper limit, status=PASS, nobs=10)

/* 4 to 6. Problems with mode=WARN: logged as WARNING, the program goes on. */
%validate_ds(ds=work.tv_claims, min=11, mode=warn, label=case 4 below min)
%expect(case=4 below min warns, status=WARN, nobs=10)

%validate_ds(ds=work.tv_claims, min=1, max=5, mode=WARN, label=case 5 above max)
%expect(case=5 above max warns, status=WARN, nobs=10)

%validate_ds(ds=work.no_such_table, mode=WARN, label=case 6 missing)
%expect(case=6 missing dataset warns, status=WARN, nobs=.)

/* 7. A passing ABORT-mode call does not stop anything. */
%validate_ds(ds=work.tv_claims, min=1, label=case 7 abort mode pass)
%expect(case=7 abort mode pass, status=PASS, nobs=10)

/* 8. mode= typo: an ERROR, and the program stops here. */
%put NOTE: [test_validate_ds] case 8: the next line is an expected ERROR and the program stops.;
%validate_ds(ds=work.tv_claims, mode=WARNN, label=case 8 bad mode)
%put %str(E)RROR: [test_validate_ds] FAIL case 8: the program should have stopped before this line.;
