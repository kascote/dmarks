.DEFAULT_GOAL := help

# Local runs use their own database, never ~/.dmarks/dmarks.db.
DB   ?= build/dev.db
PORT ?= 8080

# Where `make install` puts the bundle and the dmarks symlink.
INSTALL_DIR ?= $(HOME)/.local/share/dmarks
BIN_DIR     ?= $(HOME)/.local/bin

VERSION := $(shell sed -n 's/^version: *//p' pubspec.yaml)
TARBALL := build/dmarks-$(VERSION)-macos-arm64.tar.gz
CHROME  ?= /Applications/Google Chrome.app/Contents/MacOS/Google Chrome

.PHONY: help get ui embed run dev watch check test testf test-web lint lintf format formatf metrics release install uninstall clean

help: ## Show this help message
		@echo 'Usage: make [target] [VAR=value]'
		@echo ''
		@echo 'Available targets:'
		@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-10s\033[0m %s\n", $$1, $$2}'
		@echo ''
		@echo 'Variables: DB=$(DB) PORT=$(PORT) INSTALL_DIR=$(INSTALL_DIR) BIN_DIR=$(BIN_DIR)'

get: ## Fetch dependencies for the whole workspace
		dart pub get

ui: ## Build the web UI into build/ui/
		tool/build_ui.sh

embed: ui ## Build the UI and embed it into the server (needed before run, test, lint)
		dart run tool/embed.dart

run: embed ## Serve the embedded UI (DB=build/dev.db PORT=8080)
		dart run bin/dmarks.dart serve --db $(DB) --port $(PORT)

dev: embed ## Serve build/ui/ from disk and rebuild the UI on save; reload the page to see changes
		@trap 'kill 0' INT TERM EXIT; \
		dart run tool/watch.dart & \
		dart run bin/dmarks.dart serve --db $(DB) --port $(PORT) --web-dir build/ui

watch: ## Only rebuild the UI on save (pair with: dmarks serve --web-dir build/ui)
		dart run tool/watch.dart

check: ## Everything a change must pass: UI, embed, format, analyze, VM and Chrome tests
		tool/check.sh

test: embed ## Run the VM tests of every package (browser-only test files are skipped)
		@for dir in . packages/* ui; do \
			[ -d $$dir/test ] || continue; \
			[ -n "$$(grep -rL "@TestOn('browser')" $$dir/test --include='*_test.dart')" ] || continue; \
			echo "==> $$dir"; \
			(cd $$dir && dart test -p vm -r failures-only) || exit 1; \
		done

testf: ## Run one test file (usage: make testf FILE=test/db_test.dart)
		dart test -r failures-only $(FILE)

test-web: ## Run the Chrome tests (domkit, router, ui)
		@for dir in packages/domkit packages/router ui; do \
			echo "==> $$dir"; \
			(cd $$dir && CHROME_EXECUTABLE="$${CHROME_EXECUTABLE:-$(CHROME)}" dart test -p chrome -r failures-only) || exit 1; \
		done

lint: ## Run static analysis on the whole workspace
		dart analyze --fatal-infos .

lintf: ## Run static analysis on one file (usage: make lintf FILE=lib/src/db/database.dart)
		dart analyze $(FILE)

format: ## Format all Dart files
		dart format .

formatf: ## Format one Dart file (usage: make formatf FILE=lib/src/db/database.dart)
		dart format $(FILE)

metrics: ## Run dmetrics on the source roots
		dmetrics analyze lib bin packages/observe/lib packages/domkit/lib packages/model/lib packages/router/lib ui/lib ui/web

release: ## Checks, then build the bundle tarball into build/
		tool/release.sh

install: ## Install the release tarball into INSTALL_DIR and link dmarks into BIN_DIR (run make release first)
		@test -f $(TARBALL) || { echo "No $(TARBALL): run make release first."; exit 1; }
		rm -rf $(INSTALL_DIR)
		mkdir -p $(INSTALL_DIR) $(BIN_DIR)
		tar -xzf $(TARBALL) -C $(INSTALL_DIR) --strip-components 1
		ln -sf $(INSTALL_DIR)/bin/dmarks $(BIN_DIR)/dmarks
		$(BIN_DIR)/dmarks version

uninstall: ## Remove the installed bundle and symlink (the database is kept)
		rm -f $(BIN_DIR)/dmarks
		rm -rf $(INSTALL_DIR)

clean: ## Remove build output (including the dev database)
		rm -rf build lib/src/server/assets.g.dart
