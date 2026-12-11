#!/usr/bin/env bash
# Wait for the phone to enumerate in LK fastboot and capture its capabilities.
#
# LK fastboot on this hardware has been observed as 18d1:d00d (and 05c6:9006 on
# some builds). Everything here is read-only: getvar queries, no flash, no erase,
# no unlock.
#
# Usage: ./fastboot_probe.sh [seconds]
set -uo pipefail

secs="${1:-3600}"
WORK="${WORK:-/tmp/opencode/f20a}"
mkdir -p "$WORK"

echo "Waiting up to ${secs}s for a fastboot device..."
for _ in $(seq 1 "$secs"); do
  dev="$(fastboot devices 2>/dev/null | awk 'NF{print $1; exit}')"
  if [ -n "$dev" ]; then
    echo "fastboot device present: $dev"
    echo "--- getvar all ---"
    fastboot getvar all 2>&1 | tee "$WORK/getvar_all.txt"
    echo "--- oem device-info ---"
    fastboot oem device-info 2>&1 | tee "$WORK/oem_device_info.txt"
    echo "--- product / variant ---"
    { fastboot getvar product; fastboot getvar variant; fastboot getvar secure; } 2>&1 \
      | tee "$WORK/getvar_secure.txt"
    echo
    echo "Captured into $WORK. Nothing was written to the device."
    exit 0
  fi
  sleep 1
done
echo "no fastboot device appeared within ${secs}s"
exit 1
