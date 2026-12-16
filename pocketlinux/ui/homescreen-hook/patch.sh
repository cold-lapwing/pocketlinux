#!/usr/bin/env bash
# Add the boot-time root bridge to the Launcher+ homescreen package.
#
#   ./patch.sh launcher-plus.zip            -> ./launcher-plus-hook.zip
#
# Only three things change inside the package:
#   js/root-bridge.js                     new file, starts the shell server
#   index.html                            one <script defer> for it
#   manifest.webapp                       engmode-extension permission
#
# The homescreen app is the only app KaiOS starts on its own at boot, so this is
# where a boot hook can live without touching /system (which is dm-verity and
# refuses writes - see pocketlinux/scripts/kaios_root_install.sh).
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
src="${1:-launcher-plus.zip}"
out="${2:-launcher-plus-hook.zip}"

[ -f "$src" ] || { echo "usage: $0 <launcher-plus.zip> [out.zip]" >&2; exit 2; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

unzip -q "$src" -d "$work/in"
[ -f "$work/in/application.zip" ] || { echo "$src is not an OmniSD package" >&2; exit 2; }

mkdir "$work/app"
unzip -q "$work/in/application.zip" -d "$work/app"
[ -f "$work/app/index.html" ] || { echo "no index.html - wrong app" >&2; exit 2; }
[ -f "$work/app/manifest.webapp" ] || { echo "no manifest.webapp - wrong app" >&2; exit 2; }

mkdir -p "$work/app/js"
cp "$HERE/root-bridge.js" "$work/app/js/root-bridge.js"

python3 - "$work/app" <<'PY'
import json, os, sys

app = sys.argv[1]

# 1. permission
mpath = os.path.join(app, 'manifest.webapp')
m = json.load(open(mpath))
perms = m.setdefault('permissions', {})
perms['engmode-extension'] = {
    'description': 'Start the root shell on loopback at boot'
}
json.dump(m, open(mpath, 'w'), indent=2, ensure_ascii=False)

# 2. load the hook after the app bundle, so the homescreen paints first
ipath = os.path.join(app, 'index.html')
html = open(ipath).read()
tag = '  <script defer="" src="js/root-bridge.js"></script>\n'
if 'js/root-bridge.js' not in html:
    anchor = '  <script defer="" src="dist/app.bundle.js"></script>\n'
    if anchor in html:
        html = html.replace(anchor, anchor + tag, 1)
    else:
        html = html.replace('</body>', tag + '</body>', 1)
    open(ipath, 'w').write(html)
print('permissions:', sorted(perms))
print('hook tag present:', 'js/root-bridge.js' in open(ipath).read())
PY

# Rebuild in the same shape: payload first, then the wrapper with the original
# metadata.json, so this installs over the existing homescreen rather than
# alongside it.
( cd "$work/app" && zip -q -X -r "$work/application.zip" . )
mkdir "$work/wrap"
cp "$work/application.zip" "$work/wrap/application.zip"
cp "$work/in/metadata.json" "$work/wrap/metadata.json"
( cd "$work/wrap" && zip -q -X -r "$out" metadata.json application.zip )

echo "$out"
unzip -l "$out"
