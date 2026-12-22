"""Run this branch's SAS programs in SAS OnDemand, then check, commit and push their logs.

Run it on your own computer with ``make sas-run``; docs/SAS_ONDEMAND.md has the setup. The login
stays in your home folder and is only used to sign in to SAS.

1. Check that the branch is not ``main``, has no uncommitted code and is not behind GitHub,
   and that Git knows who commits.
2. Pick the programs to run: those named, or every SAS test, study example and the pipeline
   whose saved log is missing, out of date or failing (``--all`` runs every one).
3. Copy them and the files they use to ``~/sas-modernization-lab-run`` in SAS OnDemand.
4. Run each one through ``ondemand/save_logs.sas``, in its own submission, so a program that
   stops with ``%abort cancel`` does not stop the next one. One that runs past the time limit
   is stopped, and the log it wrote so far is kept.
5. Download each log, replace the SAS user ID in it and run the CI log checks.
6. Commit and push the logs that pass. A log that fails stays in ``results/logs/``, uncommitted.
"""

from __future__ import annotations

import argparse
import logging
import os
import re
import shutil
import signal
import subprocess
import sys
import threading
import time
from collections.abc import Callable
from pathlib import Path, PurePosixPath
from typing import Any

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "ci"))
sys.path.insert(0, str(Path(__file__).resolve().parent))

import check_sas_logs  # noqa: E402
from sascfg_oda import REGIONS, find_region  # noqa: E402

RUN_FOLDER = "sas-modernization-lab-run"
RUNNER = Path("ondemand/save_logs.sas")
REPORTS = Path("results/reports")
CODE_FOLDERS = ("src", "tests", "study/examples", "data/raw", "ondemand")
# Folders the pipeline writes to. LIBNAME creates only the last level of a path.
OUTPUT_FOLDERS = (
    "data/processed/bronze",
    "data/processed/silver",
    "data/processed/gold",
    "results/logs",
    "results/reports",
)
AUTHINFO = "_authinfo" if os.name == "nt" else ".authinfo"


PROGRESS_SECONDS = 15  # how often to say that SAS is still running
STEP_LIMIT = 5 * 60  # seconds for one upload, download or other helper step
PROGRAM_MINUTES = 10


class RunError(Exception):
    """A problem with a message that says what to do."""


class TimeLimitError(RunError):
    """SAS did not answer in time, and its session was ended."""


def kill_session(sas: Any) -> None:
    """End a session that no longer answers. SASPy has no time limit of its own."""
    logging.getLogger("saspy").setLevel(logging.CRITICAL + 1)  # it would report the kill
    process = sas._io.pid  # the Java process that holds the connection
    if process is None:
        return
    if os.name == "nt":
        process.kill()
    else:
        os.kill(process, signal.SIGKILL)


class Session:
    """A SASPy session whose calls show progress, have a time limit and stop on Ctrl+C.

    SASPy waits for a marker at the end of the log. Code that leaves a quote, a bracket or an
    %IF block open swallows that marker, and then SASPy waits forever.
    """

    def __init__(self) -> None:
        self.sas = connect()

    def _call(self, call: Callable[[], Any], limit: float) -> Any:
        done: dict[str, Any] = {}

        def work() -> None:
            try:
                done["value"] = call()
            except Exception as error:  # raised again in the main thread
                done["error"] = error

        worker = threading.Thread(target=work, daemon=True)
        start = time.monotonic()
        worker.start()
        try:
            while True:
                left = start + limit - time.monotonic()
                worker.join(max(0.0, min(PROGRESS_SECONDS, left)))
                if not worker.is_alive():
                    break
                seconds = time.monotonic() - start
                if seconds >= limit:
                    raise TimeLimitError(f"SAS did not finish within {limit / 60:g} minute(s).")
                print(f"  still running, {seconds:.0f}s (limit {limit:.0f}s)", flush=True)
        except (KeyboardInterrupt, TimeLimitError):
            kill_session(self.sas)
            worker.join(5)
            raise
        if "error" in done:
            raise done["error"]
        return done["value"]

    def submit(self, code: str, limit: float = STEP_LIMIT, **options: Any) -> dict[str, str]:
        return self._call(lambda: self.sas.submit(code, **options), limit)

    def upload(self, local: str, remote: str) -> dict[str, Any]:
        return self._call(lambda: self.sas.upload(local, remote), STEP_LIMIT)

    def download(self, local: str, remote: str) -> dict[str, Any]:
        return self._call(lambda: self.sas.download(local, remote), STEP_LIMIT)

    def dirlist(self, path: str) -> list[str]:
        return self._call(lambda: self.sas.dirlist(path), STEP_LIMIT)

    def restart(self) -> None:
        self.sas = connect()

    def endsas(self) -> None:
        self.sas.endsas()


