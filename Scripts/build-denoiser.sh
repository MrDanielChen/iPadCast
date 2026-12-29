#!/bin/bash
# RNNoise 0.1.1 includes the trained model. There are no runtime downloads.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/voice
cd .build/voice
archive=rnnoise-0.1.1.tar.gz
if [[ ! -s "$archive" ]]; then
    curl -fsSL --retry 3 -o "$archive.part" https://codeload.github.com/xiph/rnnoise/tar.gz/refs/tags/v0.1.1
    mv "$archive.part" "$archive"
fi
echo "1641712c9ae31f3b364e8b2f2e0ec3ce24330e76055c151f695941b0ea5d3987  $archive" | shasum -a 256 -c -
tar -xzf "$archive" --strip-components=1
target=()
if [[ "$(uname)" == Darwin ]]; then target=(-mmacosx-version-min=14.0); fi
# Compile against the pinned definition instead of guessing the size or
# layout of an opaque RNNoise state in Swift.
printf '\nvoid ipadcast_voice_cut(DenoiseState *state);\n' >> include/rnnoise.h
cc -O3 -Iinclude -Isrc -DRNNOISE_BUILD "${target[@]}" -c ../../Sources/Recording/VoiceCut.c -o denoise.o
cc -O3 -Iinclude -Isrc -DRNNOISE_BUILD "${target[@]}" -c src/{rnn,rnn_data,pitch,kiss_fft,celt_lpc}.c
ar rcs libVoice.a denoise.o rnn.o rnn_data.o pitch.o kiss_fft.o celt_lpc.o
