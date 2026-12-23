# Beginner Guide

What this project does and why, for someone who has never seen SAS or US health insurance rules.

## Words to Know First

| Word | Meaning |
| --- | --- |
| Pipeline | Steps that turn raw files into results, the same way every time |
| Key | The column that identifies a row, such as a claim number |
| Join | Looking up a row of one table in another, such as a claim's member to find the region |
| Branch, pull request, merge | A separate copy of the code to work on, a request to add it to `main`, and adding it |
| CI | GitHub checks every change by itself |
| Dev container | A ready-made setup that opens in VS Code, with every tool installed |

On this page:

1. [What This Repo Is For](#1-what-this-repo-is-for)
2. [SAS in Ten Minutes](#2-sas-in-ten-minutes)
3. [The Rules Behind It](#3-the-rules-behind-it)
4. [The Data](#4-the-data)
5. [Follow Three Employees Through the Pipeline](#5-follow-three-employees-through-the-pipeline)
6. [How We Know It Ran](#6-how-we-know-it-ran)
7. [The Study Guide](#7-the-study-guide)
8. [Best Practices to Take Away](#8-best-practices-to-take-away)
9. [Run It Yourself](#9-run-it-yourself)
10. [Where to Find Things](#10-where-to-find-things)
11. [What It Does Not Do](#11-what-it-does-not-do)
12. [Check Yourself](#12-check-yourself)

## 1. What This Repo Is For

It is a place to learn and show SAS. It has three parts:

- **A pipeline** that takes made-up employee records and applies US health insurance rules for employers.
- **A study guide** with 41 short examples, exercises and debugging practice.
- **A way to prove that the code runs**, although GitHub has no SAS.

## 2. SAS in Ten Minutes

SAS is a paid program for working with data, common in insurance, banking and medicine. This project uses
**SAS OnDemand for Academics**, a free service for learning. You use it in a browser through **SAS Studio**.

SAS code has three main parts.

**A DATA step** goes through a table row by row:

```sas
data work.full_time;
  set work.hours;
  if hours_worked >= 130;
run;
```

Read it as: make a table `full_time` from the table `hours`, and keep the rows with 130 hours or more.

**A PROC** is a ready-made procedure. This one counts rows per month:

```sas
proc sql;
  select month_num, count(*) as employees
    from work.hours
    group by month_num;
quit;
```

**A macro** is a piece of SAS code with a name, so it can be used again. Its name starts with `%`:

```sas
%ASSERT_ROWCOUNT(ds=GOLD.emp_aca_status, min=1, label=Employee ACA Status Gold);
```

Three more words:

| Word | Meaning |
| --- | --- |
| Dataset | A SAS table |
| Library | A folder of datasets with a short name. `GOLD.emp_aca_status` is a dataset in the library `GOLD` |
| `WORK` | The library for temporary tables. It is emptied when the session ends |

SAS writes a **log** of every run. A line starts with `NOTE:` (information), `WARNING:` (looks odd, SAS went
on) or `ERROR:` (a step failed). Some notes hide real problems, so SAS programmers read the log before the
results.

## 3. The Rules Behind It

The **Affordable Care Act (ACA)** is a US law. It says that a large employer must offer health insurance to
its full-time employees or may have to pay a penalty. Four ideas are enough to follow the code.

**Full-time** means at least 130 hours of work in a month.

**Full-time equivalent (FTE)** turns part-time hours into full-time people. Add the part-time hours in a
month and divide by 120. Three people with 90, 80 and 100 hours are 270 ÷ 120 = 2.25 FTE.
One person counts for at most 120 hours.

**Large employer** means an average of 50 or more full-time employees and equivalents over a year. The
official name is *applicable large employer* (ALE).

**Form 1095-C** is the yearly form about each full-time employee. Two lines hold short codes for
each month:

| Line | Question | Codes the sample employees get |
| --- | --- | --- |
| 14 | What insurance was offered? | `1E` family, `1A` family at a low price, `1B` employee only, `1H` none |
| 16 | Why might no penalty apply? | `2C` enrolled, `2A` not employed |

[ACA_RULES.md](ACA_RULES.md) lists the other codes.

The project also gives out **wellness points**, for example for a health check. More points mean a higher
level, from Bronze to Platinum. The points and levels are made up.

These are simplified rules for practice. [What It Does Not Do](#11-what-it-does-not-do) lists the
differences from the real ones.

## 4. The Data

Four small files in [`data/raw/`](../data/raw/). All people in them are made up.

| File | Rows | One row is |
| --- | ---: | --- |
| `hr_payroll.csv` | 20 | One employee, with hours for each month of 2024 |
| `plan_enrollments.csv` | 20 | One employee's insurance plan |
| `plan_offers.csv` | 20 | The insurance the employer offered one employee, and its price |
| `wellness_activity.csv` | 104 | One activity that earned points |

`EMPLOYEE_ID` links them.

## 5. Follow Three Employees Through the Pipeline

| | `EM0000001` | `EM0000005` | `EM0000012` |
| --- | --- | --- | --- |
| January hours | 168 | 90 | 168 |
| Status | Active | Active | Terminated, no hours from September |
| Offered | Family | Employee only | Family, until 31 August |
| Plan | Gold, family | Bronze, employee only | Gold, family, ended 30 September |

The tables are built in three layers, named like medals. Each layer is more useful than the one before:

```text
CSV files ──► Bronze ──► Silver ──► Gold ──► Excel and PDF
              as it      cleaned    rules
              arrived               applied
```

If a number in Gold looks wrong, you can look back through the layers to see where it changed.
[`run_pipeline.sas`](../src/pipeline/run_pipeline.sas) runs the four programs in order.

### Step 1: Bronze

[`ingest_raw_to_bronze.sas`](../src/pipeline/ingest_raw_to_bronze.sas) reads the files and changes no value. It
then checks the columns, the number of rows, the employee IDs, the dates and the amounts. A bad value stops the run.

The saved log shows 20, 20, 20 and 104 rows, the same as the files.

### Step 2: Silver

[`clean_bronze_to_silver.sas`](../src/pipeline/clean_bronze_to_silver.sas) cleans each table:

- `ANDERSON` becomes `Anderson`, and codes become capital letters.
- Rows that are exactly the same are kept once. Two different rows for one employee stop the run.
- Missing or negative hours stop the run, and so do more than 744 hours in a month (31 days × 24). A guess
  could make a full-time employee look part-time.
- Department and plan names are added with a **hash lookup**. SAS keeps the small list in memory and finds
  each code at once, like using the index of a book.
- Wellness activities that nobody verified are removed.

The log shows 20, 20, 20 and **103** rows. One activity was not verified. When a count changes, you should
always be able to say why.

### Step 3: Gold

[`apply_aca_rules_to_gold.sas`](../src/pipeline/apply_aca_rules_to_gold.sas) applies the rules.

**First, it turns the hours on their side.** The file has 12 month columns. Adding up per month is easier
with one row per month, so a loop writes 12 rows for each employee, 240 in all:

```text
EMPLOYEE_ID  HOURS_JAN  HOURS_FEB        EMPLOYEE_ID  MONTH_NUM  HOURS_WORKED
EM0000001          168        152   ──►  EM0000001            1           168
EM0000005           90         80        EM0000001            2           152
                                         EM0000005            1            90
                                         EM0000005            2            80
```

**Then it works out the FTE for each month.** For January:

| | People | FTE |
| --- | ---: | ---: |
| 130 hours or more | 17 | 17.00 |
| Fewer hours: 90 + 80 + 100 = 270, ÷ 120 | 3 | 2.25 |
| **Total** | **20** | **19.25** |

The average of the 12 months is 18.80. That is below 50, so this made-up company is not a large employer and
owes no penalty.

**Then it gives each employee two codes for each month.** For each line, the program goes down a list of
cases and takes the first one that fits:

| Employee | Months | Why | Line 14 | Line 16 |
| --- | --- | --- | --- | --- |
| `EM0000001` | All 12 | Offered family coverage, and enrolled | `1E` | `2C` |
| `EM0000005` | All 12 | Part-time, but offered employee-only coverage, and enrolled | `1B` | `2C` |
| `EM0000012` | January to August | Offered family coverage, and enrolled | `1E` | `2C` |
| `EM0000012` | September to December | No longer employed | `1H` | `2A` |

The order matters. Family coverage at a low price fits both `1A` and `1E`. `1A` says more, so the program tests
it first. `EM0000006` gets `1A`.

The yearly table has one row per employee. It says `VARIES` when the code changes, as for `EM0000012`.

**Last, it adds up the wellness points.** `EM0000001` has 50 + 5 + 5 + 25 + 25 + 20 = 130. Silver starts at
150, so the level is Bronze.

The numbers in this step are worked out by hand from the files and the rules. The saved log shows the row
counts of these tables but not their contents. To see the tables, run the pipeline.

### Step 4: Reports

[`publish_ods_reports.sas`](../src/pipeline/publish_ods_reports.sas) writes an Excel workbook with four sheets
and a PDF. SAS calls this part ODS, the Output Delivery System. The reports are not saved in the repo,
because each run makes them again.

## 6. How We Know It Ran

GitHub checks most projects by running the code. It cannot do that here, because SAS needs a licence.

**The answer: a person runs the code in SAS OnDemand, and the log is saved with the code.** One command,
`make sas-run`, does the whole trip:

1. Copies the committed code to SAS OnDemand.
2. Runs each program that has no good log yet.
3. Downloads the logs and removes the SAS user ID from them.
4. Checks them, and commits and pushes the ones that pass.

Each log records a fingerprint (SHA-256) of every file that was used. If someone changes a program without
running it again, the fingerprints no longer match and the check on GitHub fails. This catches forgotten
runs. It would not catch someone who edits a log on purpose.

You can read the two saved logs in [`results/logs/`](../results/logs/). In the
[test log](../results/logs/tests/test_validate_ds.log), search for `PASS`:

```text
NOTE: [test_validate_ds] PASS 1 table counts 10 live rows: status=PASS nobs=10
NOTE: [test_validate_ds] PASS 3 below min warns: status=WARN nobs=10
```

The second line is a check that is *meant* to warn: it gets a table with too few rows. A check that never
complains proves nothing, so we test that it complains when it should. The test's header announces these
warnings with `EXPECT-LOG:`, so GitHub knows that they are fine.

## 7. The Study Guide

[`study/`](../study/README.md) teaches the SAS behind the pipeline. Each example is one file that makes its own
data, so you can paste it into SAS Studio and run it.

| Part | What it is |
| --- | --- |
| [`examples/`](../study/examples/README.md) | 41 worked examples, `e01` to `e41` |
| [`revision/`](../study/revision/) | Ten topic pages for looking things up |
| [`debug_drills/`](../study/debug_drills/drills.md) | Broken code to repair, with answers |
| [`exercises/`](../study/exercises/) | Eight larger things to build |
| [`production_notes/`](../study/production_notes/) | What changes when code runs in a real company |

A good order for a beginner:

1. `e01`: how a DATA step works, row by row.
2. `e04`: missing values, the most common cause of wrong totals.
3. `e11` and `e12`: joining tables, and what goes wrong when keys repeat.
4. `e06` and `e20`: the transpose and the FTE report from this pipeline.
5. `e14`: the hash lookup from step 2.
6. `e22`: first macros.

Comments marked `REMEMBER:` hold the points worth keeping.

## 8. Best Practices to Take Away

You can use these in any SAS project.

- **Keep the raw data.** With Bronze, Silver and Gold you can trace a wrong number back to its source.
- **Explain every change in row count.** 104 rows became 103 for a reason you can name.
- **Run the code.** Reading it does not show that it works. The log does.
- **Test that a check complains.** Give it bad data on purpose.
- **Name programs by what they do.** `clean_bronze_to_silver.sas` needs no explanation.
- **Keep limits in one place.** The 130 hours are set once, in `pipeline_config.sas`.
- **Never type your home folder into a program.** The code finds the repo through `PROJECT_ROOT`, so it runs for
  anyone.

## 9. Run It Yourself

**One example, nothing to install.** Create a free SAS OnDemand account, open SAS Studio, paste
[`e01`](../study/examples/e01_pdv_compile_vs_execute.sas) into a new program and press F3. Read the **LOG** tab
first.

**The whole pipeline.** You need Docker, VS Code and your own copy (fork) of the repo:

1. Open the repo in VS Code and choose **Reopen in Container**.
2. Run `make sas-setup`, then `make sas-login`.
3. Create a branch, then run `make sas-run ARGS=--all`.

The reports are then in `results/reports/`. [SAS_ONDEMAND.md](SAS_ONDEMAND.md) has every step, and what to do
when one fails.

**The checks, without SAS:**

```bash
make install
make lint test validate
```

## 10. Where to Find Things

| You want to | Open |
| --- | --- |
| Follow the pipeline | [`src/pipeline/`](../src/pipeline/), starting with `run_pipeline.sas` |
| Read the ACA rules used | [ACA_RULES.md](ACA_RULES.md) |
| Change a limit, such as 130 hours | [`pipeline_config.sas`](../src/pipeline/pipeline_config.sas) |
| Run code in SAS OnDemand | [SAS_ONDEMAND.md](SAS_ONDEMAND.md) |
| See how the parts connect | [ARCHITECTURE.md](ARCHITECTURE.md) |
| Learn SAS | [`study/`](../study/README.md) |

## 11. What It Does Not Do

- **It is not for real tax forms.** The rules are simplified:
  - Employer size should come from the year before. The files have only 2024, so the project uses that.
  - Payroll has no leaving date. The project takes the last month with hours.
  - Some codes are left out. [ACA_RULES.md](ACA_RULES.md#limits) lists them.
- **Modules A, B and C are empty frames** for future exercises.
- **The study examples have no saved logs yet**, so GitHub has not seen proof that they run.

## 12. Check Yourself

1. Four part-time employees work 60 hours each in a month. How many FTE is that?
2. Why does Silver have 103 wellness rows and Bronze 104?
3. An employee works 129 hours every month. How many FTE is that per month?
4. Why keep Bronze, when Silver is cleaner?
5. You change the limit of 130 hours and push. The check turns red. Why?

Answers:

1. 240 ÷ 120 = 2.
2. One activity was not verified, and Silver leaves it out.
3. 1. They are not full-time, and one person counts for at most 120 hours: 120 ÷ 120.
4. To see what arrived. Without it, you could not tell a cleaning mistake from bad source data.
5. The saved log belongs to the old code. Run `make sas-run`.