def git(root: Path, *args: str) -> str:
    done = subprocess.run(["git", *args], cwd=root, capture_output=True, text=True)
    if done.returncode:
        raise RunError(f"git {args[0]} failed: {(done.stderr or done.stdout).strip()}")
    return done.stdout.strip()


def check_branch(root: Path) -> str:
    """Return the branch to push to, or stop before any time is spent in SAS."""
    branch = git(root, "branch", "--show-current")
    if branch in ("", "main"):
        raise RunError("Switch to the pull request branch first; this never pushes to main.")
    changed = git(root, "status", "--porcelain", "--untracked-files=all", "--", *CODE_FOLDERS)
    if changed:
        raise RunError(f"Commit these files first, so the logs belong to a commit:\n{changed}")
    ref = f"refs/heads/{branch}"  # a full ref can never be read as a git option
    if git(root, "ls-remote", "origin", ref):
        git(root, "fetch", "--quiet", "origin", ref)
        if git(root, "rev-list", "HEAD..FETCH_HEAD"):
            raise RunError(f"GitHub has newer commits. Run: git pull origin {branch}")
    return branch


def check_identity(root: Path) -> None:
    """Fail now, not when the finished run is committed."""
    try:
        git(root, "var", "GIT_AUTHOR_IDENT")
        git(root, "var", "GIT_COMMITTER_IDENT")
    except RunError:
        raise RunError(
            "Git does not know who you are, so it could not commit the logs. Run:\n"
            '  git config user.name "Your Name"\n'
            '  git config user.email "you@example.com"'
        ) from None


def check_login(home: Path) -> None:
    """Check for a login the way SASPy finds it, without showing what is in it."""
    if os.environ.get("ODA_USER") and os.environ.get("ODA_PASSWORD"):
        return
    path = home / AUTHINFO
    lines = path.read_text(encoding="utf-8").splitlines() if path.is_file() else []
    for line in lines:
        words = line.split()
        if len(words) == 5 and [words[0], words[1], words[3]] == ["oda", "user", "password"]:
            break
    else:
        raise RunError("No SAS OnDemand login is saved. Run: make sas-login")
    if os.name != "nt" and path.stat().st_mode & 0o077:
        raise RunError(f"Other users can read {path}. Run: chmod 600 {path}")


def check_tools() -> Any:
    """Return the saspy module, or say how to install what is missing."""
    if not shutil.which(os.environ.get("JAVA") or "java"):
        raise RunError("Java was not found. Run: make sas-setup (or set JAVA to its path)")
    try:
        import saspy
    except ImportError:
        raise RunError("SASPy is not installed. Run: make sas-setup") from None
    return saspy


def connect() -> Any:
    saspy = check_tools()
    region = find_region()
    if region not in REGIONS:
        raise RunError(f"Unknown SAS region {region!r}. Use one of: {', '.join(REGIONS)}")
    os.environ["ODA_REGION"] = region
    print(f"Signing in to SAS OnDemand (region {region})...")
    try:
        return saspy.SASsession(
            cfgfile=str(Path(__file__).with_name("sascfg_oda.py")), cfgname="oda", results="TEXT"
        )
    except Exception as error:  # SASPy raises several unrelated types here
        raise RunError(
            f"Could not connect to SAS OnDemand ({type(error).__name__}). Check that {region} is "
            "the region in your SAS Studio web address. Then see Troubleshooting in "
            "docs/SAS_ONDEMAND.md."
        ) from error


def submit(sas: Session, code: str, limit: float = STEP_LIMIT) -> str:
    # printto=True puts the log back if a program stops while it is sent to a file.
    try:
        return sas.submit(code, limit, results="TEXT", printto=True)["LOG"]
    except TimeLimitError:
        raise
    except Exception as error:  # SASPy raises its own types when the session is gone
        raise RunError(
            f"The SAS session ended ({type(error).__name__}). Logs downloaded so far are in "
            "results/logs/; make sas-run continues with the rest."
        ) from error


def check_connection() -> None:
    check_login(Path.home())
    sas = Session()
    try:
        log = submit(sas, "%put RELEASE=&sysvlong.;")
    finally:
        sas.endsas()
    match = re.search(r"^RELEASE=(\S+)", log, re.MULTILINE)
    if not match:
        raise RunError(f"Signed in, but SAS did not answer:\n{log}")
    print(f"Connected to SAS OnDemand, SAS {match.group(1)}.")


def choose_programs(root: Path, names: list[str], everything: bool) -> list[Path]:
    """The programs named, or those without a good log. The pipeline goes last."""
    if names:
        tracked = set(
            git(root, "ls-files", "--", "src/*.sas", "tests/*.sas", "study/*.sas").split()
        )
        chosen = [Path(name).with_suffix(".sas") for name in names]
        for program in chosen:
            if program.as_posix() not in tracked:
                raise RunError(f"No committed SAS program at {program}. Use its path in the repo.")
        return list(dict.fromkeys(chosen))
    programs = check_sas_logs.expected_programs(root)
    if everything:
        return programs
    return [p for p in programs if not has_good_log(root, p)]


