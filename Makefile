.PHONY: help install sas-setup sas-login sas-check sas-run setup-migration clean lint test test-sas validate

help:
	@echo "SAS Modernization Lab"
	@echo "  make install   - Install the CI tooling (ci/requirements.txt)"
	@echo "  make sas-setup - Install SASPy and Java, to run SAS OnDemand from here"
	@echo "  make sas-login - Save your SAS OnDemand login and region, outside the repo"
	@echo "  make sas-check - Sign in to SAS OnDemand and show its release"
	@echo "  make sas-run   - Run programs without an up-to-date log in SAS OnDemand; check and push the logs"
	@echo "  make setup-migration - Add swat, pandas and Jupyter on top of sas-setup (integrations/python)"
	@echo "  make lint      - Run Python and markdown lint checks"
	@echo "  make test      - Run the tests of the CI checks and of the SAS OnDemand runner"
	@echo "  make test-sas  - Opt-in SASPy smoke test against SAS OnDemand (skips without setup)"
	@echo "  make validate  - Run SAS static, saved-log, module and repo checks, and pre-commit"

install:
	python -m pip install --only-binary :all: --upgrade pip setuptools wheel
	python -m pip install --only-binary :all: -r ci/requirements.txt

# SASPy reaches SAS OnDemand and SAS 9.4 over IOM, which needs a Java runtime; the IOM client
# jars ship inside the saspy wheel. Java is installed with apt when it is missing and sudo needs
# no password, as in the dev container.
sas-setup:
	python -m pip install --only-binary :all: -r integrations/python/requirements-ondemand.txt
	@if command -v java >/dev/null 2>&1; then \
		echo "Java found: $$(java -version 2>&1 | head -n 1)"; \
	elif command -v apt-get >/dev/null 2>&1 && sudo -n true 2>/dev/null; then \
		sudo apt-get update -qq && \
		sudo apt-get install -y -qq --no-install-recommends default-jre-headless; \
	else \
		echo "No Java found; SASPy's IOM mode needs it, e.g. sudo apt-get install -y default-jre-headless"; \
	fi

sas-login:
	python integrations/python/sas_login.py

sas-check:
	@python integrations/python/sas_login.py --if-missing
	python integrations/python/run_on_sas.py --check

# PROGRAMS="path ..." runs only those; ARGS takes --all, --no-push or --timeout=<minutes>.
sas-run:
	@python integrations/python/sas_login.py --if-missing
	python integrations/python/run_on_sas.py $(ARGS) $(PROGRAMS)

setup-migration: sas-setup
	python -m pip install --only-binary :all: -r integrations/python/requirements.txt
	@test -f integrations/python/sascfg_personal.py || { \
		cp integrations/python/sascfg_personal.py.example integrations/python/sascfg_personal.py; \
		echo "Created integrations/python/sascfg_personal.py (git-ignored) from the template"; }

clean:
	find . -type d -name '__pycache__' -prune -exec rm -rf {} +
	find . -type d -name '.pytest_cache' -prune -exec rm -rf {} +
	find . -type d -name '.ruff_cache' -prune -exec rm -rf {} +
	find . -type f -name '.coverage' -delete

lint:
	ruff check ci integrations
	@if command -v markdownlint >/dev/null 2>&1; then \
		markdownlint README.md CONTRIBUTING.md CLAUDE.md $$(find docs .claude -name '*.md' -print) .github/pull_request_template.md src/README.md tests/README.md results/README.md ondemand/README.md ci/README.md integrations/python/README.md; \
	else \
		echo "markdownlint not on PATH; running it through pre-commit"; \
		pre-commit run markdownlint --all-files; \
	fi

test:
	pytest ci/tests integrations/python/tests -m "not sas" -v

test-sas:
	pytest integrations/python/tests -m sas --no-cov -v

validate:
	python ci/check_sas_static.py
	python ci/check_sas_modules.py
	python ci/check_repo_guardrails.py
	pre-commit run --all-files
	@# Last, so a missing log does not hide another problem.
	python ci/check_sas_logs.py --require-all
