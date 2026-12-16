/*
 * One-shot devtools payload: start a ROOT shell bridge on loopback.
 *
 * The devtools socket accepts exactly one client per b2g run on this device
 * (see the module docstring in kaios_devtools_install.py), so this file has to
 * do everything in a single evaluateJS call. It starts the bridge detached
 * (setsid, parent becomes init) so it survives the devtools connection being
 * closed, and writes a read-only report of the boot environment.
 *
 * Run it with:
 *   python3 kaios_devtools_install.py eval devtools_bootstrap_root.js
 *
 * Prerequisite: /data/local/tmp/termd.sh (kaios_termd.sh) must exist, which
 * kaios_root_bootstrap.sh takes care of. Nothing here writes to /system.
 */
(function () {
  // If this is not available the eval is not running with chrome privileges
  // (devtools.debugger.forbid-certified-apps=true), and nsIProcess would fail.
  if (typeof Components === "undefined") {
    return "ERROR: no chrome privileges in this eval context";
  }

  var Cc = Components.classes;
  var Ci = Components.interfaces;
  var proc = Cc["@mozilla.org/process/util;1"].createInstance(Ci.nsIProcess);
  var sh = Cc["@mozilla.org/file/local;1"].createInstance(Ci.nsIFile);
  sh.initWithPath("/system/bin/sh");
  proc.init(sh);

  var script = [
    'LOG=/data/local/tmp/bootstrap.log',
    'exec >"$LOG" 2>&1',
    'echo "=== bootstrap $(date) uid=$(id -u) ==="',
    'id',
    'getenforce',
    'echo "--- starting the root bridge ---"',
    'setsid /system/bin/sh /data/local/tmp/termd.sh </dev/null >/dev/null 2>&1 &',
    'sleep 2',
    'echo "--- loopback listener (7654 = 1DE6) ---"',
    'grep -i ":1DE6" /proc/net/tcp',
    'echo "--- bridge process (uid 0 expected) ---"',
    'ps | grep toybox',
    'echo "--- device-mapper ---"',
    'cat /sys/block/dm-0/dm/name /sys/block/dm-0/dm/uuid 2>&1',
    'echo "--- mounts ---"',
    'mount | grep -E " /system | /data | /persist "',
    'echo "--- init boot hooks ---"',
    'grep -n "post_boot\\|install-recovery\\|userinit\\|on property:sys.boot_completed" /init.rc /init.qcom.rc 2>&1',
    'echo "--- hook candidates ---"',
    'ls -l /system/etc/init.qcom.post_boot.sh /system/etc/install-recovery.sh /system/b2g/b2g 2>&1',
    'echo "--- b2g service stanza ---"',
    'grep -n -A6 "service b2g" /init.rc /init.qcom.rc 2>&1',
    'echo "=== done ==="',
    'id > /data/local/tmp/root_id.txt'
  ];

  /* run(blocking, args, argCount): the count is mandatory. blocking=false so
     the parent thread is not held while the shell runs. */
  proc.run(false, ["-c", script.join("\n")], 2);
  return "spawned sh pid=" + proc.pid +
         " - the bridge should be on 127.0.0.1:7654 as uid 0";
})()
