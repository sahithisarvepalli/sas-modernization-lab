.PHONY: help install setup-migration clean lint test test-sas validate

help:
	@echo "SAS Modernization Lab"
	@echo "  make install   - Install the CI tooling (ci/requirements.txt)"
	@echo "  make setup-migration - Add SASPy, swat, pandas and Jupyter (integrations/python)"
	@echo "  make lint      - Run Python and markdown lint checks"
	@echo "  make test      - Run the tests of the CI checks (ci/tests)"
	@echo "  make test-sas  - Opt-in SASPy smoke test against SAS OnDemand (skips without setup)"
	@echo "  make validate  - Run SAS static, saved-log, module and repo checks, and pre-commit"

install:
	python -m pip install --only-binary :all: --upgrade pip setuptools wheel
	python -m pip install --only-binary :all: -r ci/requirements.txt

setup-migration:
	python -m pip install --only-binary :all: -r integrations/python/requirements.txt
	@command -v java >/dev/null 2>&1 || \
		echo "No Java found; SASPy's IOM mode needs it: sudo apt-get install -y default-jdk-headless"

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
	pytest ci/tests -v

test-sas:
	pytest integrations/python/tests -m sas --no-cov -v

validate:
	python ci/check_sas_static.py
	python ci/check_sas_logs.py
	python ci/check_sas_modules.py
	python ci/check_repo_guardrails.py
	pre-commit run --all-files
