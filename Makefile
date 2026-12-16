.PHONY: help bootstrap test verify-localizations lint lint-swift lint-shell format build build-dev build-local build-release clean

help:
	@echo "QuanPaste Makefile targets:"
	@echo "  make bootstrap            Build/refresh build/webp/CWebP.xcframework"
	@echo "  make test                 Bootstrap libwebp and run 'swift test'"
	@echo "  make verify-localizations Run test suite and verify zh-Hans/zh-Hant/en localizations"
	@echo "  make lint                 Run Swift and Shell linters"
	@echo "  make lint-swift           Run swift format lint (--strict)"
	@echo "  make lint-shell           Run shellcheck on packaging/macos/*.sh"
	@echo "  make format               Format Swift sources in place"
	@echo "  make build                Alias for build-dev (Apple Development signed build)"
	@echo "  make build-dev            Build and sign development bundle + QuanVerify"
	@echo "  make build-local          Build ad-hoc signed local DMG"
	@echo "  make build-release        Build, notarize, and staple release DMG"
	@echo "  make clean                Remove build/ and .build/"
	@echo ""
	@echo "Environment overrides:"
	@echo "  QUANPASTE_BUNDLE_ID       Override bundle identifier (default: com.bobmaster.quanpaste)"

bootstrap:
	bash packaging/macos/webp.sh

test: bootstrap
	swift test

verify-localizations: test
	bash packaging/macos/verify-localizations.sh

lint-swift:
	swift format lint --strict --parallel -r Package.swift Sources Tests packaging/macos/fixtures

lint-shell:
	@command -v shellcheck >/dev/null 2>&1 || { echo "shellcheck not found; install with 'brew install shellcheck'" >&2; exit 1; }
	shellcheck -x -P . packaging/macos/*.sh

lint: lint-swift lint-shell

format:
	swift format format --in-place --parallel -r Package.swift Sources Tests packaging/macos/fixtures

build: build-dev

build-dev:
	bash packaging/macos/build.sh development

build-local:
	bash packaging/macos/build.sh local

build-release:
	bash packaging/macos/build.sh release

clean:
	rm -rf build .build
