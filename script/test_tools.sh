#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
scratch=$(mktemp -d "$PWD/build/tools.XXXXXXXX")
trap 'rm -rf "$scratch"' EXIT
exe="$scratch/CPA test"
cp src-tauri/src/opencode.js "$scratch/"
xcrun swiftc -D CPA_TESTING -import-objc-header macos/Config.h \
  macos/{Catalog,Storage,Profile,Claude,Tools}.swift macos/Tests/ExtraTools.swift \
  "build/$(uname -m).o" -lc++ -o "$exe"
env -i HOME="$scratch" PATH=/usr/bin:/bin CPA_TEST_ROOT="$scratch/profiles" \
  XDG_CONFIG_HOME="$scratch/config" OPENCLAW_STATE_DIR="$scratch/openclaw" \
  PI_CODING_AGENT_DIR="$scratch/pi" "$exe"
