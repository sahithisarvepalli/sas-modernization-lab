# 07. Log-Driven Debugging

**Point:** read the log top to bottom, and treat certain NOTEs as errors. Be ready to name the
options you use and a bug you traced with them.

## Must Know

| Option | Shows in the log | Use it to find |
| --- | --- | --- |
| `MPRINT` | The SAS code a macro generated | Syntax errors inside macro-built code |
| `MLOGIC` | Macro start/end, parameter values, each `%IF` result, `%DO` iterations | Wrong branch taken, loop count wrong |
| `SYMBOLGEN` | Each `&var` and what it resolved to | A macro variable with an unexpected value or blanks |
| `MFILE` (with `MPRINT`, `filename mprint`) | Generated code written to a file | Rerunning macro output as plain code |
| `FULLSTIMER` | CPU, real time, memory per step | Slow steps (see topic 08) |

- Turn them off when done: `options nomprint nomlogic nosymbolgen;`. They make logs huge.
- **NOTEs that mean a bug:** "uninitialized", "Missing values were generated",
  "Character values have been converted to numeric", "MERGE statement has more than one data set
  with repeats of BY values", "Invalid data for", "The query requires remerging summary statistics".
- `PUTLOG` (or `PUT`) writes your own messages; `PUT _ALL_;` dumps the PDV for one row.
- `%PUT _USER_;` and `%PUT &=var;` for macro variables.

## The Trap

Grepping only for `ERROR:`. Many data bugs only show as NOTEs, and a step that "ran clean"
can still produce wrong numbers.

## In This Repo

- [`pipeline_config.sas`](../../src/pipeline/pipeline_config.sas) turns on `MPRINT`,
  `MLOGIC`, `SYMBOLGEN`, `FULLSTIMER` for every run. Fine for learning; in production you would
  switch them on per job or per macro. How would you make that a parameter?
- [Debug drills](../debug_drills/drills.md), including drill 7 from this repo's own `ingest_raw_to_bronze.sas`.

## Interview Questions

1. What does each of `MPRINT`, `MLOGIC`, `SYMBOLGEN` print? Give a bug each one finds.
2. Which NOTEs do you treat as errors in a production log check?
3. A batch job ended with return code 0 but the output is wrong. Where do you start?

## References

- [SAS-in-Practice Section 7](https://github.com/sahithisarvepalli/SAS-in-Practice/blob/HEAD/Section%207/SAS%20Section7.sas): syntax, logic, and data errors

## Still Shaky

-
