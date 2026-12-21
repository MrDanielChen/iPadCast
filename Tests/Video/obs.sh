#!/bin/bash
# Compares a synthetic chart to raw video from the installed OBS 33.0.3
# Syphon plugin without opening a real scene, microphone, screen or profile.
set -euo pipefail
cd "$(dirname "$0")/../.."
if [[ ! -f .build/libVideo.a ]]; then Scripts/build-video.sh; fi
flags=()
while IFS= read -r arg; do flags+=("$arg"); done < .build/video-link.txt
xcrun clang -O2 -fobjc-arc -ISources/Video Tests/Video/OBSProbe.m .build/libVideo.a "${flags[@]}" \
  -framework AppKit -framework libobs -Wl,-rpath,/Applications/OBS.app/Contents/Frameworks -o .build/obs-probe
mkdir -p .build/probe/config
cd .build/probe
OPENGL=1 ../obs-probe
