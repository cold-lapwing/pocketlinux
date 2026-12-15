#!/bin/sh
# Start the KaiOS terminal bridge from the host, detached from the adb session.
#
#   ./kaios_termd_start.sh              # start (unprivileged, uid 2000)
#   ./kaios_termd_start.sh --status
#   ./kaios_termd_start.sh --stop
#
# The bridge is  toybox nc -s 127.0.0.1 -p 7654 -L /system/bin/sh  - the same
# thing kaios_termd.sh runs on the device. It is bound to loopback, so it is
# reachable only from the phone itself; the Terminal app is one client.
#
# Starting it from here gives a `shell` (uid 2000) bridge. For a root bridge it
# has to be started by a root process - see ui/kaios-terminal/README.md.
set -eu

PORT=7654
DEV=/system/bin/toybox
SH=/system/bin/sh
HEX=$(printf '%04X' "$PORT")

exists() {
  # adbd on this build does not propagate the remote exit status (adb shell
  # 'exit 7' returns 0 on the host), so the check has to happen host-side.
  adb shell 'cat /proc/net/tcp' 2>/dev/null | grep -qi ":$HEX 00000000:0000 0A"
}

case "${1:-start}" in
  --status)
    if exists; then echo "bridge listening on 127.0.0.1:$PORT"; else echo "bridge not running"; fi
    ;;
  --stop)
    adb shell "for p in /proc/[0-9]*; do c=\$(tr '\\0' ' ' < \$p/cmdline 2>/dev/null); case \"\$c\" in *'nc -s 127.0.0.1 -p $PORT'*) kill \$(basename \$p) 2>/dev/null;; esac; done"
    sleep 1
    exists && echo "still listening - stop failed" || echo "stopped"
    ;;
  start)
    if exists; then
      echo "already listening on 127.0.0.1:$PORT"
      exit 0
    fi
    # setsid + </dev/null detaches it from the adb shell's process group, so it
    # survives closing the shell and restarting the adb server (parent becomes
    # init). Plain nohup is not enough: adbd kills the whole group on disconnect.
    adb shell "setsid nohup $DEV nc -s 127.0.0.1 -p $PORT -L $SH </dev/null >/dev/null 2>&1 &"
    sleep 2
    if exists; then
      echo "bridge started on 127.0.0.1:$PORT (uid $(adb shell 'id -u' | tr -d '\r'))"
    else
      echo "bridge failed to start" >&2
      exit 1
    fi
    ;;
  *)
    echo "usage: $0 [--status|--stop]" >&2
    exit 2
    ;;
esac
