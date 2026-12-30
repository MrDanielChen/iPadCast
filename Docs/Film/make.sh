#!/bin/bash
# Render the whole film. LANG_=en JOBS=3 ./make.sh [height]
# Each job needs one CPU core and up to 4 GB of memory at 2160.
set -e
cd "$(dirname "$0")"; export H=${1:-2160} LANG_=${LANG_:-en}; export Q="&lang=$LANG_"; P=out/$LANG_-$H; export P
mkdir -p "$P"; [ -f out/score.wav ] || python3 score.py
part() { # one 2 s part: render, check the frame count, try again if it fell short
  local a=$(($1 * 120)) f; f=$P/part$(printf %02d "$1").mp4
  for _ in 1 2 3; do
    MALLOC_ARENA_MAX=2 MALLOC_MMAP_THRESHOLD_=65000 node render.mjs video "$H" $a $((a + 120)) "$f" > "$P/log$1.txt" 2>&1 || true
    [ "$(ffprobe -v error -count_packets -select_streams v -show_entries stream=nb_read_packets -of csv=p=0 "$f")" = 120 ] && ! grep -qE 'PAGE|THREE|ERR' "$P/log$1.txt" && { echo "part $1 done"; return; }
  done
  echo "part $1 failed, see $P/log$1.txt"; return 1
}
export -f part; seq 0 33 | xargs -P "${JOBS:-3}" -I{} bash -c 'part {}'
for f in "$P"/part*.mp4; do echo "file '$(basename "$f")'"; done > "$P/list.txt"
C="-color_primaries bt709 -color_trc bt709 -colorspace bt709 -color_range tv -pix_fmt yuv420p -movflags +faststart"
join() { ffmpeg -v error -y -f concat -safe 0 -i "$P/list.txt" -i out/score.wav -map 0:v -map 1:a "${@:2}" -c:v libx264 -profile:v high -g 120 $C -c:a aac -b:a 320k -t 68 "out/iPadCast-$LANG_-$1.mp4"; }
join "${H}p" -preset medium -crf 18 -maxrate 60M -bufsize 90M
[ "$H" -le 1080 ] || join 1080p -vf scale=1920:1080:flags=lanczos -preset slow -crf 19 -maxrate 16M -bufsize 24M
