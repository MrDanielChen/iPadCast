#!/bin/bash
# Sign a separate copy. package.sh intentionally strips and re-signs the
# ordinary build ad hoc, which would invalidate a camera-enabled app.
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/build-config.sh
mkdir -p .build
stage=$(mktemp -d "$PWD/.build/camera.XXXXXX")
trap 'rm -r "$stage"' EXIT
sourceApp=.build/iPadCast.app
host=$(plutil -extract CFBundleIdentifier raw Resources/Info.plist)
buddy=/usr/libexec/PlistBuddy

case "${1:-}" in
    --check)
        # Exercise compilation, layout and nested signatures in a disposable
        # copy of the tested host. Never install or distribute this fixture.
        identity=-
        team=LOCALCHECK
        ;;
    "")
        identity=${IPADCAST_SIGN_IDENTITY:?Set IPADCAST_SIGN_IDENTITY to an Apple signing identity}
        : "${IPADCAST_APP_PROFILE:?Set IPADCAST_APP_PROFILE to the host provisioning profile}"
        : "${IPADCAST_CAMERA_PROFILE:?Set IPADCAST_CAMERA_PROFILE to the camera provisioning profile}"
        [[ "$identity" != - ]] || { echo 'Camera builds require Apple signing.' >&2; exit 1; }
        security cms -D -i "$IPADCAST_APP_PROFILE" -o "$stage/host.plist"
        security cms -D -i "$IPADCAST_CAMERA_PROFILE" -o "$stage/camera.plist"
        team=$("$buddy" -c 'Print :TeamIdentifier:0' "$stage/host.plist")
        appID=$("$buddy" -c 'Print :Entitlements:com.apple.application-identifier' "$stage/host.plist")
        host=${appID#"$team."}
        [[ "$team" =~ ^[A-Z0-9]{10}$ && "$host" =~ ^[A-Za-z0-9.-]+$ && "$appID" == "$team.$host" &&
           $("$buddy" -c 'Print :Entitlements:com.apple.developer.system-extension.install' "$stage/host.plist") == true &&
           $("$buddy" -c 'Print :TeamIdentifier:0' "$stage/camera.plist") == "$team" &&
           $("$buddy" -c 'Print :Entitlements:com.apple.application-identifier' "$stage/camera.plist") == "$appID.Camera" ]] ||
            { echo 'Use matching explicit app and .Camera profiles with System Extension enabled on the app.' >&2; exit 1; }
        Scripts/build.sh
        ;;
    *) echo 'Usage: Scripts/build-camera.sh [--check]' >&2; exit 2 ;;
esac

app="$stage/iPadCast.app"
id="$host.Camera"
extension="$app/Contents/Library/SystemExtensions/$id.systemextension"
base="$extension/Contents"
ditto "$sourceApp" "$app"
plutil -replace CFBundleIdentifier -string "$host" "$app/Contents/Info.plist"
mkdir -p "$base/MacOS" "$base/Resources"
xcrun swiftc -swift-version 5 -O -whole-module-optimization -target "$swift_target" \
    Sources/Camera/CameraVideo.swift Sources/CameraExtension/*.swift -o "$base/MacOS/iPadCastCamera"
cp -R Resources/Camera/*.lproj "$base/Resources/"
for file in Info.plist App.entitlements Camera.entitlements; do
    sed -e "s/TEAM_ID/$team/g" -e "s/HOST_ID/$host/g" "Resources/Camera/$file" > "$stage/$file"
    plutil -lint "$stage/$file"
done
mv "$stage/Info.plist" "$base/"
plutil -insert CFBundleIdentifier -string "$id" "$base/Info.plist"
for key in CFBundleVersion CFBundleShortVersionString; do
    plutil -insert "$key" -string "$(plutil -extract "$key" raw "$app/Contents/Info.plist")" "$base/Info.plist"
done
for strings in "$base"/Resources/*.lproj/InfoPlist.strings; do plutil -lint "$strings"; done
if [[ "$identity" != - ]]; then
    cp "$IPADCAST_APP_PROFILE" "$app/Contents/embedded.provisionprofile"
    cp "$IPADCAST_CAMERA_PROFILE" "$base/embedded.provisionprofile"
fi
codesign -f -s "$identity" --options runtime "$app/Contents/Frameworks/Syphon.framework"
# The camera host uses the hardened runtime. Sign embedded components
# inside out with the same identity, retaining the downloader's entitlements.
sparkle="$app/Contents/Frameworks/Sparkle.framework"
helpers="$sparkle/Versions/B"
codesign -f -s "$identity" --options runtime "$helpers/XPCServices/Installer.xpc"
codesign -f -s "$identity" --options runtime --preserve-metadata=entitlements "$helpers/XPCServices/Downloader.xpc"
codesign -f -s "$identity" --options runtime "$helpers/Autoupdate"
codesign -f -s "$identity" --options runtime "$helpers/Updater.app"
codesign -f -s "$identity" --options runtime "$sparkle"
codesign -f -s "$identity" --options runtime --entitlements "$stage/Camera.entitlements" "$extension"
codesign -f -s "$identity" --options runtime --entitlements "$stage/App.entitlements" "$app"
codesign --verify --deep --strict "$app"
codesign --verify --strict "$extension"
# The hardened host records microphone audio. The video-only extension must
# never request that access. Check the signed products, including in --check.
codesign --display --entitlements - --xml "$app" > "$stage/signed-host.plist"
codesign --display --entitlements - --xml "$extension" > "$stage/signed-camera.plist"
plutil -lint "$stage/signed-host.plist" "$stage/signed-camera.plist"
[[ $("$buddy" -c 'Print :com.apple.security.device.audio-input' "$stage/signed-host.plist") == true ]]
[[ -n $(plutil -extract NSMicrophoneUsageDescription raw "$app/Contents/Info.plist") ]]
if "$buddy" -c 'Print :com.apple.security.device.audio-input' "$stage/signed-camera.plist" >/dev/null 2>&1; then
    echo 'The video-only camera extension must not have microphone access.' >&2
    exit 1
fi
[[ $(plutil -extract CMIOExtension.CMIOExtensionMachServiceName raw "$base/Info.plist") == "$team.$id" ]]
if [[ "$identity" != - ]]; then
    for bundle in "$extension" "$app" "$sparkle" "$helpers"/XPCServices/*.xpc "$helpers/Autoupdate" "$helpers/Updater.app"; do
        codesign --display --verbose=4 "$bundle" 2>&1 | grep -Fxq "TeamIdentifier=$team" ||
            { echo 'The signing identity and provisioning team must match.' >&2; exit 1; }
    done
fi
archive="iPadCast-Camera-macOS-$(uname -m).zip"
ditto -c -k --keepParent --norsrc --noextattr --noacl "$app" "$stage/$archive"
ditto -x -k "$stage/$archive" "$stage/check"
codesign --verify --deep --strict "$stage/check/iPadCast.app"
cmp "$base/MacOS/iPadCastCamera" "$stage/check/iPadCast.app/Contents/Library/SystemExtensions/$id.systemextension/Contents/MacOS/iPadCastCamera"
if [[ "$identity" == - ]]; then
    echo 'Camera bundle, nested ad hoc signatures and ZIP extraction passed. No camera was installed.'
    exit 0
fi
mv "$stage/$archive" .build/
echo "Built .build/$archive"
