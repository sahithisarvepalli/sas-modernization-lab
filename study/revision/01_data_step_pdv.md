# 01. DATA Step and the PDV

**Point:** every DATA step runs twice in your head: once at compile time (builds the PDV and
descriptor), then once per row at execution time. Most "weird" results come from not knowing
which phase did what.

## Must Know

- **Compile phase:** reads statements, sets each variable's type and length from its first
  appearance, builds the Program Data Vector (PDV). `LENGTH`, `FORMAT`, `RETAIN`, `ARRAY`,
  `KEEP`/`DROP` act here.
- **Execution phase:** one loop per input row. At the top of each loop, variables created by
  assignment are reset to missing; variables read by `SET`/`MERGE`, and `RETAIN`ed ones, are not.
- **Implicit `OUTPUT`** at the end of each loop, unless the step has an explicit `OUTPUT`.
- **Automatic variables:** `_N_` (loop counter, not row number after a subsetting `IF`) and
  `_ERROR_` (1 when a data error happened on this loop). Neither is written to the output.
- `IF 0 THEN SET ds;` reads no rows but puts `ds`'s variables in the PDV at compile time.

```sas
data work.running;
  set sashelp.class;
  retain total_wt 0;          /* kept across loops, starts at 0 */
  total_wt + weight;          /* sum statement: implies RETAIN and ignores missing */
  row = _n_;
run;
```

## The Trap

A variable on the input dataset is overwritten by each `SET`, so `RETAIN` on it does nothing
useful. Create a new variable to carry a value forward.

## In This Repo

- [`src/pipeline/clean_bronze_to_silver.sas`](../../src/pipeline/clean_bronze_to_silver.sas), payroll step:
  `if 0 then set work.dept_master;` before the hash, and `_N_ = 1` to load the hash once.
- Same step: the `put "WARN: ..."` lines. SAS colours only `WARNING:` in the log; `WARN:` is
  plain text. Ask yourself whether that matters for a log scanner.

## Interview Questions

1. What is in the PDV, and when is it reset?
2. Why does `total + x;` work without `RETAIN`, but `total = total + x;` does not?
3. What does `if 0 then set` do, and why does the hash step need it?

## References

- [SAS-in-Practice Section 7](https://github.com/sahithisarvepalli/SAS-in-Practice/blob/HEAD/Section%207/SAS%20Section7.sas): `PUTLOG`, `_N_`, `_ERROR_`
- [sas-code-examples DATA Step](https://github.com/sahithisarvepalli/sas-code-examples/tree/HEAD/By%20Syntax/DATA%20Step)

## Still Shaky

-
