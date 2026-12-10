# KaiOS (F300B) architecture — static reverse engineering

Scope: read-only analysis of `LYF-F300B-001-01-54-100521_RepairMyMobile`.
Goal: understand how a KaiOS app could execute **real native commands** on the
Linux kernel, as opposed to a JavaScript terminal that merely *emulates* a shell.

Evidence labels: **[VERIFIED]** = directly observed in firmware bytes;
**[INFERRED]** = strong deduction from multiple observations; **[UNKNOWN]** =
needs device test or deeper disassembly.

---

## 1. What KaiOS actually is on this device

**[VERIFIED]** `system.img` is an Android sparse image (1023.9 MiB raw,
2027 chunks) containing an ext4 filesystem labelled `system`. Unsparsed with
`scripts/re_unsparse.py` (no writes to the original bundle).

| Property | Value | Source |
|---|---|---|
| Base OS | Android **6.0.1**, API 23, `MMB29M` | `re/kaios/build.prop` |
| Build | `LYF-F300B-001-01-54-100521`, `user/dev-keys`, 2021-05-10 | same |
| Product | `LYF/F300B/msm8909_512`, board `msm8909`, ABI `armeabi-v7a` | same |
| Memory profile | `ro.config.low_ram=true` | same |
| KaiOS version | **2.5** | `/b2g/application.ini` (`Vendor=KaiOS`, `Name=B2G`, `Version=2.5`) |
| Gecko | **48.0a2**, BuildID `20210426140118` | `/b2g/platform.ini` |
| Boot chain | Linux 3.10 kernel + Android ramdisk + DTB in `boot.img` | prior RE (`REVERSE_ENGINEERING.md`) |

So the stack is **Gecko/Gaia running on an Android "Gonk" substrate**, not a
normal Android app framework and not Linux-with-a-shell as the primary UI.

---

## 2. Layer map

```
+-------------------------------+
| Gaia: 52 webapps (HTML/CSS/JS)|  /b2g/webapps/<app>/{manifest.webapp,application.zip}
|  system.gaiamobile.org = shell|  registry: /b2g/webapps/webapps.json
+-------------------------------+
| Gecko 48 (b2g chrome process) |  /b2g/b2g -> libxul.so (38 MB), omni.ja (5.3 MB)
|  WebAPIs + XPCOM + Gonk glue  |  plugin-container, xpcshell
+-------------------------------+
| KaiOS native bridges          |  /kaios/api-daemon (Rust, root), metrics_daemon
|  tcpsocket + libsignal        |  127.0.0.1:8081, WebSocket + static http_root
+-------------------------------+
| Android native services       |  rilproxy, netd, vold, servicemanager, wpa_supplicant,
|  init.rc / init.b2g.rc        |  adbd, debuggerd, logcat, gps_test, bt_test, ...
+-------------------------------+
| Linux 3.10 (Qualcomm msm8909) |  /dev/*, eMMC partitions, TZ/QSEE, modems
+-------------------------------+
```

### 2.1 Init and process privileges — **[VERIFIED]**

`re/kaios/init.b2g.rc` (from the boot ramdisk):

```
service gonksched /system/bin/gonksched
    class main
    user root
service fakeappops /system/bin/fakeappops
    class main
    user root
service b2g /system/bin/b2g.sh
    class main
    onrestart restart media
service rilproxy /system/bin/rilproxy
    class main
    socket rilproxy stream 660 root system
    user root
    group radio
service api-daemon /system/kaios/api-daemon /system/kaios/config.toml
    class main
    user root
```

The `b2g` service has **no `user` directive**, so Android init starts it as
**root**. `api-daemon` is explicitly `user root`. This matters: any native code
reached from the Gecko chrome process inherits root privileges.

`/system/bin/b2g.sh` sets `LD_PRELOAD=libmozglue.so`,
`LD_LIBRARY_PATH=/vendor/lib:/system/lib:/system/b2g`, `GRE_HOME=/system/b2g`,
then `exec $COMMAND_PREFIX "$B2G_DIR/b2g"`.

