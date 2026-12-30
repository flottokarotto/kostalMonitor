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
.PHONY: all release backend backend-release frontend frontend-force test run-sim clean help

all: frontend backend ## Build frontend (incremental) and Ada backend (dev)

release: frontend backend-release ## Build frontend and Ada backend (release)

backend: ## Build Ada backend (development profile)
	$(ALR) build

backend-release: ## Build Ada backend (release profile)
	$(ALR) build --release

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

test: ## Build and run Ada unit & simulator integration tests
	$(ALR) exec -- gprbuild -j0 -p -P tests/kostal_monitor_tests.gpr
	./tests/bin/test_kostal_monitor

run-sim: all ## Build and run in built-in SunSpec simulator mode
	./bin/kostal_monitor --simulate --http-port 8080

clean: ## Remove build artifacts (preserves SQLite databases and node_modules)
	rm -rf obj bin tests/obj tests/bin web/dist

help: ## Show available targets
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-16s\033[0m %s\n", $$1, $$2}'
