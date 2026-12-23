# 02. BY-Group Processing

**Point:** `BY` gives you `FIRST.var` and `LAST.var` flags so one pass over sorted data can
dedup, count, and total by group. It needs data sorted (or indexed) by the same keys.

## Must Know

- `FIRST.x` is 1 on the first row of each `x` group; `LAST.x` on the last. With several BY
  variables, a change in an outer key also sets `FIRST.`/`LAST.` for the inner keys.
- Running totals: reset on `FIRST.`, output on `LAST.`.
- Data must be sorted by the BY variables, or SAS stops with "BY variables are not properly
  sorted". `NOTSORTED` groups consecutive equal values without requiring a sort.
- `PROC SORT` dedup options:
  - `NODUPKEY` keeps the first row per BY key.
  - `NODUPRECS` (alias `NODUP`) removes a row only if it is identical to the **previous** row
    in every variable. Non-adjacent duplicates survive.
  - `DUPOUT=` captures the removed rows, useful for an audit trail.

```sas
proc sort data=sashelp.class out=work.class; by sex age; run;

data work.age_counts;
  set work.class;
  by sex age;
  if first.age then n_at_age = 0;
  n_at_age + 1;
  if last.age then output;
run;
```

## The Trap

`NODUPRECS` is not "dedup by key". A common mistake is to map
`proc sort noduprecs; by claim_id;` to `drop_duplicates(subset=['claim_id'])`. The
pandas call matches `NODUPKEY`; `NODUPRECS` matches `drop_duplicates()` on all columns (and
only for adjacent rows).

## In This Repo

- [`clean_bronze_to_silver.sas`](../../src/pipeline/clean_bronze_to_silver.sas): `select distinct *` removes
  exact duplicates, then `%validate_key` stops the run if an employee still has two rows. Question for
  you: why not keep the last row with `if last.HIRE_DATE;`? Think of someone who was rehired.
- Example [e03](../examples/e03_latest_coverage_record.sas) keeps the latest row per key with `LAST.`.

## Check Yourself

1. Difference between `NODUPKEY` and `NODUPRECS`? When does `NODUPRECS` miss duplicates?
2. With `by a b;`, when is `FIRST.b` 1 even though `b` did not change?
3. How do you keep the latest record per member without a second sort?

## References

- [SAS-Tutorials `create_running_total_by_group.sas`](https://github.com/sahithisarvepalli/SAS-Tutorials/blob/HEAD/create_running_total_by_group.sas)
- [sas-code-examples SORT Procedure](https://github.com/sahithisarvepalli/sas-code-examples/tree/HEAD/By%20Syntax/SORT%20Procedure) (examples 3, 5, 6 cover dedup)

## Still Shaky

-
