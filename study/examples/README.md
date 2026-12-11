# Worked SAS Examples

Runnable examples, one technique each, built on benefits and insurance practice scenarios.
Every example makes its own synthetic data (10 to 60 rows, a few bad on purpose), runs the
technique, checks the result, shows a commented-out broken version with its log message, and
ends with three interview questions. Model answers are in [`answers/`](answers/).

All scenarios are practice scenarios on synthetic data. None of this is employer or client
code, layout or numbers.

## How to Run

1. Copy the repo (or just `study/examples/`) to SAS OnDemand for Academics or any SAS 9.4
   session.
2. Once per session, set the repo root:

   ```sas
   %let PROJECT_ROOT = ~/sas-modernization-lab;
   ```

3. Open an example and submit it. Each one starts with
   `%include "&PROJECT_ROOT./study/examples/_setup.sas";`, which sets quiet options and defines
   two log-only checks:
   - `%EX_ASSERT_ROWS(ds=, min=, max=, label=)`: same parameters as `%ASSERT_ROWCOUNT` in stage
     00, but it writes `PASS` as a NOTE or `FAIL` as an ERROR and never stops the session.
   - `%EX_COMPARE_OK(label=)`: call right after `PROC COMPARE`; it reads `SYSINFO`.
4. Read the log. Each header has an **EXPECTED LOG** line. Anything else is worth a look.

Stage 00 is not included because it hard-codes the dev container path and `%AUDIT_LOG`
writes a file under it. That fix is [Build 1](../exercises/build_1_project_root.md).

These examples have not been run from this repo: CI has no SAS. The static checker
(`python scripts/check_sas_static.py`) covers this folder for header tags, absolute
libnames and shell-execution patterns only.

## File Layout

```text
1. Make the input (DATA step, with bad rows)
2. The technique, with short "why" comments
3. Show the result (small PROC PRINT) and a check (%EX_ASSERT_ROWS or PROC COMPARE)
4. WHAT BREAKS IT: a commented-out broken version and the log message it gives
5. INTERVIEW: 3 questions (answers in answers/eNN.md)
6. MY REAL-WORK LINK: one line for you to fill in
```

## Index

JD skills are from the Accenture Custom Software Engineer JD (SAS Base & Macros).

### Group A: DATA Step Core

| # | Title | Topic | Scenario | JD skill | Questions |
| --- | --- | --- | --- | --- | --- |
| e01 | [What the PDV holds at each step](e01_pdv_compile_vs_execute.sas) | Compile vs execute, `PUT _ALL_`, `_N_`, `_ERROR_`, `IF 0 THEN SET` | Monthly eligibility file | Data manipulation; debugging | [answers](answers/e01.md) |
| e02 | [Running paid-to-date per claimant](e02_running_paid_to_date.sas) | `RETAIN`, sum statement, `FIRST.` reset | Claims payments with reversals | Data manipulation | [answers](answers/e02.md) |
| e03 | [Latest coverage record per member](e03_latest_coverage_record.sas) | `LAST.` vs `NODUPKEY` + `DUPOUT=` vs `NODUPRECS`, tie-breaks | Coverage feed with resends | Data manipulation | [answers](answers/e03.md) |
| e04 | [Premiums with missing months](e04_missing_values_premiums.sas) | Missing propagation, `SUM()` vs `+`, `COALESCE`/`COALESCEC`, `.W`, `CALL MISSING` | Quarterly premiums | Data manipulation | [answers](answers/e04.md) |
| e05 | [Twelve monthly hours: impute and cap](e05_arrays_impute_and_cap.sas) | Arrays, `DIM()`, `_TEMPORARY_` | Payroll hours extract | Data manipulation | [answers](answers/e05.md) |
| e06 | [Wide monthly hours to long and back](e06_transpose_wide_long.sas) | `PROC TRANSPOSE` both ways vs array + `OUTPUT` and `DO UNTIL(LAST.)` | Hours file for a client deliverable | Data manipulation | [answers](answers/e06.md) |
| e07 | [Dates arriving as text](e07_text_dates_intck_intnx.sas) | `ANYDTDTE.`, `??`, `DATESTYLE=`, `INTCK` discrete vs `'C'`, `INTNX` `'b'`/`'e'`/`'s'` | Member DOB and hire dates | Data manipulation | [answers](answers/e07.md) |
| e08 | [Character cleanup of names and IDs](e08_character_cleanup.sas) | `STRIP`, `COMPBL`, `COMPRESS` modifiers, `PRXMATCH`, `PROPCASE`, `CATX` | Member roster | Data manipulation | [answers](answers/e08.md) |
| e09 | [Plan codes to descriptions and age bands](e09_formats_cntlin.sas) | `PROC FORMAT` `VALUE`/`INVALUE`, `CNTLIN=` with OTHER, `PUT` vs `INPUT` | Enrollment decode | Data manipulation; workflow automation | [answers](answers/e09.md) |
| e10 | [Split one feed into valid and reject](e10_split_valid_reject.sas) | Multiple `OUTPUT`, `SELECT`/`WHEN`, reject reasons, `NOBS=` reconcile | Enrollment load | Data manipulation; workflow automation | [answers](answers/e10.md) |

### Planned

| Group | Examples | Topic |
| --- | --- | --- |
| B | e11 to e17 | Combining data: `MERGE`/`IN=`, many-to-many, hash, range joins, stacking |
| C | e18 to e21 | PROC SQL and summaries |
| D | e22 to e29 | Macros |
| E | e30 to e36 | Performance and production |
| F | e37 to e41 | Validation, reporting, and reviewing a junior's program |
| G | Drills 8 to 13 | New debug drills in [`../debug_drills/`](../debug_drills/) |

## Related

- Topic notes: [`../revision/`](../revision/). Each example header links its revision page.
- Build exercises: [`../exercises/`](../exercises/). Examples show a pattern in WORK; the
  builds wire it into the pipeline and are yours to write.
