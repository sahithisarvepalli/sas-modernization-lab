# Progress Log

What was built, when, and what it taught. Newest first. One entry per merged change that adds
or fixes something real. Entries describe this repo only.

| Date | Change | What it shows | Lesson |
| --- | --- | --- | --- |
| 2026-12 | Beginner guide that follows three sample employees from CSV to 1095-C codes | The rules worked out by hand for a reader new to SAS and the ACA | Checking the codes against the IRS instructions showed that employee plus spouse should be `1D`, not `1C` |
| 2026-12 | `make sas-run`: SASPy runs programs in SAS OnDemand, and checks, commits and pushes their logs; logs record the SHA-256 of the code they ran | One command from an edit to a checked log; tests use a stand-in for the SAS session | Git history cannot show that a log came from the code beside it; a hash of each file can |
| 2026-12 | SAS-first layout: `src/`, `tests/`, `results/`, `ondemand/`, `ci/`; pipeline programs named by intent with `run_pipeline.sas`; `CLAUDE.md` and agent skills | Repo organized around SAS source, SAS tests and SAS OnDemand logs; Python only as CI tooling | Number prefixes hid what each program does; putting the run order in a driver program let the names say it |
| 2026-12 | SAS field guide in `study/`; doc templates; doc path fixes | Ten revision topics tied to pipeline code; build briefs with acceptance criteria | A review of the repo against its own docs found stale paths, a missing notebook, and open-code `%IF` without `%DO` |
| 2026-07 | ACA pipeline stages 00 to 04; `sas_code/` layout | BRONZE to GOLD layering; hash lookups, arrays, `LAST.` dedup; `INTCK`/`INTNX`; ODS Excel and PDF | Keeping SAS and Python in separate trees made CI checks simpler |
| 2026-07 | Dev container, CI, SAS static checker, saspy and Viya REST helpers | Repeatable environment; automated checks on every PR | Static checks catch structure and header issues, not SAS logic; no SAS runtime in CI |

## How to Add an Entry

When a build exercise is merged, add a row: the month, what was built, what it demonstrates,
and one honest lesson (what broke, what you would do differently). No metrics you did not
measure in this repo.