No seccomp policy files were found in the ramdisk **[VERIFIED]**. Gecko still
ships `libmozsandbox.so`, so content-process confinement is **[UNKNOWN]**.

### 2.2 Gaia and the permission model — **[VERIFIED]**

`/b2g/webapps/webapps.json` registers **52 apps**. System/privileged apps are
`type: certified`; their manifests declare fine-grained permissions. Examples:

| App | Notable permissions |
|---|---|
| `system.gaiamobile.org` | `webapps-manage`, `permissions`, `settings`, `systemXHR`, `fota`, `input-manage`, `embed-apps`, ... |
| `settings.gaiamobile.org` | `webapps-manage`, `permissions`, `settings`, `systemXHR`, `nfc-manager`, ... |
| `engmode.gaiamobile.org` | **`engmode-extension`**, `webapps-manage`, `permissions`, `settings`, `wifi-manage`, `telephony` |
| `mmitest.gaiamobile.org` | **`engmode-extension`**, `webapps-manage`, `settings`, `wifi-manage`, `telephony` |
| `logmanager.gaiamobile.org` | **`engmode-extension`**, `settings`, `device-storage:sdcard` |
| `filemanager.gaiamobile.org` | `device-storage:sdcard`, `storage` |

Certification is what makes the difference: a normal web app cannot hold these.
`re/kaios/manifest.webapp` is the Engmode manifest; `re/kaios/engmode_methods.txt`
is the method list recovered from `libxul.so`.

### 2.3 KaiOS-specific native layer — **[VERIFIED]**

`/kaios/config.toml`:

```toml
[general]
host = "127.0.0.1"
port = 8081
message_max_time = 10
verbose_log = false
log_path = "/data/local"
[http]
root_path = "/system/kaios/http_root"
```

`api-daemon` is a Rust binary (2.1 MB). Its strings show a WebSocket runtime
(`daemon/src/ws_server.rs`, `webruntime_connection.rs`), protobuf messages, and
**only two instantiated services on this build**: `tcpsocket` and `libsignal`
(`Unable to process request: Unable to format TcpSocket request`,
`... LibSignal request`; `http_root/api/v1/{tcpsocket,libsignal,shared}/
service.js.gz`). There is **no general `exec`/`shell` service** in api-daemon.

`metrics_daemon` writes to `/dev/socket/metricsd_socket` and relays MQTT to
`localhost:12345` (`re/kaios/config.json`).

Gecko prefs (`re/kaios/dev-pref.js`) include `app.kaiapi.version = "2.0"`,
`apps.disable_boot_verify = false`, `device.capability.qwerty = true`,
`device.capability.vilte = false`, `device.capability.vowifi = false`.

---

## 3. The key finding: native command execution from a web app

### 3.1 `MozEngmodeExtension` — **[VERIFIED]**

`libxul.so` contains a Gecko WebAPI bound to the XPCOM contract
`@kaiostech.com/extension;1`, exposed to JavaScript as
`navigator.engmodeExtension`. Recovered methods include:

```
execCmdLE              run                    stop
startUniversalCommand  stopUniversalCommand   checkIsCommandRunning
fileReadLE             fileWriteLE            createFileLE
checkIsFileExist       getFilesLastTime       readJson
getPropertyValue       setPropertyValue       setPropertyLE
readRoValue            getSysInfo             getSysCode
readNvitem / readNvitemEx / readNvitemRoot / writeNvitem / writeNvitemEx
setDataProfileByType   eraseAPN               readDebugInfo
startGpsTest / stopGpsTest / startAudioLoopTest / stopAudioLoopTest
startForceInCall / stopForceInCall            getFlipState
setKeypadLED / setSubLCD / setCameraLed / setChargerLed / setChargingEnabled
... (49 total; full list in re/kaios/engmode_methods.txt)
```

This is a privileged native "syscall" surface: file IO, properties, NV items,
hardware tests, and command execution.

