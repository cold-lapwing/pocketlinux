# ADB Authorization on KaiOS 2.5 (JioPhone F20A)

Status: **working on this unit** — the host key was seeded into userdata over EDL
on 2026-12-14; `adb devices` reports `device` on every boot, with no dialog and
no fingerprint prompt. See §7 for what was executed and §8 for the result.
Last updated: 2026-12-15

## 1. Symptom

- `*#*#33284#*#*` works: bug icon appears, Developer menu accessible.
- Debugger menu set to **ADB and DevTools**.
- USB re-enumerates as `05c6:9039` (Qualcomm composite, one ADB interface,
  subclass `0x42`, protocol `1`).
- `adb devices -l` → `a10dd11  unauthorized`.
- **No "Allow USB debugging?" dialog ever appears** — not on the phone screen
  and not in the notification area.
- W2D's "Set ADB port to 5555" fails with *"failed to set adbd properties"*
  (the Browser app does not expose `navigator.engmodeExtension`, so the property
  hook is unreachable from a web page on this build).

## 2. Root cause [VERIFIED]

`adbd` does not show the dialog itself. When it receives a signature from an
unknown host key it calls `adb_auth_confirm_key()`, which forwards the request
through a local socket (`adbd_cloexec_auth_socket`) to **Android's framework**
(`system_server` → `AdbDebuggingManager`). That framework component is what
draws the consent dialog and, on approval, writes the host key into
`/data/misc/adb/adb_keys`.

KaiOS does not run `system_server`. `init.rc` starts `b2g` and `api-daemon`
directly; there is no Android framework layer. Therefore:

- nothing listens on the auth socket,
- nothing can render the consent dialog,
- nothing can append a key to `adb_keys`.

`adbd` consequently answers every unknown host with `unauthorized`, forever.

### Evidence

Boot ramdisk (`boot.img` → gzip cpio), `sbin/adbd` string table:

```
adb_auth_confirm_key
adbd_cloexec_auth_socket
/adb_keys
/data/misc/adb/adb_keys
device unauthorized.
Otherwise check for a confirmation dialog on your device.
adbd cannot run as root in production builds
```

`init.rc` (ramdisk):

```
service adbd /sbin/adbd --root_seclabel=u:r:su:s0
    socket adbd stream 660 system system
    seclabel u:r:adbd:s0
```

`default.prop` (ramdisk) — F300B reference image:

```
ro.secure=1
ro.debuggable=0
ro.adb.secure=1
```

Full `/system` image scan (unsparsed `system.img`, 1023.9 MiB):

| String | Occurrences |
|---|---|
| `adb_keys` | 0 |
| `Allow USB debugging` | 0 |
| `adb_auth` | 0 |

There is no authorization UI anywhere in the KaiOS userland.

### Corroboration

- BananaHackers, *Manual jailbreak: Enable ADB and DevTools in a data partition
  image*: "we have to enable the adbkey on the partition. Add the
  `~/.android/adbkey.pub` file from your PC to `/data/misc/adb/adb_keys`".
- kaios.dev, *JScalated: From the Browser to ADB on KaiOS 3.x* (2026):
  "ADB uses a public-key authentication system, with user-authorized keys
  normally stored in `/data/misc/adb/adb_keys` … it could not simply write the
  required authorization file into this protected directory."

Both sources converge on the same conclusion: **the key must be pre-seeded in
userdata**; it cannot be granted at runtime on a stock KaiOS 2.5 build.

## 3. Engmode is not a shortcut [VERIFIED for the F300B image]

`navigator.engmodeExtension` is the certified-app API surface that reaches the
root `b2g` parent process. The stock Engmode app only calls the **restricted**
methods; the unrestricted ones exist but have no UI caller.

Unrestricted (would be sufficient):

```js
startUniversalCommand(command, isUseShell)
  // -> EngmodeSrv:UniversalCommand -> nsIProcess /system/bin/sh -c <command>  (root)
```

Parent-side root handler (`engmodeEx_service.jsm`) also implements:

```js
case 'EngmodeSrv:SetPropertyValue': this._setPropertyValue(name, value) // libcutils.property_set
case 'EngmodeSrv:FileWrite':        this._filewrite(str, path, par)    // arbitrary write, mode 0644
case 'EngmodeSrv:SetDirProp':       this._setDirProp(...)
```

