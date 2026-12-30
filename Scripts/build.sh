#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/build-config.sh
Scripts/build-sparkle.sh
Scripts/build-receiver.sh
Scripts/build-video.sh
Scripts/build-denoiser.sh
output=.build/iPadCast.app
if [[ -L "$output" || ( -e "$output" && ! -d "$output" ) ]]; then
    echo "Refusing unexpected build output: $output" >&2
    exit 1
fi
stage=$(mktemp -d "$PWD/.build/app.XXXXXX")
trap 'rm -r "$stage"' EXIT
app="$stage/iPadCast.app"
base="$app/Contents"
mkdir -p "$base/MacOS" "$base/Resources" "$base/Frameworks"
flags=()
while IFS= read -r line; do
  if [ -n "$line" ]; then flags+=("$line"); fi
done < .build/video-link.txt
xcrun swiftc -swift-version 5 -O -whole-module-optimization -target "$swift_target" \
    -F .build/sparkle -framework Sparkle \
    -I .build/voice/include -import-objc-header Sources/App/Bridge.h "${app_sources[@]}" \
    .build/libReceiver.a .build/libVideo.a .build/voice/libVoice.a "${flags[@]}" \
    -Xlinker -rpath -Xlinker @executable_path/../Frameworks -o "$base/MacOS/iPadCast"
cp Resources/Info.plist "$base/"
cp Resources/Translations.tsv THIRD-PARTY-*.md "$base/Resources/"
cp .build/sparkle/LICENSE "$base/Resources/Sparkle-LICENSE.txt"
cp -R Resources/*.lproj .build/receiver/licenses "$base/Resources/"
if [[ ! -e .build/iPadCast.icns || Scripts/Icon.swift -nt .build/iPadCast.icns ]]; then
    swift Scripts/Icon.swift
    iconutil -c icns .build/iPadCast.iconset -o .build/iPadCast.icns
fi
cp .build/iPadCast.icns "$base/Resources/"
ditto .build/sparkle/Sparkle.framework "$base/Frameworks/Sparkle.framework"
ditto "${OBS_FRAMEWORKS:-/Applications/OBS.app/Contents/Frameworks}/Syphon.framework" "$base/Frameworks/Syphon.framework"
codesign -f -s - "$base/Frameworks/Syphon.framework"
codesign -f -s - "$app"
codesign --verify --deep --strict "$app"
# Keep the last successful app until its replacement has passed verification.
if [[ -e "$output" ]]; then mv "$output" "$stage/previous.app"; fi
if ! mv "$app" "$output"; then
    if [[ -d "$stage/previous.app" ]]; then
        trap - EXIT
        mv "$stage/previous.app" "$output" || echo "Recover the previous app in $stage" >&2
    fi
    exit 1
fi
echo "Built $output"
