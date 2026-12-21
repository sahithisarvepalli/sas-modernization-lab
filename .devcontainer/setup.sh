#!/bin/bash
# Runs once inside the container after it is created (postCreateCommand).
set -euo pipefail

# The workspace is a bind mount owned by the host user; trust it without touching the
# git identity VS Code copies in from the host.
git config --global --add safe.directory "$PWD"

# A Windows checkout mounted from /mnt/c reports every file as mode-changed.
git config core.fileMode false

pre-commit install --install-hooks || echo "pre-commit hooks not installed; run 'pre-commit install' later"

echo "Dev container ready: run make lint, make test and make validate."
