#!/bin/bash
# The accidental "pocket" recording for the long-video alert scene: 42 minutes of a dark, muffled
# pocket at about 10 Mbit/s (about 3 GB), like a real one.
#   pocket-video.sh make <out.mov>              (slow: run before the recordings start)
#   pocket-video.sh add  <out.mov> <udid>       (stamps it "recorded now" and adds it to Photos)
set -euo pipefail
case "$1" in
  make)
    ffmpeg -loglevel error -y \
      -f lavfi -i "color=c=0x0d0a08:s=1080x1920:r=30,noise=alls=22:allf=t,boxblur=6:1,format=yuv420p" \
      -f lavfi -i "anoisesrc=color=brown:amplitude=0.04:sample_rate=44100" \
      -t 2520 -c:v libx264 -preset ultrafast -b:v 10M -minrate 10M -maxrate 10M -bufsize 20M \
      -x264-params nal-hrd=cbr -c:a aac -b:a 96k "$2"
    ls -la "$2"
    ;;
  add)
    now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
    ffmpeg -loglevel error -y -i "$2" -c copy -map 0 -metadata creation_time="$now" "${2%.mov}-now.mov"
    xcrun simctl addmedia "$3" "${2%.mov}-now.mov"
    ;;
esac
