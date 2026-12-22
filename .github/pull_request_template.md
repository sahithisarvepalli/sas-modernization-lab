# Pull Request

## Summary

## Type of change

- [ ] SAS macro / program addition or update
- [ ] SAS test or saved SAS OnDemand logs
- [ ] SASPy / Python interop change (`integrations/python/`)
- [ ] SAS Viya workflow addition
- [ ] CI / guardrail / tooling change
- [ ] Documentation update

## SAS-specific checklist

- [ ] All new `.sas` files include the required header block
  (`Purpose:`, `Inputs:`, `Outputs:`, `Usage:`)
- [ ] No hardcoded absolute `libname` paths; code finds the repo through `%sysget(PROJECT_ROOT)`
- [ ] No risky shell-execution patterns (`x` command, `systask`, `filename pipe`)
- [ ] SASPy / Viya credentials read from environment — no secrets in code
- [ ] Changed SAS run in SAS OnDemand (`make sas-run`); logs committed under `results/logs/`, or the PR says why not

## Validation

- `make lint`:
- `make test`:
- `make validate`:

## CI workflow summary

- CI:
- SAS Static Checks:
- Repo Guardrails:

## Follow-up backlog

- [ ] Module A implementation
- [ ] Module B modernization simulation
- [ ] Module C API reporting expansion
