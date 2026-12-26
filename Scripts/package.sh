#!/bin/bash
# Package a tested local build. Only the ZIP belongs in the public updater.
set -euo pipefail
cd "$(dirname "$0")/.."
src=".build/iPadCast.app"
codesign --verify --deep --strict "$src"
cmp Resources/Info.plist "$src/Contents/Info.plist"
cmp Resources/Translations.tsv "$src/Contents/Resources/Translations.tsv"
for strings in Resources/*.lproj/InfoPlist.strings; do
    cmp "$strings" "$src/Contents/$strings"
done
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
arch=$(lipo -archs "$src/Contents/MacOS/iPadCast")
[[ "$arch" == arm64 ]] || { echo 'This build targets Apple silicon.' >&2; exit 1; }
out="$PWD/.build/releases/$version"
mkdir -p "$out"
stage=$(mktemp -d "$PWD/.build/package.XXXXXX")
trap 'rm -r "$stage"' EXIT
mkdir "$stage/root"
app="$stage/root/iPadCast.app"
ditto --norsrc --noextattr --noacl "$src" "$app"
xcrun strip -S "$app/Contents/MacOS/iPadCast"
codesign -f -s - "$app"
codesign --verify --deep --strict "$app"

name="iPadCast-macOS-$arch"
ditto -c -k --keepParent --norsrc --noextattr --noacl "$app" "$stage/$name.zip"
unzip -tq "$stage/$name.zip"
# Exercise the production download handler on the packaged app without
# opening it or touching the installed bundle.
swiftc -swift-version 5 Sources/App/{UpdateChecker,UpdateInstaller}.swift \
    Tests/App/InstallerTests.swift -o "$stage/test-archive"
"$stage/test-archive" "$stage/$name.zip" "$version"
if [[ -e "$out/$name.pkg" ]]; then
    echo "This release directory contains a legacy PKG. Use a clean output directory." >&2
    exit 1
fi
mv "$stage/$name.zip" "$out/"
(cd "$out" && shasum -a 256 "$name.zip" | tee SHA256SUMS)
echo "Packaged in $out"
