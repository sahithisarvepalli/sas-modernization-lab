# 06. Macro Quoting

**Point:** quoting functions hide special characters (`; , ' " & % ( )` and words like `AND`,
`OR`) from the macro processor so a value is treated as text, not syntax.

## Must Know

| Function | When it acts | Masks `&` and `%`? | Typical use |
| --- | --- | --- | --- |
| `%STR(...)` | Compile time | No | Constant text with `;` `,` or `)`; `%str(%')` for one quote |
| `%NRSTR(...)` | Compile time | Yes | Constant text containing `&` or `%` that must not resolve |
| `%BQUOTE(&x)` | Execution time | No (resolves `&x` first) | A resolved value that may hold quotes or commas |
| `%SUPERQ(x)` | Execution time | Yes, and never resolves inside | User or data input that may contain `&` or `%` (note: no `&`) |
| `%QSYSFUNC`, `%QSCAN`, `%QSUBSTR` | Execution time | Yes | Quoted result of a function |
| `%UNQUOTE(...)` | Execution time | Removes masking | When the value must run as code again |

```sas
%let company = %nrstr(AT&T);
%let note    = %str(Smith%'s file, version 2);
%put &=company &=note;

%macro show(val=);
  %if %superq(val) = %then %put NOTE: empty value;
  %else %put NOTE: value is %superq(val);
%mend;
%show(val=%str(a, b))
```

## The Trap

A comma inside a value passed as a parameter splits it into two parameters
("more positional parameters found than defined"). Quote the value with `%STR` at the call.

## In This Repo

- [`00_config_and_macros.sas`](../../sas_code/00_config_and_macros.sas): `%AUDIT_LOG` calls pass
  `msg=%str(...)`. Try to predict what breaks if a message contains a comma without `%str`.
- The quoting test in [Build 4](../exercises/build_4_module_a.md) is where you prove this.

## Interview Questions

1. Difference between `%STR` and `%NRSTR`? Between `%BQUOTE` and `%SUPERQ`?
2. A parameter value contains `O'Brien`. What breaks, and how do you pass it safely?
3. When do you need `%UNQUOTE`?

## References

- SAS Macro Language Reference, "Macro Quoting" chapter (SAS documentation)

## Still Shaky

-
