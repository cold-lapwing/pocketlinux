#!/usr/bin/env bash
# Seed an Android ADB host public key into a dumped userdata partition image.
#
# Why this is needed on KaiOS: adbd authorises hosts by reading
# /data/misc/adb/adb_keys. The RSA "Allow USB debugging?" dialog is delivered by
# Android's framework (adb_auth_confirm_key -> framework socket). KaiOS runs b2g
# instead of Android's system_server, so that dialog can never be shown and the
# key can never be written from the device. The key therefore has to be present
# in userdata before boot.
#
# Subcommands:
#   probe            wait for a device in EDL (05c6:9008), find a loader that is
#                    accepted, print GPT, dump QFPROM (PK_HASH), save userdata+boot
#                    READ ONLY - no partition is written
#   patch <img>      add ~/.android/adbkey.pub to /misc/adb/adb_keys inside a dumped
#                    userdata image (local file only, device untouched)
#   verify <img>     show the stored key and inode metadata
#   flash <img>      write the patched image back to the device via EDL
#                    THIS WRITES A PARTITION - requires explicit human approval
#   restore <img>    write a previously saved stock userdata image back
#
# Usage:
#   ./edl_userdata_patch.sh probe
#   ./edl_userdata_patch.sh patch  /tmp/opencode/f20a/userdata.img
#   ./edl_userdata_patch.sh flash  /tmp/opencode/f20a/userdata.img
set -uo pipefail

EDLDIR="${EDLDIR:-/tmp/opencode/tools/edl}"
PY="${PY:-/tmp/opencode/edl-venv/bin/python}"
WORK="${WORK:-/tmp/opencode/f20a}"
KEY="${KEY:-$HOME/.android/adbkey.pub}"

# EDL IS CLOSED for this project. No firehose programmer may be used here:
# the publicly available Jio loaders belong to the F300B family, not this F20A
# unit, and feeding a wrong programmer is how a phone gets bricked. If a loader
# is ever needed, the operator must name that one file explicitly:
#   LOADER=/path/to/loader ./$(basename "$0") ...
LOADERS=()
[ -n "${LOADER:-}" ] && LOADERS=("$LOADER")

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PREFLIGHT="$HERE/preflight.sh"

die() { echo "error: $*" >&2; exit 1; }

# Artifact + target gate. Refuses F300B paths, and with "--device" refuses a
# unit whose Sahara MSM_ID/PK_HASH is not the allowlisted F20A.
preflight() { "$PREFLIGHT" "$@" || die "preflight refused the operation"; }

wait_edl() {
  local secs="${1:-900}" pid seen=""
  command -v lsusb >/dev/null || die "lsusb not found"
  echo "Waiting up to ${secs}s for a Qualcomm EDL device..."
  for _ in $(seq 1 "$secs"); do
    # Any Qualcomm VID is interesting; report the PID so unexpected modes show up.
    pid="$(lsusb 2>/dev/null | grep -o '05c6:[0-9a-f]\{4\}' | head -1)"
    if [ -n "$pid" ] && [ "$pid" != "$seen" ]; then
      seen="$pid"
      echo "$(date +%H:%M:%S) saw $pid"
    fi
    case "$pid" in
      05c6:9008)
        echo "EDL device present ($pid)."
        EDL_PID="$pid"
        return 0 ;;
      05c6:900e|05c6:901d)
        echo "$(date +%H:%M:%S) $pid looks like Qualcomm diag, not EDL - keep holding the key" ;;
      05c6:f000)
        echo "$(date +%H:%M:%S) $pid is the pre-boot composite, key was not held" ;;
      05c6:9091|05c6:9039|05c6:f003)
        echo "$(date +%H:%M:%S) $pid is the phone running normally" ;;
    esac
    sleep 1
  done
  die "no EDL device after ${secs}s (last seen: ${seen:-none})"
}

# Returns the first loader accepted by the device, echoing its path.
# Every candidate passes the artifact gate first, so the F300B package can never
# be reached even if someone re-adds it to LOADERS.
find_loader() {
  local l
  mkdir -p "$WORK"
  for l in "${LOADERS[@]}"; do
    [ -f "$l" ] || continue
    preflight "$l"
    echo "Trying loader $(basename "$l") ..." >&2
    "$PY" "$EDLDIR/edl.py" nop --loader="$l" > "$WORK/nop.log" 2>&1
    if grep -qiE 'firehose|Successfully uploaded programmer' "$WORK/nop.log"; then
      grep -E 'HWID|PK_HASH|Serial|TargetName|MemoryName' "$WORK/nop.log" >&2
      # Gate on the identity this session actually reported, before any write.
      preflight --identity-from "$WORK/nop.log" || return 1
      printf '%s\n' "$l"
      return 0
    fi
    tail -3 "$WORK/nop.log" >&2
  done
  return 1
}

