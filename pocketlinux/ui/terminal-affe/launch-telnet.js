/* Terminal application for KaiOS
 * file: launch-telnet.js
 * Copyright (C) 2020 Affe Null
 * See LICENSE.txt for more details.
 */

/* Start the shell server.
 *
 * Upstream this runs "busybox telnetd", but busybox is not installed on this
 * phone, so the command failed and `main` was never called - the app sat on
 * its splash screen forever. toybox is present in every KaiOS build and its
 * netcat has the same per-connection exec mode (-L), so nothing extra is
 * needed. The client only strips telnet control characters from what it reads
 * and never negotiates, so a plain shell over the socket behaves the same.
 *
 * The trailing sleep keeps this call from resolving before nc has bound the
 * port: the app connects to localhost:23 as soon as it does, and an immediate
 * connect would be refused.
 */

!function(){
	var ext = navigator.engmodeExtension || navigator.kaiosExtension;
	if(!ext){
		alert("This build does not grant the privileged extension.");
		return;
	}
	ext.startUniversalCommand(
		"setsid /system/bin/toybox nc -s 127.0.0.1 -p 23 -L /system/bin/sh" +
		" </dev/null >/dev/null 2>&1 & sleep 1", true
	).onsuccess = main;
	/* Starts main part of the app only when the shell server has started
	 */
}();