### 3.2 How Gaia calls it — **[VERIFIED]**

From the stock Engmode app (`application.zip`, `js/em_Main_Testbox.js`):

```js
var parmArray = new Array();
parmArray.push('wifitest');
parmArray.push('tx cmd ' + runCommand);
parmArray.push('/data/testbox_log/wifitest.txt');
var request = engmodeEx.execCmdLE(parmArray, 3);
```

Other observed calls:

```js
execCmdLE(['killadbd'], 1);                       // RootUserMode
execCmdLE(['nfc_test'], 1);                       // mmitest
execCmdLE(['data_kaioslog_upper'], 1);            // logmanager
execCmdLE(['kaiosreboot'], 1);
execCmdLE(['btTx_run', txRunCommand], 2);
execCmdLE(['gps_test', 'stop'], 2);
```

Interpretation **[INFERRED]**: signature is `execCmdLE(argv, argc)` where
`argv[0]` is a command name (resolved to `/system/bin/<name>`), `argv[1]` is an
argument string, `argv[2]` is an output log path, and `argc` is the number of
supplied entries. The JS source comments show the intended native command,
e.g. `var initCommand = '/system/bin/btTx_start > /data/testbox_log/...'`
while the actual call passes `['btTx_start', '', '/data/...']`.

Supporting evidence for native execution:

- `libxul.so` imports `fork`, `execve`, `execv`, `execl` and `kill` from libc
  **[VERIFIED]**.
- The command names (`wifitest`, `killadbd`, `btTx_start`, ...) appear **only in
  Gaia JS**, never as strings inside any `/system/lib` or `/system/bin` binary
  **[VERIFIED]** — so the native side does not use a static whitelist table; it
  builds the command from the arguments supplied by the caller **[INFERRED]**.
- The `b2g` process runs as root **[VERIFIED]** → commands would run as root.

### 3.3 What this means for a terminal app

A true terminal app is plausible: a **certified** Gaia app holding
`engmode-extension` can call `navigator.engmodeExtension.execCmdLE(...)` and
have Gecko fork/exec a real ELF binary on the Linux kernel, then read its output
back through `fileReadLE()` — no JS command emulation involved.

**Resolved statically — the `libxul.so` disassembly turned out to be
unnecessary.** The entire WebAPI is implemented in JavaScript inside
`/b2g/omni.ja`, not in C++:

- `omni.ja!components/engmodeExtension.js` — the content-side WebAPI. Copied to
  `re/kaios/engmodeExtension.js`.
- `omni.ja!modules/engmodeEx_service.jsm` — the parent-side service. Copied to
  `re/kaios/engmodeEx_service.jsm`. It is imported by the system app's
  `shell.js`/`settings.js` and registers listeners on
  `@mozilla.org/parentprocessmessagemanager;1` — i.e. it runs in the **root**
  b2g parent process **[VERIFIED]**.

 definitive findings **[VERIFIED]**:

1. `execCmdLE(cmd, args, logfile)` is **whitelisted**: `commandspecifyList`
   maps ~25 names (`wifitest`, `btTx_start`, `kaiosreboot`, `gps_test`,
   `screencap_p`, ...) to fixed command strings. `argv[0]` cannot be arbitrary;
   the log path is also restricted to `/data/testbox_log`, `/data/kaioslog`,
   `/sdcard`, etc. So `execCmdLE(['sh','-c',...],3)` would **fail**.
2. **`startUniversalCommand(command, isUseShell)` has NO whitelist at all.** It
   sends `EngmodeSrv:UniversalCommand` with `param: command` and `useShell`.
