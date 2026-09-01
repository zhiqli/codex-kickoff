#!/bin/zsh

set -euo pipefail

project_root="${0:A:h:h}"
dist_root="$project_root/dist"
bundle_root="$(mktemp -d /tmp/codex-kickoff-bundle.XXXXXX)"
app_root="$bundle_root/Codex Kickoff.app"
contents_root="$app_root/Contents"
release_binary="$project_root/.build/release/CodexKickoff"
app_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$project_root/Packaging/CodexKickoff-Info.plist")"
dmg_path="$dist_root/Codex-Kickoff-$app_version-arm64.dmg"
stage_root="$(mktemp -d /tmp/codex-kickoff-release.XXXXXX)"

cd "$project_root"
mkdir -p "$dist_root"
swift build -c release --product CodexKickoff
zsh "$project_root/scripts/build-icon.sh"

mkdir -p "$contents_root/MacOS"
mkdir -p "$contents_root/Resources"
cp -f "$release_binary" "$contents_root/MacOS/CodexKickoff"
cp -f "$project_root/Packaging/CodexKickoff-Info.plist" "$contents_root/Info.plist"
cp -f "$project_root/build/IconAssets/Assets.car" "$contents_root/Resources/Assets.car"

codesign --force --deep --sign - "$app_root"
codesign --verify --deep --strict "$app_root"

ditto "$app_root" "$stage_root/Codex Kickoff.app"
ln -s /Applications "$stage_root/Applications"
hdiutil create -volname "Codex Kickoff" -srcfolder "$stage_root" -ov -format UDZO "$dmg_path"
hdiutil verify "$dmg_path"

echo "$dmg_path"
