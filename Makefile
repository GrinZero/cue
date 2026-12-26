SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help

.PHONY: help build build-superfn test start restart package install-agent uninstall-agent check-hygiene clean

help: ## Show available make targets
	@grep -E '^[a-zA-Z0-9_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-18s\033[0m %s\n", $$1, $$2}'

build: ## Build SuperFn.app, VoiceCommandSidecar.app, and m575-voice-helper to ./build/
	./scripts/build.sh

build-superfn: ## Build only the boundless SuperFn.app bundle to ./build/
	./scripts/build-superfn.sh

test: ## Run all Swift unit tests (SuperFnTests + SidecarTests)
	./scripts/test.sh

start: ## Launch SuperFn.app on port 18775 (never touches live m575-voice-helper)
	./scripts/start.sh

restart: ## Rebuild SuperFn.app and smoothly replace the running SuperFn instance on port 18775
	./scripts/start-superfn.sh --rebuild --replace

package: ## Package signed SuperFn.app (.zip, .dmg, SHA256SUMS.txt) into ./build/release/
	./scripts/package-superfn.sh $(if $(VERSION),--version $(VERSION),) $(if $(OUT_DIR),--out-dir $(OUT_DIR),)

install-agent: ## Install LaunchAgent to auto-start SuperFn.app at login
	./scripts/install-launch-agent.sh

uninstall-agent: ## Remove SuperFn.app login LaunchAgent
	./scripts/uninstall-launch-agent.sh

check-hygiene: ## Verify no secrets, build artifacts, or broken README relative links
	./scripts/check-hygiene.sh

clean: ## Remove local build/ and dist/ directories
	rm -rf build dist
