# Python Integrations (Optional)

[![Python](https://img.shields.io/badge/Python-3.11-3776AB?logo=python)](https://python.org)
[![saspy](https://img.shields.io/badge/saspy-5.x-blue)](https://sassoftware.github.io/saspy/)

Runs this repo's SAS from Python. `make sas-run` uses SASPy to run programs in SAS OnDemand and
bring their logs back; [`docs/SAS_ONDEMAND.md`](../../docs/SAS_ONDEMAND.md#run-from-your-computer)
has the steps. CI tests the runner with a stand-in for SAS and never connects. The SAS Viya and
SAS 9.4 server helpers have not been run against a live server; they are here for the
modernization exercises ([revision 10](../../study/revision/10_modernization_integration.md),
[Build 8](../../study/exercises/build_8_migration_parity.md)).

| File | What it does |
| --- | --- |
| [`run_on_sas.py`](run_on_sas.py) | `make sas-run` and `make sas-check`: runs programs in SAS OnDemand, checks and pushes their logs |
| [`sas_login.py`](sas_login.py) | `make sas-login`: saves the SAS OnDemand login and region outside the repo |
| [`sascfg_oda.py`](sascfg_oda.py) | SASPy config for SAS OnDemand; holds no login |
| [`requirements-ondemand.txt`](requirements-ondemand.txt) | SASPy only, installed by `make sas-setup` |
| [`saspy_session.py`](saspy_session.py) | Context manager for a SASPy session, settings from environment variables |
| [`viya_client.py`](viya_client.py) | SAS Viya REST API client scaffold (OAuth 2.0 client credentials) |
| [`saspy_config.py`](saspy_config.py) | SASPy connection profiles |
| [`sascfg_personal.py.example`](sascfg_personal.py.example) | Template for your own SAS 9.4 or Viya config; the real file is git-ignored |
| [`tests/test_oda_smoke.py`](tests/test_oda_smoke.py) | Opt-in SASPy smoke test against SAS OnDemand (`make test-sas`) |
| [`tests/`](tests/) | Tests of the runner and the login, part of `make test` |
| [`requirements.txt`](requirements.txt) | SASPy, swat, pandas, Jupyter and the rest; CI does not install these |

`make setup-migration` installs everything, including what `make sas-setup` installs, and copies
`sascfg_personal.py.example` to `sascfg_personal.py` if that file is missing.

## SAS OnDemand From Python

After `make sas-setup` and `make sas-login`, from the repo root:

```python
import saspy

sas = saspy.SASsession(cfgfile="integrations/python/sascfg_oda.py", results="TEXT")
print(sas.submit("proc means data=sashelp.class; run;")["LST"])
sas.endsas()
```

`make test-sas` is an opt-in smoke test of that connection: it counts `sashelp.class` (19 rows)
in a `DATA _NULL_` step and pulls it into pandas with `sd2df`. It skips when SASPy, Java or a
login is missing, and the pandas part needs `make setup-migration`.

| Variable | Default | Used for |
| --- | --- | --- |
| `ODA_REGION` | `git config sas.region`, then `apse1-2` | Home region |
| `ODA_USER`, `ODA_PASSWORD` | none | Login to use instead of `~/.authinfo` |
| `JAVA` | `java` on `PATH` | Java 8u162 or later, for SASPy's connection |

Host names and the login format follow
[SAS's SASPy page for OnDemand](https://support.sas.com/ondemand/saspy.html).

## SASPy Profiles

`integrations/python/saspy_config.py` provides these connection profiles:

| Profile | Use Case |
| --- | --- |
| `stdio_local` | Local SAS executable |
| `iom_workspace` | SAS 9.4 Workspace Server |
| `http_viya` | SAS Viya 4 Compute API |

Example:

```python
import saspy

sas = saspy.SASsession(cfgfile="integrations/python/saspy_config.py", cfgname="stdio_local")
print(sas.submit("proc options; run;")["LOG"])
sas.endsas()
```

## Running the Pipeline Through SASPy

Every pipeline program finds the repo through the `PROJECT_ROOT` environment variable. Set it
before the session starts; the dev container sets it for you.

```python
import os
import saspy

os.environ["PROJECT_ROOT"] = os.getcwd()  # the repo folder; SAS inherits it
sas = saspy.SASsession(cfgfile="integrations/python/saspy_config.py", cfgname="stdio_local")
result = sas.submit(open("src/pipeline/run_pipeline.sas").read())
print(result["LOG"][-2000:])
sas.endsas()
```

This snippet has not been run against a live SAS session from this repo.

- [SASPy Documentation](https://sassoftware.github.io/saspy/)
