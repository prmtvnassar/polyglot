#!/usr/bin/env bash
# Lint every RTL file listed in info.yaml with Verilator. Same command locally and in CI.
#   bash tools/lint.sh
# Catches undriven outputs, accidental latches, width mismatches and unused signals before
# a 50-minute GDS run does. Run it from WSL/Linux with the OSS CAD Suite sourced.
set -euo pipefail
cd "$(dirname "$0")/.."
top=$(sed -n 's/^ *top_module: *"\(.*\)".*/\1/p' info.yaml)
files=$(sed -n 's/^ *- "\(.*\)".*/src\/\1/p' info.yaml)
[ -n "$top" ] && [ -n "$files" ] || { echo "could not read top_module / source_files from info.yaml"; exit 1; }
echo "top: $top"; echo "files: $files"
# shellcheck disable=SC2086
verilator --lint-only -Wall -Wno-DECLFILENAME --top-module "$top" $files
echo "LINT OK"
