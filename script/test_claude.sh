#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
scratch=$(mktemp -d "$PWD/build/claude.XXXXXXXX")
trap 'rm -rf "$scratch"' EXIT
exe="$scratch/CPA test"
xcrun swiftc -D CPA_TESTING -import-objc-header macos/Config.h macos/{Catalog,Storage,Profile,Claude}.swift \
  macos/Tests/ClaudeCLI.swift "build/$(uname -m).o" -lc++ -o "$exe"
python3 script/test_claude.py "$exe" "$@"
