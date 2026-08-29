#!/bin/zsh

set -euo pipefail

project_root="${0:A:h:h}"
master="$project_root/Assets/CodexKickoffIcon-master.png"
iconset="$project_root/Assets/AppIcon.xcassets/AppIcon.appiconset"
compiled="$project_root/build/IconAssets"

mkdir -p "$iconset"
mkdir -p "$compiled"
sips -z 16 16 "$master" --out "$iconset/icon_16x16.png" >/dev/null
sips -z 32 32 "$master" --out "$iconset/icon_16x16@2x.png" >/dev/null
sips -z 32 32 "$master" --out "$iconset/icon_32x32.png" >/dev/null
sips -z 64 64 "$master" --out "$iconset/icon_32x32@2x.png" >/dev/null
sips -z 128 128 "$master" --out "$iconset/icon_128x128.png" >/dev/null
sips -z 256 256 "$master" --out "$iconset/icon_128x128@2x.png" >/dev/null
sips -z 256 256 "$master" --out "$iconset/icon_256x256.png" >/dev/null
sips -z 512 512 "$master" --out "$iconset/icon_256x256@2x.png" >/dev/null
sips -z 512 512 "$master" --out "$iconset/icon_512x512.png" >/dev/null
sips -z 1024 1024 "$master" --out "$iconset/icon_512x512@2x.png" >/dev/null

xcrun actool \
  --compile "$compiled" \
  --platform macosx \
  --target-device mac \
  --minimum-deployment-target 14.0 \
  --app-icon AppIcon \
  --output-partial-info-plist "$compiled/AppIcon-partial.plist" \
  "$project_root/Assets/AppIcon.xcassets" >/dev/null

echo "$compiled/Assets.car"
