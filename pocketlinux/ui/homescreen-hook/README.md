# Boot-time root, without writing to /system

Goal: after a reboot, a root shell exists **before** anything is opened on the
phone, and no PC is involved.

`/system` cannot be used: `/dev/block/dm-0` is a **dm-verity** mapping over
`mmcblk0p23`, and the target rejects writes at the block layer. `mount -o
remount,rw /system` succeeds and `cp` returns 0, but ext4 aborts its journal and
the files are never created:

```
Buffer I/O error on device dm-0, logical block 10262
JBD2: Aborting journal on device dm-0-8
EXT4-fs (dm-0): re-mounted. Opts: (null)
```

`ro.boot.veritymode=logging` does not change that - it only makes read
verification lenient. A verifier for this is `pocketlinux/scripts/kaios_root_install.sh`.

What is left is a place that runs code at boot **outside** `/system`. The
homescreen is the one app KaiOS starts on its own.

## How it works

`app://launchermod.gaiamobile.org` is registered with `role: "homescreen"`, so
the system launches it at boot. If it holds `engmode-extension`, it can call

```js
navigator.engmodeExtension.startUniversalCommand(cmd, true)
```

which the browser parent - **uid 0** - runs as `sh -c cmd`. `js/root-bridge.js`
uses that once, at startup:

```sh
setsid /system/bin/toybox nc -s 127.0.0.1 -p 7654 -L /system/bin/sh </dev/null >/dev/null 2>&1 &
```

* `setsid` - a bare `nohup ... &` was measured to die when its session is torn
  down; the listener has to leave the shell that starts it.
* bound to `127.0.0.1`, so nothing off-device can reach it.
* re-running it is harmless: if the port is already bound, `nc` exits at once.

Nothing is written to any partition. The permission is what makes this work, and
it is granted at install time to a manifest of type `certified` and `role:
homescreen`.

## Build and install

```sh
./patch.sh launcher-plus.zip                # -> launcher-plus-hook.zip
adb push launcher-plus-hook.zip /sdcard/downloads/launcher-plus.zip
```

OmniSD -> Rescan -> `launcher-plus.zip` -> Install, then reboot.

The package changes exactly three things: the new `js/root-bridge.js`, one
`<script defer>` line in `index.html`, and the `engmode-extension` permission in
`manifest.webapp`. `metadata.json` is copied from the input so it replaces the
installed homescreen instead of adding a second one.

## Verify after a reboot, before opening any app

```sh
adb forward tcp:7654 tcp:7654
printf 'id -u\nexit\n' | nc -w 5 127.0.0.1 7654     # 0
```

`adb shell su -c id` is not available: `/system/bin/su` would also need a
`/system` write. The forward above is the supported route.

## Removing it

Uninstall Launcher+ and reinstall the stock homescreen package, or install a
build of this package made from the unpatched `launcher-plus.zip` - the hook is
entirely inside the app, so nothing else has to be undone.
