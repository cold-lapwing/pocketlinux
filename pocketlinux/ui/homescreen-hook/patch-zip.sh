#!/usr/bin/env bash
# Add the root bridge to a KaiOS homescreen application.zip.
#
#   ./patch-zip.sh launcher-application.zip [out.zip]
#
# The launcher on these builds is a packaged app: index.html loads
# dist/vendors.js and dist/app.bundle.js with `defer`, and there is no CSP meta
# tag, so one more same-origin script after the bundle is all it takes.
#
# Output is a flat zip with no directory entries, matching what the original
# package looks like. Only two things differ from the input: the new
# js/root-bridge.js and one <script> line in index.html.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
src="${1:-application.zip}"
out="${2:-application-patched.zip}"

[ -f "$src" ] || { echo "usage: $0 <application.zip> [out.zip]" >&2; exit 2; }
[ -f "$HERE/root-bridge.js" ] || { echo "root-bridge.js missing" >&2; exit 2; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

unzip -q "$src" -d "$work/app"
[ -f "$work/app/index.html" ] || { echo "$src has no index.html - wrong app" >&2; exit 2; }

mkdir -p "$work/app/js"
cp "$HERE/root-bridge.js" "$work/app/js/root-bridge.js"

python3 - "$work/app/index.html" <<'PY'
import sys

path = sys.argv[1]
html = open(path).read()
tag = '    <script defer="" src="js/root-bridge.js"></script>\n'

if 'js/root-bridge.js' in html:
    print('hook already present, leaving index.html alone')
    raise SystemExit(0)

# Load after the app bundle: if the bundle fails the hook still runs, and the
# hook never delays the homescreen painting.
for anchor in ('    <script defer="" src="dist/app.bundle.js"></script>\n',
               '  <script defer="" src="dist/app.bundle.js"></script>\n',
               '</body>'):
    if anchor in html:
        html = html.replace(anchor, anchor + tag, 1)
        break
else:
    raise SystemExit('no place to insert the hook in index.html')

open(path, 'w').write(html)
print('hook inserted after:', anchor.strip())
PY

node --check "$work/app/js/root-bridge.js"

# -D keeps directory entries out, so the result has the same shape as the
# package it came from: files only.
( cd "$work/app" && zip -q -X -D -r "$out" . )

echo "== result =="
unzip -t "$out" | tail -1
unzip -p "$out" index.html | grep -n 'root-bridge' || true
unzip -l "$out" | tail -3
echo "$out"
