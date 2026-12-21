FROM mcr.microsoft.com/devcontainers/python:3.11

# shellcheck and markdownlint for make lint; a JDK for SASPy's IOM (Workspace Server) bridge.
RUN apt-get update \
    && apt-get install -y --no-install-recommends shellcheck npm default-jdk-headless \
    && npm install -g markdownlint-cli \
    && rm -rf /var/lib/apt/lists/*

ENV JAVA_HOME=/usr/lib/jvm/default-java

# The CI tooling and the SASPy, Viya, pandas and Jupyter stack for migration experiments,
# installed from the repo's own requirement files so the image and CI never drift apart.
COPY ci/requirements.txt /tmp/requirements/ci.txt
COPY integrations/python/requirements.txt /tmp/requirements/integrations.txt
RUN pip install --no-cache-dir -r /tmp/requirements/ci.txt -r /tmp/requirements/integrations.txt \
    && rm -rf /tmp/requirements
