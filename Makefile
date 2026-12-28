SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help

.PHONY: help build build-cue test test-swift test-nsh test-codesign start restart package install-agent uninstall-agent check-hygiene clean

help: ## Show available make targets
	@grep -E '^[a-zA-Z0-9_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-18s\033[0m %s\n", $$1, $$2}'

build: ## Build single-process NSH Cue.app to ./build/Cue.app (live daemon untouched)
	./scripts/build.sh

build-cue: ## Build single-process NSH Cue.app bundle to ./build/Cue.app
	./scripts/build-cue.sh

test: ## Run Swift unit tests (CueTests + SidecarTests) and NSH TSX/module tests
	./scripts/test.sh

test-swift: ## Run only Swift regression suites (CueTests + SidecarTests)
	SKIP_NSH_TESTS=1 ./scripts/test.sh

test-nsh: ## Run NSH typecheck (nsh check) and headless UI/bridge tests (nsh test)
	./scripts/test-nsh.sh

test-codesign: ## Run macOS code-signing resolution and bundle verification tests
	./scripts/test-codesign.sh

start: ## Launch single-process Cue.app (zero TCP ports, never touches live m575-voice-helper)
	./scripts/start.sh

restart: ## Rebuild Cue.app and smoothly replace the running Cue instance
	./scripts/start-cue.sh --rebuild --replace

package: ## Package signed Cue.app (.zip, .dmg, SHA256SUMS.txt) into ./build/release/
	./scripts/package-cue.sh $(if $(VERSION),--version $(VERSION),) $(if $(OUT_DIR),--out-dir $(OUT_DIR),)

install-agent: ## Install LaunchAgent to auto-start Cue.app at login
	./scripts/install-launch-agent.sh

uninstall-agent: ## Remove Cue.app login LaunchAgent
	./scripts/uninstall-launch-agent.sh

check-hygiene: ## Verify no secrets, build artifacts, or broken README relative links
	./scripts/check-hygiene.sh

clean: ## Remove local build/ and dist/ directories
	rm -rf build dist
