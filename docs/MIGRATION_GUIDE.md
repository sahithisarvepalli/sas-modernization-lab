# Migration Guide

## Legacy SAS to modernized workflow

1. Isolate reusable logic into macros under `sas_code/macros/`.
2. Separate module-specific programs under `sas_code/modules/module_*`.
3. Externalize environment and path assumptions into `config/`.
4. Add Python interoperability only at defined handoff points (`src/python/`).
5. Validate code through SAS static checks and repository guardrails before PR submission.

For worked practice on each step, see the exercise briefs in [`study/exercises/`](../study/exercises/).
