# Debug Drills

Seven broken snippets. For each one: predict the log, find the bug, write the fix, then check
[answers.md](answers.md). Drills 1 to 6 use `SASHELP` data so they run anywhere. Drill 7 is from
this repo's own code.

The log excerpts are typical wording; exact text varies by SAS release.

## Drill 1: The Total That Will Not Add Up

```sas
data work.totals;
  set sashelp.class;
  running = running + weight;
run;
```

Log: `NOTE: Variable running is uninitialized.` and `NOTE: Missing values were generated as a
result of performing an operation on missing values.` Every `running` value is missing.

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

## Drill 7: From This Repo (Stage 01)

[`sas_code/01_data_ingestion.sas`](../../sas_code/01_data_ingestion.sas), around line 62:

```sas
%if %eval(&_bad_ids. > 0) %then
  %AUDIT_LOG(step=01_VALIDATE_EMP_ID, status=WARN, records=&_bad_ids.,
             msg=%str(&_bad_ids. EMPLOYEE_IDs fail format check /^[A-Z]{2}[0-9]{7}$/));
%else
  %AUDIT_LOG(step=01_VALIDATE_EMP_ID, status=SUCCESS,
             msg=All EMPLOYEE_IDs match the required format);
```

This is open code, not inside a `%macro`. What does SAS require for `%IF` in open code, and how
many other places in stages 01 and 02 have the same pattern? (No log given: this has not been
run from the repo. Work it out from the rules.)
