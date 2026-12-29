# ACA Rules and SAS Techniques

Reference for the pipeline in [`src/pipeline/`](../src/pipeline/). Moved here from the root
README.

## SAS Techniques Summary

| Area | Techniques |
| --- | --- |
| Bronze | `INFILE` with fixed types, header check, regex validation |
| Silver | `DECLARE HASH`, arrays, `SELECT DISTINCT`, overlapping date ranges |
| Gold | `INTCK`, `INTNX`, array with `OUTPUT`, `LEFT JOIN` on date ranges, `SELECT/WHEN` |
| Reports | `PROC REPORT`, `PROC TABULATE`, `ODS EXCEL`, `ODS PDF` |

## The Rules

[`src/macros/aca_rules.sas`](../src/macros/aca_rules.sas) holds the rules of IRC §4980H (Employer Shared
Responsibility) as macros. [`tests/test_aca_rules.sas`](../tests/test_aca_rules.sas) checks them. The limits
are set in [`pipeline_config.sas`](../src/pipeline/pipeline_config.sas).

| Rule | How the pipeline applies it |
| --- | --- |
| Full-time | 130 hours or more in the month |
| Full-time equivalent (FTE) | Full-time people, plus part-time hours ÷ 120, counting at most 120 hours per person |
| Applicable Large Employer (ALE) | The average FTE of the 12 months, rounded down, is 50 or more |
| Offered or enrolled | Only if the coverage applies to every day of the month |
| Form 1095-C is due | The employer is an ALE and the employee is full-time in any month of the year |
| Offer test | In a month, all full-time employees but 5% (or but 5, if more) are offered coverage that includes dependents |
| Exposed | Full-time in a month and no line 16 code fits |
| Penalty risk | Exposed in any month, and the employer is an ALE |

### Line 14: What Was Offered

| Code | Meaning |
| --- | --- |
| `1A` | Qualifying offer: same as `1E`, to a full-time employee, for $101.94 a month or less |
| `1B` | Employee only |
| `1C` | Employee and dependents |
| `1D` | Employee and spouse |
| `1E` | Employee, spouse and dependents |
| `1F` | Below minimum value |
| `1H` | No offer, or not employed |

### Line 15: What the Employee Pays

With codes `1B` to `1E` only: the employee's monthly share of the cheapest employee-only plan with minimum
value (`LINE_15_CONTRIB` in `GOLD.aca_1095c_monthly`). Blank with `1A`, `1F` and `1H`.

### Line 16: Why No Penalty Applies

The first code that fits is used:

| Code | Meaning |
| --- | --- |
| `2A` | Not employed on any day of the month |
| `2C` | Enrolled |
| `2D` | Waiting period: a new employee whose offer starts by the first day of the fourth full month |
| `2B` | Not full-time |
| `2G` | Affordable by the federal poverty line: $101.94 a month or less, in a month that passes the offer test |
| `2H` | Affordable by rate of pay: at most 8.39% of the hourly rate × 130, in a month that passes the offer test |
| blank | None fits |

8.39% is the limit for plan year 2024. $101.94 is 8.39% of the 2023 poverty line of $14,580, divided by 12.

### Limits

- The law decides employer size on the year **before** the reporting year. The files hold 2024 only, so the
  pipeline uses 2024.
- Payroll has no termination date. A terminated employee counts as employed up to the last month with hours.
- Plans count as fully insured, so `1G` is not used. Offers that depend on a condition (`1J`, `1K`), union
  plans (`2E`) and the W-2 safe harbor (`2F`) are not covered.
- Hours are compared per month. The look-back method, which uses a past period, is not covered.
- Payroll holds hours worked. The law counts hours of service, which include paid leave, so an employee on
  paid leave can show as part-time here.
- The rate of pay safe harbor uses the one `HOURLY_RATE` in payroll. The rule uses the lowest rate in the
  month, and salaried employees are not covered.
- Exposed is not a penalty. A §4980H(b) penalty needs an employee who got a premium tax credit, and the files
  hold no such data (`SUBSIDY_ELIGIBLE` is read but not used); no penalty amount is worked out.
- The legal limits on wellness incentives (30% of the cost of coverage, 50% with a tobacco program) are not
  tested, because the files hold no premiums. The tiers and dollar values are made up.

## References

- [SAS 9.4 PROC REPORT](https://documentation.sas.com/doc/en/pgmsascdc/9.4_3.5/proc/n0r9dp4tshpj56n1bnukvhk3gbnc.htm)
- [ODS EXCEL Reference](https://documentation.sas.com/doc/en/pgmsascdc/9.4_3.5/odsug/n17mnqxdajppekn1gsxm5pv87gwy.htm)
- [IRS: Determining if an Employer Is an Applicable Large Employer](https://www.irs.gov/affordable-care-act/employers/determining-if-an-employer-is-an-applicable-large-employer)
- [IRS Instructions for Forms 1094-C and 1095-C](https://www.irs.gov/pub/irs-pdf/i109495c.pdf)
