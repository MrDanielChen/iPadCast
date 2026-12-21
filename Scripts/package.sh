#!/bin/bash
# Package a tested local build. Creates an unsigned Installer and an ad hoc app.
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
minimum=$(plutil -extract LSMinimumSystemVersion raw Resources/Info.plist)
arch=$(lipo -archs "$src/Contents/MacOS/iPadCast")
[[ "$arch" == arm64 ]] || { echo 'This installer targets Apple silicon.' >&2; exit 1; }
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
# Install one bundle only. Disable relocation so Installer never selects a
# development build, download or backup instead of the copy in Applications.
pkgbuild --root "$stage/root" --install-location /Applications \
    --identifier com.mrdanielchen.iPadCast.pkg --version "$version" \
    --component-plist Installer/Components.plist "$stage/App.pkg"
cat > "$stage/requirements.plist" <<PLIST
<plist version="1.0"><dict>
    <key>os</key><array><string>$minimum</string></array>
    <key>arch</key><array><string>$arch</string></array>
    <key>home</key><false/>
</dict></plist>
PLIST
productbuild --synthesize --product "$stage/requirements.plist" \
    --package "$stage/App.pkg" "$stage/template.xml"
# Retain the system-generated choices and hardware requirements.
sed "/<installer-gui-script /a\\
    <title>iPadCast $version</title>\\
    <welcome file=\"Welcome.txt\"/>\\
    <conclusion file=\"Conclusion.txt\"/>
" "$stage/template.xml" > "$stage/Distribution"
productbuild --distribution "$stage/Distribution" --package-path "$stage" \
    --resources Installer/Resources "$stage/$name.pkg"
unzip -tq "$stage/$name.zip"
pkgutil --expand-full "$stage/$name.pkg" "$stage/expanded"
grep -q 'hostArchitectures="arm64"' "$stage/expanded/Distribution"
grep -q 'Welcome.txt' "$stage/expanded/Distribution"
codesign --verify --deep --strict "$stage/expanded/App.pkg/Payload/iPadCast.app"
mv "$stage/$name.pkg" "$stage/$name.zip" "$out/"
(cd "$out" && shasum -a 256 "$name.pkg" "$name.zip")
echo "Packaged in $out"
