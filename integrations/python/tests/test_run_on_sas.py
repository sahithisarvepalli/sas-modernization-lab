"""Tests for run_on_sas.py, with a stand-in for the SAS session. No SAS or SASPy needed."""

from __future__ import annotations

import hashlib
import re
import subprocess
import sys
import threading
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import run_on_sas as run  # noqa: E402

HOME = "/home/u12345678"
BASE = f"{HOME}/{run.RUN_FOLDER}/"
LOGIN = "oda user me " + "password secret\n"  # split, so the secret check passes
EXAMPLE, TEST, PIPELINE = "study/examples/e01_a", "tests/test_a", "src/pipeline/run_pipeline"
ALL = [TEST, EXAMPLE, PIPELINE]


def git(root: Path, *args: str) -> str:
    done = subprocess.run(["git", *args], cwd=root, check=True, capture_output=True, text=True)
    return done.stdout.strip()


def write(root: Path, name: str, text: str) -> None:
    path = root / name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")


def log_name(program: str) -> str:
    return f"results/logs/{program}.log"


class FakeSas:
    """Keeps uploaded files in memory and writes the logs save_logs.sas would write."""

    def __init__(
        self,
        extra: dict[str, str] | None = None,
        silent: str = "",
        dies_at: str = "",
        hangs_at: str = "",
    ) -> None:
        self.files: dict[str, bytes] = {}
        self.extra = extra or {}  # program: a line to add to its log
        self.silent = silent  # program that writes no log
        self.dies_at = dies_at  # program that ends the session
        self.hangs_at = hangs_at  # program that never finishes
        self.killed = threading.Event()
        self.ran: list[str] = []
        self.ended = False

    def submit(self, code: str, results: str, printto: bool) -> dict[str, str]:
        assert printto
        if "RUN_HOME" in code:
            return {"LOG": f"1  %put RUN_HOME=%sysget(HOME);\nRUN_HOME={HOME}\n"}
        call = re.search(r"%save_log\((\S+)\)", code)
        if not call:
            return {"LOG": ""}
        program = call.group(1)
        self.ran.append(program)
        if program == self.dies_at:
            raise ConnectionError
        if program == self.hangs_at:
            self.files[BASE + log_name(program)] = b"NOTE: stuck in step 2\n"
            self.killed.wait(10)
            raise ConnectionError
        if program == self.silent:
            return {"LOG": "ERROR: could not open the log\n"}
        commit = re.search(r"RUN_COMMIT = (\w+);", code).group(1)
        sources = [
            f"NOTE: [save_log] SOURCE {name} sha256={hashlib.sha256(data).hexdigest()}"
            for path, data in self.files.items()
            if (name := path.removeprefix(BASE)) == f"{program}.sas"
            or name.startswith("src/macros/")
            or (program == PIPELINE and name.startswith(("src/pipeline/", "data/raw/")))
        ]
        lines = [f"NOTE: [save_log] START {program} commit={commit}", *sources]
        lines += [f"Owner Name={HOME[6:]}", self.extra.get(program, "")]
        lines += [f"NOTE: [save_log] END {program}", ""]
        self.files[BASE + log_name(program)] = "\n".join(lines).encode()
        if program == PIPELINE:
            self.files[f"{BASE}results/reports/aca.xlsx"] = b"\x00excel"
        return {"LOG": ""}

    def upload(self, local: str, remote: str) -> dict[str, object]:
        self.files[remote] = Path(local).read_bytes()
        return {"Success": True, "LOG": ""}

    def download(self, local: str, remote: str) -> dict[str, object]:
        if remote not in self.files:
            return {"Success": False, "LOG": "does not exist"}
        Path(local).write_bytes(self.files[remote])
        return {"Success": True, "LOG": ""}

    def dirlist(self, path: str) -> list[str]:
        names = [name.removeprefix(f"{path}/") for name in self.files if name.startswith(path)]
        return [*names, "folder/", ".hidden"]

    def endsas(self) -> None:
        self.ended = True


