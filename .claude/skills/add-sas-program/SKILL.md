---
name: add-sas-program
description: Use when adding or renaming a SAS pipeline program, macro, module, SAS test or study example in sas-modernization-lab. Says where the file goes, the header it needs, and which lists and docs to update.
---

# Add a SAS Program

## Pick the Place

| Adding | Goes in | Also update |
| --- | --- | --- |
| Pipeline step | `src/pipeline/<verb>_<what>.sas` | `%include` line in `run_pipeline.sas`, table in `src/README.md` |
| Macro | The matching file in `src/macros/`, or a new `<purpose>.sas` | `src/README.md` if it is a new file |
| Module | `src/modules/<module>/main.sas` | `EXPECTED_MODULES` in `ci/check_sas_modules.py` |
| SAS test | `tests/test_<what>.sas` | Table in `tests/README.md` |
| Study example | `study/examples/eNN_<topic>.sas` and `answers/eNN.md` | `study/examples/README.md` |

New required files also go in `ci/check_repo_guardrails.py` and `ci/tests/test_structure.py`.

## Write It

1. Header: `Purpose:`, `Inputs:`, `Outputs:`, `Usage:` (pipeline programs use the
   `PROGRAM`/`PURPOSE`/`INPUTS`/`OUTPUTS` block like their neighbours).
2. Paths only through `%sysget(PROJECT_ROOT)`; include config with
   `%include "%sysget(PROJECT_ROOT)/src/pipeline/pipeline_config.sas";`.
3. Messages that must not match a log search in the source: `%str(E)RROR:`, `%str(W)ARNING:`.
4. Any warning or error the program causes on purpose: `EXPECT-LOG: <count> <ERROR|WARNING> <text>`
   in the header.
5. Study examples: paste the SETUP block by running `python ci/sync_example_setup.py`; never
   edit the copy.
6. Tests: one `NOTE: [test_x] PASS <case>` or `ERROR: [test_x] FAIL <case>` line per case.

## Check

```bash
python ci/check_sas_static.py
make test
```

Then follow `verify-in-sas-ondemand` to get the log.
