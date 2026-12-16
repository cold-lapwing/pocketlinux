#!/usr/bin/env bash
# Turn the one devtools session a boot allows into a root bridge.
#
# The device accepts exactly one devtools client per b2g run, so there is no
# "connect again and retry" - the single session has to spawn the bridge, and
# the bridge then carries everything else (including a persistent install).
#
# Run this once after the phone has booted:
#   pocketlinux/scripts/kaios_root_bootstrap.sh
#
# Afterwards, no PC is needed for the rest of that boot: talk to
# 127.0.0.1:7654 on the phone, or adb forward it to this machine.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PORT="${TERMD_PORT:-7654}"

say() { echo "== $*"; }
die() { echo "error: $*" >&2; exit 1; }

wait_for_boot() {
  adb wait-for-device
  # adbd on this build does not propagate the remote exit status (adb shell
  # 'exit 7' returns 0 here), so compare the value, not $?.
  # The uptime guard matters: right after `adb reboot` the old device can still
  # answer for a moment, and its devtools session is already dead.
  for _ in $(seq 1 180); do
    local done_ up_
    done_=$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')
    up_=$(adb shell cat /proc/uptime 2>/dev/null | cut -d' ' -f1 | cut -d. -f1)
    if [ "$done_" = "1" ] && [ -n "$up_" ] && [ "${FRESH_MAX:-300}" -lt 0 -o "$up_" -lt "${FRESH_MAX:-300}" ]; then
      echo "   boot_completed=1, uptime=${up_}s"
      return 0
    fi
    sleep 2
  done
  die "sys.boot_completed never became 1 on a fresh boot"
}

main() {
  say "waiting for the phone to finish booting"
  wait_for_boot

  say "staging the bridge script in /data/local/tmp"
  adb push "$HERE/kaios_termd.sh" /data/local/tmp/termd.sh >/dev/null
  adb shell 'chmod 755 /data/local/tmp/termd.sh'
  adb shell 'ls -l /data/local/tmp/termd.sh'

  say "opening the single devtools session"
  python3 "$HERE/kaios_devtools_install.py" eval "$HERE/devtools_bootstrap_root.js"

  say "checking the bridge from the host"
  adb forward --remove "tcp:$PORT" >/dev/null 2>&1 || true
  adb forward "tcp:$PORT" "tcp:$PORT" >/dev/null
  # termd.sh takes a few seconds to come up (it scans /proc and sleeps), and the
  # devtools eval returns as soon as it has spawned the shell, so poll instead
  # of asking once.
  local uid="" tries
  for tries in $(seq 1 20); do
    uid=$(printf 'id\nexit\n' | nc -w 5 127.0.0.1 "$PORT" 2>/dev/null | tr -d '\r' | head -1 || true)
    case "$uid" in uid=0*) break ;; esac
    sleep 2
  done
  echo "   bridge says: ${uid:-<no answer>} (after ${tries} tries)"
  case "$uid" in
    uid=0*) echo "   ROOT bridge is up on 127.0.0.1:$PORT" ;;
    *) die "bridge is not root (got '${uid:-nothing}') - see /data/local/tmp/bootstrap.log" ;;
  esac

  say "on-device report"
  adb shell 'cat /data/local/tmp/bootstrap.log' | tail -40
}

main "$@"
