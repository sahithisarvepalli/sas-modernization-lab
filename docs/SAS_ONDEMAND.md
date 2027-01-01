# SAS OnDemand Workflow

How code in this repo gets from VS Code to SAS OnDemand for Academics and back, and what
proves that it ran. This page is the source of truth for that workflow; the
[root README](../README.md) only summarizes it.

1. [Run From Your Computer](#run-from-your-computer)
2. [How the Pieces Fit](#how-the-pieces-fit)
3. [One-Time Setup](#one-time-setup)
4. [After Every Clone or Pull](#after-every-clone-or-pull)
5. [Running a SAS Program](#running-a-sas-program)
6. [When Is It Verified?](#when-is-it-verified)
7. [Saving Logs and Outputs](#saving-logs-and-outputs)
8. [Testing an Open Pull Request](#testing-an-open-pull-request)
9. [Troubleshooting](#troubleshooting)

`make sas-run` is the normal way to run code and save its logs. The SAS Studio steps from
[One-Time Setup](#one-time-setup) on are for exploring a program, or for when the command
cannot connect. The logs in `results/logs/` come from `make sas-run`.

## Run From Your Computer

SASPy signs in to SAS OnDemand, runs the programs there and brings the logs back.

### Set Up Once

In the dev container, or on a computer with Python 3.11 or later:

```bash
make sas-setup    # installs SASPy, and Java where apt can
make sas-login    # asks for your user ID, password and home region, then signs in to test them
```

Your home region is the code in your SAS Studio web address:

| Code | Region |
| --- | --- |
| `usw2` | US 1 |
| `usw2-2` | US 2 |
| `euw1` | Europe 1 |
| `apse1` | Asia Pacific 1 |
| `apse1-2` (default) | Asia Pacific 2 |

The login is saved in `~/.authinfo` (`_authinfo` on Windows), in plain text because SASPy needs
that, readable only by you. The region is saved with `git config sas.region`. Neither is in the
repo, and CI fails on a committed login. Rebuilding the dev container removes the login, SASPy
and Java, so run both commands again after a rebuild.

`make sas-check` signs in and shows the SAS release, and changes nothing.

### Every Run

Commit your changes on the pull request branch, then:

| Command | Runs |
| --- | --- |
| `make sas-run` | Every SAS test, study example and the pipeline whose saved log is missing, out of date or failing |
| `make sas-run PROGRAMS="tests/test_validate_ds.sas"` | Only the programs you name, separated by spaces |
| `make sas-run ARGS=--all` | Every one, even with a good log |
| `make sas-run ARGS=--no-push` | The same as `make sas-run`, but commits nothing |
| `make sas-run ARGS=--timeout=30` | The same, with 30 minutes for each program instead of 10 |

It:

1. stops if you are on `main`, have uncommitted code or are behind GitHub;
2. copies the programs and the files they use to `~/sas-modernization-lab-run` in SAS OnDemand,
   apart from the `~/sas-modernization-lab` copy you use in SAS Studio;
3. runs each program through `ondemand/save_logs.sas` and downloads its log to `results/logs/`;
4. replaces your SAS user ID in the logs and runs the CI log checks;
5. commits the logs that pass and pushes your branch.

A log that fails stays in `results/logs/` for you to read and is not committed. Fix the program,
commit and run again; the programs that passed are skipped. When the pipeline runs, its Excel and
PDF reports are downloaded to `results/reports/`, which Git ignores.

While SAS works, a `still running` line appears every 15 seconds. A program that passes the time
limit is stopped, the log it wrote so far is saved and the next program runs.

To stop a run yourself, press **Ctrl+C**, not Ctrl+Z. Ctrl+C ends the SAS session and saves the log
so far. Ctrl+Z only pauses the command and leaves SAS running; if you pressed it, type `kill %1`.

## How the Pieces Fit

| Where | What you do there |
| --- | --- |
| VS Code (your clone) | Edit code, commit, push to GitHub. The only place you push from. |
| GitHub | Holds the code; CI checks every push, including the saved logs. |
| SAS OnDemand | Run code. `get_repo.sas` pulls the latest code from GitHub; nothing is pushed from here. |

The loop is always the same:

1. Change code in VS Code and push.
2. Run `make sas-run`, and check the logs against
   [When Is It Verified?](#when-is-it-verified).

By hand in SAS Studio, step 2 becomes:

1. In SAS OnDemand, submit `get_repo.sas` to pull it, then `check_setup.sas`.
2. Run the programs and check them.
3. Save the logs, zip them, download the zip, unzip it into your clone, commit and push.

SAS can clone a Git repository itself, so you paste one program,
[`ondemand/get_repo.sas`](../ondemand/get_repo.sas), once; after that there is nothing to copy
by hand. The whole repo matters: `pipeline_config.sas`, the tests and
[`save_logs.sas`](../ondemand/save_logs.sas) `%include` other files by their place in the repo,
so a few pasted files are not enough to run them.

## One-Time Setup

1. Sign in to SAS OnDemand for Academics and open SAS Studio.
2. On GitHub, open `ondemand/get_repo.sas`, choose **Raw**, and copy all of it.
3. In SAS Studio, choose **New SAS Program**, paste, and save it in **Files (Home)** as
   `get_repo.sas`.
4. Submit it (F3). The log ends with
   `NOTE: [get_repo] DONE. main is in /home/<your-id>/sas-modernization-lab.`
5. Refresh **Server Files and Folders**. The `sas-modernization-lab` folder is under
   **Files (Home)**.

You install nothing. SAS OnDemand runs whatever SAS release SAS has put on its servers; the
program's first line of output shows it (for example `9.04.01M7...`), or submit
`%put &sysvlong;`. Older releases name the Git functions `GITFN_*` and newer ones `GIT_*`; the
program picks the right names itself.

## After Every Clone or Pull

### Get the Latest Code

Open `get_repo.sas` and submit it. A folder that is already there is pulled, not cloned again.
If it stops with `ERROR: [get_repo] Pull failed`, see [Troubleshooting](#troubleshooting).

### Folder Layout in SAS OnDemand

The repo lands in your home folder with the same layout as on GitHub:

```text
/home/<your-id>/sas-modernization-lab/   PROJECT_ROOT points here
├── src/pipeline/      pipeline programs; run_pipeline.sas runs them in order
├── src/macros/        macros the pipeline and tests %include
├── tests/             SAS tests
├── data/raw/          input CSVs the pipeline reads
├── data/processed/    bronze/, silver/, gold/ datasets the pipeline writes
├── results/logs/      logs written by save_logs.sas
├── results/reports/   Excel, PDF and pipeline_audit.log written by the pipeline
└── ondemand/          get_repo.sas, check_setup.sas, save_logs.sas, zip_results.sas
```

Keep the folder name `sas-modernization-lab` in your home folder. Every program in `ondemand/`
sets `%let LAB_DIR = %sysget(HOME)/sas-modernization-lab;` near the top; if you put the repo
elsewhere, change that line in each one.

### Libraries and Data Paths

You edit no paths. Every program finds the repo through the `PROJECT_ROOT` environment
variable, and [`pipeline_config.sas`](../src/pipeline/pipeline_config.sas) builds every library
from it:

| Libref | Folder | Holds |
| --- | --- | --- |
| `BRONZE` | `data/processed/bronze/` | Raw CSVs landed as SAS datasets |
| `SILVER` | `data/processed/silver/` | Cleaned, standardized datasets |
| `GOLD` | `data/processed/gold/` | ACA results, ready for reports |
| `REPORTS` | `results/reports/` | ODS output |

Inputs are read from `&PROJECT_ROOT./data/raw/`. `save_logs.sas` and `check_setup.sas` set
`PROJECT_ROOT` for you. To run a pipeline program or a test by hand, submit this first in the
same session:

```sas
options set=PROJECT_ROOT="/home/<your-id>/sas-modernization-lab";
```

Never type `/home/<your-id>` into a program: `ci/check_sas_static.py` fails on hardcoded roots.
Paths in SAS OnDemand are case sensitive, so `Data/raw` is not `data/raw`.

The study examples need none of this: each one makes its own data in `WORK`.

### Check the Paths

Open [`ondemand/check_setup.sas`](../ondemand/check_setup.sas) and submit it. It looks for the
pipeline, macros, tests, input CSVs and output folders and writes one line per path:

```text
NOTE: [check_setup] OK src/pipeline/pipeline_config.sas
...
NOTE: [check_setup] DONE. PROJECT_ROOT=/home/<your-id>/sas-modernization-lab. Ready to run.
```

An `ERROR: [check_setup] Missing ...` line names the path; submit `get_repo.sas` again, or fix
`LAB_DIR` if you moved the repo.

## Running a SAS Program

There are three ways, depending on what you run and whether you want to keep the log.

### A Study Example

1. In **Server Files and Folders**, open
   `sas-modernization-lab/study/examples/eNN_<topic>.sas`, or paste it from GitHub into a
   **New SAS Program**.
2. Submit the whole program (F3).
3. Read the **LOG** tab first, then **RESULTS** and **OUTPUT DATA**. Everything it makes is in
   `WORK`.

### A Pipeline Program or a Test

1. Submit the `options set=PROJECT_ROOT=...;` line above.
2. Open `src/pipeline/run_pipeline.sas` to run the whole pipeline, one program in
   `src/pipeline/` to run one step (the steps before it must have run), or a test in `tests/`.
3. Submit it (F3), then read the **LOG** tab.
4. Look at the datasets in the **Libraries** panel (`BRONZE`, `SILVER`, `GOLD`) and the reports
   under `results/reports/` in **Server Files and Folders**.

`pipeline_config.sas` stops the run with
`ERROR: [PIPELINE_CONFIG] Environment variable PROJECT_ROOT is not set or is empty.` when step 1
was skipped.

### Any Program, Keeping Its Log

This is the run that counts as proof, because the log is saved for CI. `make sas-run` does it for
you; by hand:

1. Open [`ondemand/save_logs.sas`](../ondemand/save_logs.sas).
2. As written it runs every study example. To run something else, replace its last line with
   one `%save_log` line per program, path from the repo root and without `.sas`:

   ```sas
   %save_log(src/pipeline/run_pipeline)
   %save_log(tests/test_validate_ds)
   ```

3. Submit it. Each log is written to `results/logs/<program path>.log`, and nothing shows in the
   **LOG** tab while a program runs. Open the saved `.log` files under `results/logs/` to read
   them.

`tests/test_validate_ds.sas` ends with a case that stops the submission on purpose, so put it on
the last `%save_log` line, and afterwards submit `proc printto; run;` to get the **LOG** tab
back.

## When Is It Verified?

A program counts as verified when every row below holds for its latest run. CI checks the first
two rows on every push; the others are yours to check.

| Check | Verified when | Checked by |
| --- | --- | --- |
| Errors and warnings | No `ERROR:` and no `WARNING:` line, except those the program declares with `EXPECT-LOG:` in its header | CI (`ci/check_sas_logs.py`) |
| Same code | The SHA-256 of the program, and of the macros, pipeline programs and input CSVs it uses, match the repo; the log reaches its `END` line and has no SAS user ID | CI |
| Problem notes | None of the notes below, unless the program's header lists it as the lesson (`EXPECTED LOG:`) | You; the check lists them as `review:` lines, and `EXPECT-LOG: <count> NOTE <text>` declares one |
| Built-in checks | Every check prints `PASS`; no `FAIL` line | You (a `FAIL` is also an `ERROR:`, so CI catches it) |
| Outputs | The expected datasets exist with sensible row counts, and the reports open | You |

Notes that mean the code did something you did not intend:

- `NOTE: Variable <x> is uninitialized.`
- `NOTE: Character values have been converted to numeric values` (or numeric to character)
- `NOTE: Missing values were generated as a result of performing an operation on missing values.`
- `NOTE: Invalid data for <x>` and `NOTE: Invalid argument to function`
- `NOTE: MERGE statement has more than one data set with repeats of BY values.`
- `NOTE: Division by zero detected`
- `NOTE: At least one W.D format was too small for the number to be printed.`
- `NOTE: The SAS System stopped processing this step because of errors.`

What "expected outputs" means for each kind of program:

| Program | Expected outputs |
| --- | --- |
| Study example | `NOTE: [EX_ASSERT_ROWS] PASS ...`, `[EX_COMPARE_OK] PASS` and `[EX_ASSERT_EQ] PASS` lines; the log matches the header's `EXPECTED LOG:` line |
| `tests/test_*.sas` | One `NOTE: [test_<name>] PASS <case>` line per case, as many as the header's `EXPECT-LOG` count; no `FAIL` |
| `ingest_raw_to_bronze.sas` | `BRONZE.hr_payroll_raw` (20 rows in the CSV), `BRONZE.plan_enrollments_raw` (20), `BRONZE.plan_offers_raw` (20), `BRONZE.wellness_activity_raw` (104), `BRONZE.ingestion_summary` |
| `clean_bronze_to_silver.sas` | `SILVER.hr_payroll_clean`, `SILVER.plan_enrollments_clean`, `SILVER.plan_offers_clean`, `SILVER.wellness_activity_clean` |
| `apply_aca_rules_to_gold.sas` | The `NOTE: [GOLD_CONTROL]` line equals the one declared in `run_pipeline.sas`; `GOLD.aca_1095c_monthly` (240 rows), `GOLD.org_monthly_fte` (12), `GOLD.ale_determination` (1), `GOLD.emp_aca_status`, `GOLD.aca_1095c_determination`, `GOLD.wellness_incentive_summary` |
| `publish_ods_reports.sas` | `results/reports/ACA_Practice_Report_<YEAR>.xlsx` and `.pdf` open and show data; the log ends with `NOTE: *** PIPELINE COMPLETE ...` |

The pipeline's own checks write a `NOTE:`, `WARNING:` or `ERROR:` line, and an `ERROR:` stops
the run. Cleaning can drop rows on purpose (exact duplicates, unverified activities), so Silver and Gold counts can be lower than
the CSVs; compare them with `BRONZE.ingestion_summary` and the audit lines rather than expecting
the raw counts.

A program is **verified** when all five rows hold and its saved log is committed with CI green.

The `validate` check on a pull request fails until `src/pipeline/run_pipeline.sas` and every
`tests/test_*.sas` and every `study/examples/eNN_*.sas` have a passing log of the code in that
pull request, so an example that was never run cannot merge.

## Saving Logs and Outputs

### When

- After any change to a `.sas` file, before its pull request is merged.
- When CI reports a saved log as stale (its program changed after the run).
- Before a release or a demo, for the pipeline and all tests.

### How

`make sas-run` does all of this ([Every Run](#every-run)). By hand:

1. Run the programs through `save_logs.sas`, as in
   [Any Program, Keeping Its Log](#any-program-keeping-its-log).
2. Open [`ondemand/zip_results.sas`](../ondemand/zip_results.sas) and submit it. It packs
   everything under `results/` (logs and reports) into `sas-lab-results.zip` in your home
   folder.
3. Download `sas-lab-results.zip` (right click, **Download**).
4. In your clone, on the same branch as the code change, unzip it at the top of the repo and
   commit the logs:

   ```bash
   unzip -o ~/Downloads/sas-lab-results.zip
   python ci/check_sas_logs.py --fix
   git add results/logs
   git commit -m "test: save SAS OnDemand logs for <what you ran>"
   git push
   ```

   The pre-commit hook does the `--fix` step for you (it replaces your SAS OnDemand user
   ID). `check_sas_logs.py` prints any problem CI would find.

### Naming

A log has the same path as its program under `results/logs/`, with `.log` in place of `.sas`:

| Program | Saved log |
| --- | --- |
| `src/pipeline/run_pipeline.sas` | `results/logs/src/pipeline/run_pipeline.log` |
| `tests/test_validate_ds.sas` | `results/logs/tests/test_validate_ds.log` |
| `study/examples/e17_stack_monthly_files.sas` | `results/logs/study/examples/e17_stack_monthly_files.log` |

Keep one log per program, from its latest run: a new run overwrites it. Never rename, trim or
edit a log by hand; rerun the program instead. A log saved beside its program, or with no
program at the matching path, fails CI.

### Commit or Exclude

| What | Commit? | Why |
| --- | --- | --- |
| `results/logs/**/*.log` | Yes | The proof that the program ran; CI checks it |
| `results/reports/` (`.xlsx`, `.pdf`, `pipeline_audit.log`) | No, git-ignored | Rebuilt on every run, binary, and the audit log only grows |
| `data/processed/**` datasets (`.sas7bdat`, `.sas7bndx`, `.sas7bcat`) | No, git-ignored | Rebuilt from `data/raw/` by the pipeline |
| `.lst` listing files | No, git-ignored | Output also in the reports |
| `sas-lab-results.zip` | No, git-ignored | Unzip it; the files inside are what count |
| `WORK` datasets | Never on disk in the repo | Gone when the session ends |

To keep a report as evidence, attach the file to the pull request or a GitHub release instead of
committing it.

## Testing an Open Pull Request

Check out the branch in your clone and run `make sas-run`. By hand in SAS Studio:

1. Copy the branch name from the pull request page, for example `refactor/sas-first-layout`.
2. Delete the `sas-modernization-lab` folder. A branch is always a fresh clone.
3. In `get_repo.sas`, set `%let BRANCH = refactor/sas-first-layout;` and submit.
4. Submit `check_setup.sas`, then run what the pull request asks for.
5. Afterwards, delete the folder, set `BRANCH` back to `main`, and submit.

Checking out a branch needs SAS 9.4M7 or later (`M7` or higher in that first line). On an older
release, test the pull request in VS Code instead and run only main in SAS OnDemand.

## Where to Edit Code

Edit in your clone and push to GitHub, then pull in SAS OnDemand. The SAS OnDemand copy is for
running: pushing from it would need a GitHub token saved in a SAS program, and edits made there
make the next pull fail. If you change a file in SAS Studio to try something, copy the change
into the same file in VS Code (or download the file and replace it), commit and push from there.
Then delete the SAS OnDemand folder and submit `get_repo.sas` again so both copies match.

## Troubleshooting

### Connection

Start with `make sas-check`: it separates a connection problem from a problem in the SAS code.

| You see | Do this |
| --- | --- |
| `Java was not found` or `SASPy is not installed` | Run `make sas-setup`. |
| `No SAS OnDemand login is saved` | Run `make sas-login`. |
| `The load balancing object spawner timed out` | Usually the wrong region; `apse1` and `apse1-2` are easy to mix up. Compare it with your SAS Studio web address and change it with `git config sas.region <code>`. |
| `Could not connect to SAS OnDemand` | Check the region, then run `make sas-login` to type the password again. If it still fails, try another network: some block port 8591. |
| `The SAS session ended` | Run `make sas-run` again; it continues with the programs that have no good log. |
| `SAS did not finish within 10 minute(s)` | Read the end of the log it names. Usually the code leaves a quote, a bracket or an `%IF` without `%DO` open. If it only needs longer, use `ARGS=--timeout=<minutes>`. |
| `Commit these files first` | Commit the files it lists, so the logs belong to a commit. |

### Runs and Logs

| You see | Do this |
| --- | --- |
| `ERROR: [get_repo] Pull failed` | Saved logs or your own edits changed files that the pull also changes. Delete the `sas-modernization-lab` folder (right click, **Delete**) and submit `get_repo.sas` again for a clean copy. |
| `ERROR: [get_repo] Clone failed` | See [If the Clone Fails](#if-the-clone-fails). |
| `ERROR: [check_setup] Missing ...` | Pull again; if the repo is not in `~/sas-modernization-lab`, fix `LAB_DIR` in the `ondemand/` programs. |
| `ERROR: [PIPELINE_CONFIG] Environment variable PROJECT_ROOT is not set or is empty.` | Submit the `options set=PROJECT_ROOT=...;` line in the same session, or run through `save_logs.sas`. |
| The **LOG** tab stays empty after `save_logs.sas` | The log went to `results/logs/`. If a program stopped the submission, submit `proc printto; run;`. |
| CI: `not declared with EXPECT-LOG` | Fix the program, or add `EXPECT-LOG:` if the message is the lesson; rerun and save the log again. |
| CI: `missing; run make sas-run` | The pipeline or a SAS test has no saved log on this branch; run `make sas-run`. |
| CI: `stale` | The program or a file it uses changed after the run; run `make sas-run`. |
| CI: `no SOURCE lines` or `no END line` | The log was not written by `save_logs.sas`, or the run was cut off; run `make sas-run`. |

### If the Clone Fails

`ERROR: [get_repo] Clone failed` means SAS could not reach GitHub or Git is turned off for your
account. Then:

- **One example:** open it on GitHub, choose **Raw**, copy it, and paste it into a new SAS
  program. Each `eNN_*.sas` file runs on its own.
- **The whole repo:** choose **Code**, then **Download ZIP** on GitHub, unzip it on your
  computer, create a `sas-modernization-lab` folder in **Files (Home)**, and upload the folders
  you need into it with the same layout.

## References

- [Using built-in Git operations in SAS](https://blogs.sas.com/content/sasdummy/2019/01/17/git-in-sas/)
- [How to use Git to share SAS programs](https://blogs.sas.com/content/iml/2023/02/06/git-share-sas-programs.html)
- [Using Git with SAS Studio](https://dmsenter89.github.io/post/21/01-git-with-sas-studio/)
- [Checking out a remote branch with SAS Git functions](https://communities.sas.com/t5/SAS-Programming/Git-checkout-onto-a-branch-from-origin-does-not-work/m-p/834078)
