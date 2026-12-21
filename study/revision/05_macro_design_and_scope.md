# 05. Macro Design and Scope

**Point:** a good production macro has keyword parameters with safe defaults, declares every
internal variable `%LOCAL`, validates its inputs, and reports what it did.

## Must Know

- **Positional vs. keyword parameters.** Keyword (`ds=, min=1`) are self-documenting and can
  default; positional must come first. Prefer keyword for shared libraries.
- **Scope rules.** A macro first looks up a variable in its own local table, then outer macros,
  then global. `%LET` on a name that already exists in an outer scope **updates that outer
  variable** unless the current macro declared it `%LOCAL`.
- `%GLOBAL` inside a macro creates or reuses a global; `%SYMEXIST`, `%SYMLOCAL`, `%SYMGLOBL` test.
- **Loops:** `%DO i = 1 %TO &n;` builds code, not data. If the logic can be a `BY` group,
  it usually should be (see the SAS-Tutorials macro tutorial).
- **Ending early:** `%RETURN;` leaves the macro; `%ABORT CANCEL;` stops the submission.
- **Calling functions:** `%SYSFUNC(exist(&ds))`, `%SYSFUNC(open(...))`, `%SYSEVALF` for decimals
  (`%EVAL` is integer only).

```sas
%macro outer;
  %local i;                 /* without this, inner would change outer's i */
  %do i = 1 %to 3;
    %inner
  %end;
%mend;

%macro inner;
  %local i;
  %do i = 1 %to 2; %end;
%mend;
```

## The Trap

Missing `%LOCAL i;` in a nested macro: the inner loop changes the outer loop counter, and the
outer loop runs the wrong number of times (or forever) with no error.

## In This Repo

- [`macros/validation.sas`](../../sas_code/macros/validation.sas): `%validate_ds` declares every
  internal variable `%local` and only its two results `%global`. Check every macro in
  [`00_config_and_macros.sas`](../../sas_code/00_config_and_macros.sas) for the same discipline.
- `%ASSERT_ROWCOUNT` and `%validate_dataset` used to do almost the same thing. [Build 3](../exercises/build_3_validation_macro.md)
  merged them into `%validate_ds`, with `%ASSERT_ROWCOUNT` kept as a one-line wrapper so the stages
  did not change.
- Before and after story: [SAS-Tutorials, Turning a program into a macro](https://github.com/sahithisarvepalli/SAS-Tutorials/blob/HEAD/Turning%20a%20program%20into%20a%20macro.md).
  Practise telling a before-and-after story of your own: repeated logic turned into one macro.

## Interview Questions

1. How do you avoid macro variable scope bugs in nested macros?
2. Keyword or positional parameters for a shared macro library? Why?
3. When should you *not* write a macro?

## Still Shaky

-
