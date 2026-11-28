#!/bin/bash
# Turns a 1024×1024 PNG into an .icns file. Usage: scripts/make-icon.sh <logo.png> <out.icns>
set -euo pipefail
SRC="$1" OUT="$2"
SET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$SET"
for size in 16 32 128 256 512; do
  sips -z $size $size "$SRC" --out "$SET/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) "$SRC" --out "$SET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o "$OUT"
rm -rf "$(dirname "$SET")"
echo "Wrote $OUT"
