# Hand-Coded SAS and SAS DI Studio: Concept Map

Many SAS ETL teams build jobs in SAS Data Integration Studio, a GUI that generates SAS code from
metadata. This pipeline is hand-coded Base SAS, SQL, and macros. The table maps one to the other,
so a hand-coded developer can talk about DI Studio concepts, and a DI Studio developer can read
this repo.

This repo was not built in DI Studio; the mapping is conceptual.

| DI Studio term | What it is | Equivalent in hand-coded SAS / this repo |
| --- | --- | --- |
| Job | A unit of ETL work, built as a flow diagram, generating SAS code | One stage program, for example `clean_bronze_to_silver.sas` |
| Transformation | A reusable step in a job (Extract, Sort, SQL Join, Lookup, Loader, User Written Code) | A DATA step, `PROC SORT`, `PROC SQL`, or a macro call |
| Metadata repository | Central store of tables, columns, jobs, and lineage (on the SAS Metadata Server) | Library and dataset definitions in `pipeline_config.sas`; docs in `docs/` |
| Source and target tables | Registered tables a job reads and writes | `BRONZE` and `SILVER` libnames |
| Column mapping | Drag-and-drop mapping of source to target columns, with expressions | Assignments in a DATA step; a source-to-target spec ([template](../../docs/templates/technical_spec.md)) |
| Lookup transformation | Enrich rows from a reference table, with error handling for misses | The `h_dept` hash lookup in `clean_bronze_to_silver.sas` |
| Loader (Table Loader) | Writes to the target with a load style: replace, append, update | `DATA` step to a permanent library, `PROC APPEND`, `MODIFY` |
| SCD Type 1 / Type 2 Loader | Overwrites, or keeps history with effective dates and a current flag | Not built here |
| Job status and return codes | Job-level success or failure seen by the scheduler | `&SYSCC`, `%ABORT`, [Build 5](../exercises/build_5_module_b_control_table.md) control table |
| Deployed job | A job exported as a `.sas` file for the scheduler | A stage program run by a scheduler |
| Impact and reverse impact analysis | Which jobs use a column; where a column comes from | Lineage documented by hand in specs |

## Moving Hand-Coded Logic Into DI Studio

- Business rules and validation logic move over unchanged; they become transformation
  expressions or User Written Code steps.
- The gain is metadata: lineage and impact analysis come for free once tables are registered.
- Shared macros can be called from User Written Code transformations, or registered as custom
  transformations.
- Team standards (naming, load styles, error tables) matter more than the GUI itself.
