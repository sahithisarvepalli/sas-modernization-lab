# SAS Source

All production SAS code. Tests are in [`../tests/`](../tests/), and the logs and reports from
SAS OnDemand runs are in [`../results/`](../results/).

| Folder | What is in it |
| --- | --- |
| [`pipeline/`](pipeline/) | The ACA healthcare payer pipeline, raw CSV to Bronze, Silver, Gold and reports |
| [`macros/`](macros/) | Reusable macros: `logging.sas`, `validation.sas` (`%validate_ds`) |
| [`modules/`](modules/) | Modules A, B and C, one folder each with a `main.sas` |

## The Pipeline

Run [`pipeline/run_pipeline.sas`](pipeline/run_pipeline.sas). It runs the programs below in
order; the order lives in that file, so the program names can say what each one does.

| Order | Program | What it does |
| --- | --- | --- |
| Shared | [`pipeline_config.sas`](pipeline/pipeline_config.sas) | Options, `PROJECT_ROOT`, librefs and audit macros; every program `%include`s it |
| 1 | [`ingest_raw_to_bronze.sas`](pipeline/ingest_raw_to_bronze.sas) | Bronze: `PROC IMPORT` of the raw CSVs, structure and format checks |
| 2 | [`clean_bronze_to_silver.sas`](pipeline/clean_bronze_to_silver.sas) | Silver: cleaning, hash lookups, deduplication, reference integrity |
| 3 | [`apply_aca_rules_to_gold.sas`](pipeline/apply_aca_rules_to_gold.sas) | Gold: ACA rules, FTE, ALE status and 1095-C offer codes |
| 4 | [`publish_ods_reports.sas`](pipeline/publish_ods_reports.sas) | ODS Excel and PDF reports into `results/reports/` |

Each program can also run on its own once the one before it has run. `PROJECT_ROOT` must be
set first; see [`../config/.env.example`](../config/.env.example).

Orchestration entry points and scenario runners also belong in `pipeline/`, next to
`run_pipeline.sas`.

### Why the Programs No Longer Start With 00 to 04

The programs were first named `00_config_and_macros.sas` to `04_ods_reporting.sas`. The number
prefix is a common habit in batch SAS: it makes a folder listing show the run order. It also
hides what each program does and has to be renumbered when a step is added. The run order now
lives in `run_pipeline.sas`, and each name says its job and the layer it writes.
