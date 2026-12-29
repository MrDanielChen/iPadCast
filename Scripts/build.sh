#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
Scripts/build-sparkle.sh
Scripts/build-receiver.sh
Scripts/build-video.sh
Scripts/build-denoiser.sh
app=".build/iPadCast.app"
base="$app/Contents"
for dir in "$app" "$base" "$base"/{MacOS,Resources,Frameworks}; do
    [[ ! -L "$dir" ]] || { echo "Refusing linked build output: $dir" >&2; exit 1; }
done
mkdir -p "$base/MacOS" "$base/Resources" "$base/Frameworks"
flags=()
while IFS= read -r line; do
  if [ -n "$line" ]; then flags+=("$line"); fi
done < <(cat .build/receiver-link.txt .build/video-link.txt)
xcrun swiftc -swift-version 5 -O -whole-module-optimization -target "$(uname -m)-apple-macos14.0" \
    -F .build/sparkle -framework Sparkle -framework AVKit \
    -I .build/voice/include -import-objc-header Sources/App/Bridge.h Sources/{App,Audio,OBS,Recording,Camera}/*.swift \
    .build/libReceiver.a .build/libVideo.a .build/voice/libVoice.a "${flags[@]}" \
    -Xlinker -rpath -Xlinker @executable_path/../Frameworks -o "$base/MacOS/iPadCast"
# VideoPlayer uses the SwiftUI overlay and its AVPlayerView superclass.
# Older SDKs can link just the overlay and abort when the sheet first opens.
otool -L "$base/MacOS/iPadCast" | grep -F '/AVKit.framework/' >/dev/null || {
    echo "Missing AVKit playback dependency" >&2
    exit 1
}
cp Resources/Info.plist "$base/"
cp Resources/Translations.tsv THIRD-PARTY-*.md "$base/Resources/"
cp .build/sparkle/LICENSE "$base/Resources/Sparkle-LICENSE.txt"
cp -R Resources/*.lproj .build/receiver/licenses "$base/Resources/"
if [[ ! -e .build/iPadCast.icns || Scripts/Icon.swift -nt .build/iPadCast.icns ]]; then
    swift Scripts/Icon.swift
    iconutil -c icns .build/iPadCast.iconset -o .build/iPadCast.icns
fi
cp .build/iPadCast.icns "$base/Resources/"
# Replace the whole framework so old helpers cannot survive a version change.
rm -rf "$base/Frameworks/Sparkle.framework"
ditto .build/sparkle/Sparkle.framework "$base/Frameworks/Sparkle.framework"
ditto "${OBS_FRAMEWORKS:-/Applications/OBS.app/Contents/Frameworks}/Syphon.framework" "$base/Frameworks/Syphon.framework"
codesign -f -s - "$base/Frameworks/Syphon.framework"
codesign -f -s - "$app"
codesign --verify --deep --strict "$app"
echo "Built $app"
