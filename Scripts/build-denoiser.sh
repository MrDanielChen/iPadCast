#!/bin/bash
# RNNoise 0.1.1 includes the trained model. There are no runtime downloads.
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/build-config.sh
root="$PWD"
mkdir -p .build/voice
cd .build/voice
archive=rnnoise-0.1.1.tar.gz
sha=1641712c9ae31f3b364e8b2f2e0ec3ce24330e76055c151f695941b0ea5d3987
stage=$(mktemp -d "$PWD/unpack.XXXXXX")
trap 'rm -r "$stage"' EXIT
if [[ ! -f "$archive" || "$(shasum -a 256 "$archive" | cut -d' ' -f1)" != "$sha" ]]; then
    curl -fsSL --retry 3 -o "$stage/archive" https://codeload.github.com/xiph/rnnoise/tar.gz/refs/tags/v0.1.1
    printf '%s  %s\n' "$sha" "$stage/archive" | shasum -a 256 -c -
    mv "$stage/archive" "$archive"
fi
# Build from a clean extraction so stale headers and objects never enter the library.
tar -xzf "$archive" --strip-components=1 -C "$stage"
target=()
if [[ "$(uname)" == Darwin ]]; then target=(-mmacosx-version-min="$minimum_macos"); fi
(
    cd "$stage"
    printf '\nvoid ipadcast_voice_cut(DenoiseState *state);\n' >> include/rnnoise.h
    cc -O3 -Iinclude -Isrc -DRNNOISE_BUILD "${target[@]}" -c "$root/Sources/Recording/VoiceCut.c" -o denoise.o
    cc -O3 -Iinclude -Isrc -DRNNOISE_BUILD "${target[@]}" -c src/{rnn,rnn_data,pitch,kiss_fft,celt_lpc}.c
    ar rcs libVoice.a denoise.o rnn.o rnn_data.o pitch.o kiss_fft.o celt_lpc.o
)
mkdir -p include
mv "$stage/include/rnnoise.h" include/
mv "$stage/libVoice.a" .
