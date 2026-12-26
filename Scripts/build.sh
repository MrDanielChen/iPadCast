#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
Scripts/build-receiver.sh
Scripts/build-video.sh
Scripts/build-denoiser.sh
app=".build/iPadCast.app"
base="$app/Contents"
mkdir -p "$base/MacOS" "$base/Resources" "$base/Frameworks"
flags=()
while IFS= read -r line; do
  if [ -n "$line" ]; then flags+=("$line"); fi
done < <(cat .build/receiver-link.txt .build/video-link.txt)
xcrun swiftc -swift-version 5 -O -whole-module-optimization -target "$(uname -m)-apple-macos14.0" \
    -I .build/voice/include -import-objc-header Sources/App/Bridge.h Sources/{App,Audio,OBS,Recording,Camera}/*.swift \
    .build/libReceiver.a .build/libVideo.a .build/voice/libVoice.a "${flags[@]}" \
    -Xlinker -rpath -Xlinker @executable_path/../Frameworks -o "$base/MacOS/iPadCast"
cp Resources/Info.plist "$base/"
cp Resources/Translations.tsv THIRD-PARTY-*.md "$base/Resources/"
cp -R Resources/*.lproj .build/receiver/licenses "$base/Resources/"
if [[ ! -e .build/iPadCast.icns || Scripts/Icon.swift -nt .build/iPadCast.icns ]]; then
    swift Scripts/Icon.swift
    iconutil -c icns .build/iPadCast.iconset -o .build/iPadCast.icns
fi
cp .build/iPadCast.icns "$base/Resources/"
ditto "${OBS_FRAMEWORKS:-/Applications/OBS.app/Contents/Frameworks}/Syphon.framework" "$base/Frameworks/Syphon.framework"
codesign -f -s - "$base/Frameworks/Syphon.framework"
codesign -f -s - "$app"
codesign --verify --deep --strict "$app"
echo "Built $app"
