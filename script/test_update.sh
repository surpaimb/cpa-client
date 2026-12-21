#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version=${1:?Expected version}
tmp=$(mktemp -d "$PWD/build/update-check.XXXXXXXX")
mkdir "$tmp/codex"
xcrun swiftc -D CPA_TESTING -import-objc-header macos/Config.h \
  macos/{Catalog,Storage,Profile,Updates,FirstLaunch}.swift macos/Tests/Update.swift \
  "build/$(uname -m).o" -lc++ -o "$tmp/check"
CODEX_HOME="$tmp/codex" CLAUDE_CONFIG_DIR="$tmp/claude" CPA_SMOKE=1 "$tmp/check" "$tmp" "$version"
test ! -e "$tmp/codex/config.toml"
test ! -e "$tmp/claude/settings.json"