But every caller in the shipped Engmode app goes through the restricted path
(`engmodeEx.execCmdLE`, `fileWriteLE`, `fileReadLE`).

`fileWriteLE` path whitelist (`_isCurrentPathtoAllow`):

```
/storage/sdcard*          /data/kaioslog*
/data/logmanager*         /data/testbox_log*
/system/system.ver        /proc/study
/data/userdata.ver        /system/b2g/defaults/pref/user.js
/data/nfc_pcd.txt
```

`/data/misc/adb/adb_keys` is not reachable. `/system/b2g/defaults/pref/user.js`
is reachable but `/system` is mounted read-only with dm-verity, so the write
does not land (and would be a Tier 1 modification).

`setPropertyLE` uses `libcutils.property_set`, which refuses `ro.*` after boot —
so `ro.adb.secure=0` cannot be set at runtime this way. `propsWhiteList` contains
only `persist.*` keys.

`execCmdLE` builds `commandspecifyList[cmd] + ' ' + arg1 + ' > ' + arg2` and runs
it through `sh -c`. `_isCurrentParam` only rejects arguments containing `>` —
`;`, `|`, `&&` and `$( )` are not filtered. So *if* a stock screen ever fed a
user-typed string into `execCmdLE` argument 1, that would be root command
execution. No shipped screen does. Recorded as a latent injection surface, not a
usable primitive on this build.

## 4. Fix

Seed the host public key into `/data/misc/adb/adb_keys` on the **userdata**
partition:

```
/data/misc/adb/adb_keys   mode 0640, uid 0, gid 2000 (shell)
contents: one line — the host's ~/.android/adbkey.pub
```

`adbd` reads this file at start (`adb_auth_init`), so after one reboot the host
is authorized permanently. No prompt is involved.

### Why userdata and not boot

| Target | Verified by boot chain | Blast radius on a bad write |
|---|---|---|
| `userdata` | no | `/data` lost → behaves like a factory reset; stock image restores it |
| `boot` | yes (aboot / verified boot) | boot failure until restored through EDL |

`userdata` is the documented JioPhone route and the smaller risk.

### Tooling (host-side, staged)

- `/tmp/opencode/tools/edl/` — `plugnburn/edl`, the fork BananaHackers tested on
  MSM890x KaiOS devices
- `/tmp/opencode/edl-venv/` — pyusb, pyserial, capstone, keystone
- `/tmp/opencode/loaders/` — `uhwid_jio2.mbn`, `0x000940e100000000.mbn`
  (generic MSM8905), `0x009600e100420024.mbn`
- F300B bundle also provides `prog_emmc_firehose_8909_ddr.mbn`

`pocketlinux/scripts/edl_userdata_patch.sh`:

```
probe            wait for EDL, find an accepted loader, print GPT + PK_HASH,
                 dump boot + userdata (read-only)
patch  <img>     add /misc/adb/adb_keys to the dumped image (local file only)
verify <img>     print the stored key and its inode metadata
flash  <img>     write the patched image back (requires typed confirmation)
restore <img>    write the stock image back (requires typed confirmation)
```

### Procedure

1. Phone off, hold the EDL key, insert USB. PC must show `05c6:9008`.
   Candidate keys for this model family (not documented for F20A specifically):
   OK/center (F90M, F50Y), up+down (F30C, F250Y), `*` (F220B), `*`+`#` (F120B).
2. `edl_userdata_patch.sh probe` → GPT, `PK_HASH`, stock `boot.img`,
   `userdata.img`. **No writes.**
3. If no candidate loader is accepted, the unit is fused to a different
   `PK_HASH` and EDL writing is off the table — stop there.
4. `patch` the dumped image, `verify` it, then `flash` and reboot.
5. `adb devices -l` should now list the device as `device`.

## 5. Open questions

- [UNKNOWN] `PK_HASH` / fuse state of this specific F20A; whether any staged
  loader is accepted. — *answered in §7/§8: the unit accepted a BSS-wrapped
  JioPhone 2 loader and userdata was written successfully.*
- [UNKNOWN] Whether the 2018 F20A `system.img` has the same Engmode whitelists as
  the 2021 F300B image (static claims above are from F300B).
