# Development Environment

Where to edit the repo and run its checks. SAS itself runs in SAS OnDemand
([`SAS_ONDEMAND.md`](SAS_ONDEMAND.md)); nothing here runs SAS.

| Tool | Used for | Installed |
| --- | --- | --- |
| Python 3.11 with `ci/requirements.txt` | `make lint`, `make test`, `make validate` | By default |
| Node.js for markdownlint, shellcheck | `make lint`, pre-commit | By pre-commit, on first use |
| `integrations/python/requirements.txt` (SASPy, swat, pandas, Jupyter) | SAS-to-Python migration experiments | `make setup-migration` |
| Java runtime (`default-jre-headless`) | SASPy's IOM connection to SAS OnDemand or a SAS 9.4 Workspace Server | `make setup-migration`, with apt when sudo needs no password |

## Dev Container (Recommended)

[`.devcontainer/`](../.devcontainer/) uses the prebuilt `devcontainers/python:3.11` image with
no build step, then installs `ci/requirements.txt`, which takes seconds. Open the repo in VS
Code and choose **Reopen in Container**. The repo is mounted at
`/workspaces/sas-modernization-lab`, and `PROJECT_ROOT`, `PYTHONPATH` and `SASPY_CFG` point
there.

The first `make lint` or commit takes about a minute longer while pre-commit sets up its
markdownlint and shellcheck environments. For migration experiments, run
`make setup-migration` once; it adds about 650 MB of Python packages plus a headless Java
runtime. `make test-sas` then checks that SASPy reaches SAS OnDemand; setup is in
[`integrations/python/README.md`](../integrations/python/README.md).

The container installs only the SAS, Python, Pylance and Ruff extensions. Add others, such as
Jupyter or GitLens, from the Extensions view; VS Code remembers them for this container.

### On Windows

Docker Desktop with WSL 2 integration, or Docker Engine inside WSL, is enough.

- Clone inside WSL, not under `C:\` (`/mnt/c`). It works from either place, but file access
  across `/mnt/c` is several times slower:

  ```bash
  cd ~ && git clone https://github.com/sahithisarvepalli/sas-modernization-lab.git
  cd sas-modernization-lab && code .
  ```

- [`.gitattributes`](../.gitattributes) checks out text files with LF on every OS. A clone made
  before it existed, with `core.autocrlf=true`, still has CRLF files, and bash fails on them
  with errors such as `set: pipefail: invalid option name`. Refresh the working tree once (this
  discards uncommitted changes):

  ```bash
  git rm -rq --cached . && git reset --hard
  ```

- If the build still fails, run **Dev Containers: Show Container Log** and read the lines just
  before `Command failed`.

## Local Setup Without the Container

On Linux, macOS or WSL:

```bash
python3.11 -m venv .venv && source .venv/bin/activate
make install              # ci/requirements.txt
make setup-migration       # only for migration experiments
pre-commit install
export PROJECT_ROOT="$PWD"
make lint && make test && make validate
```

pre-commit fetches markdownlint and shellcheck itself. Java is needed only for SASPy's IOM
mode; `make setup-migration` installs `default-jre-headless` with apt when sudo needs no
password, and otherwise prints the command.
