.PHONY: help install clean lint test validate

help:
	@echo "SAS Modernization Lab"
	@echo "  make install   - Install the CI tooling (ci/requirements.txt)"
	@echo "  make lint      - Run Python and markdown lint checks"
	@echo "  make test      - Run the tests of the CI checks (ci/tests)"
	@echo "  make validate  - Run SAS static, saved-log, module and repo checks, and pre-commit"

install:
	python -m pip install --upgrade pip setuptools wheel
	python -m pip install -r ci/requirements.txt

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
		echo "markdownlint not found; install via devcontainer or npm"; \
		exit 1; \
	fi

test:
	pytest ci/tests -v

validate:
	python ci/check_sas_static.py
	python ci/check_sas_logs.py
	python ci/check_sas_modules.py
	python ci/check_repo_guardrails.py
	pre-commit run --all-files