- [UNKNOWN] SELinux enforcement mode on the device; if enforcing, an unlabelled
  `adb_keys` created offline could be denied to `adbd`. The documented
  BananaHackers method has the same property and is reported to work, so this is
  expected to be permissive or labelled on mount. — *answered: SELinux is
  **permissive** on this unit (`getenforce` → `Permissive`).*
- [UNKNOWN] Whether this unit received the autumn-2019 Jio OTA that blocks older
  firehose loaders. — *answered: it did not; the loader was accepted.*

## 6. Constraint

Every step that writes a partition requires explicit human approval. The probe
above is read-only by construction.

## 7. Executed on this unit — 2026-12-14

Approved by the operator, then performed in this order:

1. Entered EDL (battery pull → hold UP+DOWN → battery + USB).
2. `firehose-deauther.py` (no flags) — RAM-only auth bypass.
3. `edl.py --memory=emmc --loader=uhwid_jio2_bssfix.mbn r userdata
   /tmp/opencode/f20a/userdata_stock.img` — 992 MiB, read-only.
4. The dump came from a mounted filesystem, so it had a dirty journal
   (`needs_recovery`). `e2fsck -fy` on the *copy* replayed it; a second
   `e2fsck -fn` returned 0.
5. `debugfs` wrote `~/.android/adbkey.pub` to `/misc/adb/adb_keys`
   (mode 0640, uid 0, gid 2000). Verified with `cat` + `stat`; `e2fsck -fn`
   still returns 0.
6. `edl.py w userdata userdata_seeded.img` — wrote 2031583 sectors
   (~992 MiB, rc=0). No other partition was touched.
7. `edl.py reset --loader=...` — device dropped off USB and rebooted.

Result: see §8.

## 8. Outcome [WORKS — 2026-12-14]

```
$ adb devices -l
a10dd11   device 1-2 product:F20A model:F20A device:F20A transport_id:1

$ adb shell id
uid=2000(shell) gid=2000(shell) groups=2000(shell),1004(input),1007(log),
1011(adb),1015(sdcard_rw),1023(media_rw),1028(sdcard_r),3001(net_bt_admin),
3002(net_bt),3003(inet),3006(net_bw_stats) context=u:r:shell:s0

$ adb shell 'getprop ro.product.name; getprop ro.build.version.release'
F20A
6.0.1

$ adb shell uname -a
Linux localhost 3.10.49-g4c65191 #1 SMP PREEMPT Wed Aug 15 14:25:21 CST 2018 armv7l

$ adb shell 'ls /data/misc/adb'
adb_keys
```

The device comes up as `device` (not `unauthorized`) on every boot, with no
dialog and no fingerprint prompt — as predicted in §2.

Notes:

- `adb root` is refused silently; `id` stays uid 2000. `ro.debuggable=1` but
  `ro.secure=1`, so adbd is a production daemon. Shell can write
  `/data/local/tmp` (mode 0666) but not `/data/local/webapps`.
- `/data/local/webapps` is `shell`-inaccessible; the live app registry is
  `/system/b2g/webapps/webapps.json` (world-readable).
- OmniSD (flashed earlier) *is* registered there:
  `/system/b2g/webapps/omnisd.831337.xyz`, manifest `type: certified`,
  permission `webapps-manage`, and an entry in `webapps.json`. So the earlier
  "icon not registered" state is a launcher/cache issue, not a flash failure.

## 9. WebIDE path on this unit — 2026-12-14

WebIDE talks to the device over the b2g devtools socket, not over raw adb
shell. Verified that the socket exists and answers:

```
$ adb forward tcp:6000 localfilesystem:/data/local/debugger-socket
6000
$ # <len>:<json> protocol, {"to":"root","type":"listTabs"}
$ # reply
{"from":"root","applicationType":"operating-system", ... }
{"from":"root","selected":0,"tabs":[],
 "webappsActor":"server1.conn0.webappsActor1",
 "deviceActor":"server1.conn0.deviceActor2",
 "settingsActor":"server1.conn0.settingsActor3"}
```

So the device side of WebIDE is functional: the `webapps` actor (app install /
list) and `device` actor are both offered. The blocker is host-side only —
the local Firefox is 161.0.1 and WebIDE was removed after Firefox 70. Use
Firefox ESR ≤ 70 (or drive the socket directly).

