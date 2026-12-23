# Debug Logging

How to see what the macros do in a run. Tracing is off by default, because it makes the pipeline
log more than twice as long.

## What the Trace Shows

| Search the log for | It shows | Use it to find |
| --- | --- | --- |
| `MPRINT` | The SAS code a macro wrote. Start here | An error inside code that a macro built |
| `MLOGIC` | The parameters, and which `%IF` and `%DO` paths ran | A wrong branch or loop count |
| `SYMBOLGEN` | The value of each macro variable | An empty or unexpected value |

An example from the pipeline log, with all three on:

```text
MLOGIC(ACA_ALE):  Parameter YEAR has value 2024
MPRINT(ACA_ALE):   proc sql;
```

## Trace One Macro in SAS Studio

Put the options around the call, and turn them off again:

```sas
options mprint mlogic symbolgen;
%aca_ale(fte=GOLD.org_monthly_fte, out=work.ale_check, year=2024)
options nomprint nomlogic nosymbolgen;
```

This example needs `src/macros/aca_rules.sas` included and the pipeline run earlier in the same
session. The tests do not read `G_LOG_LVL`, so this is also the way to trace a test.

## Trace the Whole Pipeline

`G_LOG_LVL` in [`pipeline_config.sas`](../src/pipeline/pipeline_config.sas) turns all three on when
it is `DEBUG`, in capitals. `make sas-run` runs only committed code, so use a branch that you never push.

1. Turn it on and run:

   ```bash
   git switch main && git pull
   git switch -c debug/trace
   sed -i '/^%let G_LOG_LVL/s/INFO/DEBUG/' src/pipeline/pipeline_config.sas
   git commit -am "debug: turn on macro tracing"
   make sas-run ARGS=--no-push PROGRAMS=src/pipeline/run_pipeline.sas
   ```

   `--no-push` saves the log on your computer but does not commit or push it.

2. Read `results/logs/src/pipeline/run_pipeline.log`.

3. Go back to normal. This discards the debug log and the branch:

   ```bash
   git restore results/logs/src/pipeline/run_pipeline.log
   git switch main
   git branch -D debug/trace
   ```

[Topic 07](../study/revision/07_log_debugging.md) has more on reading logs.
