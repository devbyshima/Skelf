#!/usr/bin/env bash
# Draw every app icon file again from Resources/Skelf.icon (the Icon Composer document, the one
# source of the icon): the PNGs in Resources/AppIcon/ and Resources/Skelf.icns.
#
# Run it after changing Skelf.icon, then commit what it wrote. Needs Xcode, for Icon Composer.
# build.sh compiles Skelf.icon into the app itself; Skelf.icns is only its fallback without Xcode.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ICON="$ROOT/Resources/Skelf.icon"
OUT="$ROOT/Resources/AppIcon"
export ICON ICTOOL=""
for d in "$(xcode-select -p 2>/dev/null)/.." /Applications/Xcode.app/Contents /Applications/Xcode-beta.app/Contents; do
  t="$d/Applications/Icon Composer.app/Contents/Executables/ictool"
  if [ -x "$t" ]; then ICTOOL="$t"; break; fi
done
[ -n "$ICTOOL" ] || { echo "error: Icon Composer not found (install Xcode)" >&2; exit 1; }

# The names say what each file is: Skelf-<platform>-<rendition>-<points>@<scale>x.png
draw() {
  local name platform rendition size points scale
  name="$(basename "$1" .png)"
  IFS=- read -r _ platform rendition size <<<"$name"
  points="${size%@*}"; scale="${size#*@}"; scale="${scale%x}"
  "$ICTOOL" "$ICON" --export-image --output-file "$1" --platform "$platform" \
    --rendition "$rendition" --width "$points" --height "$points" --scale "$scale" >/dev/null
}
export -f draw
find "$OUT" -name 'Skelf-*.png' -print0 | xargs -0 -P 6 -I{} bash -c 'draw "$1"' _ {}

SET="$(mktemp -d)/Skelf.iconset"
mkdir "$SET"
for s in 16 32 128 256 512; do
  sips -z "$s" "$s" "$OUT/Skelf-iOS-Default-1024@1x.png" --out "$SET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s * 2)) $((s * 2)) "$OUT/Skelf-iOS-Default-1024@1x.png" --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o "$ROOT/Resources/Skelf.icns"
rm -rf "$(dirname "$SET")"
echo "Drew $(find "$OUT" -name 'Skelf-*.png' | wc -l | tr -d ' ') PNGs and Skelf.icns"
