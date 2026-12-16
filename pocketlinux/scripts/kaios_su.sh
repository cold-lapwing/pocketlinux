#!/system/bin/sh
# /system/bin/su - a client for the root bridge, not a setuid binary.
#
# The kernel ignores setuid on scripts, so this is not privilege escalation in
# the traditional sense: it simply talks to the loopback bridge that init starts
# as root at boot (/system/etc/termd.sh, via b2g.sh). If that bridge is not
# running, su does nothing.
#
#   su                 line-based root shell over the bridge
#   su -c COMMAND      run one command as root
#
# The bridge is a pipe, not a TTY, so the command's exit status is not
# propagated back (there is no side channel for it). Output and stdin-free
# one-shots work; interactive programs do not.

PORT="${TERMD_PORT:-7654}"
NC=/system/bin/toybox

if [ $# -eq 0 ]; then
  exec "$NC" 127.0.0.1 "$PORT"
fi

if [ "$1" != "-c" ] || [ $# -lt 2 ]; then
  echo "usage: su [-c COMMAND]" >&2
  exit 2
fi

shift
printf '%s\n' "$*" | "$NC" -w 300 127.0.0.1 "$PORT"
exit 0
