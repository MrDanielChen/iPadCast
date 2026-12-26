#!/bin/bash
# Run locally after package.sh and package-virtual-camera.sh. The only
# signing inputs are the release ZIP and the existing Sparkle Keychain item.
set -euo pipefail
cd "$(dirname "$0")/.."
die() { echo "$*" >&2; exit 1; }
[[ $# -le 1 ]] || die "Usage: Scripts/sign-release.sh [release-directory]"
account=com.mrdanielchen.iPadCast
base=https://github.com/MrDanielChen/iPadCast/releases
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
build=$(plutil -extract CFBundleVersion raw Resources/Info.plist)
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$build" =~ ^[0-9]+$ ]] || die 'Invalid release version.'
out=${1:-"$PWD/.build/releases/$version"}
zip=iPadCast-macOS-arm64.zip
image=iPadCast-VirtualCamera-macOS-arm64.dmg
prefix="$base/download/v$version/"
[[ -d "$out" && ! -L "$out" ]] || die 'Expected a release directory.'
out=$(cd "$out" && pwd -P)
shopt -s dotglob nullglob
for file in "$out"/*; do
    [[ -f "$file" && -s "$file" && ! -L "$file" ]] || die "Unexpected release entry: $file"
    case "${file##*/}" in
        "$zip"|"$image"|appcast.xml|SHA256SUMS) ;;
        *) die "Unexpected release file: $file" ;;
    esac
done
files=("$zip" "$image")
if [[ -f "$out/appcast.xml" ]]; then files+=(appcast.xml); fi
(cd "$out" && shasum -a 256 "${files[@]}" | cmp - SHA256SUMS) ||
    die 'The release files differ from the package checksums.'

# Keep the camera DMG out of Sparkle's input directory. It contains two apps.
stage=$(mktemp -d "$out/.sign.XXXXXX")
trap 'rm -r "$stage"' EXIT
mkdir "$stage/input"
cp -p "$out/$zip" "$stage/input/"
ditto -x -k "$stage/input/$zip" "$stage/unpacked"
app="$stage/unpacked/iPadCast.app"
entries=("$stage"/unpacked/*)
[[ ${#entries[@]} == 1 && -d "$app" && ! -L "$app" && ! -e "$app/Contents/Library/SystemExtensions" ]] ||
    die 'Only a standard iPadCast app can be signed for this feed.'
codesign --verify --deep --strict "$app"
[[ $(lipo -archs "$app/Contents/MacOS/iPadCast") == arm64 ]] || die 'Expected an Apple silicon app.'
info="$app/Contents/Info.plist"
cmp Resources/Info.plist "$info"
[[ $(plutil -extract CFBundleIdentifier raw "$info") == "$account" &&
   $(plutil -extract SUFeedURL raw "$info") == "$base/latest/download/appcast.xml" ]] ||
    die 'Incorrect bundle or update feed.'
for flag in SURequireSignedFeed SUVerifyUpdateBeforeExtraction SURequireFeedBundleIdentifier; do
    [[ $(plutil -extract "$flag" raw -expect bool "$info") == true ]] || die "$flag must be enabled."
done
[[ $(plutil -extract SUAllowsPackageUpdates raw -expect bool "$info") == false ]] ||
    die 'Package updates must be disabled.'
public=$(plutil -extract SUPublicEDKey raw "$info")
if [[ -f "$out/appcast.xml" ]]; then
    # A repeated run verifies the exact published bytes without re-signing.
    cp "$out/appcast.xml" "$stage/"
else
    Scripts/build-sparkle.sh
    tools=.build/sparkle/bin
    existing=$("$tools/generate_keys" --account "$account" -p) || die 'Cannot read the Sparkle public key.'
    [[ -n "$existing" && "$existing" == "$public" ]] || die 'Sparkle public key mismatch.'
    "$tools/generate_appcast" --account "$account" --maximum-deltas 0 \
        --download-url-prefix "$prefix" --link "$base/tag/v$version" -o "$stage/appcast.xml" "$stage/input"
fi

# Verify both Ed25519 signatures with the key from the shipping app.
# Sparkle signs every byte preceding its final XML signature comment.
xcrun swift - "$stage/appcast.xml" "$stage/input/$zip" "$public" "$account" "$build" "$version" "$prefix$zip" <<'SWIFT'
import CryptoKit
import Foundation

func fail(_ message: String) -> Never { fputs(message + "\n", stderr); exit(1) }
func one(_ parent: XMLElement, _ name: String) -> XMLElement {
    let children = parent.elements(forName: name)
    guard children.count == 1 else { fail("Expected one \(name) in the appcast.") }
    return children[0]
}
let args = CommandLine.arguments
let feed = try Data(contentsOf: URL(fileURLWithPath: args[1]))
let zip = try Data(contentsOf: URL(fileURLWithPath: args[2]))
guard let rawKey = Data(base64Encoded: args[3]),
      let marker = feed.range(of: Data("<!-- sparkle-signatures:\n".utf8), options: .backwards)
else { fail("Missing public key or appcast signature.") }
let key = try Curve25519.Signing.PublicKey(rawRepresentation: rawKey)
let content = feed[..<marker.lowerBound]
let lines = String(decoding: feed[marker.upperBound...], as: UTF8.self).components(separatedBy: "\n")
let prefix = "edSignature: "
guard lines.count == 4, lines[0].hasPrefix(prefix), lines[1] == "length: \(content.count)",
      lines[2] == "-->", lines[3].isEmpty,
      let signature = Data(base64Encoded: String(lines[0].dropFirst(prefix.count))),
      key.isValidSignature(signature, for: content) else { fail("Invalid appcast signature.") }
let doc = try XMLDocument(data: content, options: .nodeLoadExternalEntitiesNever)
guard let root = doc.rootElement(), root.name == "rss" else { fail("Invalid appcast.") }
let channel = one(root, "channel")
let item = one(channel, "item")
let enclosure = one(item, "enclosure")
guard one(channel, "sparkle:bundleIdentifier").stringValue == args[4],
      one(item, "sparkle:version").stringValue == args[5],
      one(item, "sparkle:shortVersionString").stringValue == args[6],
      item.elements(forName: "sparkle:deltas").isEmpty,
      enclosure.attribute(forName: "url")?.stringValue == args[7],
      enclosure.attribute(forName: "length")?.stringValue == String(zip.count),
      let encoded = enclosure.attribute(forName: "sparkle:edSignature")?.stringValue,
      let zipSignature = Data(base64Encoded: encoded),
      key.isValidSignature(zipSignature, for: zip) else { fail("Invalid update metadata or ZIP signature.") }
SWIFT

cmp "$out/$zip" "$stage/input/$zip"
(cd "$out" && shasum -a 256 "${files[@]}" | cmp - SHA256SUMS)
if [[ ! -f "$out/appcast.xml" ]]; then
    cp "$out/SHA256SUMS" "$stage/manifest"
    (cd "$stage" && shasum -a 256 appcast.xml) >> "$stage/manifest"
    mv "$stage/appcast.xml" "$out/"
    mv "$stage/manifest" "$out/SHA256SUMS"
fi
echo "Verified signed appcast and ZIP for iPadCast $version ($build) in $out"