3. The parent handler is unambiguous:

   ```js
   if (msg.useShell) {
     file.initWithPath('/system/bin/sh');
     args[0] = '-c';
     args[1] = msg.param;
   } else {
     // split msg.param into program + argv, exec directly
   }
   let process = Components.classes['@mozilla.org/process/util;1']
                           .createInstance(Components.interfaces.nsIProcess);
   process.init(file);
   process.runAsync(args, args.length, observer);
   ```

   Therefore `navigator.engmodeExtension.startUniversalCommand('<any shell
   command>', true)` executes `/system/bin/sh -c <command>` **as root**, via
   `nsIProcess`, from the main Gecko process. This is the true native-execution
   primitive — arbitrary commands, no emulation **[VERIFIED]**.

Still **[UNKNOWN]**: whether a `certified` app can be installed on a given unit
(community jailbreak via OmniSD/WebIDE + `webapps-manage`), and whether the
content-process IPC boundary imposes further restrictions. The command itself
is unrestricted.

### 3.4 Why the api-daemon is not the answer (on this build) — **[VERIFIED]**

Its only services are `tcpsocket` and `libsignal`. The `tcpsocket` service is
still useful as a generic network primitive (raw TCP from JS), but it does not
execute processes. It might be used to reach a local service that does, but no
such exec service was found.

---

## 4. Native tools already present (no emulation needed)

From `/system/bin` and `/system/xbin` listings **[VERIFIED]**:
`sh`, `toybox`, `toolbox`, `busybox` (`/system/xbin`, 1.1 MB), `wpa_cli`, `zip`,
`logcat`, `getprop`/`setprop` (symlinked to `toybox`), `b2g-ps`, `b2g-info`,
`b2g-prlimit`, plus hardware test binaries `gps_test`, `bt_test`, `lcd_test`,
`fmfactorytest`, `nfc_test`, etc.

`/data/local/tmp` is created `0777` by `b2g.sh` — a natural staging directory
for a dropped script or helper binary **[VERIFIED]**.

---

## 5. Reproduce this analysis

```sh
python3 pocketlinux/scripts/re_unsparse.py \
  LYF-F300B-001-01-54-100521_RepairMyMobile/LINUX/android/out/target/product/msm8909_512/system.img \
  /tmp/opencode/system_raw.img

debugfs -R 'ls -l /b2g/webapps' /tmp/opencode/system_raw.img
debugfs -R 'rdump /b2g/webapps/engmode.gaiamobile.org /tmp/out' /tmp/opencode/system_raw.img
debugfs -R 'dump /b2g/libxul.so /tmp/out/libxul.so' /tmp/opencode/system_raw.img
strings -a /tmp/out/libxul.so | grep MozEngmodeExtension

python3 pocketlinux/scripts/re_extract_bootimg.py <boot.img> /tmp/out/boot
cpio/gzip extract boot_ramdisk -> init.b2g.rc
```

`scripts/re_find_xrefs.py` was used to attempt ARM string-xref recovery in
`libxul.so`; the string-to-code path is obscured by stripped symbols / PLT and
remains an open item.

---

## 6. Bottom line

- **[VERIFIED]** KaiOS 2.5 = Gecko 48 over Android 6.0.1, with a root `b2g`
  process, 52 certified/web Gaia apps, and a Rust `api-daemon` that exposes
  only `tcpsocket` + `libsignal` here.
- **[VERIFIED]** A privileged WebAPI `navigator.engmodeExtension.execCmdLE()`
  exists and is used by stock certified apps to invoke native hardware-test
  commands.
- **[VERIFIED]** `startUniversalCommand(cmd, true)` runs
  `/system/bin/sh -c cmd` via `nsIProcess` in the root parent process, with no
  whitelist. `execCmdLE` is only a restricted convenience wrapper. This fully
  settles the arbitrary-exec question; further ARM disassembly is unnecessary.
- **[UNKNOWN]** whether certified-app installation is available on a given unit.

---

## 7. Related device-side notes

- `ADB_AUTHORIZATION.md` — why `adb` stays `unauthorized` on KaiOS even with the
  Developer menu and USB debugging enabled (no framework layer to show the
  consent dialog), and the userdata-key fix.
- `REVERSE_ENGINEERING.md` — static boot-chain, DT, partition and signing work.

