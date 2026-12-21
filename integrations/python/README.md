# Python Integrations (Optional)

[![Python](https://img.shields.io/badge/Python-3.11-3776AB?logo=python)](https://python.org)
[![saspy](https://img.shields.io/badge/saspy-5.x-blue)](https://sassoftware.github.io/saspy/)

SASPy and SAS Viya REST helpers for running this repo's SAS from Python. Nothing in the SAS
OnDemand workflow or in CI uses them. `make test-sas` checks that SASPy can reach SAS OnDemand
for Academics; the other helpers have not been run against a live SAS server.
They are kept here, apart from the SAS code, for the modernization exercises
([revision 10](../../study/revision/10_modernization_integration.md),
[Build 8](../../study/exercises/build_8_migration_parity.md)).

| File | What it does |
| --- | --- |
| [`saspy_session.py`](saspy_session.py) | Context manager for a SASPy session, settings from environment variables |
| [`viya_client.py`](viya_client.py) | SAS Viya REST API client scaffold (OAuth 2.0 client credentials) |
| [`saspy_config.py`](saspy_config.py) | SASPy connection profiles |
| [`sascfg_personal.py.example`](sascfg_personal.py.example) | Template for your own SASPy config, with the SAS OnDemand `oda` profile; the real file is git-ignored |
| [`tests/test_oda_smoke.py`](tests/test_oda_smoke.py) | Opt-in SASPy smoke test against SAS OnDemand (`make test-sas`) |
| [`requirements.txt`](requirements.txt) | saspy, swat, pandas, Jupyter and the rest; CI does not install these |

Install from the repo root: `pip install -r integrations/python/requirements.txt`.

## SAS OnDemand Smoke Test

`make test-sas` opens a SASPy session to SAS OnDemand for Academics, runs a `DATA _NULL_` step
that counts `sashelp.class` (19 rows), and pulls the table into pandas with `sd2df`. It is not
part of `make test` or CI, and each test skips with the reason when something below is missing.
SASPy reaches OnDemand over IOM on port 8591, not SSH, so it needs Java. The IOM client jars
ship inside the saspy wheel.

It works in the dev container, which starts without Java; `make setup-migration` adds it.

1. `make setup-migration` (about 30 s, plus Java):
   - installs `requirements.txt`: SASPy, pandas, swat, Jupyter;
   - installs `default-jre-headless` with apt when `java` is missing and sudo needs no
     password, as in the dev container (OpenJDK 21 on its Debian image); elsewhere it prints
     the command. Any Java 8u162 or later works;
   - copies `sascfg_personal.py.example` to `sascfg_personal.py` if that file is missing. The
     copy is git-ignored, and the dev container points `SASPY_CFG` at it.
2. Credentials, never in the config: a `~/.authinfo` line (`chmod 600 ~/.authinfo`)

   ```text
   oda user YOUR_ODA_USER_ID_OR_EMAIL password YOUR_ODA_PASSWORD
   ```

   or `export ODA_USER=... ODA_PASSWORD=...`.
3. `export ODA_REGION=...` if your home region is not US Home Region 1 (`usw2`). The others are
   `usw2-2`, `euw1`, `apse1` and `apse1-2`.
4. `make test-sas`.

| Variable | Default | Used for |
| --- | --- | --- |
| `SASPY_CFG` | `integrations/python/sascfg_personal.py` | SASPy config file |
| `SASPY_CFGNAME` | `oda` | Profile the test connects with |
| `ODA_REGION` | `usw2` | Picks `odaws01-<region>.oda.sas.com` and `odaws02-<region>` |
| `ODA_USER`, `ODA_PASSWORD` | none | Credentials when `~/.authinfo` has no `oda` line |
| `JAVA` | `java` on `PATH` | Java executable for the IOM bridge |

Host names and the credentials format follow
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
