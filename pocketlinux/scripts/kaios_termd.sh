#!/system/bin/sh
# Root command bridge for the KaiOS Terminal app (pocketlinux/ui/kaios-terminal).
#
# Listens on loopback only and runs a shell per connection, so every connection
# is a shell owned by whoever started this script. Started by init (root) it is
# a root shell; started from `adb shell` it is an unprivileged one.
#
#   sh /system/etc/termd.sh &          # as root
#
# There is no binary to cross-compile: toybox netcat already does the work.

PORT=7654
NC=/system/bin/toybox
SH=/system/bin/sh

# One bridge per port; toybox has no pkill, so kill by scanning /proc.
for pid in /proc/[0-9]*; do
  cmd=$(tr '\0' ' ' < "$pid/cmdline" 2>/dev/null)
  case "$cmd" in
    *"nc -s 127.0.0.1 -p $PORT"*) kill "$(basename "$pid")" 2>/dev/null ;;
  esac
done

exec "$NC" nc -s 127.0.0.1 -p "$PORT" -L "$SH"
