# ADB Authorization on KaiOS 2.5 (JioPhone F20A)

Status: **diagnosis complete / fix pending device-side probe**
Last updated: 2026-12-10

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
  loader is accepted.
- [UNKNOWN] Whether the 2018 F20A `system.img` has the same Engmode whitelists as
  the 2021 F300B image (static claims above are from F300B).
- [UNKNOWN] SELinux enforcement mode on the device; if enforcing, an unlabelled
  `adb_keys` created offline could be denied to `adbd`. The documented
  BananaHackers method has the same property and is reported to work, so this is
  expected to be permissive or labelled on mount.
- [UNKNOWN] Whether this unit received the autumn-2019 Jio OTA that blocks older
  firehose loaders.

## 6. Constraint

Every step that writes a partition requires explicit human approval. The probe
above is read-only by construction.
