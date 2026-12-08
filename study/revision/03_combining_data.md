# 03. Combining Data: MERGE, Hash, and SQL Joins

**Point:** three ways to join, each with a cost. Pick by data size, sort state, and whether the
lookup table fits in memory.

## Must Know

| Method | Needs | Strength | Watch out for |
| --- | --- | --- | --- |
| DATA step `MERGE` + `BY` | Both inputs sorted by key | Control with `IN=` flags; one pass | Many-to-many gives only a NOTE and wrong results |
| Hash object | Lookup table fits in memory | No sort of the big table; fast lookups | Memory; must define host variables (`if 0 then set` or `LENGTH`) |
| `PROC SQL` join | Nothing | Many-to-many works as a Cartesian product per key; readable | Can be slower on big unsorted data; check with `_METHOD` |
| Format lookup (`CNTLIN=`) | Key-to-one-value | Very light | Only returns one value |

```sas
data work.matched work.only_a;
  merge work.a (in=ina) work.b (in=inb);
  by id;
  if ina and inb then output work.matched;
  else if ina then output work.only_a;
run;
```

## The Trap

Overlapping non-key variables: in a `MERGE`, the value from the dataset listed last wins,
silently. Rename or drop them.

## In This Repo

- [`02_data_cleaning.sas`](../../sas_code/02_data_cleaning.sas): `h_dept` hash enriches payroll
  with department data without sorting payroll by `DEPT_CODE`. Rewrite it as a `MERGE` on paper
  and list what extra sorts you would need.
- Same file, reference check: `not in (select ...)` subqueries find orphan employees. An
  anti-join (`left join ... where b.id is null`) is the usual alternative.

## Interview Questions

1. When would you choose a hash lookup over `MERGE`? What are its limits?
2. What does SAS do with a many-to-many `MERGE`? How would you detect it?
3. How does `NOT IN` behave if the subquery returns a missing key? (Hint: SAS SQL and DB2 differ.)

## References

- [SAS-Tutorials Base Certification guide](https://github.com/sahithisarvepalli/SAS-Tutorials/blob/HEAD/Base_Certification_Resource_Guide.md), "Combine SAS Data Sets"
- [my-learning-hub `sas/data_cleaning.md`](https://github.com/sahithisarvepalli/my-learning-hub/blob/HEAD/sas/data_cleaning.md), section 10 (merge to pandas)

## Still Shaky

-
