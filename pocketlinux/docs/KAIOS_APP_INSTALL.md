# Installing KaiOS apps on the F20A without WebIDE

Status: **working** — TeleKram 1.3.0 and OmniSD installed and launched on the
JioPhone 2 F20A (`LYF-F20A-000-01-52-291119`) on 2026-12-14, over the b2g
devtools socket. WebIDE is not usable on this host (Firefox 161 dropped it), but
WebIDE is only a GUI for the socket used here, and it needs adb to reach the
device in exactly the same way.

## 1. What WebIDE actually uses

Not adb shell — the b2g devtools socket:

```bash
adb forward tcp:6000 localfilesystem:/data/local/debugger-socket
```

Protocol is `"<len>:<json>"` length-prefixed JSON. `{"to":"root","type":"listTabs"}`
answers with:

```json
{"from":"root","applicationType":"operating-system", ...}
{"from":"root","selected":0,"tabs":[],
 "webappsActor":"server1.conn0.webappsActor1",
 "deviceActor":"server1.conn0.deviceActor2",
 "settingsActor":"server1.conn0.settingsActor3"}
```

The `webapps` actor is the app manager: `getAll`, `getApp`, `install`,
`uninstall`, `launch`, `close`, `getIconAsDataURL`.

## 2. The one transport quirk that matters

The forwarded unix socket comes up **stale** very often. The symptom is
confusing: `connect()` succeeds and the peer closes immediately, so the client
sees an empty read (`closed after 0.0s`), *not* `ECONNREFUSED`. That is adbd
failing to reach the target socket, not b2g refusing the client.

The reliable recipe:

```bash
adb kill-server; adb start-server
adb forward tcp:6000 localfilesystem:/data/local/debugger-socket
# connect; if you get EOF, repeat the two lines above and retry
```

A handshaking session answers `listTabs` in ~0.1 s. Once it does, **do
everything in that one session** (dump, install, verify, launch) — the listener
does not like a client vanishing mid-handshake, and in practice only one
session is needed. Do not `adb forward --remove` between attempts; restart the
server instead.

Rebooting is *not* part of the procedure and does not fix anything that the adb
server restart does not.

## 3. Install without the bulk/upload protocol

WebIDE uploads the package through a bulk actor. That is unnecessary: the actor
also installs from a path it expects on the device:

```js
let appDir = FileUtils.getDir("TmpD", ["b2g", appId], false, false);
let testFile = appDir.clone(); testFile.append("application.zip");
if (testFile.exists()) { return this.installPackagedApp(appDir, appId, receipts); }
```

`TmpD` is `/data/local/tmp` and is world-writable (`drwxrwxrwt`), so:

```bash
adb shell 'rm -rf /data/local/tmp/b2g/<appId> && mkdir -p /data/local/tmp/b2g/<appId>'
adb push app.zip /data/local/tmp/b2g/<appId>/application.zip
# same devtools session:
#   {"to":"<webappsActor>","type":"install","appId":"<appId>"}
```

Reply: `{"appId": "<appId>", "path": "/data/local/tmp/b2g/<appId>"}`.

The zip must have `manifest.webapp` **at its root**. Community zips sometimes
carry a top-level folder (`wabridge-3.6/manifest.webapp`), which fails with
"Missing manifest.webapp or manifest.json". Repackage:

```bash
unzip -q wabridge-3.6.zip && cd wabridge-3.6 && zip -q -r ../wabridge-app.zip .
```

## 4. What the actor permits, and what it shows

- `UNSAFE_PERMISSIONS` comes from `devtools.apps.forbidden-permissions` =
  `embed-apps,engineering-mode,embed-widgets`. `tcp-socket`, `systemXHR`,
  `serviceworker`, `alarms`, `audio-capture`, `push`, `volumes` are fine.
- Installs are marked `sideloaded = true`, `removable = true`, `enabled = true`,
  `installState = "installed"`, and no signature is checked, so `privileged`
  and `certified` manifests both install.
- `getAll` returns only apps with `sideloaded == true`
  (`_isAppAllowed(); return aApp.sideloaded;`). Core Gaia apps and anything
  imported from `/system/b2g/webapps/webapps.json` are invisible there — that
  is a filter, not evidence that the app is missing.
- A devtools install cannot replace a **non-sideloaded** app; the reply is
  `"The application <id> can't be overridden."`

## 5. Results (2026-12-14)

| app | manifest type | appId (origin) | localId | installState |
|---|---|---|---|---|
| TeleKram 1.3.0 | privileged | `telekram.cyankindasus.com` | 1057 | installed |
| OmniSD | certified | `omnisd.831337.xyz` | 1058 | installed |

Both came back as `sideloaded: true, enabled: true, removable: true`, and
`launch` for `app://telekram.cyankindasus.com/manifest.webapp` returned no
error. Note the manifest spells the name `ТеleKram` with a Cyrillic `Т`, so the
grid label looks like "ТеleKram".

TeleKram first run needs network; OmniSD reads app zips from the SD card.

## 6. Why apps looked "missing" from the launcher

The launcher (`launcher.gaiamobile.org`, `role: homescreen`) builds the grid
from:

```js
navigator.mozApps.mgmt.getAll().onsuccess = function(t) {
  t.target.result.forEach(function(t) {
    "pending" !== t.installState && e.parse(t)     // installState gate
  })
}
```

`getAll` there is `AppsServiceChild.getAll` → `Webapps:GetList` →
`doGetList` → **every** entry in the live registry, with manifests read from
disk. So visibility needs only two things: an entry in the live registry
(`/data/local/webapps/webapps.json`) and `installState !== "pending"`. A
devtools install satisfies both, and the actor broadcasts `Webapps:AddApp` +
install events, so the grid updates without a reboot.

A core app that is dropped into `/system/b2g/webapps/` *after* first boot does
**not** appear, because `installSystemApps()` only runs inside
`if (runUpdate || !loadAppPermission)` and imports `coreAppsDir/webapps/webapps.json`
into the live registry. On this phone the OmniSD copy under `/system` was never
imported, which is why it had no icon — installing it through the actor (as
done above) is the fix.

## 7. Tooling

`scripts/kaios_devtools_install.py` — `list`, `install <appId> <zip>`,
`uninstall <manifestURL>`, `launch <manifestURL>`. It handles the adb
server/forward restart loop and keeps one session for the whole operation.
