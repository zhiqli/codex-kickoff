#!/bin/zsh

set -euo pipefail

project_root="${0:A:h:h}"
app_root="$project_root/build/Codex Kickoff.app"
contents_root="$app_root/Contents"

mkdir -p "$contents_root/MacOS"
mkdir -p "$contents_root/Resources"
zsh "$project_root/scripts/build-icon.sh"
cp -f "$project_root/.build/debug/CodexKickoff" "$contents_root/MacOS/CodexKickoff"
cp -f "$project_root/Packaging/CodexKickoff-Info.plist" "$contents_root/Info.plist"
cp -f "$project_root/build/IconAssets/Assets.car" "$contents_root/Resources/Assets.car"

echo "$app_root"
