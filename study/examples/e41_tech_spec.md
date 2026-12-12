# Technical Specification: Monthly Paid Claims by Plan (e41 Rewrite)

Practice scenario on synthetic data. Filled from
[docs/templates/technical_spec.md](../../docs/templates/technical_spec.md) for the rewritten
program in [e41_review_junior_program.sas](e41_review_junior_program.sas).

| Field | Value |
| --- | --- |
| Author | (you) |
| Requirement or ticket | Practice: paid totals by plan do not match finance |
| Version and date | 1.0, (date of your review) |
| Reviewer | (a colleague) |

## 1. Purpose

Report the claims paid in one calendar month, by plan, so that finance can match them to
payments. Claims that belong to no known member are listed separately for follow-up.

## 2. Scope

- In scope: one month per run, selected by `month=`; claims joined to members on `member_id`;
  totals by plan; orphan claims; reconciliation of the month's claims.
- Out of scope: claim adjustments and reversals, premium data, restating earlier months (see
  e35).

## 3. Inputs

| Source | Library or file | Key | Frequency | Owner |
| --- | --- | --- | --- | --- |
| Claims | `WORK.E41_CLAIMS` | `claim_id` | Daily feed, read monthly | Claims system team |
| Members | `WORK.E41_MEMBERS` | `member_id` | Monthly snapshot | Enrollment team |

## 4. Outputs

| Target | Library or file | Key | Consumer |
| --- | --- | --- | --- |
| Summary | `<prefix>_SUMMARY` | `plan_cd` | Finance |
| Detail | `<prefix>_DETAIL` | `claim_id` | Analysts, audit |
| Orphans | `<prefix>_ORPHANS` | `claim_id` | Claims operations |

## 5. Source-to-Target Mapping

| Target column | Source column(s) | Rule or expression | Notes |
| --- | --- | --- | --- |
| `plan_cd` | `E41_MEMBERS.plan_cd` | Blank becomes `UNKN` | Kept at full length; no `SUBSTR` |
| `n_claims` | `E41_CLAIMS.claim_id` | `COUNT(*)` by plan | Matched claims in the month only |
| `total_paid` | `E41_CLAIMS.paid_amt` | `SUM(paid_amt)` by plan | Missing amounts are ignored by `SUM` |

## 6. Processing Steps

1. Check parameters: `month=` is YYYYMM with a month of 01 to 12; `prefix=` is given.
2. Select claims with `paid_dt` from the first to the last day of the month.
3. Match to members by `member_id` with `IN=` flags: matched rows to DETAIL, claims with no
   member to ORPHANS. Members with no claims are not output.
4. Summarise DETAIL by plan with `PROC SQL GROUP BY`.
5. Reconcile, then delete the work tables.

## 7. Validation and Error Handling

- Row-count and control-total checks: the month's paid amount equals the summary total plus
  the orphan total; the run logs the month's claim count and each amount.
- What stops the job, and what only warns: a bad parameter or a failed reconciliation writes an
  `ERROR:` line, sets `E41_RC=1` and stops the macro. Orphans do not stop the job; they are
  reported.
- Where errors are logged: the SAS log, prefixed `[e41_monthly_paid]`.

## 8. Parameters and Configuration

| Macro variable or setting | Default | Meaning |
| --- | --- | --- |
| `month=` | none (required) | Business month, YYYYMM |
| `prefix=` | none (required) | Library and name prefix for the three outputs |
| `E41_RC` | set by the macro | 0 success, 1 failure |

## 9. Scheduling and Rerun

- Trigger and dependencies: after the month's last claims load and the member snapshot.
- How to rerun safely after a failure: rerun with the same `month=`. Outputs are replaced, not
  appended, so a rerun gives the same result.

## 10. Open Questions

- Should claims paid to members who left the plan during the month count against their old
  plan?
- Who owns the follow-up on orphan claims, and how fast?
