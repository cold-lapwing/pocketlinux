#!/usr/bin/env bash
# Seed an ADB host key into /data/misc/adb/adb_keys via the fastboot channel.
#
# Why: KaiOS has no Android framework, so adbd's "Allow USB debugging?" dialog
# can never be shown and a host can never be authorised at runtime. The key has
# to be present in userdata before adbd starts.
#
# fastboot cannot read partitions, so there is no way to patch the existing
# userdata in place: this replaces it with a freshly built ext4 image that holds
# only /misc/adb/adb_keys. Anything currently in /data is LOST.
#
# Subcommands:
#   build            create the seeded image (host only, no device contact)
#   verify           show the key + inode inside the built image
#   state            read-only: list fastboot devices, product, lock state
#   flash            WRITES USERDATA. Requires the typed phrase.
#
# Hard rules:
#   * No F300B artifact may be referenced (enforced by preflight.sh).
#   * `flash` refuses unless the image is the seeded one and the operator types
#     the confirmation phrase.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PREFLIGHT="$HERE/preflight.sh"
WORK="${WORK:-/tmp/opencode/f20a}"
IMG="${IMG:-$WORK/userdata_seeded.img}"
KEY="${KEY:-$HOME/.android/adbkey.pub}"
SIZE="${SIZE:-64M}"

die() { echo "error: $*" >&2; exit 1; }
preflight() { "$PREFLIGHT" "$@" || die "preflight refused the operation"; }

cmd_build() {
  mkdir -p "$WORK"
  [ -f "$KEY" ] || die "no host public key at $KEY (run: adb keygen ~/.android/adbkey)"
  preflight "$IMG" "$KEY"
  rm -f "$IMG"
  # Old-kernel-safe ext4: no metadata_csum/64bit/orphan_file (Android 6 era
  # kernels cannot mount those features).
  mke2fs -q -F -t ext4 -b 4096 -I 256 -L userdata -m 0 \
    -O ^metadata_csum,^64bit,^orphan_file,^casefold,^large_dir,^fast_commit \
    "$IMG" "$SIZE" || die "mke2fs failed"
  debugfs -w -R "mkdir /misc" "$IMG" >/dev/null 2>&1
  debugfs -w -R "mkdir /misc/adb" "$IMG" >/dev/null 2>&1
  debugfs -w -R "write $KEY /misc/adb/adb_keys" "$IMG" || die "debugfs write failed"
  debugfs -w -R "sif /misc/adb/adb_keys mode 0100640" "$IMG" >/dev/null
  debugfs -w -R "sif /misc/adb/adb_keys uid 0" "$IMG" >/dev/null
  debugfs -w -R "sif /misc/adb/adb_keys gid 2000" "$IMG" >/dev/null
  cmd_verify
}

cmd_verify() {
  [ -f "$IMG" ] || die "no image at $IMG (run: $0 build)"
  echo "--- $IMG ---"
  file "$IMG"
  echo "--- /misc/adb/adb_keys ---"
  debugfs -R "cat /misc/adb/adb_keys" "$IMG" 2>/dev/null
  debugfs -R "stat /misc/adb/adb_keys" "$IMG" 2>/dev/null | grep -E 'Inode|Mode|User|Group|Size'
  command -v sha256sum >/dev/null && sha256sum "$IMG"
}

cmd_state() {
  command -v fastboot >/dev/null || die "fastboot not installed"
  local dev
  dev="$(fastboot devices 2>/dev/null | awk '{print $1; exit}')"
  [ -n "$dev" ] || die "no fastboot device (nothing to read)"
  echo "serial: $dev"
  for v in product variant version secure unlocked serialno partition-size:userdata; do
    printf '%-24s %s\n' "$v" "$(fastboot getvar "$v" 2>&1 | head -1)"
  done
}

cmd_flash() {
  [ -f "$IMG" ] || die "no image at $IMG (run: $0 build)"
  preflight "$IMG"
  command -v fastboot >/dev/null || die "fastboot not installed"
  local dev product
  dev="$(fastboot devices 2>/dev/null | awk '{print $1; exit}')"
  [ -n "$dev" ] || die "no fastboot device"
  product="$(fastboot getvar product 2>&1 | head -1)"

  cat <<EOF
About to REPLACE the userdata partition on fastboot device $dev
  product : $product
  image   : $IMG
  key     : $(sha256sum "$KEY" | cut -d' ' -f1)
Everything currently in /data (apps, accounts, contacts, media) will be lost and
is NOT recoverable, because fastboot cannot read the existing partition first.
This also cannot be undone without a stock userdata image.

Hold down (power) and select "start" on the phone if it asks to confirm.
Type exactly FLASH-USERDATA to continue:
EOF
  read -r answer
  [ "$answer" = "FLASH-USERDATA" ] || die "aborted by operator"

  fastboot flash userdata "$IMG" || die "fastboot flash failed"
  fastboot reboot || echo "warning: fastboot reboot failed; power-cycle manually"
  echo
  echo "Done. After boot: adb devices -l  (expect 'device', not 'unauthorized')"
  echo "If it still says unauthorized, adbd read no key -> userdata did not mount."
}

case "${1:-}" in
  build)  cmd_build ;;
  verify) cmd_verify ;;
  state)  cmd_state ;;
  flash)  cmd_flash ;;
  *) sed -n '2,22p' "$0" ;;
esac
