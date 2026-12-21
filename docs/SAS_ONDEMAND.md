# Using This Repo in SAS OnDemand

SAS can clone a Git repository itself. One small program,
[`ondemand/get_repo.sas`](../ondemand/get_repo.sas), puts the whole repo in your
SAS OnDemand home folder and brings it up to date later. You paste it once; after that there is
nothing to copy by hand.

The whole repo matters for more than the examples: `pipeline_config.sas`, `tests/` and
[`save_logs.sas`](../ondemand/save_logs.sas) `%include` other files by their place in
the repo, so a few pasted files are not enough to run them.

## How the Pieces Fit

| Where | What you do there |
| --- | --- |
| VS Code (your clone) | Edit code, commit, push to GitHub. The only place you push from. |
| GitHub | Holds the code. SAS OnDemand reads it from here. |
| SAS OnDemand | Run code. `get_repo.sas` pulls the latest code from GitHub; nothing is pushed from here. |

The loop is always the same:

1. Change code in VS Code and push.
2. In SAS OnDemand, submit `get_repo.sas` to pull it, then run the programs.
3. To keep logs, zip them in SAS OnDemand, download the zip, unzip it into your clone in
   VS Code, commit and push.

If you change a file in SAS Studio to try something, copy the change into the same file in
VS Code (or download the file and replace it), commit and push from there. Then delete the
SAS OnDemand folder and submit `get_repo.sas` again so both copies match.

These programs have not been run in SAS OnDemand from this repo yet. The first run confirms
them; if a step fails, the `ERROR:` line says what to do, and the upload steps at the end still
work.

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

## Get the Latest main

Open `get_repo.sas` and submit it. A folder that is already there is pulled, not cloned again.

If it stops with `ERROR: [get_repo] Pull failed`, saved logs or your own edits changed files
that the pull also changes. Delete the `sas-modernization-lab` folder (right click, **Delete**)
and submit again for a clean copy.

## Test an Open Pull Request

1. Copy the branch name from the pull request page, for example `feat/project-root-from-env`.
2. Delete the `sas-modernization-lab` folder. A branch is always a fresh clone.
3. In `get_repo.sas`, set `%let BRANCH = feat/project-root-from-env;` and submit.
4. Run what the pull request's **How to Test** section asks for.
5. Afterwards, delete the folder, set `BRANCH` back to `main`, and submit.

Checking out a branch needs SAS 9.4M7 or later (`M7` or higher in that first line). On an
older release, test the pull request in VS Code instead and run only main in SAS OnDemand.

## Save Logs and Results for CI

1. Open `sas-modernization-lab/ondemand/save_logs.sas` from **Files (Home)** and submit
   it. Each program's log is written under `results/logs/` at the same path as the program,
   for example `results/logs/study/examples/e17_stack_monthly_files.log`.
2. Open `zip_results.sas` in the same folder and submit it. It packs everything under
   `results/` (logs and any ODS reports) into `sas-lab-results.zip` in your home folder.
3. Download `sas-lab-results.zip` (right click, **Download**).
4. In your clone, on the same branch, unzip it at the top of the repo and commit:

   ```bash
   unzip -o ~/Downloads/sas-lab-results.zip
   git add results/logs
   git commit -m "test: save SAS OnDemand logs"
   ```

   The pre-commit hook replaces your home path in the logs with `~`. Without the hook, run
   `python ci/check_sas_logs.py --fix` first. CI then checks each log against its program;
   see [Saved logs](../study/examples/README.md#saved-logs).

## Where to Edit Code

Edit in your clone and push to GitHub, then pull in SAS OnDemand. The SAS OnDemand copy is for
running: pushing from it would need a GitHub token saved in a SAS program, and edits made there
make the next pull fail. If you try something in SAS Studio, copy the change to your clone
before you delete the folder.

## If the Clone Fails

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
