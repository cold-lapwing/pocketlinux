#!/usr/bin/env bash
# Repackage Affe Null's Terminal (terminal-omnisd.zip) with the launch fix.
#
#   ./patch.sh terminal-omnisd.zip          -> ./terminal-omnisd-patched.zip
#
# Nothing but launch-telnet.js is replaced, so the app keeps its origin
# (app://terminal.affe.null), its permissions, its keys and its look. The output
# is the same OmniSD shape as the input, so it installs over the existing copy.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
src="${1:-terminal-omnisd.zip}"
out="${2:-terminal-omnisd-patched.zip}"

[ -f "$src" ] || { echo "usage: $0 <terminal-omnisd.zip> [out.zip]" >&2; exit 2; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

unzip -q "$src" -d "$work/in"
[ -f "$work/in/application.zip" ] || { echo "$src is not an OmniSD package" >&2; exit 2; }

mkdir "$work/app"
unzip -q "$work/in/application.zip" -d "$work/app"
[ -f "$work/app/launch-telnet.js" ] || { echo "no launch-telnet.js - wrong app" >&2; exit 2; }

cp "$HERE/launch-telnet.js" "$work/app/launch-telnet.js"

# Rebuild in the same shape: payload first, then the wrapper.
( cd "$work/app" && zip -q -X -r "$work/application.zip" . )
mkdir "$work/wrap"
cp "$work/application.zip" "$work/wrap/application.zip"
# Keep the original metadata.json byte-for-byte: it carries the manifest URL
# that makes this an upgrade of the installed app rather than a second install.
cp "$work/in/metadata.json" "$work/wrap/metadata.json"
( cd "$work/wrap" && zip -q -X -r "$out" metadata.json application.zip )

echo "$out"
unzip -l "$out"
