# Debug Drill Answers

Try [the drills](drills.md) first.

## 1. Uninitialized Accumulator

`running` is created by assignment, so it is reset to missing at the top of every loop, and
missing plus anything is missing. Fix: `running + weight;` (sum statement: implied `RETAIN`,
starts at 0, ignores missing), or `retain running 0;` with `running = sum(running, weight);`.
Topic: [01 PDV](../revision/01_data_step_pdv.md).

## 2. Many-to-Many Merge

`MERGE` does not build all combinations. For `id=1` it pairs rows by position: (10,100) and
(11,101). A Cartesian join would give four rows. Either the keys should be unique (dedup one side
first and check), or the author wanted `PROC SQL` join semantics. Treat this NOTE as an error in
production log checks. Topic: [03 Combining data](../revision/03_combining_data.md).

## 3. WHERE on a Computed Variable

`WHERE` filters rows before they reach the PDV, so it can only see variables on the input
dataset. Use a subsetting `IF` after the assignment: `if age >= 13 then age_group = 'TEEN';`
then `if age_group = 'TEEN';`. Or filter directly with `where age >= 13;`.
Topic: [08 Performance](../revision/08_performance_tuning.md).

## 4. Scope Leak

Neither macro declares `i` local. `%outer` creates `i` in its local table; `%inner` does not
have its own `i`, so its `%DO` updates outer's `i` to 3 on exit. Back in `%outer`, `i` is
incremented to 4, which is past 3, so the loop ends. Fix: `%local i;` in both macros.
Topic: [05 Macro design](../revision/05_macro_design_and_scope.md).

## 5. Unquoted Comma

The comma after `rows` ends the `msg=` value; "2 rejected" becomes a second positional
parameter, which the macro does not define. Fix at the call: `msg=%str(Loaded 500 rows, 2 rejected)`.
Topic: [06 Macro quoting](../revision/06_macro_quoting.md).

## 6. Compile vs. Execute

`&n_rows` is resolved when the step is compiled, before `CALL SYMPUTX` runs. Fix: use it in a
later step (`%put NOTE: &=n_rows;` after `run;`), or `put "Rows: " _n_;` in the same step.
Topic: [04 Macro variables](../revision/04_macro_variables.md).

## 7. Open-Code %IF Without %DO

Since SAS 9.4M5, `%IF` is allowed in open code, but only as `%IF ... %THEN %DO; ... %END;`,
with `%ELSE %DO; ... %END;`, and no nested `%IF`. Before 9.4M5, `%IF` in open code is not
allowed at all. The snippet uses `%THEN` and `%ELSE` without `%DO`, so SAS rejects it and the
audit log call does not run as written.

Places with the same pattern (as of this guide): stage 01 lines 62, 65, 77, 115, 128, 165, and
stage 02 line 285 (`%else` without `%do`). Fix each with `%do; ... %end;`, or wrap the checks in a
macro. This is a real finding about the built code; put it in your "what I'd fix next" answer.
