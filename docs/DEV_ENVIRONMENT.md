# Development Environment

Where to edit the repo and run its checks. SAS itself runs in SAS OnDemand
([`SAS_ONDEMAND.md`](SAS_ONDEMAND.md)); nothing here runs SAS.

Two ways to set up, both giving the same tools:

| Tool | Used for |
| --- | --- |
| Python 3.11 with `ci/requirements.txt` | `make test`, `make validate`, pre-commit |
| `integrations/python/requirements.txt` (SASPy, swat, pandas, Jupyter) | SAS-to-Python migration experiments |
| Java (JDK) | SASPy's IOM connection to a SAS 9.4 Workspace Server |
| markdownlint, shellcheck | `make lint` and pre-commit |

## Dev Container (Recommended)

The image in [`.devcontainer/`](../.devcontainer/) installs everything in the table above.
Open the repo in VS Code and choose **Reopen in Container**. The repo is mounted at
`/workspaces/sas-modernization-lab`, and `PROJECT_ROOT`, `PYTHONPATH` and `SASPY_CFG` point
there. JupyterLab is forwarded on port 8888.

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
make install                                           # ci/requirements.txt
pip install -r integrations/python/requirements.txt   # only for migration experiments
npm install -g markdownlint-cli                        # needs Node.js
pre-commit install --install-hooks
export PROJECT_ROOT="$PWD"
make lint && make test && make validate
```

Install `shellcheck` and a JDK with the system package manager, for example
`sudo apt install shellcheck default-jdk-headless` on Ubuntu.
