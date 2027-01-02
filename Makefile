# Strip any pre-populated Alire gnat_native toolchain from PATH so `alr` always
# selects the version pinned in alire.toml (gnat = "^14.0").
CLEAN_PATH := $(shell printf '%s' "$$PATH" | tr ':' '\n' | grep -v '/alire/toolchains/gnat_native_' | paste -sd: -)
ALR := PATH="$(CLEAN_PATH)" alr

FRONTEND_DIR := frontend
FRONTEND_DIST := web/dist/index.html
FRONTEND_SRCS := $(shell find $(FRONTEND_DIR)/src $(FRONTEND_DIR)/public -type f 2>/dev/null) \
                 $(FRONTEND_DIR)/index.html \
                 $(FRONTEND_DIR)/package.json \
                 $(FRONTEND_DIR)/tsconfig.json \
                 $(FRONTEND_DIR)/vite.config.ts

.DEFAULT_GOAL := all
.PHONY: all release dev backend backend-dev frontend frontend-force gen-api check-contract test run-sim clean help

all: frontend backend ## Build frontend (incremental) and Ada backend (release)

release: all ## Alias for all (release build)

dev: frontend backend-dev ## Build frontend and Ada backend (dev/debug with assertions)

backend: ## Build Ada backend (release profile, -O2)
	$(ALR) build --release -- -XKOSTAL_BUILD_MODE=release

backend-dev: ## Build Ada backend (development profile, -g -Og -gnata)
	$(ALR) build --development -- -XKOSTAL_BUILD_MODE=dev

$(FRONTEND_DIST): $(FRONTEND_SRCS)
	@if [ ! -d "$(FRONTEND_DIR)/node_modules" ]; then \
		echo "==> Installing frontend dependencies..."; \
		cd "$(FRONTEND_DIR)" && (npm ci --no-audit --no-fund || npm install --no-audit --no-fund); \
	fi
	@echo "==> Building React frontend -> web/dist..."
	cd "$(FRONTEND_DIR)" && npm run build

frontend: $(FRONTEND_DIST) ## Build React frontend if sources changed

frontend-force: ## Force rebuild of React frontend
	@if [ ! -d "$(FRONTEND_DIR)/node_modules" ]; then \
		cd "$(FRONTEND_DIR)" && (npm ci --no-audit --no-fund || npm install --no-audit --no-fund); \
	fi
	cd "$(FRONTEND_DIR)" && npm run build

gen-api: ## Regenerate frontend/src/api.generated.ts from api/openapi.yaml
	cd "$(FRONTEND_DIR)" && npm run gen:api

check-contract: ## Verify both Ada backend JSON and frontend TS types against api/openapi.yaml
	$(ALR) exec -- gprbuild -j0 -p -P tests/kostal_monitor_tests.gpr
	./tests/bin/test_kostal_monitor --dump-contract /tmp/kostal_contract_samples.json
	python3 api/validate_contract.py api/openapi.yaml /tmp/kostal_contract_samples.json
	rm -f /tmp/kostal_contract_samples.json
	cd "$(FRONTEND_DIR)" && npm run check:api

test: ## Build and run Ada unit, simulator & OpenAPI contract tests
	$(ALR) exec -- gprbuild -j0 -p -P tests/kostal_monitor_tests.gpr
	./tests/bin/test_kostal_monitor
	./tests/bin/test_kostal_monitor --dump-contract /tmp/kostal_contract_samples.json
	python3 api/validate_contract.py api/openapi.yaml /tmp/kostal_contract_samples.json
	rm -f /tmp/kostal_contract_samples.json

run-sim: all ## Build and run in built-in SunSpec simulator mode
	./bin/kostal_monitor --simulate --http-port 8080

clean: ## Remove build artifacts (preserves SQLite databases and node_modules)
	rm -rf obj bin tests/obj tests/bin web/dist

help: ## Show available targets
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-16s\033[0m %s\n", $$1, $$2}'
