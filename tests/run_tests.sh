#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

TMP_DATA="$(mktemp -d)"
trap 'rm -rf "$TMP_DATA"' EXIT

XDG_DATA_HOME="$TMP_DATA" nvim --headless -u tests/minimal_init.lua \
	-c 'luafile tests/run_tests.lua' 2>&1
