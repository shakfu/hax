# Shortcuts over the meson build for humans, editors (nvim :make), coding agents, and CI (V=1):
# build, test, lint, install, and uninstall. Preset build directories set themselves up on first
# use, and PREFIX is the one configure option. For anything else, configure the build directory
# with meson directly (meson setup, meson configure); these targets keep working with it.
# scripts/check.py runs build, test, and lint, and documents the presets and output modes.

BUILD_DIR ?= build
# The install prefix, kept by the build directory once set; empty leaves it as configured, or
# ~/.local for a preset directory's first setup.
PREFIX ?=
V ?=

.PHONY: all test tests lint bindings wheel install uninstall symlink clean

all:
	@BUILD_DIR='$(BUILD_DIR)' PREFIX='$(PREFIX)' V='$(V)' scripts/check.py build

tests:
	@BUILD_DIR='$(BUILD_DIR)' PREFIX='$(PREFIX)' V='$(V)' scripts/check.py test

test: tests

lint:
	@BUILD_DIR='$(BUILD_DIR)' PREFIX='$(PREFIX)' V='$(V)' scripts/check.py lint

# The Python binding needs libhax, so it lives in its own build directory
# rather than turning -Dembed=true on for every build.
bindings:
	@BUILD_DIR=build-embed V='$(V)' scripts/check.py build

# meson-python drives the same meson build and packages its install output, so
# the wheel carries the cffi extension, libhax, and the hax binary.
#
# The deployment target has to reach the build as an environment variable rather than a meson
# option: it sets the compiler's minimum OS *and* is the only thing meson-python reads to compute
# the wheel's platform tag, which otherwise defaults to the version of macOS doing the building
# and produces a wheel pip rejects everywhere older. 11.0 is the floor for arm64. Ignored off
# macOS, and overridable from the environment.
MACOSX_DEPLOYMENT_TARGET ?= 11.0
wheel: export MACOSX_DEPLOYMENT_TARGET := $(MACOSX_DEPLOYMENT_TARGET)
wheel:
	uv build --wheel

install: all
	meson install -C '$(BUILD_DIR)'

# Removes what the last install from this build directory put in place. Unlike meson install, it
# does not ask for sudo itself. It runs what ninja's uninstall target runs, since ninja would first
# regenerate a stale build directory, and under sudo leave it owned by root. The cd enters the
# directory as meson does: physically, and never through CDPATH.
uninstall:
	CDPATH= cd -P '$(BUILD_DIR)' && meson --internal uninstall

# hax resolves subagent `hax` invocations through PATH, so development is nicest
# with the dev binary linked there; the symlink tracks every rebuild.
symlink: all
	@mkdir -p "$(HOME)/.local/bin"; \
	target="$$(cd "$(BUILD_DIR)" && pwd)/hax"; \
	link="$(HOME)/.local/bin/hax"; \
	ln -sf "$$target" "$$link" && echo "$$link -> $$target"

clean:
	rm -rf '$(BUILD_DIR)' dist
