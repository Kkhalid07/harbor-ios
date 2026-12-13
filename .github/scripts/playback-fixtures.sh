#!/bin/bash
set -euo pipefail
root="$1"
mkdir -p "$root/hls" "$root/dash"
printf '1\n00:00:00,000 --> 00:00:06,000\nHarbor test subtitles\n' > "$root/test.srt"
ffmpeg -hide_banner -loglevel error -y -f lavfi -i 'color=c=0x20cc60:s=320x180:r=24' \
  -f lavfi -i 'sine=frequency=440:sample_rate=44100' -t 12 -c:v libx264 -pix_fmt yuv420p \
  -g 48 -c:a aac -movflags +faststart "$root/direct.mp4"
ffmpeg -hide_banner -loglevel error -y -i "$root/direct.mp4" -i "$root/test.srt" \
  -map 0:v -map 0:a -map 1:s -c copy "$root/signed.mkv"
ffmpeg -hide_banner -loglevel error -y -i "$root/direct.mp4" -c copy \
  -hls_time 2 -hls_list_size 0 "$root/hls/index.m3u8"
ffmpeg -hide_banner -loglevel error -y -i "$root/direct.mp4" -c copy \
  -seg_duration 2 -adaptation_sets 'id=0,streams=v id=1,streams=a' "$root/dash/index.mpd"