def has_good_log(root: Path, program: Path) -> bool:
    log = check_sas_logs.log_for(program)
    return (root / log).is_file() and not check_sas_logs.check_log(root, log)[0]


def files_to_upload(root: Path, programs: list[Path]) -> list[str]:
    needed = {s for p in programs for s in check_sas_logs.sources_for(root, p)}
    return sorted(path.as_posix() for path in {*needed, RUNNER})


def remote_home(sas: Session) -> str:
    log = submit(sas, "%put RUN_HOME=%sysget(HOME);")
    match = re.search(r"^RUN_HOME=(/[\w./-]+)\s*$", log, re.MULTILINE)
    if not match:
        raise RunError(f"SAS did not say where its home folder is:\n{log}")
    return match.group(1)


def prepare_folders_code(remote: str, files: list[str]) -> str:
    """SAS code that makes each folder and empties it of files from an earlier run.

    Only folders that hold uploaded files are emptied, never data/processed/ or results/.
    """
    folders = sorted({PurePosixPath(f).parent for f in files})
    wanted = [*folders, *map(PurePosixPath, OUTPUT_FOLDERS)]
    needed = sorted({p for f in wanted for p in (f, *f.parents) if p.as_posix() != "."})
    base = PurePosixPath(remote)
    lines = ["data _null_;", "  length new name $ 500;"]
    for path in [base, *(base / folder for folder in needed)]:
        lines.append(
            f"  if not fileexist('{path}') then new = dcreate('{path.name}', '{path.parent}');"
        )
    for folder in folders:
        lines += [
            f"  rc = filename('_dir', '{base / folder}');",
            "  did = dopen('_dir');",
            "  if did > 0 then do;",
            "    do i = dnum(did) to 1 by -1;",
            "      name = dread(did, i);",
            "      if index(name, '.') > 1 then do;",
            f"        rc = filename('_old', cats('{base / folder}/', name));",
            "        rc = fdelete('_old');",
            "        rc = filename('_old');",
            "      end;",
            "    end;",
            "    rc = dclose(did);",
            "  end;",
            "  rc = filename('_dir');",
        ]
    return "\n".join([*lines, "run;"])


def upload_sources(sas: Session, root: Path, remote: str, programs: list[Path]) -> None:
    files = files_to_upload(root, programs)
    print(f"Copying {len(files)} file(s) to ~/{RUN_FOLDER}...")
    submit(sas, prepare_folders_code(remote, files))
    for name in files:
        done = sas.upload(str(root / name), f"{remote}/{name}")
        if not done["Success"]:
            raise RunError(f"Could not upload {name}:\n{done['LOG']}")


def download(sas: Session, root: Path, remote: str, name: str) -> Path:
    path = root / name
    path.parent.mkdir(parents=True, exist_ok=True)
    done = sas.download(str(path), f"{remote}/{name}")
    if not done["Success"]:
        raise RunError(f"Could not download {name}:\n{done['LOG']}")
    return path


def save_partial_log(sas: Session, root: Path, remote: str, program: Path) -> str:
    """Fetch what a stopped program logged, in a new session, and say where it is."""
    log = check_sas_logs.log_for(program)
    print("  Fetching the log it wrote so far...", flush=True)
    sas.restart()
    try:
        path = download(sas, root, remote, log.as_posix())
    except RunError:
        return "It wrote no log."
    check_sas_logs.fix([path], root)
    tail = path.read_text(encoding="utf-8", errors="replace").splitlines()[-15:]
    return "\n".join([f"Its log so far is in {log}. The last lines:", *tail])


def run_program(
    sas: Session, root: Path, remote: str, commit: str, program: Path, limit: float
) -> list[str]:
    """Run one program, save its log in the clone and return what is wrong with it."""
    log = check_sas_logs.log_for(program)
    # Delete the last run's log first, so a run that writes none cannot show an old one.
    session_log = submit(
        sas,
        f"data _null_;\n  rc = filename('_old', '{remote}/{log.as_posix()}');\n"
        "  if fexist('_old') then rc = fdelete('_old');\n  rc = filename('_old');\nrun;\n"
        f"%let LAB_DIR = {remote};\n%let RUN_COMMIT = {commit};\n"
        f'%include "&LAB_DIR./{RUNNER.as_posix()}";\n'
        f"%save_log({program.with_suffix('').as_posix()})",
        limit,
    )
    try:
        path = download(sas, root, remote, log.as_posix())
    except RunError:
        tail = "\n".join(session_log.splitlines()[-25:])
        return [f"{log}: SAS wrote no log. End of the session log:\n{tail}"]
    check_sas_logs.fix([path], root)
    problems, review = check_sas_logs.check_log(root, log)
    for note in review:
        print(f"  review: {note}")
    return problems


