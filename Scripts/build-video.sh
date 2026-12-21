#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
frameworks="${OBS_FRAMEWORKS:-/Applications/OBS.app/Contents/Frameworks}"
if [[ ! -f "$frameworks/Syphon.framework/Syphon" ]]; then
  echo "Missing Syphon.framework in $frameworks. Install OBS for macOS or set OBS_FRAMEWORKS." >&2
  exit 1
fi
mkdir -p .build
xcrun clang -fobjc-arc -Wall -Wextra -O2 -mmacosx-version-min="${MACOSX_DEPLOYMENT_TARGET:-13.0}" \
    -c Sources/Video/Video.m -o .build/Video.o
xcrun libtool -static -o .build/libVideo.a .build/Video.o
printf '%s\n' "-F$frameworks" -framework Syphon -framework Metal -framework VideoToolbox \
    -framework CoreMedia -framework CoreVideo -framework CoreGraphics -framework CoreText \
    -framework Foundation > .build/video-link.txt
