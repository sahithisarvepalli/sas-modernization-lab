# Using This Repo in SAS OnDemand

SAS can clone a Git repository itself. One small program,
[`study/examples/_get_repo.sas`](../study/examples/_get_repo.sas), puts the whole repo in your
SAS OnDemand home folder and brings it up to date later. You paste it once; after that there is
nothing to copy by hand.

The whole repo matters for more than the examples: stage 00, `tests/sas` and
[`_save_logs.sas`](../study/examples/_save_logs.sas) `%include` other files by their place in
the repo, so a few pasted files are not enough to run them.

These programs have not been run in SAS OnDemand from this repo yet. The first run confirms
them; if a step fails, the `ERROR:` line says what to do, and the upload steps at the end still
work.

## One-Time Setup

1. Sign in to SAS OnDemand for Academics and open SAS Studio.
2. On GitHub, open `study/examples/_get_repo.sas`, choose **Raw**, and copy all of it.
3. In SAS Studio, choose **New SAS Program**, paste, and save it in **Files (Home)** as
   `get_repo.sas`.
4. Submit it (F3). The log ends with
   `NOTE: [get_repo] DONE. main is in /home/<your-id>/sas-modernization-lab.`
5. Refresh **Server Files and Folders**. The `sas-modernization-lab` folder is under
   **Files (Home)**.

The program picks the Git function names for your SAS release (`GITFN_*` in SAS 9.4M6,
`GIT_*` from 9.4M7) and prints which it used on the first line of its output.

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

Checking out a branch needs SAS 9.4M7 or later.

## Save Logs for CI

1. Open `sas-modernization-lab/study/examples/_save_logs.sas` from **Files (Home)** and submit
   it. Each program's log is written beside it.
2. Open `_zip_logs.sas` in the same folder and submit it. It packs the logs from
   `study/examples` and `tests/sas` into `sas-lab-logs.zip` in your home folder, each in its
   repo folder.
3. Download `sas-lab-logs.zip` (right click, **Download**).
4. In your clone, on the same branch, unzip it at the top of the repo and commit:

   ```bash
   unzip -o ~/Downloads/sas-lab-logs.zip
   git add study/examples/*.log tests/sas/*.log
   git commit -m "docs: save SAS logs from SAS OnDemand"
   ```

   The pre-commit hook replaces your home path in the logs with `~`. Without the hook, run
   `python scripts/check_sas_logs.py --fix` first. CI then checks each log against its program;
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
