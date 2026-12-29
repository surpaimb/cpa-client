#!/bin/bash
set -euo pipefail
dmg=${1:?Expected the packaged DMG}
scratch=$(mktemp -d "${RUNNER_TEMP:-$TMPDIR}/cpa-install.XXXXXXXX")
scratch=$(cd "$scratch" && pwd -P)
mount="$scratch/disk"
installed="$scratch/Applications/CPA.app"
mkdir -p "$mount" "$scratch/Applications" "$scratch/codex"
hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$mount" "$dmg" >/dev/null
trap 'hdiutil detach -quiet "$mount"' EXIT
test "$(readlink "$mount/Applications")" = /Applications
ditto "$mount/CPA.app" "$installed"
hdiutil detach -quiet "$mount"
trap - EXIT
codesign --verify --strict --deep --all-architectures "$installed"
version=$(plutil -extract CFBundleShortVersionString raw "$installed/Contents/Info.plist")
test "$version" = "$CPA_VERSION"
for logo in ethergate.svg 88api.png infistar.png; do
  cmp "public/providers/$logo" "$installed/Contents/Resources/providers/$logo"
done
# Resolve this exact staged copy, never an already running user installation.
cat > "$scratch/check.swift" <<'SWIFT'
import AppKit
let path = URL(fileURLWithPath: CommandLine.arguments[1]).resolvingSymlinksInPath().path
func copy() -> NSRunningApplication? {
  NSRunningApplication.runningApplications(withBundleIdentifier: "ren.aishui.cpa.macos")
    .first { $0.bundleURL?.resolvingSymlinksInPath().path == path }
}
func hasWindow(_ app: NSRunningApplication) -> Bool {
  guard app.isFinishedLaunching, !app.isTerminated,
    let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID)
      as? [[String:Any]] else { return false }
  return windows.contains { w in
    guard w[kCGWindowOwnerPID as String] as? Int32 == app.processIdentifier,
      w[kCGWindowLayer as String] as? Int == 0,
      let b = w[kCGWindowBounds as String] as? [String:Double] else { return false }
    return (b["Width"] ?? 0) >= 400 && (b["Height"] ?? 0) >= 480
  }
}
let deadline = Date().addingTimeInterval(40)
var consecutive = 0
while Date() < deadline {
  RunLoop.current.run(until: Date().addingTimeInterval(0.5))
  if let app = copy(), hasWindow(app) {
    consecutive += 1
    if consecutive >= 4 {
      print("Installed CPA displayed its main window")
      guard app.terminate() else { exit(2) }
      for _ in 0..<40 {
        RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        if app.isTerminated { exit(0) }
      }
      break
    }
  } else { consecutive = 0 }
}
_ = copy()?.terminate()
exit(1)
SWIFT
xcrun swiftc "$scratch/check.swift" -o "$scratch/check"
/usr/bin/open -n --env "CODEX_HOME=$scratch/codex" --env "CLAUDE_CONFIG_DIR=$scratch/claude" --env "HERMES_HOME=$scratch/hermes" --env "XDG_CONFIG_HOME=$scratch/config" --env "OPENCLAW_STATE_DIR=$scratch/openclaw" --env "PI_CODING_AGENT_DIR=$scratch/pi" --env CPA_SMOKE=1 "$installed"
"$scratch/check" "$installed"
test ! -e "$scratch/codex/config.toml"
test ! -e "$scratch/claude/settings.json"
test ! -e "$scratch/hermes/config.yaml"
test ! -e "$scratch/hermes/.env"
cmp public/tools/hermes.png "$installed/Contents/Resources/tools/hermes.png"
echo "macOS $version installation and launch passed"
