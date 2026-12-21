# Build 1: Read PROJECT_ROOT From the Environment

**Goal:** the pipeline runs from any folder. `pipeline_config.sas` reads the project root from an environment
variable, and the static checker fails if someone hardcodes it again.

**Why it matters:** config hygiene is the first thing a reviewer spots. It also gives you a
short, concrete "I found and fixed this" story. Revision topic:
[04 Macro variables](../revision/04_macro_variables.md).

## Where

- [`src/pipeline/pipeline_config.sas`](../../src/pipeline/pipeline_config.sas): `%let PROJECT_ROOT = /workspaces/sas-modernization-lab;`
- The ingest, clean, ACA-rules and report programs: `%include "/workspaces/sas-modernization-lab/src/pipeline/pipeline_config.sas";`
- [`ci/check_sas_static.py`](../../ci/check_sas_static.py): skips the pipeline programs today.
- [`config/.env.example`](../../config/.env.example)

## Hints

1. `%SYSGET(NAME)` returns an environment variable's value. What happens if it is not set?
   Look at `%SYSFUNC(SYSEXIST(NAME))`.
2. Decide a fallback: stop with a clear message, or default to the dev container path. Write
   down why.
3. The `%include` lines run before `pipeline_config.sas` is loaded, so they cannot use a macro variable that
   `pipeline_config.sas` defines. How else could a stage find `pipeline_config.sas`? (Think: who launches the stage.)
4. In the checker, a second pattern for `%let ... = /` or a quoted absolute path in `%include`.
   Keep the header check limited to `macros/` and `modules/`, but run the path check on all
   `.sas` files.

## Acceptance Criteria

- [ ] No absolute `/workspaces/...` path left in any `.sas` file.
- [ ] `pipeline_config.sas` reads the root from an environment variable and writes a clear `ERROR:` (or a
      documented default) when it is missing.
- [ ] `config/.env.example` documents the variable.
- [ ] `python ci/check_sas_static.py` fails on a test file with a hardcoded root, and
      passes on the repo.
- [ ] README "Running The Pipeline" updated.

**Suggested commit message:** `config: read PROJECT_ROOT from env; static check for hardcoded roots`
