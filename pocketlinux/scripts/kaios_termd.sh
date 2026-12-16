#!/system/bin/sh
# Root command bridge for the KaiOS Terminal app.
#
# Listens on loopback and runs one shell per connection, so every connection is
# a shell owned by whoever started this script. Started by init (via the
# post_boot hook) it is a root shell; the app itself can also start one through
# the privileged extension, in which case this script is not involved at all.
#
#   sh /system/etc/termd.sh           # as root
#   PORT=7655 sh /system/etc/termd.sh # different port
#
# toybox netcat with -L already re-executes the command per connection in a
# loop; the outer loop here only covers the case where nc itself exits.
#
# Logs go to /data/kaioslog because init wipes /data/local/tmp at every boot.

PORT="${PORT:-7654}"
NC=/system/bin/toybox
SH=/system/bin/sh
LOG="${LOG:-/data/kaioslog/termd.log}"

# init runs its scripts with a restrictive umask; keep the log readable.
umask 022

mkdir -p /data/kaioslog 2>/dev/null
[ -w "$(dirname "$LOG")" ] || LOG=/dev/null

# One bridge per port, and no stale copy of this script. toybox has no pkill, so
# scan /proc. Three things can match: this script's own shell (excluded by pid),
# the `nc -L` listener behind it, and a bridge the app started directly with the
# same command line - that last one is replaced by this wrapper, which restarts
# nc if it ever dies.
for pid in /proc/[0-9]*; do
  [ -r "$pid/cmdline" ] || continue
  cmd=$(tr '\0' ' ' < "$pid/cmdline" 2>/dev/null)
  case "$cmd" in
    *"nc -s 127.0.0.1 -p $PORT"*|*"termd.sh"*)
      [ "${pid#/proc/}" = "$$" ] || kill "${pid#/proc/}" 2>/dev/null
      ;;
  esac
done
sleep 1

echo "--- termd start $(date) uid=$(id -u) port=$PORT ---" >>"$LOG"

while :; do
  "$NC" nc -s 127.0.0.1 -p "$PORT" -L "$SH" 2>>"$LOG"
  echo "--- nc exited ($?), restarting ---" >>"$LOG"
  sleep 2
done
