# Test Plan: [Program or Change Name]

One-page outline. Link each test to a line in the technical spec.

| Field | Value |
| --- | --- |
| Spec version | |
| Tester | |
| Environment | |
| Date | |

## 1. Approach

- Unit: each macro or step on small hand-built inputs.
- Integration: the full flow on a sample extract.
- Regression: `PROC COMPARE` of new output vs. the last approved output.
- Double programming (if required): an independent build of key outputs.

## 2. Test Cases

| ID | Spec ref | What is tested | Input | Expected result | Actual | Pass/Fail | Evidence |
| --- | --- | --- | --- | --- | --- | --- | --- |
| T01 | | Row counts reconcile source to target | | | | | Log excerpt |
| T02 | | Missing and invalid keys are rejected and logged | | | | | |
| T03 | | Boundary values (dates, thresholds) | | | | | |
| T04 | | Rerun after failure gives the same output | | | | | |
| T05 | | Output matches baseline (`PROC COMPARE`, `&SYSINFO`=0) | | | | | |

## 3. Log Review

Clean log required: no `ERROR`, no unexpected `WARNING`, and none of these NOTEs: uninitialized,
missing values generated, character converted to numeric, repeats of BY values, invalid data.

## 4. Sign-Off

| Role | Name | Date |
| --- | --- | --- |
| Developer | | |
| Reviewer | | |
