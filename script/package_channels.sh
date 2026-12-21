#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d "$PWD/build/channels.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
version=$(plutil -extract CFBundleShortVersionString raw build/CPA.app/Contents/Info.plist)
[[ "$version" == "$CPA_VERSION" ]]
if plutil -extract CPACampaign raw build/CPA.app/Contents/Info.plist >/dev/null 2>&1; then
  echo 'The universal app must be untagged' >&2
  exit 1
fi
for channel in csdn wx xhs jj zh bili dy check; do
  staging="$work/$channel"
  mkdir "$staging"
  ditto build/CPA.app "$staging/CPA.app"
  plutil -insert CPACampaign -string "$channel" "$staging/CPA.app/Contents/Info.plist"
  codesign --force --options runtime --sign "${CPA_SIGN_IDENTITY:--}" "$staging/CPA.app"
  codesign --verify --strict --deep --all-architectures "$staging/CPA.app"
  ln -s /Applications "$staging/Applications"
  file="build/CPA-$version-$channel-macos-universal.dmg"
  hdiutil create -quiet -ov -fs HFS+ -format UDZO -volname "CPA $version" -srcfolder "$staging" "$file"
  hdiutil verify -quiet "$file"
  shasum -a 256 "$file"
done
