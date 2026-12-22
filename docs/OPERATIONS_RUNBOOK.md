# Operations Runbook

## Local bootstrap checks

```bash
make install
make lint
make test
make validate
```

## CI expectations

- `Validate` runs the same four commands on every pull request
- It fails while the pipeline or a SAS test has no passing log of the current code; run
  `make sas-run` ([guide](SAS_ONDEMAND.md#every-run))

## Incident response

If CI fails:

1. Re-run the failing command locally.
2. Fix the specific scaffold or guardrail issue.
3. Update docs if operating steps changed.
