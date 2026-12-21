# Branching Strategy

- `main` remains the protected integration branch.
- Create short-lived feature branches for bootstrap and module work, named by kind and
  topic: `feat/`, `fix/`, `refactor/`, `docs/`, `test/`, `ci/`.
- Rebase on `main` instead of merging `main` into a branch, so history has no merge commits
  from branches.
- Keep changes additive and validate with `make lint`, `make test`, and
  `make validate` before opening a PR.
- Capture replication vs adaptation notes in every bootstrap-related PR.
