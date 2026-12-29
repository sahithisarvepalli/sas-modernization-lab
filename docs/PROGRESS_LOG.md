# Progress Log

What was built, when, and what it taught. Newest first. One entry per merged change that adds
or fixes something real. Entries describe this repo only.

| Date | Change | What it shows | Lesson |
| --- | --- | --- | --- |
| 2026-12 | Review fixes: forms due only from a large employer, line 15, the 95% offer test before `2G` and `2H`, ALE rounding, sortable run IDs, PASS counts and Gold control totals checked in CI, logs required for every example | A non-large employer told it owed 17 forms; a test file that can lose a case without CI noticing | A clean log proves the program ran, not that its answers are right. Declare the numbers you expect |
| 2026-12 | Study examples e42 (DS2 packages and threads) and e43 (`PROC SQL` rewritten in FedSQL) | The same rule in a DATA step and in DS2 threads, and the same summary in both SQL procedures, checked with `PROC COMPARE` | A thread knows only its own rows, so its total is a part. The same `WHERE` can count missing values in one mode and skip them in another |
| 2026-12 | Macro tracing only with `G_LOG_LVL = DEBUG`; `%log_message` writes real `WARNING:` and `ERROR:` lines; modules find the repo through `PROJECT_ROOT` | A SAS test that fails if an error is logged as a note | Tracing filled more than half of the pipeline log, so the lines that matter were hard to find |
| 2026-12 | Reports say what they show: practice data, average rows, only employees a form is due for, no wellness compliance claim | `PROC REPORT` summary rows with `ANALYSIS MEAN`; a count shown even when it is 0 | A report can be wrong while every number in it is right. The compliance flag compared points with points, but the rule is about dollars |
| 2026-12 | 1095-C codes per employee and month, from what was offered; employer size from the yearly average; new made-up `plan_offers.csv` | Rules in macros, with a SAS test whose answers were worked out by hand first | One code per year hid that a person who left in August was full-time and covered until then. Dates compared with `today()` made old results change |
| 2026-12 | Bad data now stops the pipeline: fixed CSV column types, unique-key, overlap and hours checks, real `WARNING:` lines, one run ID per run | Five check macros with a SAS test for each kind of bad data | A check that only prints `WARN:` is read by nobody. Replacing a missing value with 0 hides the problem and can change the result |
| 2026-12 | Study examples e01, e05, e19, e25, e36 and e37 fixed after their first run in SAS OnDemand | Each failure traced to one cause and marked `REMEMBER` in its example | Code that has only been read is not tested. Five were mistakes in the code; e19 expected the wrong result from `PROC FREQ` |
| 2026-12 | Employee plus spouse now gets 1095-C code `1D`, not `1C` | Offer codes match the IRS instructions | `1C` is employee plus dependents. Tests cannot catch a rule that was misread, so check it against the official source |
| 2026-12 | Beginner guide that follows three sample employees from CSV to 1095-C codes | The rules worked out by hand for a reader new to SAS and the ACA | Working a rule out by hand for a few rows is the quickest way to explain it, and to check it |
| 2026-12 | `make sas-run`: SASPy runs programs in SAS OnDemand, and checks, commits and pushes their logs; logs record the SHA-256 of the code they ran | One command from an edit to a checked log; tests use a stand-in for the SAS session | Git history cannot show that a log came from the code beside it; a hash of each file can |
| 2026-12 | SAS-first layout: `src/`, `tests/`, `results/`, `ondemand/`, `ci/`; pipeline programs named by intent with `run_pipeline.sas`; `CLAUDE.md` and agent skills | Repo organized around SAS source, SAS tests and SAS OnDemand logs; Python only as CI tooling | Number prefixes hid what each program does; putting the run order in a driver program let the names say it |
| 2026-12 | SAS field guide in `study/`; doc templates; doc path fixes | Ten revision topics tied to pipeline code; build briefs with acceptance criteria | A review of the repo against its own docs found stale paths, a missing notebook, and open-code `%IF` without `%DO` |
| 2026-07 | ACA pipeline stages 00 to 04; `sas_code/` layout | BRONZE to GOLD layering; hash lookups, arrays, `LAST.` dedup; `INTCK`/`INTNX`; ODS Excel and PDF | Keeping SAS and Python in separate trees made CI checks simpler |
| 2026-07 | Dev container, CI, SAS static checker, saspy and Viya REST helpers | Repeatable environment; automated checks on every PR | Static checks catch structure and header issues, not SAS logic; no SAS runtime in CI |

## How to Add an Entry

When a build exercise is merged, add a row: the month, what was built, what it demonstrates,
and one honest lesson (what broke, what you would do differently). No metrics you did not
measure in this repo.
