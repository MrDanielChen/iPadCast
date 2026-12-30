#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/build-config.sh
frameworks="${OBS_FRAMEWORKS:-/Applications/OBS.app/Contents/Frameworks}"
if [[ ! -f "$frameworks/Syphon.framework/Syphon" ]]; then
  echo "Missing Syphon.framework in $frameworks. Install OBS for macOS or set OBS_FRAMEWORKS." >&2
  exit 1
fi
mkdir -p .build
xcrun clang -fobjc-arc -Wall -Wextra -O2 -mmacosx-version-min="$native_macos" \
    -c Sources/Video/Video.m -o .build/Video.o
xcrun libtool -static -o .build/libVideo.a .build/Video.o
printf '%s\n' "-F$frameworks" -framework Syphon -framework Metal -framework VideoToolbox \
    -framework CoreMedia -framework CoreVideo -framework CoreGraphics -framework CoreText \
    -framework Foundation > .build/video-link.txt
