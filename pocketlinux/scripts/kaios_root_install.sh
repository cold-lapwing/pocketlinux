#!/usr/bin/env bash
# Root-at-boot for the JioPhone 2 F20A.
#
# This script exists to answer one question and then to stop: can /system be
# written? The answer, measured on this phone, is no.
#
#   /dev/block/dm-0 is a dm-verity mapping over mmcblk0p23 (the `system`
#   partition). `mount -o remount,rw /system` reports success and flips the
#   VFS flags, but the verity target rejects every block write. ext4 then
#   aborts its journal and the files are never created:
#
#     Buffer I/O error on device dm-0, logical block 10262
#     JBD2: Aborting journal on device dm-0-8
#     EXT4-fs (dm-0): re-mounted. Opts: (null)
#
# Nothing reaches the disk (the writes fail in the target), so the partition
# stays intact, but nor does anything get installed - and a naive script that
# trusts `cp`'s exit status reports success while nothing happened.
#
# `ro.boot.veritymode=logging` only makes *verification* lenient: a corrupted
# block is logged instead of being fatal on read. It does not make the mapping
# writable. So a /system hook, and /system/bin/su, are both out.
#
# Where a boot hook can come from instead:
#
#   * the homescreen app - role "homescreen", started by the system at boot,
#     certified, holding engmode-extension, which lets it ask the browser
#     parent (uid 0) to run a command. Nothing is written to /system. See
#     pocketlinux/ui/homescreen-hook/.
#   * the boot ramdisk, which means writing a signed boot image (EDL).
#
# Usage:
#   kaios_root_install.sh check     read-only; reports the verity state
#
# There is deliberately no --apply.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PORT="${TERMD_PORT:-7654}"

say() { echo "== $*"; }
die() { echo "error: $*" >&2; exit 1; }

bridge_run() {
  { cat; printf 'exit\n'; } | nc -w 30 127.0.0.1 "$PORT" | tr -d '\r'
}

require_root() {
  adb forward "tcp:$PORT" "tcp:$PORT" >/dev/null 2>&1 || true
  local uid
  uid=$(printf 'id -u\nexit\n' | nc -w 5 127.0.0.1 "$PORT" 2>/dev/null | tr -d '\r' | head -1 || true)
  [ "$uid" = "0" ] || die "no root shell on 127.0.0.1:$PORT (got '${uid:-nothing}') - open Terminal, then retry"
  echo "   root shell on $PORT"
}

check() {
  require_root
  say "identity"
  bridge_run <<'EOS'
id
getenforce
EOS
  say "device-mapper topology"
  bridge_run <<'EOS'
ls -l /sys/block/dm-0/slaves/ 2>&1
cat /sys/block/dm-0/dm/name 2>&1
grep -c verity /proc/modules 2>/dev/null
EOS
  say "mount and verified boot state"
  bridge_run <<'EOS'
grep " /system " /proc/mounts
getprop ro.boot.veritymode
getprop ro.boot.verifiedbootstate
getprop ro.boot.secureboot
EOS

  local verity
  verity=$(bridge_run <<'EOS'
if [ -e /sys/module/dm_verity ] && [ -d /sys/block/dm-0/slaves ]; then
  echo verity
fi
EOS
)
  if [ "$verity" = "verity" ]; then
    cat <<'EOF'

== verdict
/system is a read-only dm-verity mapping. Writes there fail at the block layer,
so no boot hook can be installed under /system - not a script, not /system/bin/su.
`veritymode=logging` does not help: it only makes read verification lenient.

Use the homescreen hook instead: the homescreen starts at boot, is certified,
and can ask the engmode extension for a root shell on loopback without writing
to any partition. See pocketlinux/ui/homescreen-hook/.
EOF
    return 0
  fi
  echo "   /system does not look verity-backed - re-check before writing anything"
}

case "${1:-check}" in
  check) check ;;
  install)
    echo "no --apply on purpose: see the comment block at the top of this file" >&2
    exit 2
    ;;
  *)
    echo "usage: $0 check" >&2
    exit 2
    ;;
esac
