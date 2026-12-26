#!/bin/bash
# Add an opt-in disk image to an already verified standard release.
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
out=${1:-"$PWD/.build/releases/$version"}
name=iPadCast-macOS-arm64
image=iPadCast-VirtualCamera-macOS-arm64.dmg
[[ -f "$out/$name.pkg" && -f "$out/$name.zip" ]]
if [[ -f "$out/SHA256SUMS" ]]; then (cd "$out" && shasum -a 256 -c SHA256SUMS); fi

mkdir -p .build
stage=$(mktemp -d "$PWD/.build/virtual-camera.XXXXXX")
mount="$stage/mount"
content="$stage/content"
mounted=false
cleanup() {
    if $mounted; then hdiutil detach -quiet "$mount" || return; fi
    rm -r "$stage"
}
trap cleanup EXIT
attach() {
    hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$mount" "$1"
    mounted=true
}
mkdir "$content" "$mount"
ditto -x -k "$out/$name.zip" "$content"
app="$content/iPadCast.app"
cmp Resources/Info.plist "$app/Contents/Info.plist"
codesign --verify --deep --strict "$app"
[[ ! -d "$app/Contents/Library/SystemExtensions" ]]

# Preserve the upstream app's Developer ID signature and nested extension.
upstream=m96-chan/VirtualCamera4Mac
curl -fsSL --retry 3 "https://github.com/$upstream/releases/download/v0.0.7/VirtualCamera4Mac-0.0.7.dmg" -o "$stage/helper.dmg"
curl -fsSL --retry 3 "https://raw.githubusercontent.com/$upstream/v0.0.7/LICENSE" -o "$stage/LICENSE"
(cd "$stage" && shasum -a 256 -c - <<'SUMS'
88846e42b6fdb96bd4b7d2a61a4b24d2600e413436d9c68c8ec8372d618126ee  helper.dmg
0587d120e9684034cfbbde2284a9808ee3ebdd91da200846a91104c56573a201  LICENSE
SUMS
)
attach "$stage/helper.dmg"
ditto --norsrc --noextattr --noacl "$mount/VirtualCamera4Mac.app" "$content/VirtualCamera4Mac.app"
hdiutil detach -quiet "$mount"
mounted=false
cp "$stage/LICENSE" "$content/VirtualCamera4Mac-LICENSE.txt"
cp Installer/VirtualCamera.txt "$content/Read Me.txt"
ln -s /Applications "$content/Applications"
hdiutil create -quiet -srcfolder "$content" -volname "iPadCast $version" -fs HFS+ -format UDZO "$stage/$image"
hdiutil verify -quiet "$stage/$image"
attach "$stage/$image"
codesign --verify --deep --strict "$mount/iPadCast.app"
cmp "$app/Contents/MacOS/iPadCast" "$mount/iPadCast.app/Contents/MacOS/iPadCast"
codesign --verify --deep --strict "$mount/VirtualCamera4Mac.app"
spctl -a -vv -t execute "$mount/VirtualCamera4Mac.app"
cmp "$stage/LICENSE" "$mount/VirtualCamera4Mac-LICENSE.txt"
cmp Installer/VirtualCamera.txt "$mount/Read Me.txt"
[[ "$(readlink "$mount/Applications")" == /Applications ]]
hdiutil detach -quiet "$mount"
mounted=false
mv "$stage/$image" "$out/"
(cd "$out" && shasum -a 256 "$name.pkg" "$name.zip" "$image" > SHA256SUMS && shasum -a 256 -c SHA256SUMS)
