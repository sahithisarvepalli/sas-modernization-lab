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

`NODUPRECS` is not "dedup by key". In
[my-learning-hub `sas/data_cleaning.md`](https://github.com/sahithisarvepalli/my-learning-hub/blob/HEAD/sas/data_cleaning.md),
`proc sort noduprecs; by claim_id;` is mapped to `drop_duplicates(subset=['claim_id'])`. The
pandas call matches `NODUPKEY`; `NODUPRECS` matches `drop_duplicates()` on all columns (and
only for adjacent rows).

## In This Repo

- [`02_data_cleaning.sas`](../../sas_code/02_data_cleaning.sas): `if last.HIRE_DATE;` keeps the
  last record per employee and hire date.
- Same file: `proc sort data=SILVER.plan_enrollments_clean noduprecs;`. Question for you: is
  that meant to remove exact duplicates, or one row per key? Would `DUPOUT=` help the audit?

## Interview Questions

1. Difference between `NODUPKEY` and `NODUPRECS`? When does `NODUPRECS` miss duplicates?
2. With `by a b;`, when is `FIRST.b` 1 even though `b` did not change?
3. How do you keep the latest record per member without a second sort?

## References

- [SAS-Tutorials `create_running_total_by_group.sas`](https://github.com/sahithisarvepalli/SAS-Tutorials/blob/HEAD/create_running_total_by_group.sas)
- [sas-code-examples SORT Procedure](https://github.com/sahithisarvepalli/sas-code-examples/tree/HEAD/By%20Syntax/SORT%20Procedure) (examples 3, 5, 6 cover dedup)

## Still Shaky

-
