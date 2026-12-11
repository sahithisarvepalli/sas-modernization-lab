# SAS Field Guide: Base, Macros, Debugging, and Tuning

A practical guide for SAS developers who want to sharpen SAS Base and Macros, log debugging,
and performance tuning, or prepare for SAS programming interviews. Every topic page points at
working code in this repo, so you learn by reading and changing real code, not by rereading notes.

Everything here is generic: simulated ACA data, public reference code, and patterns common to
batch SAS work. No employer or client code.

## How to Use It

1. Read one topic page. Answer its three questions out loud before checking the code.
2. Find the "In this repo" pointer and explain that code line by line.
3. Do the linked debug drill or build exercise. Write the code yourself; the briefs give goal,
   hints, and acceptance criteria only.
4. Note what is still shaky at the bottom of the page you studied.

## Four-Week Plan (About an Hour a Day)

| Week | Topics | Build and drill work |
| --- | --- | --- |
| 1 | [01 PDV](revision/01_data_step_pdv.md), [02 BY groups](revision/02_by_group_processing.md), [03 Combining data](revision/03_combining_data.md), [07 Log debugging](revision/07_log_debugging.md) | [Debug drills](debug_drills/drills.md) 1 to 3; [Build 1](exercises/build_1_project_root.md) |
| 2 | [04 Macro variables](revision/04_macro_variables.md), [05 Macro design and scope](revision/05_macro_design_and_scope.md), [06 Macro quoting](revision/06_macro_quoting.md) | Drills 4 to 6; [Build 3](exercises/build_3_validation_macro.md); macro part of [Build 4](exercises/build_4_module_a.md) |
| 3 | [08 Performance](revision/08_performance_tuning.md), [09 Validation](revision/09_validation.md) | Finish Build 4 (`_METHOD`); start [Build 7](exercises/build_7_restatement.md) |
| 4 | [10 Modernization and integration](revision/10_modernization_integration.md); review [production readiness](production_notes/production_readiness.md) | [Build 5](exercises/build_5_module_b_control_table.md) or [Build 6](exercises/build_6_module_c_proc_http.md) |

Working with SAS DI Studio teams? Add one day for the [DI Studio concept map](production_notes/di_studio_concepts.md).

## Folder Map

| Folder | What is in it |
| --- | --- |
| [`revision/`](revision/) | Ten topic pages: summary, must-know syntax, the classic trap, where it is in this repo, three interview questions |
| [`examples/`](examples/) | Runnable worked examples on synthetic benefits data, with checks, a broken version, and interview questions; answers in `examples/answers/` |
| [`debug_drills/`](debug_drills/) | Broken snippets with the log they produce; answers in a separate file |
| [`exercises/`](exercises/) | Build 1 to 8 briefs: goal, hints, acceptance criteria, suggested commit message |
| [`production_notes/`](production_notes/) | What the built code would need for production; hand-coded SAS vs. DI Studio concept map |

## Reference Repos

These are forks of other people's work, linked rather than copied:

- [sas-code-examples](https://github.com/sahithisarvepalli/sas-code-examples) (fork of sassoftware, Apache 2.0): short examples by syntax
- [SAS-Tutorials](https://github.com/sahithisarvepalli/SAS-Tutorials) (fork of statgeek, GPL 2.0): macro conversion tutorial, Base certification links
- [SAS-in-Practice](https://github.com/sahithisarvepalli/SAS-in-Practice) (fork of Packt, MIT): course code, Section 7 covers errors and debugging

## Honest Limits

- No SAS runtime in CI. Snippets in these pages are illustrative and have not been run from this repo.
- Modules A, B, and C are stubs until their build exercises are done.
