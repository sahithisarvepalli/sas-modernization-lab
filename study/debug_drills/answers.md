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

Places with the same pattern (as of this guide): `ingest_raw_to_bronze.sas` lines 62, 65, 77, 115, 128, 165, and
`clean_bronze_to_silver.sas` line 285 (`%else` without `%do`). Fix each with `%do; ... %end;`, or wrap the checks in a
macro. This is a real finding about the built code; put it in your "what I'd fix next" answer.

## 8. Unsorted BY

`BY` needs the input sorted (or indexed) by the BY variables; `SASHELP.CARS` is not in `origin`
order, so SAS stops at the first row out of order, and the output holds only the rows before it.
Fix: `proc sort data=sashelp.cars out=work.cars; by origin; run;` and read `WORK.CARS`. If
equal values are already together but not in order, `by origin notsorted;` works. An index on
`origin` also works (e32). Example: [e03](../examples/e03_latest_coverage_record.sas),
[e32](../examples/e32_indexes_idxwhere.sas). Topic: [02 BY-group](../revision/02_by_group_processing.md).

## 9. Numeric-to-Character Conversion

`||` needs text, so SAS converts `student_id` with `BEST12.`: right-aligned in 12 characters.
`id_txt` is `S        1001`, with eight blanks. Fix: `id_txt = cats('S', student_id);` or
`'S' || put(student_id, 4.)`. Treat the conversion NOTE as a bug in log checks: it means SAS
chose a format for you. Example: [e08](../examples/e08_character_cleanup.sas).
Topic: [01 PDV](../revision/01_data_step_pdv.md).

## 10. Length From the First SET

The length of `plan_cd` is set by the first table that defines it, `WORK.JAN`, at `$3`. `HDHP`
is cut to `HDH`. Fix: a `LENGTH plan_cd $4;` statement before the `SET`. In real jobs, define
lengths in one place (an empty template table or a `LENGTH` statement) so every month stacks the
same way. Example: [e13](../examples/e13_merge_overwrite_trap.sas),
[e17](../examples/e17_stack_monthly_files.sas). Topic: [03 Combining data](../revision/03_combining_data.md).

## 11. %EVAL Is Integers Only

`%EVAL` does integer arithmetic; `2.5` is text to it. Fix: `%let next_rate = %sysevalf(&rate +
0.5);`. Use `%SYSEVALF` for any decimal arithmetic or comparison, including `%IF` conditions with
decimals. Example: [e27](../examples/e27_validate_ds_mode.sas).
Topic: [04 Macro variables](../revision/04_macro_variables.md).

## 12. Unresolved and Unresolvable References

`&yr` is a typo for `&year`: no such variable, so SAS warns and leaves the text. `'Year &year'`
is in single quotes, and the macro processor does not look inside single quotes, so there is
nothing to warn about: the text is printed as written. Fix: `title "Claims for &year";` and
`title2 "Year &year";`. Search logs for `Apparent symbolic reference`, and search code for `&`
inside single quotes. Example: [e22](../examples/e22_macro_lists_loops.sas).
Topic: [04 Macro variables](../revision/04_macro_variables.md).

## 13. Unbalanced Quote in a Macro Call

The apostrophe in `Member's` opens a string that never closes, so SAS reads everything after it,
including `run;`, as part of that string, and waits for the closing quote. Fix the call:
`%note(msg=%str(Member%'s file loaded))` (`%'` marks a lone quote inside `%STR`). To recover
the session, submit `*'; *"; */; %mend; run;` once, or restart the SAS session. Example:
[e25](../examples/e25_macro_quoting.sas). Topic: [06 Macro quoting](../revision/06_macro_quoting.md).

## 14. Hash Data Variable Not in the PDV

`defineData('age')` needs a variable `age` in the PDV when the hash is defined. `WORK.NAMES` only
has `name`, so the compiler never created `age`. Fix: add `if 0 then set sashelp.class(keep=age);`
(defines `age` with the right type and length, reads nothing), or `length age 8;`, before the
`declare`. Add `call missing(age);` before `find()` so a miss gives a blank, and check `rc`.
Example: [e14](../examples/e14_hash_lookup.sas). Topic: [03 Combining data](../revision/03_combining_data.md).
