#!/usr/bin/env bash
# Root at boot for the JioPhone 2 F20A, by patching the installed homescreen.
#
#   ./install.sh check       read-only report (default)
#   ./install.sh apply       patch the homescreen, then reboot
#   ./install.sh rollback    undo it
#
# Why the homescreen and not an init script: /system is dm-verity (block writes
# fail), and no init service reads anything from /data or /persist, so the app
# the system launches at boot is the only self-starting code path. Which app
# that is comes from the `homescreen.manifestURL` setting, not from the
# `role: homescreen` field - that field is inert.
#
# Why not OmniSD: mozApps.mgmt.import() is an importer, never an updater.
# modules/ImportExport.jsm rejects `version !== 1` and rejects any package whose
# manifestURL already exists ("AppAlreadyInstalled"), and it assigns every app a
# fresh UUID origin. So a homescreen hook cannot be installed over an existing
# app - it has to be written into the app that is already there.
#
# The three writable authorities (none of them is /system):
#
#   /data/local/webapps/webapps.json     which copy of an app runs (basePath)
#   /data/local/permissions.sqlite       the permission grants (moz_perms)
#   /data/local/webapps/<id>/application.zip
#
# basePath is not a trick: Webapps.jsm's _applyDownload sets it to
# /data/local/webapps when Gaia applies an app update. We do the same by hand.
#
# Everything runs through the root bridge on loopback. adb alone is not enough:
# adbd is uid 2000 and /data/local/webapps is root-only.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PORT="${TERMD_PORT:-7654}"
APP_ID="launcher.gaiamobile.org"
LOCAL_ID=1015
ORIGIN="app://${APP_ID}^appId=${LOCAL_ID}"
BACKUP=/sdcard/kaios-backup
SYSTEM_ZIP="/system/b2g/webapps/${APP_ID}/application.zip"
SYSTEM_MANIFEST="/system/b2g/webapps/${APP_ID}/manifest.webapp"

WORK=""
trap '[ -n "$WORK" ] && rm -rf "$WORK"' EXIT

say() { echo "== $*"; }
die() { echo "error: $*" >&2; exit 1; }

bridge() {
  { cat; printf 'exit\n'; } | nc -w 90 127.0.0.1 "$PORT" | tr -d '\r'
}

require_root() {
  adb forward "tcp:$PORT" "tcp:$PORT" >/dev/null 2>&1 || true
  local uid
  uid=$(printf 'id -u\nexit\n' | nc -w 5 127.0.0.1 "$PORT" 2>/dev/null | tr -d '\r' | head -1 || true)
  [ "$uid" = "0" ] || die "no root bridge on 127.0.0.1:$PORT (got '${uid:-nothing}') - open Terminal, then retry"
  echo "   root shell on $PORT"
}

# Pull a root-only file out of the device: the bridge copies it somewhere adb
# (uid 2000) can read.
pull_root() {
  local src="$1" dst="$2" base
  base=$(basename "$dst")
  local stage="pk-$$-get-$base"
  bridge <<EOS >/dev/null
cp "$src" /data/local/tmp/$stage
chmod 644 /data/local/tmp/$stage
EOS
  adb pull "/data/local/tmp/$stage" "$dst" >/dev/null 2>&1 || die "could not pull $src"
  bridge <<EOS >/dev/null
rm -f /data/local/tmp/$stage
EOS
}

# Push a file in as root: adb lands it in /data/local/tmp, the bridge moves it.
# The staging name carries $$ and a direction tag because adb is uid 2000 and
# cannot overwrite, or reuse, a root-owned file left behind by an earlier step.
push_root() {
  local src="$1" dst="$2" mode="${3:-600}" base
  base=$(basename "$src")
  local stage="pk-$$-put-$base"
  adb push "$src" "/data/local/tmp/$stage" >/dev/null || die "adb could not stage $src"
  bridge <<EOS >/dev/null
cp "/data/local/tmp/$stage" "$dst"
chown root:root "$dst"
chmod $mode "$dst"
rm -f "/data/local/tmp/$stage"
EOS
}

