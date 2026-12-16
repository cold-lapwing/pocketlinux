'use strict';

/*
 * KaiOS Terminal - front end for a root command bridge.
 *
 * A content process cannot spawn processes, so execution is delegated to a
 * bridge that listens on loopback and runs a shell per connection:
 *
 *     toybox nc -s 127.0.0.1 -p 7654 -L /system/bin/sh
 *
 * Two ways to get that bridge running, tried in this order:
 *
 *  1. navigator.engmodeExtension.startUniversalCommand(). A certified app with
 *     the engmode-extension permission can ask the browser parent (which runs
 *     as uid 0) to run a command. This is the same primitive Wallace Toolbox
 *     and Affe Null's Terminal use; here it needs nothing but toybox, so it
 *     works without busybox or a PC.
 *  2. An already running bridge (started at boot from /system, or by hand).
 *
 * Whoever started the bridge owns the shell: started as root, every connection
 * is a root shell. The status line reports the uid that answered.
 */

(function () {
  var HOST = '127.0.0.1';
  var PORT = 7654;
  var MAX_LINES = 400;
  var HELP = [
    'kaios terminal 1.3.0',
    'the app starts its own root shell on 127.0.0.1:' + PORT + ';',
    'no pc, no busybox, nothing written to /system.',
    'enter or soft-left runs the line, up/down walks history,',
    'shift-up / shift-down resizes the text,',
    'soft-right opens the menu (start root shell, text size,',
    'clear, reconnect, exit).'
  ];

  var RETRY_MS = 4000;

  /* ---- privileged start -------------------------------------------------
   * engmodeExtension is exposed by the browser parent, which runs as uid 0,
   * and startUniversalCommand() runs a shell command there. It is the same
   * call Wallace Toolbox and Affe Null's Terminal use; the difference is that
   * this one only needs toybox (present in every KaiOS build), so it works
   * without busybox and without a PC.
   *
   * Only apps holding the engmode-extension permission see the object at all,
   * so a build without it lands in the fallback path and can still attach to
   * a bridge that was started some other way. */

  /* Two forms, tried in order. `setsid` detaches the bridge from the shell
     that starts it, which is what keeps it alive after that shell exits (a
     bare `nohup ... &` was measured to die when its session is torn down). The
     second form covers a spawner that is already a session leader, where
     setsid() fails with EPERM but nothing kills the process group either. */
  var NC = '/system/bin/toybox nc -s ' + HOST + ' -p ' + PORT + ' -L /system/bin/sh';
  var BRIDGE_CMDS = [
    'setsid ' + NC + ' </dev/null >/dev/null 2>&1 &',
    'nohup ' + NC + ' </dev/null >/dev/null 2>&1 &'
  ];
  var BRIDGE_HINT = NC + ' &';

  /* How many times we have asked the system to start the bridge; also picks
     which of BRIDGE_CMDS to send next. */
  var startTries = 0;

  function engmode() {
    try {
      return navigator.engmodeExtension || navigator.kaiosExtension || null;
    } catch (e) {
      return null;
    }
  }

  function startBridge() {
    var ext = engmode();
    if (!ext) {
      sys('this build does not expose the privileged extension,');
      sys('so the shell has to be listening already:');
      sys('  ' + BRIDGE_HINT);
      return false;
    }
    var cmd = BRIDGE_CMDS[Math.min(startTries, BRIDGE_CMDS.length - 1)];
    try {
      var req = ext.startUniversalCommand(cmd, true);
      /* Fire and forget: the callback reports the exit status of the command
         that started the bridge, never the bridge itself. */
      if (req) {
        req.onsuccess = function () { /* it returned */ };
        req.onerror = function () { sys('the system refused to run it'); };
      }
      sys('starting a root shell on ' + HOST + ':' + PORT + ' ...');
      return true;
    } catch (e) {
      sys('could not ask for a root shell: ' + e);
      return false;
    }
  }

  /* Terminal text sizes, smallest first. Stored as rem because the stock CSS
     pins the root font to 10px, so 1.05rem ~= 10.5px on the 320x240 panel. */
  var SIZES = [0.85, 0.95, 1.05, 1.15, 1.3, 1.45];
  var DEFAULT_SIZE = 2;
  var FONT_KEY = 'term.font';

  var out = document.getElementById('out');
  var bufEl = document.getElementById('buf');
  var cmdEl = document.getElementById('cmd');
  var statusEl = document.getElementById('sk-status');
  var skLeft = document.getElementById('sk-left');
  var skRight = document.getElementById('sk-right');
  var menuEl = document.getElementById('menu');
  var menuTitle = document.getElementById('menu-title');
  var menuItems = document.getElementById('menu-items');

  var sock = null;
  var connected = false;
  var line = '';
  var stream = '';
  var tail = null;
  var history = [];
  var hpos = 0;
  var queue = [];
  var probe = false;
  var probeLines = [];
  var hinted = false;
  var retryTimer = null;
  var flashTimer = null;
  var baseStatus = ['offline', 'warn'];
  var up = false;   /* we have a session (or are looking for one) */

  function setStatus(text, cls) {
    baseStatus = [text, cls || ''];
    if (flashTimer) { return; }
    statusEl.textContent = text;
    statusEl.className = 'sk ' + (cls || '');
  }

  /* Briefly show something in the middle softkey slot, then go back to the
     connection state so the size change is visible without a dialog. */
  function flash(text) {
    if (flashTimer) { clearTimeout(flashTimer); }
    statusEl.textContent = text;
    statusEl.className = 'sk ok';
    flashTimer = setTimeout(function () {
      flashTimer = null;
      statusEl.textContent = baseStatus[0];
      statusEl.className = 'sk ' + baseStatus[1];
    }, 1200);
  }

  /* ---- font size -------------------------------------------------------- */

  var sizeIdx = DEFAULT_SIZE;

  function applySize() {
    document.documentElement.style.setProperty('--term-font', SIZES[sizeIdx] + 'rem');
    out.scrollTop = out.scrollHeight;
  }

  function loadSize() {
    var stored = null;
    try { stored = localStorage.getItem(FONT_KEY); } catch (e) { /* ignore */ }
    var n = parseInt(stored, 10);
    if (!isNaN(n) && n >= 0 && n < SIZES.length) { sizeIdx = n; }
    applySize();
  }

  function stepSize(delta) {
    var next = Math.max(0, Math.min(SIZES.length - 1, sizeIdx + delta));
    if (next === sizeIdx) { return; }
    sizeIdx = next;
    applySize();
    try { localStorage.setItem(FONT_KEY, String(sizeIdx)); } catch (e) { /* ignore */ }
    if (menuOpen) { menuTitle.textContent = menuTitleText(); }
    flash('text ' + (sizeIdx + 1) + '/' + SIZES.length);
  }

  /* ---- menu ------------------------------------------------------------
   * The F20A keyboard has no Ctrl key, so the only inputs guaranteed on every
   * variant are the two soft keys, the arrow cluster and Enter. Everything
   * that is not "run this line" therefore lives in this menu. */

  var MENU = [
    { label: 'start root shell', run: function () {
        startTries = 0;
        if (!startBridge()) { reconnect(); return; }
        /* nc needs a moment to bind before a connect can succeed. */
        setTimeout(reconnect, 1500);
      } },
    { label: 'text bigger', keep: true, run: function () { stepSize(1); } },
    { label: 'text smaller', keep: true, run: function () { stepSize(-1); } },
    { label: 'clear screen', run: function () { clearScreen(); } },
    { label: 'reconnect bridge', run: function () { reconnect(); } },
    { label: 'help', run: function () { clearScreen(); showHelp(); } },
    { label: 'exit', run: function () { closeApp(); } }
  ];
  var menuOpen = false;
  var menuIdx = 0;

  function menuTitleText() {
    return 'menu  -  text ' + (sizeIdx + 1) + '/' + SIZES.length;
  }

  function buildMenu() {
    menuItems.innerHTML = '';
    MENU.forEach(function (item) {
      var el = document.createElement('div');
      el.className = 'item';
      el.textContent = item.label;
      menuItems.appendChild(el);
      item.el = el;
    });
  }

  function paintMenu() {
    MENU.forEach(function (item, i) {
      item.el.className = 'item' + (i === menuIdx ? ' sel' : '');
    });
  }

  function openMenu() {
    menuOpen = true;
    menuIdx = 0;
    menuTitle.textContent = menuTitleText();
    menuEl.classList.remove('hidden');
    paintMenu();
    skLeft.textContent = 'select';
    skRight.textContent = 'close';
  }

  function closeMenu() {
    menuOpen = false;
    menuEl.classList.add('hidden');
    skLeft.textContent = 'run';
    skRight.textContent = 'menu';
    focusCmd();
  }

  function menuActivate() {
    var item = MENU[menuIdx];
    if (!item) { return; }
    item.run();
    if (item.keep) {
      paintMenu();
    } else if (menuOpen) {
      closeMenu();
    }
  }

  function menuKey(ev) {
    var key = ev.key;
    ev.preventDefault();
    if (key === 'ArrowUp') {
      menuIdx = (menuIdx + MENU.length - 1) % MENU.length;
      paintMenu();
    } else if (key === 'ArrowDown') {
      menuIdx = (menuIdx + 1) % MENU.length;
      paintMenu();
    } else if (key === 'Enter' || key === 'SoftLeft') {
      menuActivate();
    } else if (key === 'SoftRight' || key === 'Backspace' || key === 'Escape') {
      closeMenu();
    }
  }

  function makeLine(text, cls) {
    var el = document.createElement('div');
    el.className = 'line' + (cls ? ' ' + cls : '');
    el.textContent = text;
    out.appendChild(el);
    while (out.childNodes.length > MAX_LINES) {
      out.removeChild(out.firstChild);
    }
    out.scrollTop = out.scrollHeight;
    return el;
  }

  function sys(text) {
    makeLine(text, 'sys');
  }

  function render() {
    bufEl.textContent = line;
  }

  function showHelp() {
    HELP.forEach(function (l) { sys(l); });
  }

  /* ---- output stream ---------------------------------------------------- */

  function feed(data) {
    stream += data;
    var idx;
    while ((idx = stream.indexOf('\n')) >= 0) {
      var text = stream.slice(0, idx);
      stream = stream.slice(idx + 1);
      if (text.charAt(text.length - 1) === '\r') {
        text = text.slice(0, -1);
      }
      if (probe) {
        probeLines.push(text);
        continue;
      }
      if (tail) {
        tail.textContent = text;
        tail = null;
      } else {
        makeLine(text);
      }
    }
    if (probe) {
      return;
    }
    if (stream) {
      if (!tail) {
        tail = makeLine('');
      }
      tail.textContent = stream;
      out.scrollTop = out.scrollHeight;
    }
  }

  function finishProbe() {
    probe = false;
    var uid = '';
    probeLines.some(function (l) {
      if (l.trim()) { uid = l.trim(); return true; }
      return false;
    });
    probeLines = [];
    if (uid === '0') {
      setStatus('root shell', 'ok');
    } else if (uid) {
      setStatus('shell uid=' + uid, 'warn');
      sys('bridge is running unprivileged (uid ' + uid + ')');
    } else {
      setStatus('connected', 'ok');
    }
  }

  /* ---- transport -------------------------------------------------------- */

  function connect() {
    if (sock) { return; }
    if (!navigator.mozTCPSocket) {
      setStatus('no tcp api', 'bad');
      sys('mozTCPSocket is unavailable in this build');
      return;
    }
    up = true;
    setStatus('connecting', 'warn');
    try {
      sock = navigator.mozTCPSocket.open(HOST, PORT, { binaryType: 'string' });
    } catch (e) {
      sock = null;
      setStatus('offline', 'bad');
      offlineHint();
      scheduleRetry();
      return;
    }

    sock.onopen = function () {
      connected = true;
      hinted = false;
      if (retryTimer) { clearTimeout(retryTimer); retryTimer = null; }
      /* probe first so a queued command's output is never eaten by it */
      probe = true;
      probeLines = [];
      sock.send('id -u 2>/dev/null\n');
      var pending = queue;
      queue = [];
      pending.forEach(function (t) { sock.send(t); });
    };

    sock.ondata = function (ev) {
      feed(ev.data);
      if (probe && probeLines.length && stream.indexOf('\n') < 0) {
        /* id may come without a trailing newline flush; probe ends on first line */
        finishProbe();
      }
    };

    sock.onerror = function () {
      connected = false;
      sock = null;
      setStatus('offline', 'bad');
      offlineHint();
      scheduleRetry();
    };

    sock.onclose = function () {
      connected = false;
      sock = null;
      setStatus('offline', 'bad');
      offlineHint();
      scheduleRetry();
    };
  }

  /* The bridge may be started long after the app (or restarted underneath it),
     so keep looking while the app is open instead of needing a manual retry.
     When nothing answers, ask the parent process for a root shell first - that
     is what makes the app usable with no PC in the loop. */
  function scheduleRetry() {
    if (retryTimer || !up) { return; }
    var asked = false;
    if (startTries < 2) {
      asked = startBridge();
      startTries++;
    }
    retryTimer = setTimeout(function () {
      retryTimer = null;
      connect();
    }, asked ? 1500 : RETRY_MS);
  }

  function offlineHint() {
    if (hinted) { return; }
    hinted = true;
    sys('nothing on ' + HOST + ':' + PORT + ' yet');
  }

  function reconnect() {
    try { if (sock) { sock.close(); } } catch (e) { /* ignore */ }
    sock = null;
    connected = false;
    hinted = false;
    startTries = 0;
    if (retryTimer) { clearTimeout(retryTimer); retryTimer = null; }
    connect();
  }

  function send(text) {
    if (connected && sock) {
      sock.send(text);
    } else {
      queue.push(text);
      connect();
    }
  }

  /* ---- command line ----------------------------------------------------- */

  function run() {
    var text = line;
    line = '';
    render();
    if (!text.trim()) { return; }
    history.push(text);
    hpos = history.length;
    makeLine('$ ' + text, 'cmd');
    send(text + '\n');
  }

  function walkHistory(delta) {
    if (!history.length) { return; }
    hpos = Math.max(0, Math.min(history.length, hpos + delta));
    line = hpos === history.length ? '' : history[hpos];
    render();
  }

  function scrollOutput(dir) {
    out.scrollTop += dir * (out.clientHeight - 20);
  }

  function clearScreen() {
    out.innerHTML = '';
    tail = null;
    stream = '';
  }

  /* ---- full screen ------------------------------------------------------
   * The System app hides its status bar while the app document is full
   * screen, which is the only way to get the whole 320x240. The request may
   * need a user gesture on some builds, so it is retried on the first key. */

  function onFullScreenChange() {
    var fs = !!(document.mozFullScreen || document.fullscreenElement);
    document.documentElement.classList.toggle('fs', fs);
    if (fs) { out.scrollTop = out.scrollHeight; }
  }

  function goFullScreen() {
    if (document.mozFullScreen || document.fullscreenElement) { return; }
    var el = document.documentElement;
    try {
      if (el.mozRequestFullScreen) { el.mozRequestFullScreen(); }
      else if (el.requestFullscreen) { el.requestFullscreen(); }
    } catch (e) { /* ignore */ }
  }

  /* ---- keys ------------------------------------------------------------- */

  function onKey(ev) {
    var key = ev.key;

    /* First keypress is a guaranteed user gesture, which some builds require
       before the full-screen request is honoured. Cheap: it returns early once
       the document is already full screen. */
    goFullScreen();

    /* Shift+Up / Shift+Down resize the text - Shift exists on the F20A
       keyboard, Ctrl does not. Ctrl is kept as an alias for builds that have
       it, and the menu below is the guaranteed path. */
    if ((ev.shiftKey || ev.ctrlKey) && key === 'ArrowUp') {
      ev.preventDefault();
      stepSize(1);
      return;
    }
    if ((ev.shiftKey || ev.ctrlKey) && key === 'ArrowDown') {
      ev.preventDefault();
      stepSize(-1);
      return;
    }

    if (menuOpen) {
      menuKey(ev);
      return;
    }

    switch (key) {
      case 'Enter':
        ev.preventDefault();
        run();
        return;
      case 'SoftLeft':
        ev.preventDefault();
        run();
        return;
      case 'SoftRight':
        ev.preventDefault();
        openMenu();
        return;
      case 'Backspace':
        ev.preventDefault();
        if (line) { line = line.slice(0, -1); render(); }
        return;
      case 'ArrowUp':
        ev.preventDefault();
        walkHistory(-1);
        return;
      case 'ArrowDown':
        ev.preventDefault();
        walkHistory(1);
        return;
      case 'ArrowLeft':
        ev.preventDefault();
        scrollOutput(-1);
        return;
      case 'ArrowRight':
        ev.preventDefault();
        scrollOutput(1);
        return;
      default:
        break;
    }

    if (ev.ctrlKey) {
      var c = (key || '').toLowerCase();
      if (c === 'l') { ev.preventDefault(); clearScreen(); return; }
      if (c === 'c') { ev.preventDefault(); line = ''; render(); return; }
      if (c === 'r') { ev.preventDefault(); reconnect(); return; }
    }

    /* Printable characters normally arrive through the input event below, and
       handling them here as well typed every character twice ("l" -> "ll"),
       because preventDefault() does not stop the character reaching the focused
       field on this build. So this branch runs only while the field is NOT
       focused - the two paths cannot both fire - which keeps the keyboard alive
       if focus is ever lost to the IME or an early load. */
    if (document.activeElement !== cmdEl &&
        !ev.ctrlKey && !ev.altKey && !ev.metaKey &&
        typeof key === 'string' && key.length === 1) {
      ev.preventDefault();
      line += key;
      render();
    }
  }

  /* Text arrives through the input event, which works for hardware keyboards
     that report keyCode 229 as well. The field is cleared every time so the
     caret and the IME never get in the way of our own buffer. */
  function onInput() {
    var text = cmdEl.value;
    if (!text) { return; }
    line += text;
    cmdEl.value = '';
    render();
  }

  function focusCmd() {
    try { cmdEl.focus(); } catch (e) { /* ignore */ }
  }

  /* Closing a KaiOS app window: window.close() is the documented way and works
     for app frames. If a build ignores it the app simply stays open, which is
     harmless. */
  function closeApp() {
    closeMenu();
    try { window.close(); } catch (e) { /* ignore */ }
    try { parent.close(); } catch (e) { /* ignore */ }
  }

  /* ---- start ------------------------------------------------------------ */

  /* One capture listener on the document covers the hidden input too; adding a
     second one on the input would double-handle every keystroke. */
  document.addEventListener('keydown', onKey, true);
  cmdEl.addEventListener('input', onInput);
  document.addEventListener('click', focusCmd);
  document.addEventListener('mozfullscreenchange', onFullScreenChange);
  document.addEventListener('fullscreenchange', onFullScreenChange);
  window.addEventListener('resize', function () {
    out.scrollTop = out.scrollHeight;
  });

  setStatus('offline', 'warn');
  buildMenu();
  loadSize();
  showHelp();
  focusCmd();
  goFullScreen();
  connect();

  /* The hidden field needs focus for text entry, and the app window may not be
     focusable the instant the script runs. Keep nudging it for the first few
     seconds, then leave it alone. */
  var focusTries = 0;
  (function ensureFocus() {
    if (document.activeElement !== cmdEl) { focusCmd(); }
    if (++focusTries < 16) { setTimeout(ensureFocus, 300); }
  })();
})();
