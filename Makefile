SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help

.PHONY: help build build-cue test start restart package install-agent uninstall-agent check-hygiene clean

help: ## Show available make targets
	@grep -E '^[a-zA-Z0-9_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-18s\033[0m %s\n", $$1, $$2}'

build: ## Build Cue.app, VoiceCommandSidecar.app, and m575-voice-helper to ./build/
	./scripts/build.sh

build-cue: ## Build only the Cue.app bundle to ./build/
	./scripts/build-cue.sh

test: ## Run all Swift unit tests (CueTests + SidecarTests)
	./scripts/test.sh

start: ## Launch Cue.app on port 18775 (never touches live m575-voice-helper)
	./scripts/start.sh

restart: ## Rebuild Cue.app and smoothly replace the running Cue instance on port 18775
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
