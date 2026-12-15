#!/bin/sh
# Build the OmniSD-installable package for the KaiOS Terminal app.
#
#   ./build.sh [outdir]
#
# Produces <outdir>/terminal.zip (metadata.json + application.zip) and copies it
# nowhere else - push it to /sdcard/downloads/ yourself.
set -eu

src=$(cd "$(dirname "$0")" && pwd)
out=${1:-$src/out}
files="manifest.webapp index.html style.css app.js icon.png"

rm -rf "$out"
mkdir -p "$out/app" "$out/wrap"

for f in $files; do
  [ -f "$src/$f" ] || { echo "missing $f" >&2; exit 1; }
  cp "$src/$f" "$out/app/$f"
done

(cd "$out/app" && zip -q -X -r ../application.zip $files)
printf '%s' '{"version":1,"manifestURL":"app://kaios-terminal.local/manifest.webapp","installOrigin":"app://kaios-terminal.local"}' \
  > "$out/wrap/metadata.json"
cp "$out/application.zip" "$out/wrap/application.zip"
(cd "$out/wrap" && zip -q -X -r ../terminal.zip metadata.json application.zip)

echo "$out/terminal.zip"
unzip -l "$out/terminal.zip" 2>/dev/null || true