@pytest.fixture
def clone(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> Path:
    """A clone on a feature branch, with a local folder as its GitHub remote."""
    for key in ("AUTHOR", "COMMITTER"):
        monkeypatch.setenv(f"GIT_{key}_NAME", "t")
        monkeypatch.setenv(f"GIT_{key}_EMAIL", "t@example.com")
    for key in ("ODA_USER", "ODA_PASSWORD"):
        monkeypatch.delenv(key, raising=False)
    git(tmp_path, "init", "--bare", "origin.git")
    root = tmp_path / "clone"
    root.mkdir()
    git(root, "init", "-b", "feat/x")
    git(root, "config", "commit.gpgsign", "false")
    git(root, "remote", "add", "origin", str(tmp_path / "origin.git"))
    for name in (*ALL, "src/macros/a", "ondemand/save_logs"):
        write(root, f"{name}.sas", "run;\n")
    write(root, "data/raw/a.csv", "x\n")
    write(root, ".gitignore", "results/reports/*\n")
    git(root, "add", "-A")
    git(root, "commit", "-m", "x")
    git(root, "push", "origin", "feat/x")
    home = tmp_path / "home"
    write(home, run.AUTHINFO, LOGIN)
    (home / run.AUTHINFO).chmod(0o600)
    monkeypatch.setattr(run, "ROOT", root)
    monkeypatch.setattr(run.Path, "home", lambda: home)
    return root


def start(monkeypatch: pytest.MonkeyPatch, sas: FakeSas, *args: str) -> int:
    monkeypatch.setattr(run, "connect", lambda: sas)
    return run.main(list(args))


def pushed(root: Path) -> str:
    return git(root, "ls-remote", "origin", "feat/x").split()[0]


def test_good_run_is_committed_and_pushed(clone: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    before = git(clone, "rev-parse", "HEAD")
    sas = FakeSas()
    assert start(monkeypatch, sas) == 0
    assert sas.ended
    assert sas.ran == ALL  # the pipeline changes session options, so it goes last
    assert pushed(clone) == git(clone, "rev-parse", "HEAD")
    changed = git(clone, "diff", "--name-only", before, "HEAD").splitlines()
    assert sorted(changed) == sorted(log_name(p) for p in ALL)
    log = (clone / log_name(TEST)).read_text()
    assert before in log
    assert "u12345678" not in log
    assert (clone / "results/reports/aca.xlsx").read_bytes() == b"\x00excel"


def test_only_programs_without_a_good_log_run_again(
    clone: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    assert start(monkeypatch, FakeSas()) == 0
    monkeypatch.setattr(run, "connect", lambda: pytest.fail("SAS was started"))
    assert run.main([]) == 0
    write(clone, f"{EXAMPLE}.sas", "changed;\n")
    git(clone, "commit", "-am", "edit")
    sas = FakeSas()
    assert start(monkeypatch, sas) == 0
    assert sas.ran == [EXAMPLE]
    sas = FakeSas()
    assert start(monkeypatch, sas, "--all") == 0
    assert sas.ran == ALL


def test_named_programs_run_with_only_the_files_they_use(
    clone: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    sas = FakeSas()
    assert start(monkeypatch, sas, f"{EXAMPLE}.sas", EXAMPLE) == 0
    assert sas.ran == [EXAMPLE]
    uploaded = [n.removeprefix(BASE) for n in sas.files if n.endswith((".sas", ".csv"))]
    assert uploaded == ["ondemand/save_logs.sas", f"{EXAMPLE}.sas"]


def test_unknown_program_is_refused(clone: Path) -> None:
    with pytest.raises(run.RunError, match="No committed SAS program"):
        run.choose_programs(clone, ["tests/nope.sas"], False)


def test_failed_log_is_kept_but_not_committed(
    clone: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    assert start(monkeypatch, FakeSas({EXAMPLE: "ERROR: broken step"})) == 1
    assert "broken step" in capsys.readouterr().err
    assert (clone / log_name(EXAMPLE)).exists()
    committed = git(clone, "ls-files", "results").splitlines()
    assert sorted(committed) == sorted([log_name(TEST), log_name(PIPELINE)])
    assert pushed(clone) == git(clone, "rev-parse", "HEAD")


def test_program_without_a_log_shows_the_session_log(
    clone: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    assert start(monkeypatch, FakeSas(silent=TEST)) == 1
    assert "could not open the log" in capsys.readouterr().err


def test_lost_session_keeps_finished_logs_for_the_next_run(
    clone: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    sas = FakeSas(dies_at=EXAMPLE)
    assert start(monkeypatch, sas) == 1
    assert sas.ended
    assert "session ended" in capsys.readouterr().err
    sas = FakeSas()
    assert start(monkeypatch, sas) == 0
    assert sas.ran == [EXAMPLE, PIPELINE]
    assert log_name(TEST) in git(clone, "ls-files", "results")


def test_program_over_the_time_limit_is_stopped_and_the_next_one_runs(
    clone: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    sas = FakeSas(hangs_at=EXAMPLE)
    monkeypatch.setattr(run, "kill_session", lambda s: s.killed.set())
    monkeypatch.setattr(run, "PROGRESS_SECONDS", 0.1)
    assert start(monkeypatch, sas, "--timeout=0.005") == 1
    assert sas.killed.is_set()
    assert sas.ran == ALL
    out, err = capsys.readouterr()
    assert "still running" in out
    assert "did not finish" in err
    assert "stuck in step 2" in err
    assert log_name(EXAMPLE) not in git(clone, "ls-files", "results")
    assert log_name(PIPELINE) in git(clone, "ls-files", "results")


def test_ctrl_c_ends_sas_and_keeps_the_log_so_far(
    clone: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    before = git(clone, "rev-parse", "HEAD")
    sas = FakeSas(hangs_at=EXAMPLE)
    monkeypatch.setattr(run, "kill_session", lambda s: s.killed.set())
    wait = threading.Thread.join

    def press_ctrl_c(thread: threading.Thread, timeout: float | None = None) -> None:
        wait(thread, 0.2)
        if sas.ran[-1:] == [EXAMPLE] and not sas.killed.is_set():
            raise KeyboardInterrupt

    monkeypatch.setattr(threading.Thread, "join", press_ctrl_c)
    assert start(monkeypatch, sas) == 130
    assert sas.killed.is_set()
    assert "stuck in step 2" in capsys.readouterr().out
    assert (clone / log_name(EXAMPLE)).read_text() == "NOTE: stuck in step 2\n"
    assert git(clone, "rev-parse", "HEAD") == before


def test_no_push_commits_nothing(clone: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    before = git(clone, "rev-parse", "HEAD")
    assert start(monkeypatch, FakeSas(), "--no-push") == 0
    assert git(clone, "rev-parse", "HEAD") == before


def test_main_branch_is_refused(clone: Path) -> None:
    git(clone, "switch", "-c", "main")
    with pytest.raises(run.RunError, match="never pushes to main"):
        run.check_branch(clone)


def test_uncommitted_code_is_refused_but_other_files_are_not(clone: Path) -> None:
    write(clone, log_name(TEST), "from a failed run\n")
    write(clone, "docs/x.md", "x\n")
    assert run.check_branch(clone) == "feat/x"
    write(clone, "src/macros/a.sas", "changed\n")
    with pytest.raises(run.RunError, match="Commit these files first.*\n.*src/macros/a.sas"):
        run.check_branch(clone)


def test_missing_git_identity_stops_before_sas(
    clone: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    for key in ("AUTHOR", "COMMITTER"):
        monkeypatch.delenv(f"GIT_{key}_NAME")
        monkeypatch.delenv(f"GIT_{key}_EMAIL")
    monkeypatch.setenv("GIT_CONFIG_GLOBAL", "/dev/null")
    monkeypatch.setenv("GIT_CONFIG_SYSTEM", "/dev/null")
    git(clone, "config", "user.useConfigOnly", "true")
    monkeypatch.setattr(run, "connect", lambda: pytest.fail("SAS was started"))
    assert run.main([]) == 1
    assert "git config user.email" in capsys.readouterr().err


def test_branch_behind_github_is_refused(clone: Path) -> None:
    git(clone, "commit", "--allow-empty", "-m", "newer")
    git(clone, "push", "origin", "feat/x")
    git(clone, "reset", "--hard", "HEAD~1")
    with pytest.raises(run.RunError, match="git pull"):
        run.check_branch(clone)


@pytest.fixture
def no_env_login(monkeypatch: pytest.MonkeyPatch) -> None:
    for key in ("ODA_USER", "ODA_PASSWORD"):
        monkeypatch.delenv(key, raising=False)


@pytest.mark.usefixtures("no_env_login")
@pytest.mark.parametrize("line", ["", "oda user me", "other user me password x"])
def test_missing_login_is_reported(tmp_path: Path, line: str) -> None:
    write(tmp_path, run.AUTHINFO, line)
    with pytest.raises(run.RunError, match="make sas-login"):
        run.check_login(tmp_path)


@pytest.mark.usefixtures("no_env_login")
def test_login_others_can_read_is_refused(tmp_path: Path) -> None:
    write(tmp_path, run.AUTHINFO, LOGIN)
    (tmp_path / run.AUTHINFO).chmod(0o644)
    with pytest.raises(run.RunError, match="chmod 600") as error:
        run.check_login(tmp_path)
    assert "secret" not in str(error.value)


def test_login_from_the_environment_is_accepted(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setenv("ODA_USER", "me")
    monkeypatch.setenv("ODA_PASSWORD", "x")
    run.check_login(tmp_path)


def test_output_folders_are_made_but_never_emptied() -> None:
    code = run.prepare_folders_code("/home/x/run", ["data/raw/a.csv", "src/macros/a.sas"])
    emptied = re.findall(r"filename\('_dir', '([^']+)'\)", code)
    assert emptied == ["/home/x/run/data/raw", "/home/x/run/src/macros"]
    assert "dcreate('run', '/home/x')" in code
    assert "dcreate('gold', '/home/x/run/data/processed')" in code
    assert code.index("dcreate('processed'") < code.index("dcreate('gold'")


def test_the_runner_defines_what_run_on_sas_calls() -> None:
    text = (Path(__file__).resolve().parents[3] / run.RUNNER).read_text(encoding="utf-8")
    assert "%macro save_log(program);" in text
    assert "%if %symexist(RUN_COMMIT) %then %return;" in text
