# Boot-time root, without writing to /system

After a reboot a root shell exists **before** anything is opened on the phone,
and no PC is involved beyond `adb forward`. Verified across three cold boots on
the JioPhone 2 F20A (KaiOS 2.5): listener up ~65 s after `adb reboot`, `uid=0`,
`nc` running as a direct child of init (`PPid: 1`).

## Why /system is not an option

`/dev/block/dm-0` is a **dm-verity** mapping over `mmcblk0p23`. `mount -o
remount,rw /system` succeeds, `cp` returns 0, and the files are never created:

```
Buffer I/O error on device dm-0, logical block 10262
JBD2: Aborting journal on device dm-0-8
EXT4-fs (dm-0): re-mounted. Opts: (null)
```

`ro.boot.veritymode=logging` does not help - it only makes read verification
lenient. `pocketlinux/scripts/kaios_root_install.sh check` re-proves this on
demand; it no longer has an `--apply`.

There is also no init-level hook to use instead: no `service`/`on` block in
`init.rc`, `init.qcom.rc`, `init.target.rc` or `init.b2g.rc` reads anything from
`/data` or `/persist`, `init.qcom.post_boot.sh` sources nothing writable, and
`/persist/__post_reset_cmd__` has no consumer in `/system` (its handler is on the
signed vendor side).

So the only remaining self-starting code path is the app the system launches at
boot: the homescreen.

## Which app is the homescreen

Not the `role: "homescreen"` field - that is inert. `apps/system/js/
homescreen_launcher.js` does exactly one thing:

```js
SettingsListener.observe('homescreen.manifestURL', '', ...)
```

On this device that setting still holds only its `defaultValue`,
`app://launcher.gaiamobile.org/manifest.webapp`, so the **stock Launcher** is
what boots. A second app registered with `role: "homescreen"`
(`launchermod.gaiamobile.org`, "Launcher+") only ever runs when opened by hand.

## Why OmniSD cannot install this

`mozApps.mgmt.import()` is an importer, never an updater. In `omni.ja` →
`modules/ImportExport.jsm`:

```js
if (meta.version !== 1) { throw "IncorrectVersion"; }
let app = DOMApplicationRegistry.getAppByManifestURL(meta.manifestURL);
if (app) { throw "AppAlreadyInstalled"; }
meta.id = this.getUUID();          // every import gets a fresh UUID origin
```

So a hook package for an already-installed app is refused no matter what
`metadata.json` says, and bumping its `version` field breaks it differently. The
hook therefore cannot be *installed*; it has to be written into the app that is
already there.

## How it works

Three authorities decide what runs, and with root all three are writable - none
of them is `/system`:

| authority | path |
|---|---|
| which copy of an app runs | `basePath` in `/data/local/webapps/webapps.json` |
| permissions | `moz_perms` in `/data/local/permissions.sqlite` |
| the app content itself | `/data/local/webapps/<id>/application.zip` |

`basePath` is not a trick: `Webapps.jsm`'s `_applyDownload` sets exactly that
field to `/data/local/webapps` when Gaia applies an app update. This does the
same by hand.

An app whose manifest is `type: "certified"` **and** that holds
`engmode-extension` is given `navigator.engmodeExtension`, whose
`startUniversalCommand(cmd, true)` runs `sh -c cmd` in the browser parent -
**uid 0**. `js/root-bridge.js` uses it once, at startup:

```sh
setsid /system/bin/toybox nc -s 127.0.0.1 -p 7654 -L /system/bin/sh </dev/null >/dev/null 2>&1 &
```

* `setsid` is required - a bare `nohup ... &` dies with its session.
* bound to `127.0.0.1`, so nothing off-device can reach it.
* re-running it is harmless: if the port is already bound, `nc` exits at once.
* toybox supplies `nc -L`; busybox is not installed on this build, which is why
  Wallace Toolbox's `busybox telnetd` approach is unusable here.

## Usage

```sh
./install.sh check       # read-only report, the default
./install.sh apply       # patch the homescreen + grant the permission
./install.sh rollback    # undo both
```

`apply` needs the root bridge already running (open Terminal once, or have it
from the previous boot). It patches the stock launcher's zip, points its
`basePath` at `/data/local/webapps`, grants `engmode-extension` to
`app://launcher.gaiamobile.org^appId=1015`, then tells you to reboot.

`patch-zip.sh <application.zip> [out.zip]` does the zip work on its own if you
want to inspect it: the output is the input plus `js/root-bridge.js` and one
`<script defer>` line after `dist/app.bundle.js`. It is a flat zip with no
directory entries, matching the shape of the original package.

## Verify after a reboot, before opening any app

```sh
adb forward tcp:7654 tcp:7654
printf 'id -u\nexit\n' | nc -w 5 127.0.0.1 7654     # 0
```

`adb shell su -c id` is not available: `/system/bin/su` would also need a
`/system` write. The forward above is the supported route.

## Recovery

`apply` leaves `application.zip` at `664 root:shell` with the parent directory
traversable but not writable. adbd runs as uid 2000 in group `shell` and pushes
in place (it does not unlink first), so the *only* thing uid 2000 can change is
that one file:

```sh
adb push /sdcard/kaios-backup/launcher-orig.zip \
  /data/local/webapps/launcher.gaiamobile.org/application.zip
adb reboot
```

That matters because the drawer is itself the homescreen - a broken launcher
means no way to open Terminal, and `adb shell` otherwise cannot reach a
root-only `/data/local/webapps`. To close the path again, overwrite the zip as
`root:root 644` from the bridge.

Backups written by `apply` (never overwritten on a later run, so they stay
pristine) live in `/sdcard/kaios-backup/`:

```
webapps.json.bak   permissions.sqlite.bak
launcher-orig.zip  launcher-orig-manifest.webapp
```

## Notes

* b2g caches `webapps.json` and the permission store in memory and rewrites
  them, so edits must be followed promptly by a reboot or they are clobbered.
* `screencap` is broken on this build (`app_process: not found`), so the proof
  of a working boot is the bridge itself: it only exists if the launcher page
  loaded, parsed its zip and ran `startUniversalCommand`.
* Launcher+ (`launchermod.gaiamobile.org`, localId 1065) is untouched and unused
  by this mechanism. It can be uninstalled through `mozApps.mgmt.uninstall` from
  an app holding `webapps-manage` (Wallace Toolbox has it) - not through OmniSD.
