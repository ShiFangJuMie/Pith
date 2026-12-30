.PHONY: all test build build-only install clean clean-derived

DERIVED_ROOT := $(HOME)/Library/Developer/Xcode/DerivedData/Pith-Build
CARGO_TARGET_DIR := $(DERIVED_ROOT)/cargo-target
SWIFTPM_SCRATCH := $(DERIVED_ROOT)/swift-build
SWIFTPM_CACHE := $(HOME)/Library/Caches/org.swift.swiftpm

all: test build

# Runs full pixel-lossless & worker IPC test suite using external DerivedData cache (zero repo pollution)
test:
	CARGO_TARGET_DIR="$(CARGO_TARGET_DIR)" cargo test --release --workspace

# Builds native Apple Silicon (arm64) Release Pith.app and installs to /Applications/Pith.app
build:
	./scripts/build-app.sh

# Builds Pith.app into ./dist/Pith.app without modifying /Applications
build-only:
	./scripts/build-app.sh --no-install

install: build

# Removes any stray local build artifacts inside the source repository
clean:
	rm -rf dist target macos/PithApp/.build

# Cold-archive cleanup: reclaims external DerivedData build caches (not needed during active development)
clean-derived: clean
	rm -rf "$(DERIVED_ROOT)"
