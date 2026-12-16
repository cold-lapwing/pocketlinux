/* pocketlinux: start the root command bridge when the homescreen starts.
 *
 * The homescreen is launched by the system at boot, before anyone touches the
 * phone, which makes it the one place in a KaiOS app lifecycle that runs on its
 * own. Which app that is comes from the `homescreen.manifestURL` setting - in
 * this project it is the stock app://launcher.gaiamobile.org, patched in place
 * under /data/local/webapps so that nothing has to be installed.
 *
 * How a certified app gets root without a PC: a manifest of type "certified"
 * that holds the engmode-extension permission is shown
 * navigator.engmodeExtension, whose startUniversalCommand() runs a command in
 * the browser parent - uid 0. That is the primitive Wallace Toolbox and Affe
 * Null's Terminal use; theirs needs busybox ("busybox telnetd"), which is not
 * installed on this phone, so theirs silently does nothing. This one uses
 * toybox, which is in every KaiOS build, and writes nothing to /system.
 *
 * The listener is bound to loopback, so it is not reachable from the network.
 */
(function () {
  'use strict';

  var HOST = '127.0.0.1';
  var PORT = 7654;
  var NC = '/system/bin/toybox nc -s ' + HOST + ' -p ' + PORT +
           ' -L /system/bin/sh';

  /* setsid detaches the listener from the shell that starts it, which is what
     keeps it alive once that shell exits; a bare `nohup ... &` was measured to
     die when its session is torn down. The nohup form is the fallback for a
     spawner that is already a session leader (setsid then fails with EPERM). */
  var CMDS = [
    'setsid ' + NC + ' </dev/null >/dev/null 2>&1 &',
    'nohup ' + NC + ' </dev/null >/dev/null 2>&1 &'
  ];

  function ask(i) {
    var ext;
    try {
      ext = navigator.engmodeExtension || navigator.kaiosExtension;
    } catch (e) {
      return false;
    }
    if (!ext || typeof ext.startUniversalCommand !== 'function') {
      return false;
    }
    try {
      var req = ext.startUniversalCommand(CMDS[i] || CMDS[0], true);
      /* The callback reports the exit status of the shell that spawned the
         bridge, not the bridge itself, so there is nothing to wait for. */
      if (req) {
        req.onerror = function () { if (i === 0) { ask(1); } };
      }
      return true;
    } catch (e) {
      return false;
    }
  }

  /* Nothing to tear down: if a bridge is already listening the bind fails and
     that nc exits immediately, which is why this is safe to run on every
     homescreen start (including after the system restarts it). If the
     permission is missing nothing happens here - the terminal app can still ask
     for the bridge itself. */
  ask(0);
})();
