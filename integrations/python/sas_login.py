"""Ask for the SAS OnDemand login and region once, and save them outside the repo.

``make sas-login`` runs it; ``make sas-check`` and ``make sas-run`` run it with ``--if-missing``. The login goes to ``.authinfo`` (``_authinfo`` on
Windows) in your home folder, readable only by you, where SASPy looks for it. The region goes to
the clone's git settings.
"""

from __future__ import annotations

import argparse
import getpass
import os
import sys
from pathlib import Path

import run_on_sas
from sascfg_oda import REGIONS, find_region


def has_login(home: Path) -> bool:
    try:
        run_on_sas.check_login(home)
    except run_on_sas.RunError:
        return False
    return True


def ask_word(prompt: str, secret: bool = False) -> str:
    """Ask until the answer is one word: SASPy splits the login file on spaces."""
    while True:
        answer = (getpass.getpass if secret else input)(prompt).strip()
        if len(answer.split()) == 1:
            return answer
        print("It cannot be empty or contain a space.")


def ask_region(current: str) -> str:
    print("Home region: the code in your SAS Studio web address, one of")
    print("  " + ", ".join(f"{key} ({name})" for key, name in REGIONS.items()))
    while True:
        answer = input(f"Region [{current}]: ").strip() or current
        # Return the listed value, never the typed text: it is passed to git.
        for region in REGIONS:
            if region == answer:
                return region
        print("Type one of the values above, for example euw1.")


def save_login(home: Path, user: str, password: str) -> Path:
    """Replace the oda line and keep any other line in the file."""
    path = home / run_on_sas.AUTHINFO
    lines = path.read_text(encoding="utf-8").splitlines() if path.is_file() else []
    kept = [line for line in lines if line.split()[:1] != ["oda"]]
    text = "\n".join([*kept, f"oda user {user} password {password}", ""])
    # Create the new file with its permissions already set, then swap it in.
    draft = path.with_name(path.name + ".new")
    draft.unlink(missing_ok=True)
    handle = os.open(draft, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(handle, "w", encoding="utf-8") as file:
        file.write(text)
    draft.replace(path)
    return path


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Save your SAS OnDemand login.")
    parser.add_argument("--if-missing", action="store_true", help="do nothing if one is saved")
    args = parser.parse_args(argv)
    home = Path.home()
    if args.if_missing and has_login(home):
        return 0
    if not sys.stdin.isatty():
        print("No SAS OnDemand login yet. In a terminal, run: make sas-login")
        return 0 if args.if_missing else 1
    print("SAS OnDemand for Academics login. It is saved in your home folder, not in the repo.")
    try:
        user = ask_word("User ID or email: ")
        password = ask_word("Password (not shown): ", secret=True)
        region = ask_region(find_region())
    except (KeyboardInterrupt, EOFError):
        print("\nNothing was saved. Run make sas-login when you are ready.")
        return 0 if args.if_missing else 1
    path = save_login(home, user, password)
    run_on_sas.git(run_on_sas.ROOT, "config", "sas.region", region)
    os.environ["ODA_REGION"] = region
    print(f"Saved in {path}.")
    return run_on_sas.main(["--check"])


if __name__ == "__main__":
    raise SystemExit(main())
