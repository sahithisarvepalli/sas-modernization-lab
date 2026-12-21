#!/bin/bash
# Runs once inside the container after it is created (postCreateCommand). Installs only what
# make lint, make test and make validate need; `make setup-migration` adds the SASPy stack.
set -euo pipefail

# The workspace is a bind mount owned by the host user; trust it without touching the
# git identity VS Code copies in from the host.
git config --global --add safe.directory "$PWD"

# A Windows checkout mounted from /mnt/c reports every file as mode-changed.
git config core.fileMode false

# pip installs into ~/.local as the vscode user; devcontainer.json puts its bin on PATH.
export PATH="$HOME/.local/bin:$PATH"
# Wheels only: no package setup scripts run at install time.
python -m pip install --no-cache-dir --disable-pip-version-check --only-binary :all: \
    -r ci/requirements.txt

# Register the git hook only; pre-commit builds each hook's environment on first use.
pre-commit install

echo "Dev container ready: run make lint, make test and make validate."