check() {
  require_root
  WORK=$(mktemp -d)

  say "homescreen entry in the registry"
  pull_root /data/local/webapps/webapps.json "$WORK/webapps.json"
  python3 - "$WORK/webapps.json" "$APP_ID" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
app = d[sys.argv[2]]
print("   basePath  %s" % app['basePath'])
print("   localId   %s   role %r   appStatus %s" % (app['localId'], app['role'], app['appStatus']))
print("   apps in registry: %d" % len(d))
PY

  say "installed copy under /data"
  # No unzip on the device, so inspect the pulled file here instead.
  local present
  present=$(bridge <<EOS
[ -f /data/local/webapps/$APP_ID/application.zip ] && echo yes || echo no
EOS
)
  if [ "$present" = yes ]; then
    bridge <<EOS
ls -l /data/local/webapps/$APP_ID/
EOS
    pull_root "/data/local/webapps/$APP_ID/application.zip" "$WORK/installed.zip"
    if unzip -l "$WORK/installed.zip" 2>/dev/null | grep -q 'js/root-bridge.js'; then
      echo "   hook: present (js/root-bridge.js)"
    else
      echo "   hook: NOT in the zip"
    fi
    unzip -l "$WORK/installed.zip" 2>/dev/null | tail -2
  else
    echo "   not shadowed - the /system copy is what runs"
  fi

  say "permission grant"
  pull_root /data/local/permissions.sqlite "$WORK/perms.sqlite"
  python3 - "$WORK/perms.sqlite" "$ORIGIN" <<'PY'
import sqlite3, sys
con = sqlite3.connect(sys.argv[1])
row = con.execute("select permission from moz_perms where origin=? and type='engmode-extension'",
                  (sys.argv[2],)).fetchone()
print("   %s -> %s" % (sys.argv[2], "ALLOW" if row and row[0] == 1 else "absent"))
PY

  say "boot app"
  cat <<'EOF'
   The system launches whatever `homescreen.manifestURL` points at; the stock
   default is app://launcher.gaiamobile.org/manifest.webapp. This script
   patches that app. If you ever change the setting, patch the new target.
EOF

  say "recovery path"
  local modes zipmode
  modes=$(bridge <<EOS
ls -ld /data/local/webapps /data/local/webapps/$APP_ID
ls -l /data/local/webapps/$APP_ID/application.zip
EOS
)
  echo "$modes" | sed 's/^/   /'
  zipmode=$(bridge <<EOS
ls -l /data/local/webapps/$APP_ID/application.zip
EOS
)
  case "$zipmode" in
    *'rw-rw-r-- root     shell'*|*'rw-rw-rw-'*)
      cat <<'EOF'
   an adb-only rollback is possible right now:

     adb push /sdcard/kaios-backup/launcher-orig.zip \
       /data/local/webapps/launcher.gaiamobile.org/application.zip

   to close it, let the bridge write root:root 644 over the zip instead.
EOF
      ;;
    *)
      echo "   adb-only rollback is closed (zip is not writable by uid 2000);"
      echo "   recovery needs the root bridge or a factory reset."
      ;;
  esac
}

