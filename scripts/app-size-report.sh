#!/usr/bin/env bash
#
# Harbor app size report.
#
# Usage:
#   bash scripts/app-size-report.sh [Harbor.app] [Harbor-unsigned.ipa]
#
# Writes build/size-report.txt and prints the same content. When a previous
# package is available (see HARBOR_BASELINE_IPA), the report adds a comparison
# so size changes can be attributed to a commit instead of guesswork.

set -euo pipefail

APP_PATH="${1:-build/Harbor.xcarchive/Products/Applications/Harbor.app}"
IPA_PATH="${2:-build/Harbor-unsigned.ipa}"
BASELINE_IPA="${HARBOR_BASELINE_IPA:-build/baseline/Harbor-baseline.ipa}"
REPORT_PATH="build/size-report.txt"
TOP_LIMIT=30

mkdir -p build

mb() {
  # $1 = kilobytes
  awk -v kb="$1" 'BEGIN { printf "%.1f MB", kb / 1024 }'
}

file_mb() {
  # $1 = path
  if [ -f "$1" ]; then
    local bytes
    bytes=$(stat -f%z "$1" 2>/dev/null || stat -c%s "$1" 2>/dev/null || echo 0)
    awk -v b="$bytes" 'BEGIN { printf "%.1f MB", b / 1048576 }'
  else
    echo "missing"
  fi
}

dir_kb() {
  # $1 = path
  if [ -d "$1" ]; then
    du -sk "$1" 2>/dev/null | awk '{print $1}'
  else
    echo 0
  fi
}

du_listing() {
  # $1 = directory, $2 = limit
  if [ -d "$1" ]; then
    du -sk "$1"/* 2>/dev/null | sort -rn | head -"$2" | \
      while read -r kb path; do
        printf "  %8s  %s\n" "$(mb "$kb")" "$(basename "$path")"
      done
  else
    echo "  (directory not found)"
  fi
}

section() {
  echo
  echo "== $1 =="
}

{
  echo "Harbor app size report"
  echo "Generated: $(date -u '+%Y-%m-%d %H:%M:%S UTC')"
  echo "Commit: $(git rev-parse --short HEAD 2>/dev/null || echo unknown)"
  echo "App bundle: $APP_PATH"

  section "Packages"
  if [ -f "$IPA_PATH" ]; then
    ipa_bytes=$(stat -f%z "$IPA_PATH" 2>/dev/null || stat -c%s "$IPA_PATH" 2>/dev/null || echo 0)
    ipa_kb=$((ipa_bytes / 1024))
    echo "Compressed IPA: $(mb "$ipa_kb") ($ipa_bytes bytes)"
  else
    echo "Compressed IPA: not found at $IPA_PATH"
  fi
  echo "Uncompressed .app: $(mb "$(dir_kb "$APP_PATH")")"

  if [ ! -d "$APP_PATH" ]; then
    echo
    echo "App bundle is missing; stopping after package sizes."
    exit 0
  fi

  executable_name=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP_PATH/Info.plist" 2>/dev/null || echo Harbor)
  echo "Executable ($executable_name): $(file_mb "$APP_PATH/$executable_name")"

  section "Apple frameworks and libraries"
  echo "  MobileVLCKit total: $(mb "$(dir_kb "$APP_PATH/Frameworks/MobileVLCKit.framework")")"
  echo "  Firebase frameworks total: $(mb "$(awk 'BEGIN { total = 0 } { total += $1 } END { print total + 0 }' < <(du -sk "$APP_PATH/Frameworks"/Firebase*.framework 2>/dev/null | awk '{print $1}'))")"
  du_listing "$APP_PATH/Frameworks" 15

  section "Images and resources"
  echo "  Assets.car: $(file_mb "$APP_PATH/Assets.car")"
  resource_kb=$(find "$APP_PATH" -type f ! -path "$APP_PATH/Frameworks/*" ! -name "$executable_name" -exec du -k {} + 2>/dev/null | awk '{ total += $1 } END { print total + 0 }')
  echo "  Bundle resources total (excluding executable and frameworks): $(mb "${resource_kb:-0}")"
  image_kb=$(find "$APP_PATH" -type f \( -name '*.png' -o -name '*.jpg' -o -name '*.jpeg' -o -name '*.pdf' -o -name '*.svg' -o -name '*.heic' \) -exec du -k {} + 2>/dev/null | awk '{ total += $1 } END { print total + 0 }')
  echo "  Image files total: $(mb "${image_kb:-0}")"
  audio_kb=$(find "$APP_PATH" -type f \( -name '*.mp3' -o -name '*.wav' -o -name '*.m4a' -o -name '*.caf' \) -exec du -k {} + 2>/dev/null | awk '{ total += $1 } END { print total + 0 }')
  echo "  Audio files total: $(mb "${audio_kb:-0}")"
  font_kb=$(find "$APP_PATH" -type f \( -name '*.ttf' -o -name '*.otf' \) -exec du -k {} + 2>/dev/null | awk '{ total += $1 } END { print total + 0 }')
  echo "  Font files total: $(mb "${font_kb:-0}")"

  section "Translations"
  for lproj in "$APP_PATH"/*.lproj; do
    [ -d "$lproj" ] || continue
    printf "  %8s  %s\n" "$(mb "$(dir_kb "$lproj")")" "$(basename "$lproj")"
  done

  section "Largest files (top $TOP_LIMIT)"
  find "$APP_PATH" -type f -exec stat -f '%z %N' {} + 2>/dev/null | sort -rn | head -"$TOP_LIMIT" | \
    while read -r bytes path; do
      relative=$(printf '%s' "$path" | sed "s#^$APP_PATH/##")
      printf "  %8s  %s\n" "$(mb "$((bytes / 1024))")" "$relative"
    done

  section "Baseline comparison"
  if [ -f "$BASELINE_IPA" ]; then
    baseline_bytes=$(stat -f%z "$BASELINE_IPA" 2>/dev/null || stat -c%s "$BASELINE_IPA" 2>/dev/null || echo 0)
    current_bytes=$(stat -f%z "$IPA_PATH" 2>/dev/null || echo 0)
    if [ "$baseline_bytes" -gt 0 ] && [ "$current_bytes" -gt 0 ]; then
      delta=$((current_bytes - baseline_bytes))
      awk -v base="$baseline_bytes" -v now="$current_bytes" -v delta="$delta" 'BEGIN {
        printf "  Baseline IPA: %.1f MB\n", base / 1048576
        printf "  Current IPA:  %.1f MB\n", now / 1048576
        printf "  Change:       %+.1f MB\n", delta / 1048576
      }'
    else
      echo "  Baseline path exists but is not a readable IPA."
    fi
  else
    echo "  No baseline package found. Place one at $BASELINE_IPA to compare against 5158708."
  fi

  section "App size vs memory, CPU, and caches"
  cat <<'TEXT'
  App size is disk and download cost: the IPA plus the unpacked bundle.
  Memory and CPU depend on what is resident while running: decoded images,
  SwiftUI view trees, player buffers, and URLSession caches. A large bundled
  library can therefore sit quietly on disk without raising runtime memory,
  and a small app can still use a lot of RAM through artwork or video buffers.
  This report measures package weight only; it does not prove runtime gains.
TEXT
} | tee "$REPORT_PATH"

echo
echo "Report written to $REPORT_PATH"
