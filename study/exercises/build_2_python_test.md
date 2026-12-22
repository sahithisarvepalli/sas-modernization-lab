# Build 2: A Python Smoke Test That Can Fail

**Goal:** `ci/tests/test_check_sas_modules.py` (was `tests/test_python_entry.py`) fails when a SAS module folder is missing or renamed.

**Why it matters:** a test that cannot fail proves nothing. Interviewers who look at CI notice.
Revision topic: [09 Validation](../revision/09_validation.md).

## Where

- [`ci/check_sas_modules.py`](../../ci/check_sas_modules.py): `MODULE_ROOTS` lists
  `src/sas/module_*`, but the modules live in `src/modules/`. The payload returns names only,
  so the test passes anyway.
- [`ci/tests/test_check_sas_modules.py`](../../ci/tests/test_check_sas_modules.py)

## Hints

1. Discover module folders on disk (`Path.glob`) instead of a hardcoded list.
2. Return which expected modules exist and which are missing; let `status` reflect that.
3. Write the failing test first: point it at a temporary folder with one module missing
   (`tmp_path` fixture) and check that it reports the gap.

## Acceptance Criteria

- [ ] `MODULE_ROOTS` (or its replacement) points at `src/modules/`.
- [ ] A test using `tmp_path` proves a missing module is reported.
- [ ] `python ci/check_sas_modules.py` still passes on the real repo.
- [ ] `ruff check` passes.

**Suggested commit message:** `test: discover SAS modules on disk; fail when one is missing`
