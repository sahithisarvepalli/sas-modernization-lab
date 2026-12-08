# Build 2: A Python Smoke Test That Can Fail

**Goal:** `tests/test_python_entry.py` fails when a SAS module folder is missing or renamed.

**Why it matters:** a test that cannot fail proves nothing. Interviewers who look at CI notice.
Revision topic: [09 Validation](../revision/09_validation.md).

## Where

- [`src/python/interop_entry.py`](../../src/python/interop_entry.py): `MODULE_ROOTS` lists
  `src/sas/module_*`, but the modules live in `sas_code/modules/`. The payload returns names only,
  so the test passes anyway.
- [`tests/test_python_entry.py`](../../tests/test_python_entry.py)

## Hints

1. Discover module folders on disk (`Path.glob`) instead of a hardcoded list.
2. Return which expected modules exist and which are missing; let `status` reflect that.
3. Write the failing test first: point it at a temporary folder with one module missing
   (`tmp_path` fixture) and check that it reports the gap.

## Acceptance Criteria

- [ ] `MODULE_ROOTS` (or its replacement) points at `sas_code/modules/`.
- [ ] A test using `tmp_path` proves a missing module is reported.
- [ ] The existing smoke test still passes on the real repo.
- [ ] `ruff check` passes.

**Suggested commit message:** `test: discover SAS modules on disk; fail when one is missing`
