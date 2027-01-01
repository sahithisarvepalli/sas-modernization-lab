# 10. Modernization and Integration

**Point:** SAS rarely runs alone. Integrating it into a wider software ecosystem means SAS talking to schedulers, files, APIs, and Python, with a clear
handoff and an audit trail at each boundary.

## Must Know

- **Batch control (JCL, Control-M, or any scheduler):** trigger files, a control table with
  run ID, counts, status, and start/end times; a rerun that is safe because it checks the
  control table first. `&SYSCC` and `%ABORT` set the return code the scheduler sees.
- **Return codes:** `&SYSERR` (last step), `&SYSCC` (session condition code). Setting
  `%let syscc=0;` hides failures, so do it only on purpose.
- **APIs from SAS:** `PROC HTTP` (`URL=`, `METHOD=`, `OUT=`, `HEADEROUT=`, `TIMEOUT=`); check
  `&SYS_PROCHTTP_STATUS_CODE`; read JSON with `libname x json fileref=...;`.
- **SAS from Python:** `saspy` submits code and moves data both ways (`sd2df`, `df2sd`).
  On Viya, `python-swat` talks to CAS, and REST APIs manage jobs and files.
- **SAS to Python mapping** for migration work: DATA step to pandas, `PROC SQL` to SQL via
  SQLAlchemy, `PROC SORT NODUPKEY` to `drop_duplicates(subset=...)`, macros to functions.
  See [`sas-to-python-project-ideas/concept_1.md`](https://github.com/sahithisarvepalli/sas-to-python-project-ideas/blob/HEAD/concept_1.md).
- **DS2 and FedSQL** are part of Base SAS 9.4 and also run in CAS. DS2 threads each see only their
  own rows, so add up the partial totals ([e42](../examples/e42_ds2_packages_threads.sas)). FedSQL is
  ANSI SQL: no remerge, no `CALCULATED`, single quotes for text
  ([e43](../examples/e43_fedsql_vs_proc_sql.sas)).
- **Parity check:** after migrating, compare SAS and Python outputs on the same input
  (topic 09). Without it, "migrated" is just a claim.

## The Trap

Treating an HTTP 200 as success. The body can still hold an error, be empty, or be HTML from a
proxy. Check the status code, then the content.

## In This Repo

- Built: [`integrations/python/saspy_session.py`](../../integrations/python/saspy_session.py) and
  [`viya_client.py`](../../integrations/python/viya_client.py) (not tested against a live server).
- Stubs: Module B (control table, [Build 5](../exercises/build_5_module_b_control_table.md)) and
  Module C (`PROC HTTP`, [Build 6](../exercises/build_6_module_c_proc_http.md)).
- Not built: a SAS vs. Python parity check ([Build 8](../exercises/build_8_migration_parity.md)).

## Check Yourself

1. How would you make a nightly SAS job safe to rerun after a failure halfway through?
2. How do you call a REST API from SAS and handle a failure?
3. How would you move a SAS reporting job to Python without changing the numbers?

## References

- [sas-code-examples HTTP Procedure 1 to 3](https://github.com/sahithisarvepalli/sas-code-examples/tree/HEAD/By%20Syntax/HTTP%20Procedure)
- [SASPy documentation](https://sassoftware.github.io/saspy/)

## Still Shaky

-
