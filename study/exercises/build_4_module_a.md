# Build 4: Module A, Parameterized Macro, Quoting Test, and _METHOD

**Goal:** turn the Module A stub into three small, working examples: a parameterized macro built
from repeated code, a macro quoting test, and an indexed vs. unindexed `PROC SQL _METHOD`
comparison.

**Why it matters:** macro design and query tuning are the two skills SAS development work
leans on most. Revision topics: [05](../revision/05_macro_design_and_scope.md),
[06](../revision/06_macro_quoting.md), [08](../revision/08_performance_tuning.md).

## Where

- [`sas_code/modules/module_a_advanced_core/main.sas`](../../sas_code/modules/module_a_advanced_core/main.sas)

## Part 1: Parameterized Macro

Start from two or three near-identical blocks of code (write them first, on GOLD or `SASHELP`
data). Then turn them into one macro. Keep the "before" in a comment so you can show it.

Hints: keyword parameters with defaults; validate inputs; `%local` everything.

## Part 2: Quoting Test

Call your macro (or a tiny one) with values that contain a comma, an apostrophe, `&`, and `%`.
Record which fail without quoting and which function fixes each.

## Part 3: _METHOD Comparison

Build a large enough table (for example, `SASHELP.CLASS` repeated with a `DO` loop) and join it
to a lookup with and without an index on the key. Capture the `_METHOD` output and
`FULLSTIMER` lines for both.

Hints: `options msglevel=i;` shows index use. Try a selective `WHERE` too. Expect that the index
may not help for a full join; explaining why is the point.

## Acceptance Criteria

- [ ] `main.sas` runs end to end on `SASHELP` or GOLD data and keeps the required header.
- [ ] Part 1: the macro replaces the repeated blocks and produces the same output (prove it
      with `PROC COMPARE`).
- [ ] Part 2: each special character has a passing call, with a comment naming the function used.
- [ ] Part 3: a short `README.md` in the module folder with both `_METHOD` plans and timings
      copied from your log, and two sentences on what they show. Real numbers from your run
      only.
- [ ] Static checks pass.

**Suggested commit message:** `module-a: parameterized macro, quoting cases, _METHOD index comparison`
