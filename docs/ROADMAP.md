# Roadmap

The roadmap is tracked as eight build exercises. Each brief in
[`study/exercises/`](../study/exercises/) has a goal, hints, and acceptance
criteria. An item moves to "Built" in the README only when its code is merged.

| # | Item | Brief |
| --- | --- | --- |
| 1 | Read `PROJECT_ROOT` from the environment; static checker catches hardcoded roots | [build_1](../study/exercises/build_1_project_root.md) |
| 2 | Python smoke test that fails when a module folder is missing | [build_2](../study/exercises/build_2_python_test.md) |
| 3 | One validation macro with `mode=ABORT\|WARN` | [build_3](../study/exercises/build_3_validation_macro.md) |
| 4 | Module A: parameterized macro, quoting test, `PROC SQL _METHOD` comparison | [build_4](../study/exercises/build_4_module_a.md) |
| 5 | Module B: trigger file and control table with safe rerun | [build_5](../study/exercises/build_5_module_b_control_table.md) |
| 6 | Module C: `PROC HTTP` with timeout, status check, JSON libname | [build_6](../study/exercises/build_6_module_c_proc_http.md) |
| 7 | Late-correction (restatement) path with audit trail | [build_7](../study/exercises/build_7_restatement.md) |
| 8 | Healthcare flow in SAS then Python, with a parity check | [build_8](../study/exercises/build_8_migration_parity.md) |

Known limit: CI cannot run SAS. The SAS tests run in SAS OnDemand, and CI checks their saved logs. The
three modules are stubs, so no log is required for them yet.
