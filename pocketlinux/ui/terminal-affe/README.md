# Affe Null's Terminal, patched for the JioPhone F20A

The preferred terminal on this project's phones. It is a `certified` app
(`app://terminal.affe.null`) that asks the browser parent - which runs as uid 0
- to start a shell server on loopback, then talks to it with `mozTCPSocket`:

```js
var ext = navigator.engmodeExtension || navigator.kaiosExtension;
ext.startUniversalCommand("COLUMNS=20 LINES=13 busybox telnetd -b 127.0.0.1 -l /system/bin/sh", true)
```

That is the same privileged primitive Wallace Toolbox uses for its "ADB root";
no PC and no root binary of our own is involved. On this phone it does nothing,
though: **`busybox` is not installed**, the command fails, and because `main` is
only called from `.onsuccess` the app stays on its splash screen forever.

## The patch

`launch-telnet.js` is replaced (that is the only file touched):

```js
setsid /system/bin/toybox nc -s 127.0.0.1 -p 23 -L /system/bin/sh </dev/null >/dev/null 2>&1 & sleep 1
```

* **toybox** instead of busybox - present in every KaiOS build.
* **`nc -L`** re-executes the command per connection with the socket as
  stdin/stdout, which is what `telnetd -l` did here.
* **`setsid`** detaches the listener from the shell that starts it. Measured on
  the device: a bare `nohup ... &` dies as soon as its session is torn down.
* **`sleep 1`** keeps the call from resolving before `nc` has bound. The app
  connects to `localhost:23` the moment the call resolves, and an immediate
  connect gets ECONNREFUSED, which the app turns into "connection error" and
  closes itself.
* **port 23** is kept so `app.js` needs no change at all. It also means the app
  attaches to a listener that already exists instead of failing.
* The client never negotiates telnet options - it only strips IAC bytes from
  what it reads (`String.fromCharCode(255)`) - so a plain shell is enough.

## Build and install

```sh
./patch.sh /path/to/terminal-omnisd.zip     # -> terminal-omnisd-patched.zip
adb push terminal-omnisd-patched.zip /sdcard/downloads/terminal-omnisd.zip
```

Then OmniSD -> Rescan -> `terminal-omnisd.zip` -> Install. Same origin, so it
replaces the installed copy and keeps its granted permissions.

Opening the app starts the shell; `id -u` must print `0`.

## Verifying from a PC

```sh
adb forward tcp:2323 tcp:23          # 23 is privileged on the host too
printf 'id -u\nexit\n' | nc -w 5 127.0.0.1 2323
```

Note that `adb forward tcp:23 tcp:23` fails with "cannot bind listener:
Permission denied" unless the host process is privileged - use a high local
port like the one above.

## Why not patch the installed copy in place

`/data/local/webapps/terminal.affe.null/application.zip` is root-owned and we
have root, but the app registry caches the package metadata; replacing the zip
underneath a running app registry is a good way to end up with an app that the
system cannot start. Reinstalling through OmniSD is the supported path and
costs one rescan.
