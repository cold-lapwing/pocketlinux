#!/usr/bin/env bash
# Log every USB device that appears or disappears, with vendor:product IDs.
#
# The JioPhone 2 (F20A/F300B) reports itself under several identities depending
# on how it was powered on:
#   05c6:f000   pre-boot / PBL composite
#   05c6:9008   Sahara / EDL (QDL)
#   05c6:900e   Qualcomm diagnostic-only
#   05c6:f003   Android diag (no adb)
#   05c6:9091   Android composite (booted normally)
#   05c6:9039   Android composite with adb service
#   18d1:d00d   LK fastboot (Google VID) -- also 05c6:9006 on some builds
#
# Usage: ./usb_watch.sh [seconds]
set -uo pipefail

secs="${1:-900}"
prev=""
echo "Watching USB for ${secs}s. Power-cycle the phone now."
echo

snapshot() {
  lsusb 2>/dev/null | sed -E 's/^Bus ([0-9]+) Device ([0-9]+): ID ([0-9a-f]{4}):([0-9a-f]{4}).*/\3:\4\t&/' | sort
}

prev="$(snapshot)"
for _ in $(seq 1 "$secs"); do
  sleep 1
  cur="$(snapshot)"
  [ "$cur" = "$prev" ] && continue

  # Newly added
  while IFS=$'\t' read -r id line; do
    [ -z "$id" ] && continue
    if ! printf '%s\n' "$prev" | grep -qxF "$id"$'\t'"$line"; then
      printf '%s  + %s\n' "$(date +%H:%M:%S)" "$line"
      case "$id" in
        05c6:9008) echo '              ^ EDL (Sahara) -- the EDL tool will pick this up' ;;
        18d1:d00d|05c6:9006) echo '              ^ FASTBOOT -- run: fastboot devices' ;;
        05c6:f000) echo '              ^ pre-boot composite (key not held at power-on)' ;;
        05c6:900e) echo '              ^ Qualcomm diag only, not EDL' ;;
        05c6:f003|05c6:9091|05c6:9039) echo '              ^ phone booted normally' ;;
      esac
    fi
  done <<< "$cur"

  # Removed
  while IFS=$'\t' read -r id line; do
    [ -z "$id" ] && continue
    if ! printf '%s\n' "$cur" | grep -qxF "$id"$'\t'"$line"; then
      printf '%s  - %s\n' "$(date +%H:%M:%S)" "$line"
    fi
  done <<< "$prev"

  prev="$cur"
done
echo "Watcher finished."