# edl.py <command> [args] --loader=<file>  (docopt CLI used by edl >= 3.3x)
edl() { local c="$1"; shift; "$PY" "$EDLDIR/edl.py" "$c" "$@" --loader="$LOADER"; }

cmd_probe() {
  mkdir -p "$WORK"
  wait_edl 3600
  LOADER="$(find_loader)" || die "no candidate loader was accepted (device is probably fused to a different PK_HASH)"
  echo "Accepted loader: $LOADER"
  edl printgpt | tee "$WORK/gpt.txt"
  edl qfp "$WORK/qfprom.img" 2>&1 | tail -5
  command -v strings >/dev/null && strings "$WORK/qfprom.img" 2>/dev/null | head -20
  echo "--- dumping partitions (read-only) ---"
  edl r boot "$WORK/boot.img"
  edl r userdata "$WORK/userdata.img"
  ls -la "$WORK"
  echo "Probe complete. Nothing was written to the device."
}

cmd_patch() {
  local img="${1:-}" tmp
  [ -f "$img" ] || die "usage: $0 patch <userdata.img>"
  [ -f "$KEY" ] || die "missing host public key: $KEY"
  preflight "$img" "$KEY"

  # Refuse to patch something that is not an ext4 filesystem.
  file "$img" | grep -q 'ext[234] filesystem' || die "$img is not an ext4 image"

  # Ensure the target directory exists (init normally creates it, but a fresh
  # /data may not have it yet).
  debugfs -w -R "mkdir /misc" "$img" >/dev/null 2>&1
  debugfs -w -R "mkdir /misc/adb" "$img" >/dev/null 2>&1

  # debugfs' write refuses to overwrite, so stage then rename.
  tmp="$(mktemp -d)/adb_keys"
  cat "$KEY" > "$tmp"
  debugfs -w -R "rm /misc/adb/adb_keys" "$img" >/dev/null 2>&1
  debugfs -w -R "write $tmp /misc/adb/adb_keys" "$img" \
    || die "debugfs write failed"
  debugfs -w -R "sif /misc/adb/adb_keys mode 0100640" "$img" >/dev/null
  debugfs -w -R "sif /misc/adb/adb_keys uid 0" "$img" >/dev/null
  debugfs -w -R "sif /misc/adb/adb_keys gid 2000" "$img" >/dev/null

  cmd_verify "$img"
  echo "Patched image: $img"
  echo "Review it, then flash with: $0 flash $img"
}

cmd_verify() {
  local img="${1:-}"
  [ -f "$img" ] || die "usage: $0 verify <userdata.img>"
  echo "--- /misc/adb/adb_keys ---"
  debugfs -R "cat /misc/adb/adb_keys" "$img" 2>/dev/null
  echo "--- inode ---"
  debugfs -R "stat /misc/adb/adb_keys" "$img" 2>/dev/null | grep -E 'Inode|Mode|User|Group|Size'
}

cmd_flash() {
  local img="${1:-}"
  [ -f "$img" ] || die "usage: $0 flash <userdata.img>"
  cat <<'EOF'
This writes the userdata partition. Stock userdata must already be backed up.
Type exactly WRITE-USERDATA to continue:
EOF
  read -r answer
  [ "$answer" = "WRITE-USERDATA" ] || die "aborted by operator"
  preflight "$img"
  wait_edl 300
  LOADER="$(find_loader)" || die "loader rejected or identity mismatch"
  edl w userdata "$img"
  edl reset
  echo "Done. Verify with: adb devices -l"
}

cmd_restore() {
  local img="${1:-}"
  [ -f "$img" ] || die "usage: $0 restore <stock_userdata.img>"
  echo "Restoring stock userdata. Type exactly RESTORE-USERDATA to continue:"
  read -r answer
  [ "$answer" = "RESTORE-USERDATA" ] || die "aborted by operator"
  preflight "$img"
  wait_edl 300
  LOADER="$(find_loader)" || die "loader rejected or identity mismatch"
  edl w userdata "$img"
  edl -reset
}

sub="${1:-}"
shift || true
case "$sub" in
  probe)   cmd_probe "$@" ;;
  patch)   cmd_patch "$@" ;;
  verify)  cmd_verify "$@" ;;
  flash)   cmd_flash "$@" ;;
  restore) cmd_restore "$@" ;;
  *) sed -n '2,26p' "$0" ;;
esac
