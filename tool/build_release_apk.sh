#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

SYMBOLS_DIR="build/app/outputs/symbols"
APK_DIR="build/app/outputs/flutter-apk"

flutter build apk --release --split-per-abi --obfuscate --split-debug-info="$SYMBOLS_DIR" "$@"

echo ""
echo "=== Release APK sizes ==="
for abi in arm64-v8a armeabi-v7a x86_64; do
  apk="$APK_DIR/app-${abi}-release.apk"
  if [[ -f "$apk" ]]; then
    bytes="$(wc -c < "$apk" | tr -d ' ')"
    mb="$(awk "BEGIN { printf \"%.2f\", $bytes / 1048576 }")"
    echo "  $(basename "$apk"): ${mb} MiB (${bytes} bytes)"
  fi
done

if [[ -f "$APK_DIR/app-debug.apk" && -f "$APK_DIR/app-arm64-v8a-release.apk" ]]; then
  debug_bytes="$(wc -c < "$APK_DIR/app-debug.apk" | tr -d ' ')"
  release_bytes="$(wc -c < "$APK_DIR/app-arm64-v8a-release.apk" | tr -d ' ')"
  ratio="$(awk "BEGIN { printf \"%.1f\", $debug_bytes / $release_bytes }")"
  debug_mb="$(awk "BEGIN { printf \"%.2f\", $debug_bytes / 1048576 }")"
  echo ""
  echo "Compression vs app-debug.apk (${debug_mb} MiB): ${ratio}x smaller"
fi