apply() {
  require_root
  WORK=$(mktemp -d)

  say "0/6 backups in $BACKUP"
  # Only ever written once: after an install these must still hold the pristine
  # files, so a second `apply` or a `rollback` restores the real original.
  bridge <<EOS
mkdir -p $BACKUP
[ -f $BACKUP/webapps.json.bak ] || cp /data/local/webapps/webapps.json $BACKUP/webapps.json.bak
[ -f $BACKUP/permissions.sqlite.bak ] || cp /data/local/permissions.sqlite $BACKUP/permissions.sqlite.bak
[ -f $BACKUP/launcher-orig.zip ] || cp $SYSTEM_ZIP $BACKUP/launcher-orig.zip
[ -f $BACKUP/launcher-orig-manifest.webapp ] || cp $SYSTEM_MANIFEST $BACKUP/launcher-orig-manifest.webapp
chmod 644 $BACKUP/*
ls -l $BACKUP/
EOS

  say "1/6 building the patched package"
  pull_root "$SYSTEM_ZIP" "$WORK/orig.zip"
  "$HERE/patch-zip.sh" "$WORK/orig.zip" "$WORK/patched.zip"

  say "2/6 installing it under /data/local/webapps/$APP_ID"
  adb push "$WORK/patched.zip" /data/local/tmp/launcher-patched.zip >/dev/null
  bridge <<EOS
mkdir -p /data/local/webapps/$APP_ID
cp /data/local/tmp/launcher-patched.zip /data/local/webapps/$APP_ID/application.zip
cp $SYSTEM_MANIFEST /data/local/webapps/$APP_ID/manifest.webapp
chown root:root /data/local/webapps/$APP_ID/manifest.webapp
chmod 644 /data/local/webapps/$APP_ID/manifest.webapp
# 664 root:shell - see step 5.
chown root:shell /data/local/webapps/$APP_ID/application.zip
chmod 664 /data/local/webapps/$APP_ID/application.zip
chmod 755 /data/local/webapps/$APP_ID
EOS
  echo "   device: $(bridge <<EOS
md5sum /data/local/webapps/$APP_ID/application.zip
EOS
)"
  echo "   local : $(md5sum "$WORK/patched.zip")"

  say "3/6 pointing the registry at it"
  pull_root /data/local/webapps/webapps.json "$WORK/webapps.json"
  python3 - "$WORK/webapps.json" "$APP_ID" <<'PY'
import json, sys
path, app_id = sys.argv[1], sys.argv[2]
d = json.load(open(path))
before = d[app_id]['basePath']
d[app_id]['basePath'] = '/data/local/webapps'
json.dump(d, open(path, 'w'), indent=2, ensure_ascii=False)
print("   basePath: %s -> %s (apps: %d)" % (before, d[app_id]['basePath'], len(d)))
PY
  push_root "$WORK/webapps.json" /data/local/webapps/webapps.json 600

  say "4/6 granting engmode-extension"
  pull_root /data/local/permissions.sqlite "$WORK/perms.sqlite"
  python3 - "$WORK/perms.sqlite" "$ORIGIN" <<'PY'
import sqlite3, sys, time
con = sqlite3.connect(sys.argv[1])
origin = sys.argv[2]
if con.execute("select 1 from moz_perms where origin=? and type='engmode-extension'",
               (origin,)).fetchone():
    print("   already granted")
else:
    con.execute("insert into moz_perms (origin,type,permission,expireType,expireTime,modificationTime)"
                " values (?,?,?,?,?,?)",
                (origin, 'engmode-extension', 1, 0, 0, int(time.time() * 1000)))
    con.commit()
    print("   granted to", origin)
print("   integrity:", con.execute("pragma integrity_check").fetchone()[0])
PY
  push_root "$WORK/perms.sqlite" /data/local/permissions.sqlite 600

  say "5/6 leaving a rollback path that does not need root"
  # The app dir is traversable but not writable, and only the zip itself is
  # group-writable by the `shell` group that adbd runs as. adb push overwrites
  # in place (it does not unlink first), so that one bit is all recovery needs -
  # no 777 directory, and nothing else in /data/local/webapps is exposed.
  bridge <<EOS
chmod 711 /data/local/webapps
chmod 755 /data/local/webapps/$APP_ID
chown root:shell /data/local/webapps/$APP_ID/application.zip
chmod 664 /data/local/webapps/$APP_ID/application.zip
ls -ld /data/local/webapps /data/local/webapps/$APP_ID
ls -l /data/local/webapps/$APP_ID
EOS

  say "6/6 done - reboot, then test"
  cat <<EOF

Reboot. Before opening anything on the phone:

  adb forward tcp:$PORT tcp:$PORT
  printf 'id -u\\\\nexit\\\\n' | nc -w 5 127.0.0.1 $PORT        # expect 0

If the launcher does not come up, restore it without root:

  adb push $BACKUP/launcher-orig.zip /data/local/webapps/$APP_ID/application.zip
  adb reboot

That works because application.zip is 664 root:shell and adbd is uid 2000 in
group shell; the rest of /data/local/webapps stays root-only.
EOF
}

rollback() {
  require_root
  WORK=$(mktemp -d)

  say "1/3 restoring the original package"
  bridge <<EOS
[ -f $BACKUP/launcher-orig.zip ] && cp $BACKUP/launcher-orig.zip /data/local/webapps/$APP_ID/application.zip
chown root:root /data/local/webapps/$APP_ID/application.zip
chmod 644 /data/local/webapps/$APP_ID/application.zip
md5sum /data/local/webapps/$APP_ID/application.zip $BACKUP/launcher-orig.zip
EOS

  say "2/3 pointing the registry back at /system"
  pull_root /data/local/webapps/webapps.json "$WORK/webapps.json"
  python3 - "$WORK/webapps.json" "$APP_ID" <<'PY'
import json, sys
path, app_id = sys.argv[1], sys.argv[2]
d = json.load(open(path))
d[app_id]['basePath'] = '/system/b2g/webapps'
json.dump(d, open(path, 'w'), indent=2, ensure_ascii=False)
print("   basePath ->", d[app_id]['basePath'])
PY
  push_root "$WORK/webapps.json" /data/local/webapps/webapps.json 600

  say "3/3 removing the grant"
  pull_root /data/local/permissions.sqlite "$WORK/perms.sqlite"
  python3 - "$WORK/perms.sqlite" "$ORIGIN" <<'PY'
import sqlite3, sys
con = sqlite3.connect(sys.argv[1])
con.execute("delete from moz_perms where origin=? and type='engmode-extension'", (sys.argv[2],))
con.commit()
print("   engmode grants left:", con.execute(
    "select count(*) from moz_perms where type='engmode-extension'").fetchone()[0])
PY
  push_root "$WORK/perms.sqlite" /data/local/permissions.sqlite 600

  bridge <<EOS
chmod 700 /data/local/webapps
EOS
  echo
  echo "Rolled back. Reboot; root then exists only after opening Terminal."
}

case "${1:-check}" in
  check)    check ;;
  apply)    apply ;;
  rollback) rollback ;;
  *)        echo "usage: $0 [check|apply|rollback]" >&2; exit 2 ;;
esac
