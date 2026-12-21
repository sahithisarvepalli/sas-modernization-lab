# Debug Drills

Fourteen broken snippets. For each one: predict the log, find the bug, write the fix, then check
[answers.md](answers.md). Drills 1 to 6 and 8 to 14 use `SASHELP` data or build their own, so they
run anywhere. Drill 7 is from this repo's own code. Each answer links the worked example in
[`../examples/`](../examples/) that covers the same topic.

The log excerpts are typical wording; exact text varies by SAS release.

## Drill 1: The Total That Will Not Add Up

```sas
data work.totals;
  set sashelp.class;
  running = running + weight;
run;
```

Log: `NOTE: Missing values were generated as a result of performing an operation on missing
values.` Every `running` value is missing. (There is no "uninitialized" NOTE: `running` is
assigned in the step, so SAS treats it as initialized.)

## Drill 2: The Merge That Ran Clean

```sas
data work.a; input id x; datalines;
1 10
1 11
2 20
;
data work.b; input id y; datalines;
1 100
1 101
2 200
;
data work.ab; merge work.a work.b; by id; run;
```

Log: `NOTE: MERGE statement has more than one data set with repeats of BY values.`
The job "worked". What is wrong with the output for `id=1`, and what did the author probably want?

## Drill 3: Filter on a New Variable

```sas
data work.teens;
  set sashelp.class;
  where age_group = 'TEEN';
  if age >= 13 then age_group = 'TEEN';
run;
```

Log: `ERROR: Variable age_group is not on file SASHELP.CLASS.`

## Drill 4: The Loop That Runs Once

```sas
%macro inner;
  %do i = 1 %to 2;
    %put NOTE: inner &i;
  %end;
%mend inner;

%macro outer;
  %do i = 1 %to 3;
    %put NOTE: outer &i;
    %inner
  %end;
%mend outer;
%outer
```

Expected three outer iterations; the log shows `outer 1` only. Turn on `MLOGIC` and explain why.

## Drill 5: The Comma in the Message

```sas
%macro log_it(step=, msg=);
  %put NOTE: [&step] &msg;
%mend log_it;
%log_it(step=LOAD, msg=Loaded 500 rows, 2 rejected)
```

Log: `ERROR: More positional parameters found than defined.`

## Drill 6: Same-Step Macro Variable

```sas
data _null_;
  set sashelp.class end=last;
  if last then call symputx('n_rows', _n_);
  if last then put "Rows: &n_rows";
run;
```

Log (fresh session): `WARNING: Apparent symbolic reference N_ROWS not resolved.`

## Drill 7: From This Repo (Ingest Program)

[`src/pipeline/ingest_raw_to_bronze.sas`](../../src/pipeline/ingest_raw_to_bronze.sas), around line 62:

```sas
%if %eval(&_bad_ids. > 0) %then
  %AUDIT_LOG(step=BRONZE_VALIDATE_EMP_ID, status=WARN, records=&_bad_ids.,
             msg=%str(&_bad_ids. EMPLOYEE_IDs fail format check /^[A-Z]{2}[0-9]{7}$/));
%else
  %AUDIT_LOG(step=BRONZE_VALIDATE_EMP_ID, status=SUCCESS,
             msg=All EMPLOYEE_IDs match the required format);
```

This is open code, not inside a `%macro`. What does SAS require for `%IF` in open code, and how
many other places in the ingest and clean programs have the same pattern? (No log given: this has not been
run from the repo. Work it out from the rules.)

## Drill 8: BY Without a Sort

```sas
data work.first_by_origin;
  set sashelp.cars;
  by origin;
  if first.origin;
run;
```

Log: `ERROR: BY variables are not properly sorted on data set SASHELP.CARS.` followed by a dump
of the row where it stopped, and `WARNING: The data set WORK.FIRST_BY_ORIGIN may be incomplete.`

## Drill 9: The Quiet Conversion

```sas
data work.ids;
  set sashelp.class(obs=3);
  student_id = 1000 + _n_;
  id_txt = 'S' || student_id;
run;
```

Log: `NOTE: Numeric values have been converted to character values at the places given by:
(Line):(Column).` The step ran. Print `id_txt`: what does it hold, and why?

## Drill 10: The Plan Code That Lost a Letter

```sas
data work.jan; plan_cd = 'PPO';  run;
data work.feb; plan_cd = 'HDHP'; run;
data work.both;
  set work.jan work.feb;
run;
```

Log: `WARNING: Multiple lengths were specified for the variable plan_cd by input data set(s).
This can cause truncation of data.` What is `plan_cd` on the second row?

## Drill 11: A Rate of 2.5

```sas
%let rate = 2.5;
%let next_rate = %eval(&rate + 0.5);
%put NOTE: next rate is &next_rate;
```

Log: `ERROR: A character operand was found in the %EVAL function or %IF condition where a
numeric operand is required. The condition was: 2.5 + 0.5`

## Drill 12: The Title That Shows an Ampersand

```sas
%macro claims_title(year=);
  title "Claims for &yr";
  title2 'Year &year';
%mend claims_title;
%claims_title(year=2025)
proc print data=sashelp.class(obs=2); run;
```

Log: `WARNING: Apparent symbolic reference YR not resolved.` The output's titles read
`Claims for &yr` and `Year &year`. Two bugs, one warning: why is there no warning for the
second?

## Drill 13: The Session That Stopped Answering

```sas
%macro note(msg=);
  %put NOTE: &msg;
%mend note;
%note(msg=Member's file loaded)
proc print data=sashelp.class(obs=2); run;
```

Log: nothing after the macro call. No NOTE, no PROC PRINT output, and SAS Studio keeps showing
the program as running. What happened, and how do you get the session back?

## Drill 14: The Lookup That Failed at Run Time

```sas
data work.names;
  set sashelp.class(keep=name obs=5);
run;

data work.with_age;
  if _n_ = 1 then do;
    declare hash h(dataset: 'sashelp.class');
    h.defineKey('name');
    h.defineData('age');
    h.defineDone();
  end;
  set work.names;
  rc = h.find();
run;
```

Log: `ERROR: Undeclared data symbol Age for hash object at line ... column ...` and
`ERROR: DATA STEP Component Object failure. Aborted during the EXECUTION phase.`
