#!/bin/bash
# Local integration test. Requires Metal, a logged-in macOS GUI session, the
# Syphon runtime from OBS, and FFmpeg + ffprobe with libx264 and libx265.
set -euo pipefail
cd "$(dirname "$0")/../.."
[[ "${1:-}" == --built ]] || Scripts/build-video.sh
flags=()
while IFS= read -r token; do flags+=("$token"); done < .build/video-link.txt
xcrun clang -fobjc-arc -O2 -Wall -Wextra -ISources/Video Tests/Video/Smoke.m \
    .build/libVideo.a "${flags[@]}" -framework AppKit \
    -Wl,-rpath,"${OBS_FRAMEWORKS:-/Applications/OBS.app/Contents/Frameworks}" -o .build/video-smoke

mkdir -p .build/video-test
cd .build/video-test
for option in 'h264 1920x1080 60' 'hevc 2560x1440 60' 'hevc 3840x2160 6'; do
    read -r codec size frames <<< "$option"
    if [[ "$codec" == h264 ]]; then
        settings=(-c:v libx264 -x264-params aud=1:bframes=0:keyint=15)
    else
        settings=(-c:v libx265 -x265-params log-level=error:aud=1:bframes=0:keyint=15:pools=4)
    fi
    file="chart-$size.$codec"
    ffmpeg -loglevel error -y -f lavfi -i "testsrc2=s=$size:r=30" -frames:v "$frames" \
        "${settings[@]}" -preset ultrafast -color_primaries bt709 -color_trc bt709 -colorspace bt709 "$file"
    ffprobe -loglevel error -show_packets -show_entries packet=size -of csv=p=0 "$file" > "$file.sizes"
done
"$PWD/../video-smoke"
ffmpeg -loglevel error -y -f rawvideo -pix_fmt bgra -s 1920x1080 -i chart.bgra \
    -vf scale=in_range=full:out_color_matrix=bt709:out_range=limited,format=yuv420p \
    -color_range tv -color_primaries bt709 -color_trc bt709 -colorspace bt709 \
    -c:v libx264 -preset ultrafast -crf 8 -frames:v 1 colors.h264
"$PWD/../video-smoke" --colors