def download_reports(sas: Session, root: Path, remote: str) -> None:
    """Fetch the Excel and PDF reports to look at. They are git-ignored."""
    names = sas.dirlist(f"{remote}/{REPORTS.as_posix()}")
    names = [name for name in names if re.fullmatch(r"\w[\w.-]*", name)]
    for name in names:
        download(sas, root, remote, f"{REPORTS.as_posix()}/{name}")
    print(f"Downloaded {len(names)} report file(s) to {REPORTS}/ (not committed).")


def run_programs(
    sas: Session, root: Path, remote: str, commit: str, programs: list[Path], limit: float
) -> dict[Path, list[str]]:
    """Run every program and return the problems of those that failed."""
    failed = {}
    for number, program in enumerate(programs, start=1):
        print(f"[{number}/{len(programs)}] {program}", flush=True)
        try:
            problems = run_program(sas, root, remote, commit, program, limit)
        except TimeLimitError as error:
            problems = [
                f"{error} The code may leave a quote, a bracket or an %IF block open. If it only "
                f"needs longer, use ARGS=--timeout=<minutes>. "
                f"{save_partial_log(sas, root, remote, program)}"
            ]
        except KeyboardInterrupt:
            print("\nStopping SAS. Press Ctrl+C again to skip fetching the log.", flush=True)
            print(save_partial_log(sas, root, remote, program))
            raise
        if problems:
            failed[program] = problems
            print(f"  FAILED: {len(problems)} problem(s)")
    if check_sas_logs.PIPELINE in programs:
        download_reports(sas, root, remote)
    return failed


def commit_and_push(root: Path, branch: str, commit: str) -> None:
    """Commit every new log that passes, including one left by an earlier --no-push run."""
    good = [
        log.as_posix()
        for log in check_sas_logs.find_logs(root)
        if not check_sas_logs.check_log(root, log)[0]
        and git(root, "status", "--porcelain", "--untracked-files=all", "--", log.as_posix())
    ]
    if good:
        git(root, "add", "--", *good)
        git(root, "commit", "-m", f"results: save SAS OnDemand logs of {commit[:7]}", "--", *good)
    # Push even without a new log: an earlier push may have failed after its commit.
    git(root, "push", "origin", f"HEAD:refs/heads/{branch}")
    print(f"Pushed {branch} with {len(good)} new log(s). CI checks them on the pull request.")


def report_failures(failed: dict[Path, list[str]]) -> None:
    print(f"\n{len(failed)} program(s) failed; their logs were not committed:", file=sys.stderr)
    for program, problems in failed.items():
        print(f"\n{program}", file=sys.stderr)
        for problem in problems[:10]:
            print(f"- {problem}", file=sys.stderr)
        if len(problems) > 10:
            print(f"- and {len(problems) - 10} more", file=sys.stderr)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Run this branch in SAS OnDemand.")
    parser.add_argument("programs", nargs="*", help="paths such as tests/test_validate_ds.sas")
    parser.add_argument("--all", action="store_true", help="also run programs with a good log")
    parser.add_argument("--no-push", action="store_true", help="stop after the log checks")
    parser.add_argument(
        "--timeout",
        type=float,
        default=PROGRAM_MINUTES,
        metavar="MINUTES",
        help=f"stop a program that runs longer than this (default {PROGRAM_MINUTES})",
    )
    parser.add_argument("--check", action="store_true", help="only sign in and show the release")
    args = parser.parse_args(argv)
    try:
        if args.check:
            check_connection()
            return 0
        branch = check_branch(ROOT)
        if not args.no_push:
            check_identity(ROOT)
        commit = git(ROOT, "rev-parse", "HEAD")
        programs = choose_programs(ROOT, args.programs, args.all)
        failed: dict[Path, list[str]] = {}
        if programs:
            check_login(Path.home())
            sas = Session()
            try:
                remote = f"{remote_home(sas)}/{RUN_FOLDER}"
                upload_sources(sas, ROOT, remote, programs)
                failed = run_programs(sas, ROOT, remote, commit, programs, args.timeout * 60)
            finally:
                sas.endsas()
        else:
            print("Every program has an up-to-date log. Use --all to run them again.")
        if args.no_push:
            print("Nothing was committed (--no-push).")
        else:
            commit_and_push(ROOT, branch, commit)
    except RunError as error:
        print(f"\nStopped: {error}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        print(
            "\nStopped. SAS was ended and nothing was committed. Finished logs are in "
            "results/logs/; make sas-run continues with the rest.",
            file=sys.stderr,
        )
        return 130
    if failed:
        report_failures(failed)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
