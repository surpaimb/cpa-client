#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bin=""
for c in /Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex /Applications/Codex.app/Contents/Resources/codex "$(command -v codex || true)"; do
  if [[ -x "$c" ]];then bin="$c";break;fi
done
if [[ -z "$bin" ]]; then echo 'Codex is needed for the isolated catalog test.' >&2; exit 1; fi
scratch=$(mktemp -d "$PWD/build/catalog.XXXXXXXX")
(cd "$scratch"; env -i HOME="$scratch" CODEX_HOME="$scratch" PATH=/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin "$bin" debug models --bundled > "$scratch/models.json")
arches=(arm64 x86_64)
for a in "${arches[@]}"; do
  if ! arch -"$a" /usr/bin/true >/dev/null 2>&1;then echo "Architecture $a unavailable on this host"; continue;fi
  xcrun swiftc -D CPA_TESTING -target "$a-apple-macos12.0" -import-objc-header macos/Config.h macos/{Catalog,Storage,Profile,Claude,SetupLink}.swift macos/Tests/Integration.swift "build/$a.o" -lc++ -o "build/Tests-$a"
  echo "Testing $a"
  "build/Tests-$a" "$scratch/models.json"
done
