# 04. Macro Variables

**Point:** macro variables are text substitution that happens before the code compiles. Know
the four ways to create them and *when* each value becomes available.

## Must Know

| Method | Runs at | Use for |
| --- | --- | --- |
| `%LET x = value;` | Macro processing, before compile | Constants, parameters |
| `CALL SYMPUTX('x', value);` | DATA step execution | A value computed from data; trims blanks, converts numbers |
| `PROC SQL ... INTO :x trimmed` | SQL execution | Counts, max dates, one value from a query |
| `INTO :list separated by ' '` | SQL execution | A list of values for an `IN` or a loop |
| `INTO :v1-` | SQL execution | A numbered series (`&v1`, `&v2`, ...) plus `&sqlobs` |

- `CALL SYMPUTX` has a third argument for scope: `'G'` global, `'L'` local.
- Indirect references: `&&v&i` resolves `&i` first, then `&v1`.
- A period ends a macro variable name: `&lib..table` gives `lib.table`.
- `%PUT _USER_;` lists user-defined macro variables; `%SYMDEL` removes one.

```sas
proc sql noprint;
  select count(*) into :n_rows trimmed from sashelp.class;
  select distinct name into :names separated by ' ' from sashelp.class where age = 12;
quit;
%put NOTE: &=n_rows &=names;
```

## The Trap

A value set by `CALL SYMPUTX` cannot be used with `&x` in the same DATA step: the step was
already compiled. Use it in the next step, or use `SYMGET('x')` at execution time.

## In This Repo

- [`pipeline_config.sas`](../../src/pipeline/pipeline_config.sas): `%GLOBAL G_...` and
  `G_PIPELINE_RUN_ID` built with nested `%SYSFUNC` calls.
- [`ingest_raw_to_bronze.sas`](../../src/pipeline/ingest_raw_to_bronze.sas): `select count(*) into :_bad_ids trimmed`.
  What is `&_bad_ids` if the table does not exist?

## References

- [sas-code-examples Macro Language 1 and 2](https://github.com/sahithisarvepalli/sas-code-examples/tree/HEAD/By%20Syntax/Macro%20Language)
- [SAS-in-Practice Section 8](https://github.com/sahithisarvepalli/SAS-in-Practice/blob/HEAD/Section%208/SAS%20Section8.sas), "SAS MACROS"

## Still Shaky

-
