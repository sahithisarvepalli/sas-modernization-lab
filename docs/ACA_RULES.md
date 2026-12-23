# ACA Rules and SAS Techniques

Reference for the pipeline in [`src/pipeline/`](../src/pipeline/). Moved here from the root
README.

## SAS Techniques Summary

| Area | Techniques |
| --- | --- |
| Bronze | `INFILE` with fixed types, header check, regex validation |
| Silver | `DECLARE HASH`, arrays, `SELECT DISTINCT`, overlapping date ranges |
| Gold | `INTCK`, `INTNX`, `PROC TRANSPOSE`, `SELECT/WHEN` |
| Reports | `PROC REPORT`, `PROC TABULATE`, `ODS EXCEL`, `ODS PDF` |

## ACA Compliance Context

This pipeline models the IRC §4980H Employer Shared Responsibility rules.

| Rule | Threshold |
| --- | --- |
| Full-time employee | >= 130 hours/month |
| Applicable Large Employer (ALE) | >= 50 full-time equivalents/month |
| Wellness incentive cap | 30% of total annual plan premium |
| Tobacco-cessation incentive cap | 50% of total annual plan premium |

### 1095-C Offer Codes

| Code | Description |
| --- | --- |
| `1A` | Qualifying offer |
| `1B` | MEC offered to employee only |
| `1D` | MEC offered to employee and spouse, not dependents |
| `1E` | MEC offered to employee and family |
| `1H` | No offer of coverage |

## References

- [SAS 9.4 PROC REPORT](https://documentation.sas.com/doc/en/pgmsascdc/9.4_3.5/proc/n0r9dp4tshpj56n1bnukvhk3gbnc.htm)
- [ODS EXCEL Reference](https://documentation.sas.com/doc/en/pgmsascdc/9.4_3.5/odsug/n17mnqxdajppekn1gsxm5pv87gwy.htm)
- [IRS Instructions for Forms 1094-C and 1095-C](https://www.irs.gov/pub/irs-pdf/i109495c.pdf)
