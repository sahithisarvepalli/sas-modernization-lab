"""SASPy connection to SAS OnDemand for Academics, used by run_on_sas.py and make test-sas.

Holds no login. SASPy reads that from the ``oda`` line in .authinfo (_authinfo on Windows) in
your home folder, which make sas-login writes, or from ODA_USER and ODA_PASSWORD.
Hosts and port come from https://support.sas.com/ondemand/saspy.html.
"""

import os
import shutil
import subprocess

REGIONS = {
    "usw2": "US 1",
    "usw2-2": "US 2",
    "euw1": "Europe 1",
    "apse1": "Asia Pacific 1",
    "apse1-2": "Asia Pacific 2",
}
DEFAULT_REGION = "apse1-2"


def find_region() -> str:
    """ODA_REGION, or the sas.region setting of the clone you are in, or the default."""
    found = subprocess.run(["git", "config", "sas.region"], capture_output=True, text=True)
    return os.environ.get("ODA_REGION") or found.stdout.strip() or DEFAULT_REGION


SAS_config_names = ["oda"]
SAS_config_options = {"lock_down": False, "verbose": False, "prompt": False}

_region = find_region()
oda = {
    "java": shutil.which(os.environ.get("JAVA") or "java") or "java",
    "iomhost": [f"odaws01-{_region}.oda.sas.com", f"odaws02-{_region}.oda.sas.com"],
    "iomport": 8591,
    "authkey": "oda",
    "encoding": "utf-8",
}
if os.environ.get("ODA_USER") and os.environ.get("ODA_PASSWORD"):
    del oda["authkey"]  # or SASPy looks for .authinfo first
    oda["omruser"] = os.environ["ODA_USER"]
    oda["omrpw"] = os.environ["ODA_PASSWORD"]
