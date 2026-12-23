# 08. Performance Tuning

**Point:** most SAS speed-ups come from reading less data, sorting less, and pushing work to
the database. Measure first with `FULLSTIMER`, then change one thing at a time.

## Must Know

- **Read less:** `KEEP=`/`DROP=` and `WHERE=` as dataset options on the *input*, so fewer
  columns and rows enter the PDV.
- **`WHERE` vs. subsetting `IF`:** `WHERE` filters before rows reach the PDV and can use an
  index; `IF` runs after the row is read. `IF` is needed only for variables created in the step.
- **Indexes:** help when you select a small share of rows by the indexed key, or for
  `BY` without a sort. Little help when you read most of the table. `options msglevel=i;` writes
  a NOTE when an index is used.
- **Sorting:** avoid re-sorting; `PROC SORT ... PRESORTED` checks first; hash lookups avoid
  sorting the large table.
- **`PROC SQL _METHOD`:** prints the plan SAS chose, for example `sqxjm` (sort-merge join),
  `sqxjhsh` (hash join), `sqxjndx` (index join), `sqxsort`. Use it to explain a slow join.
- **Pass-through vs. implicit SQL:** with a database libname, implicit SQL may pull rows into
  SAS before joining. Explicit pass-through (`connect to db2 ...; select * from connection to db2 (...)`)
  runs the query in the database. `options sastrace=',,,d' sastraceloc=saslog;` shows what was sent.
- **Database side (for example DB2):** `EXPLAIN` shows the access path; a job that suddenly
  slows down often has stale statistics (`RUNSTATS`), a changed plan, or data skew.
- `COMPRESS=BINARY` saves space for wide numeric data, but costs CPU; check the NOTE on the
  compression percentage.

```sas
options msglevel=i fullstimer;
proc sql _method;
  create table work.j as
  select a.name, b.height
  from sashelp.class a inner join sashelp.class b
    on a.name = b.name;
quit;
```

## The Trap

Adding an index and assuming it is used. Confirm with `MSGLEVEL=I` or `_METHOD`; for a query that
returns most rows, SAS will (correctly) ignore it.

## In This Repo

- [`pipeline_config.sas`](../../src/pipeline/pipeline_config.sas) sets `fullstimer` and
  `compress=no`. It used to compress every dataset, which made these small ones larger. When would
  you turn it on?
- [`clean_bronze_to_silver.sas`](../../src/pipeline/clean_bronze_to_silver.sas): hash lookup instead of sort-merge.
- The indexed vs. unindexed `_METHOD` comparison is part of
  [Build 4](../exercises/build_4_module_a.md).

## Check Yourself

1. A 40-minute DB2 job now takes 3 hours. What do you check first?
2. `WHERE` vs. `IF`: which can use an index, and why?
3. What does `_METHOD` show, and how would you use it to justify a change?

## References

- [sas-code-examples SQL Procedure](https://github.com/sahithisarvepalli/sas-code-examples/tree/HEAD/By%20Syntax/SQL%20Procedure)
- [SAS-Tutorials, How to work with big files](https://github.com/sahithisarvepalli/SAS-Tutorials/blob/HEAD/SAS%20UE%20-%20How%20to%20work%20with%20big%20files.md)

## Still Shaky

-
