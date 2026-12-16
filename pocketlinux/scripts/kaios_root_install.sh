#!/usr/bin/env bash
# Install the boot-time root bridge on the JioPhone 2 F20A.
#
# The terminal app already starts its own root shell through the privileged
# engmode extension, with no PC and no /system write. This script is for the
# other case: root that exists before the app is opened - for `adb shell su`,
# or anything that has to run at boot.
#
# Two phases, deliberately separate:
#
#   check             read-only. Confirms the bridge is root and reports what
#                     would change.
#   install --apply   writes to /system. Refuses unless the bridge answered as
#                     uid 0.
#
# What gets installed:
#   /system/etc/termd.sh                     the bridge (kaios_termd.sh)
#   /system/bin/su                           client for the bridge (kaios_su.sh)
#   /system/etc/init.qcom.post_boot.sh       one guarded line appended
#   /system/etc/init.qcom.post_boot.sh.orig  untouched copy of the original
#
# Why post_boot.sh and not b2g.sh: init has a service for it,
#
#   service qcom-post-boot /system/bin/sh /system/etc/init.qcom.post_boot.sh
#       class late_start
#       user root
#       oneshot
#
# so it runs as root at every boot without touching anything that b2g needs. A
# bad line at the end of it costs the bridge, not the UI. Patching b2g.sh would
# put the whole user interface behind one edit, which is a worse trade.
#
# Why this is safe to write: /system is dm-verity in *logging* mode
# (ro.boot.veritymode=logging) and `mount -o remount,rw /system` succeeds. Reads
# of modified blocks are logged, not refused, and the boot image is untouched,
# so verified-boot state is unchanged.
#
# Recovery if the bridge ever fails: the phone still boots normally. Open the
# Terminal app - it starts its own root shell - and fix or restore
# init.qcom.post_boot.sh.orig.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PORT="${TERMD_PORT:-7654}"

say() { echo "== $*"; }
die() { echo "error: $*" >&2; exit 1; }

bridge_run() {
  # stdin: shell commands. One connection, then exit. Output is returned.
  { cat; printf 'exit\n'; } | nc -w 30 127.0.0.1 "$PORT" | tr -d '\r'
}

require_root() {
  adb forward "tcp:$PORT" "tcp:$PORT" >/dev/null 2>&1 || true
  local uid
  uid=$(printf 'id -u\nexit\n' | nc -w 5 127.0.0.1 "$PORT" 2>/dev/null | tr -d '\r' | head -1 || true)
  [ "$uid" = "0" ] || die "no root bridge on 127.0.0.1:$PORT (got '${uid:-nothing}') - open the Terminal app, then retry"
  echo "   bridge is root"
}

check() {
  require_root
  say "identity"
  bridge_run <<'EOS'
id
getenforce
EOS
  say "/system mount and verity mode"
  bridge_run <<'EOS'
mount | grep " /system "
getprop ro.boot.veritymode
getprop ro.boot.verifiedbootstate
EOS
  say "boot hook"
  bridge_run <<'EOS'
grep -n "service qcom-post-boot" /init.qcom.rc
echo ---
tail -3 /system/etc/init.qcom.post_boot.sh
echo ---
ls -l /system/etc/termd.sh /system/bin/su /system/etc/init.qcom.post_boot.sh.orig 2>&1
EOS
}

install() {
  [ "${1:-}" = "--apply" ] || die "install needs --apply (it writes to /system)"
  require_root

  say "1/4 staging the files in /data/local/tmp"
  adb push "$HERE/kaios_termd.sh" /data/local/tmp/termd.sh >/dev/null
  adb push "$HERE/kaios_su.sh" /data/local/tmp/su.sh >/dev/null
  adb shell 'ls -l /data/local/tmp/termd.sh /data/local/tmp/su.sh'

  say "2/4 remount /system read-write"
  local rw
  rw=$(bridge_run <<'EOS'
mount -o remount,rw /system 2>&1
mount | grep " /system "
EOS
)
  echo "$rw"
  case "$rw" in
    *" rw,"*|*" rw "*) ;;
    *) die "remount failed - /system stayed read-only, nothing written" ;;
  esac

  say "3/4 install the bridge, su, and the boot hook"
  bridge_run <<'EOS'
set -e
cp /data/local/tmp/termd.sh /system/etc/termd.sh
cp /data/local/tmp/su.sh /system/bin/su
chmod 755 /system/etc/termd.sh /system/bin/su
/system/bin/sh -n /system/etc/termd.sh || { echo "termd.sh does not parse - aborting"; exit 2; }

# Append once, at the end, and keep the original. post_boot.sh is a plain sh
# script and this line is the last thing in it, so a failure cannot take
# anything else down with it.
POST=/system/etc/init.qcom.post_boot.sh
if ! grep -q pocketlinux-bridge "$POST"; then
  [ -f "$POST.orig" ] || cp "$POST" "$POST.orig"
  cat >> "$POST" <<'HOOK'

# pocketlinux-bridge: root shell on 127.0.0.1:7654, ssh-free and PC-free.
# Started detached so it survives this oneshot script exiting.
[ -x /system/etc/termd.sh ] && setsid /system/bin/sh /system/etc/termd.sh </dev/null >/dev/null 2>&1 &
HOOK
fi

# Never leave a script behind that does not parse; restore the backup if so.
if ! /system/bin/sh -n "$POST"; then
  echo "post_boot.sh does not parse after the edit - restoring the backup"
  cp "$POST.orig" "$POST"
  exit 3
fi
sync
echo "   installed"
EOS

  say "4/4 remount read-only and show the result"
  bridge_run <<'EOS'
mount -o remount,ro /system 2>&1
mount | grep " /system "
echo ---
ls -l /system/etc/termd.sh /system/bin/su /system/etc/init.qcom.post_boot.sh /system/etc/init.qcom.post_boot.sh.orig
echo ---
tail -5 /system/etc/init.qcom.post_boot.sh
EOS

  cat <<'EOF'

Installed. Test the hook before rebooting, on a spare port:
  (run through the root bridge) PORT=7655 setsid sh /system/etc/termd.sh &
  printf 'id\nexit\n' | nc -w 5 127.0.0.1 7655     # after: adb forward tcp:7655 tcp:7655

If that answers uid=0, reboot. After the reboot, before opening any app:
  adb forward tcp:7654 tcp:7654
  printf 'id\nexit\n' | nc -w 5 127.0.0.1 7654     # uid=0, no devtools, no PC step
  adb shell su -c id                               # same, through the su shim
EOF
}

case "${1:-check}" in
  check)   check ;;
  install) install "${2:-}" ;;
  *)       echo "usage: $0 [check|install --apply]" >&2; exit 2 ;;
esac
