# 09. Validation and Testing

**Point:** prove the output is right, not just that the job ran. Control totals, independent
double programming, and `PROC COMPARE` are the standard tools.

## Must Know

- **Control totals:** row counts and sums at each layer (source, BRONZE, SILVER, GOLD) that
  must reconcile or be explained by documented drops.
- **`PROC COMPARE`:**
  - `BASE=` and `COMPARE=` datasets; `ID key;` matches rows by key (both sorted by it).
  - `CRITERION=` with `METHOD=ABSOLUTE` or `RELATIVE` for numeric tolerance.
  - `OUT=` with `OUTNOEQUAL OUTBASE OUTCOMP OUTDIF` keeps only differing rows.
  - `&SYSINFO` right after the step is a bit code; 0 means identical.
  - `LISTALL` lists rows and variables found in only one dataset.
- **Double programming:** a second person (or a second method, for example SQL vs. DATA step)
  builds the same output independently; `PROC COMPARE` must show no differences.
- **Plausibility checks:** ranges, cross-field rules (end date after start date), and
  period-over-period change limits.
- **Test plan structure:** what is tested, the input, the expected result, the evidence. See the
  [test plan template](../../docs/templates/test_plan.md).

```sas
proc sort data=work.prod;  by id; run;
proc sort data=work.qc;    by id; run;

proc compare base=work.prod compare=work.qc
             out=work.diffs outnoequal outbase outcomp
             criterion=0.01 method=absolute;
  id id;
run;
%put NOTE: PROC COMPARE return code &=sysinfo;
```

## The Trap

`PROC COMPARE` without `ID` compares row 1 to row 1, row 2 to row 2. One extra row at the top
makes everything look different.

## In This Repo

- Built: `%ASSERT_ROWCOUNT`, `%CHECK_NULLS`, and the reference checks in stage 02.
- Not built: any `PROC COMPARE` or double-programming check. The restatement path in
  [Build 7](../exercises/build_7_restatement.md) is the place to add one.
- [my-learning-hub `sql/queries.md`](https://github.com/sahithisarvepalli/my-learning-hub/blob/HEAD/sql/queries.md),
  section 6, lists data-quality checks you could port to `PROC SQL`.

## Interview Questions

1. How do you prove a migrated job produces the same output as the old one?
2. What does `&SYSINFO` tell you after `PROC COMPARE`?
3. Describe a test plan item that caught a defect before production.

## Still Shaky

-
