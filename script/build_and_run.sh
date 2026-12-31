#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode=${1:-run}
B="$PWD/build"
app="$B/CPA.app"
exe="$app/Contents/MacOS/CPA"
case "$mode" in run|--verify|--build|--test|--package|--debug|--logs|--telemetry) ;; *) echo "Unsupported mode" >&2; exit 2;;esac
# Stop only a running copy from this build tree.
for pid in $(pgrep -x CPA || true); do
  if [[ "$(ps -p "$pid" -o comm=)" == "$exe" ]]; then kill -TERM "$pid"; fi
done
mkdir -p "$B" "$app/Contents/MacOS" "$app/Contents/Resources"
cp macos/Info.plist "$app/Contents/"
cp third_party/nlohmann/LICENSE.MIT "$app/Contents/Resources/nlohmann-json-LICENSE"
cp third_party/libyaml/License "$app/Contents/Resources/libyaml-LICENSE"
cp macos/vendor/tomlplusplus-LICENSE "$app/Contents/Resources/"
cp -R public/tools public/providers "$app/Contents/Resources/"
cp src-tauri/src/opencode.js "$app/Contents/Resources/"
cp third_party/cc-switch/LICENSE "$app/Contents/Resources/CC-Switch-LICENSE"
icons="$B/CPA.iconset"
if [[ ! -e "$app/Contents/Resources/CPA.icns" || src-tauri/icons/icon.png -nt "$app/Contents/Resources/CPA.icns" ]]; then
  mkdir -p "$icons"
  for s in 16 32 128 256 512; do
    sips -z "$s" "$s" src-tauri/icons/icon.png --out "$icons/icon_${s}x${s}.png" >/dev/null
    sips -z "$((s*2))" "$((s*2))" src-tauri/icons/icon.png --out "$icons/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$icons" -o "$app/Contents/Resources/CPA.icns"
fi
build_slice() {
  local arch="$1" obj="$B/$1.o" bin="$B/CPA-$1"
  if [[ ! -e "$obj" || macos/Config.cpp -nt "$obj" || macos/Config.h -nt "$obj" || macos/vendor/toml-3.4.0.hpp -nt "$obj" ]]; then
    xcrun clang++ -std=c++17 -Wno-deprecated-literal-operator -O2 -target "$arch-apple-macos12.0" -c macos/Config.cpp -o "$obj"
  fi
  if [[ ! -e "$B/hermes-$arch.a" || -n "$(find native third_party/libyaml third_party/nlohmann macos/vendor script/build_hermes.sh -newer "$B/hermes-$arch.a" -print -quit)" ]]; then
    bash script/build_hermes.sh "$arch"
  fi
  if [[ "$B/hermes-$arch.a" -nt "$bin" || ! -e "$bin" || "$obj" -nt "$bin" || "$0" -nt "$bin" || -n "$(find macos -maxdepth 1 -name '*.swift' -newer "$bin" -print -quit)" ]]; then
    xcrun swiftc -O -whole-module-optimization -import-objc-header macos/Config.h -target "$arch-apple-macos12.0" macos/*.swift "$obj" "$B/hermes-$arch.a" -lc++ -o "$bin"
  fi
}
build_slice arm64 & p1=$!
build_slice x86_64 & p2=$!
wait "$p1"
wait "$p2"
lipo -create "$B/CPA-arm64" "$B/CPA-x86_64" -output "$exe"
cp macos/Info.plist "$app/Contents/Info.plist"
identity="${CPA_SIGN_IDENTITY:--}"
codesign --force --options runtime --sign "$identity" "$app"
codesign --verify --strict --deep --all-architectures "$app"
for arch in arm64 x86_64; do
  lipo -archs "$exe" | tr ' ' '\n' | grep -Fx "$arch"
done
echo "Built $app"
case "$mode" in
 --build) exit 0;;
 --package)
   staging=$(mktemp -d "$B/image.XXXXXXXX")
   ditto "$app" "$staging/CPA.app"
   ln -s /Applications "$staging/Applications"
   version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
   dmg="$B/CPA-$version-macos-universal.dmg"
   hdiutil create -quiet -ov -fs HFS+ -format UDZO -volname "CPA $version" -srcfolder "$staging" "$dmg"
   hdiutil verify -quiet "$dmg"
   shasum -a 256 "$dmg";;
 --test) ./script/test.sh;;
 --verify)
   testhome=$(mktemp -d "$B/verify.XXXXXXXX")
   /usr/bin/open -n --env "CODEX_HOME=$testhome" --env "CLAUDE_CONFIG_DIR=$testhome/claude" "$app"
   sleep 3
   pgrep -x CPA >/dev/null
   ps -axo comm= | grep -Fx "$exe"
   echo "CPA is running. Isolated CODEX_HOME=$testhome";;
 --debug) lldb -- "$exe";;
 --logs|--telemetry)
   /usr/bin/open -n "$app"
   /usr/bin/log stream --info --style compact --predicate 'process == "CPA"';;
 run) /usr/bin/open -n "$app";;
esac
