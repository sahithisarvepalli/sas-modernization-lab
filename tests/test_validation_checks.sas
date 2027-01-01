/*
Purpose: Exercise the data checks that stop the pipeline: %validate_none,
         %validate_key, %validate_header and %validate_no_errors. Each gets good
         and bad data, and prints PASS or FAIL for each case.
Inputs:  src/macros/validation.sas, found through the PROJECT_ROOT
         environment variable. Makes its own WORK tables and CSV files.
Outputs: One "NOTE: [test_validation_checks] PASS ..." line per case, or an ERROR
         line with FAIL. The last case stops the program on purpose.
Usage:   make sas-run PROGRAMS=tests/test_validation_checks.sas, on your computer.
         By hand: see tests/test_validate_ds.sas; the steps are the same.
EXPECT-LOG: 12 NOTE [test_validation_checks] PASS
EXPECT-LOG: 2 WARNING [validate_none]
EXPECT-LOG: 3 WARNING [validate_key]
EXPECT-LOG: 2 WARNING [validate_header]
EXPECT-LOG: 1 WARNING [validate_no_errors]
EXPECT-LOG: 1 ERROR [validate_key]
EXPECT-LOG: 1 ERROR ABORT CANCEL
*/
%include "%sysget(PROJECT_ROOT)/src/macros/validation.sas";

%macro expect(case=, status=);
  %if &VALIDATE_DS_STATUS. = &status. %then
    %put NOTE: [test_validation_checks] PASS &case.: status=&status.;
  %else
    %put %str(E)RROR: [test_validation_checks] FAIL &case.: expected &status., got &VALIDATE_DS_STATUS.;
%mend expect;

/* E3 is there twice, as a rehire is: same employee, other hire date. */
data work.tc_staff;
  input id $ hired :date9. hours;
  format hired date9.;
datalines;
E1 01JAN2020 160
E2 01FEB2021 0
E3 01MAR2019 150
E3 01APR2024 80
;
run;

/* 1 and 2. A condition that no row meets, and one that a missing value meets. */
%validate_none(ds=work.tc_staff, where=hours < 0 or hours > 744, mode=WARN, label=case 1 hours)
%expect(case=1 zero hours are allowed, status=PASS)

data work.tc_gap;
  set work.tc_staff;
  if id = 'E2' then hours = .;
run;
%validate_none(ds=work.tc_gap, where=hours < 0 or hours > 744, mode=WARN, label=case 2 hours)
%expect(case=2 missing hours are caught, status=WARN)

/* 3. Commas inside brackets and a regular expression reach PROC SQL unchanged. */
%validate_none(ds=work.tc_staff, mode=WARN, label=case 3 pattern,
  where=not prxmatch('/^[A-Z]{1}[0-9]{1}$/', strip(id)) or id in ('E3', 'E9'))
%expect(case=3 condition with commas, status=WARN)

/* 4 to 7. Keys: repeated, unique with two variables, and missing. */
%validate_key(ds=work.tc_staff, key=id, mode=WARN, label=case 4 rehire)
%expect(case=4 employee with two rows, status=WARN)

%validate_key(ds=work.tc_staff, key=id hired, mode=WARN, label=case 5 two variables)
%expect(case=5 two-variable key is unique, status=PASS)

data work.tc_blank;
  set work.tc_staff;
  where id ne 'E3';
  if id = 'E1' then id = ' ';
run;
%validate_key(ds=work.tc_blank, key=id, mode=WARN, label=case 6 blank key)
%expect(case=6 one blank key, status=WARN)

data work.tc_same;
  set work.tc_staff work.tc_staff;
run;
%validate_key(ds=work.tc_same, key=id hired, mode=WARN, label=case 7 same rows twice)
%expect(case=7 repeated two-variable key, status=WARN)

/* 8 to 10. CSV headers. Case 8 has a Windows line end and other letter case. */
%let tc_dir = %sysfunc(pathname(work));
data _null_;
  file "&tc_dir./tc_good.csv" termstr=crlf;
  put 'Employee_ID,Hours,Status';
  put 'E1,160,ACTIVE';
run;
data _null_;
  file "&tc_dir./tc_moved.csv";
  put 'EMPLOYEE_ID,STATUS,HOURS';
  put 'E1,ACTIVE,160';
run;
%validate_header(file=&tc_dir./tc_good.csv, expected=EMPLOYEE_ID HOURS
  STATUS, mode=WARN, label=case 8 header)
%expect(case=8 same columns, status=PASS)

%validate_header(file=&tc_dir./tc_moved.csv, expected=EMPLOYEE_ID HOURS STATUS, mode=WARN,
  label=case 9 header)
%expect(case=9 columns in another order, status=WARN)

%validate_header(file=&tc_dir./tc_none.csv, expected=EMPLOYEE_ID HOURS STATUS, mode=WARN,
  label=case 10 header)
%expect(case=10 no such file, status=WARN)

/* 11 and 12. SYSCC: 4 is only a warning; 1012 is what a failed step leaves. */
%let syscc = 4;
%validate_no_errors(mode=WARN, label=case 11 warnings only)
%expect(case=11 a warning is not an error, status=PASS)

%let syscc = 1012;
%validate_no_errors(mode=WARN, label=case 12 after an error)
%expect(case=12 an earlier error is caught, status=WARN)
%let syscc = 0;

/* 13. The default mode stops the program. */
%put NOTE: [test_validation_checks] case 13: the next line is an expected ERROR and the program stops.;
%validate_key(ds=work.tc_staff, key=id, label=case 13 rehire)
%put %str(E)RROR: [test_validation_checks] FAIL case 13: the program should have stopped before this line.;