Note: the devtools server accepts a single client per b2g session; a client
that disconnects mid-request leaves it refusing until b2g restarts
(`adb reboot`).

## 10. OmniSD state on this unit — 2026-12-14

- `/system/b2g/webapps/omnisd.831337.xyz/` present: `application.zip`
  (27545 bytes, intact — icons `icon_56.png` / `icon_112.png` inside),
  `manifest.webapp` (781 bytes, `type: certified`,
  permission `webapps-manage`).
- Registered in `/system/b2g/webapps/webapps.json` as
  `omnisd.831337.xyz`, `appStatus: 3` (installed), `localId: 50006`,
  `removable: false`, `manifestHash: 67a83100…`.
- The stored `manifestHash` matches `md5sum manifest.webapp` exactly, so the
  registry entry is self-consistent.
- The recovery zip also left a nested duplicate directory
  `omnisd.831337.xyz/omnisd.831337.xyz/{application.zip,manifest.webapp}` —
  harmless to the registry, but a sign the zip carried the app directory as
  its top-level member.

Icon visibility is therefore a launcher/cache question, not a missing app.

## 11. Reproducing this on another F20A

Short version of the whole process, in order. Everything up to step 5 is
read-only; step 5 is the single partition write and needs approval.

```sh
# 0. host key - one per host, reused for every device
ls ~/.android/adbkey.pub || adb keygen ~/.android/adbkey
cat ~/.android/adbkey.pub          # single line, "QAAA... user@host"

# 1. power off, hold UP+DOWN, insert USB -> 05c6:9008
pocketlinux/scripts/sahara_identify.py        # read-only identity check
#    expect HWID 0x000940e100000000, serial 0x1368e2f8 on this unit

# 2. RAM-only auth bypass + full read-only dump (GPT, all partitions, QFPROM)
pocketlinux/scripts/edl_full_dump.sh           # writes nothing to the phone

# 3. verify the dump's userdata copy, then patch a *copy*
e2fsck -fy userdata_stock.img
debugfs -w -R "write adbkey.pub /misc/adb/adb_keys" userdata_stock.img
debugfs -R "stat /misc/adb/adb_keys" userdata_stock.img   # 0640, uid 0, gid 2000
e2fsck -fn userdata_stock.img                            # must be clean

# 4. dry run: verify the seeded image before it goes near the phone
pocketlinux/scripts/edl_userdata_patch.sh verify userdata_seeded.img

# 5. the one write
pocketlinux/scripts/edl_userdata_patch.sh flash userdata_seeded.img   # typed confirmation
edl.py reset --loader=...

# 6. confirm
adb devices -l      # a10dd11   device ...
adb shell id        # uid=2000(shell)
```

### What the key survives, and what it does not

| Event | Effect |
|---|---|
| Reboot | key persists — `adbd` reads it at start, host stays `device` |
| `adb kill-server` | irrelevant, key is on the phone, not in the server |
| Factory reset / userdata wipe | **key is gone**, phone returns to `unauthorized`; repeat from step 1 |
| Flashing a stock userdata image | same as a factory reset |

### Things that look like fixes but are not

| Attempt | Result |
|---|---|
| `adb root` | sets `service.adb.root=1`, but this B2G `init.rc` has no adbd-restart trigger, so the shell stays uid 2000 |
| Re-pairing, `adb kill-server`, unplugging | no effect — there is no dialog to answer |
| `navigator.engmodeExtension.setPropertyLE('ro.adb.secure','0')` | `ro.*` is refused after boot, and the property hook is unreachable from the Browser on this build |
| Writing `adb_keys` as `shell` | `/data/misc/adb` is root-only |
| WebIDE / devtools `webapps` actor | installs apps, does not write `/data/misc/adb` |

### Consequences worth knowing

- The key is device-wide, not per-app: **any** host holding the private key of a
  seeded `adbkey.pub` gets a shell, forever. Treat the host key as a credential
  for the phone.
- `adb` gives uid 2000, not root. `/data/local/tmp` is writable; `/system` is
  read-only with dm-verity; `/data/b2g` (settings DB, prefs) and
  `/data/local/webapps` are root-only.
- The devtools socket at `/data/local/debugger-socket` is a *separate* channel
  that also becomes usable once adb works, because it is reached through an adb
  forward (`adb forward tcp:6000 localfilesystem:/data/local/debugger-socket`).
