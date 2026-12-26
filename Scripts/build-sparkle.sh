#!/bin/bash
# Embed the release framework intact. The release tools stay in .build.
set -euo pipefail
cd "$(dirname "$0")/.."
version=2.11.1
archive="Sparkle-$version.tar.xz"
sha=d1ab0b72bb04127d1bc3c530a65521a69399149c772d18937e4b5a18a73ade98
url="https://github.com/sparkle-project/Sparkle/releases/download/$version/$archive"

for dir in .build .build/sparkle .build/sparkle/bin; do
    [[ ! -L "$dir" ]] || { echo "Refusing linked dependency directory: $dir" >&2; exit 1; }
    mkdir -p "$dir"
done
cd .build/sparkle
stage=$(mktemp -d "$PWD/unpack.XXXXXX")
trap 'rm -r "$stage"' EXIT

# Verify a private copy on every build. Never extract over stale framework
# links or let a partial download replace the local archive.
if [[ -f "$archive" && ! -L "$archive" ]]; then
    cp "$archive" "$stage/$archive"
elif [[ -L "$archive" || -e "$archive" ]]; then
    echo "Invalid Sparkle cache entry: $archive" >&2
    exit 1
fi
if [[ ! -s "$stage/$archive" || $(shasum -a 256 "$stage/$archive" | cut -d' ' -f1) != "$sha" ]]; then
    curl -q -fsSL --proto '=https' --proto-redir '=https' --retry 3 --connect-timeout 15 \
        --max-time 300 "$url" -o "$stage/$archive"
fi
(cd "$stage" && echo "$sha  $archive" | shasum -a 256 -c - &&
    tar -xf "$archive" ./Sparkle.framework ./LICENSE ./bin/{generate_appcast,generate_keys,sign_update})
codesign --verify --deep --strict "$stage/Sparkle.framework"
for tool in "$stage"/bin/*; do codesign --verify --strict "$tool"; done

mkdir -p "$stage/previous/bin"
for item in "$archive" LICENSE bin/{generate_appcast,generate_keys,sign_update} Sparkle.framework; do
    if [[ -e "$item" || -L "$item" ]]; then mv "$item" "$stage/previous/$item"; fi
    mv "$stage/$item" "$item"
done
