# KaiOS Terminal

A terminal app for the JioPhone-class KaiOS devices in this project. It runs
real shell commands on the device, typed on the physical keyboard, and **needs
no PC after installation**.

```
pocketlinux/ui/kaios-terminal/        app source + build script
pocketlinux/scripts/kaios_termd.sh    optional boot-time wrapper for the bridge
```

## How it gets a root shell with no PC

A KaiOS app runs in a content process as its own uid (`u0_aXXXX`) and cannot
spawn a process: no XPCOM, no `nsIProcess`. But a `certified` app that holds the
`engmode-extension` permission gets

```js
navigator.engmodeExtension.startUniversalCommand(cmd, true)
```

which the browser parent - running as **uid 0** - executes as `sh -c cmd`. That
is the same privileged primitive Wallace Toolbox and Affe Null's Terminal use.
Their version shells out to `busybox telnetd`, which fails on this phone because
`busybox` is not installed. This app shells out to **toybox**, which is in every
KaiOS build:

```sh
setsid /system/bin/toybox nc -s 127.0.0.1 -p 7654 -L /system/bin/sh </dev/null >/dev/null 2>&1 &
```

`nc -L` re-executes the given command per connection with the socket as its
stdin/stdout, so each connection is a fresh shell owned by whoever started the
listener - here, root. It is bound to loopback, so it is not reachable from the
network. `setsid` matters: a bare `nohup ... &` was measured to die as soon as
the shell that started it is torn down.

The app then talks to that shell over `mozTCPSocket` (the `tcp-socket`
permission), which gives real streaming output instead of a fire-and-forget call.

Startup order:

1. try to connect to `127.0.0.1:7654`;
2. if nothing answers, ask the system for a root shell (above) and retry;
3. if the extension is missing, say so and keep retrying every 4 s - a bridge
   started another way still gets picked up.

Nothing is written to `/system` at any point, and the install needs no reboot.

## Install

```sh
./build.sh                      # -> out/terminal.zip
adb push out/terminal.zip /sdcard/downloads/terminal.zip
```

Then on the phone: OmniSD -> Rescan -> `terminal.zip` -> Install. The app
appears as **Terminal** (`app://kaios-terminal.local`).

The `engmode-extension` permission is granted at install time to a manifest of
type `certified`; that is the whole trick. If it were not granted, the app still
installs and simply reports that it is waiting for a bridge.

## Optional: a shell before the app is opened

The app covers the normal case. To also have root at boot - for `adb shell su`,
or a script that runs before anyone touches the phone - install the boot hook.
Init has a root shell script of its own, so this needs no boot image:

```sh
# /system/etc/init.qcom.post_boot.sh is run by init as root (late_start):
#   service qcom-post-boot /system/bin/sh /system/etc/init.qcom.post_boot.sh
# Append one guarded line at the end; b2g is never touched, so a failure here
# cannot cost you the UI.
[ -x /system/etc/termd.sh ] && nohup sh /system/etc/termd.sh >/dev/null 2>&1 &
```

with `/system/etc/termd.sh` being `pocketlinux/scripts/kaios_termd.sh`. That
world is scripted in `pocketlinux/scripts/kaios_root_install.sh` (`check`, then
`install --apply`).

## Keys

| key | action |
|---|---|
| printable | append to the command line |
| Enter / soft-left | run |
| Backspace | delete last character |
| Up / Down | command history |
| Left / Right | scroll output |
| Shift-Up / Shift-Down | grow / shrink the text size (persisted) |
| soft-right | menu: start root shell, text size, clear screen, reconnect, help, exit |
| Ctrl-L | clear screen (if the keyboard has Ctrl) |
| Ctrl-C | discard the current line (if the keyboard has Ctrl) |

The F20A has no Ctrl key, so nothing depends on one - the menu is the reliable
path and `Shift+Up` / `Shift+Down` the shortcut. **Start root shell** in the menu
forces a fresh request to the system, which is the fix when the listener died
underneath the app.

Text entry goes through exactly one path: the `input` event on a hidden field.
Handling printable keys in `keydown` as well typed every character twice on this
build (`l` produced `ll`), because `preventDefault()` there does not stop the
character from reaching the focused input. `keydown` is therefore limited to keys
that never produce text: Enter, soft keys, Backspace, arrows.

The theme is monochrome: black background, white text, grey for hints. State is
carried by the words in the middle softkey slot (`offline`, `connecting`,
`shell uid=2000`, `root shell`), not by colour.

The app asks for full screen on start, so the system status bar is hidden and
the whole 320x240 belongs to the terminal. It is asked again on the first
keypress, because some builds only honour the request from a user gesture; if it
is ever refused, the layout falls back to reserving the status bar strip instead
of drawing under the clock.

## Limits

* The shell is not a TTY, so full-screen or interactive commands (`vi`, `top`,
  anything that reads stdin) will not behave. Output, one-shots and pipelines
  are fine.
* There is no line editing beyond Backspace/history - the terminal keeps its own
  buffer so the IME never interferes with the keyboard.
* Anything typed is executed as root. The bridge is loopback-only, but any app
  holding `tcp-socket` on the phone can reach it, so it is a local root shell
  rather than a private one.

## Troubleshooting

**The app says `nothing on 127.0.0.1:7654 yet` and keeps retrying.** The
privileged request did not produce a listener. Check, in order:

* does the menu's **start root shell** print `starting a root shell on ...`? If
  it prints `this build does not expose the privileged extension`, the
  `engmode-extension` permission was not granted - reinstall the app so the
  manifest is read again.
* is something else already bound to 7654? `adb shell cat /proc/net/tcp` and
  look for `0100007F:1DE6` (loopback, 7654 in hex).
* is `toybox` there? `adb shell ls -l /system/bin/toybox`.

**`--status` says listening but nothing connects.** Check on the device rather
than trusting a command's exit status. This adbd does not propagate it:
`adb shell 'exit 7'` returns 0 on the host, so `if adb shell '...'; then` is
always true. The check has to happen host-side:

```sh
adb shell 'cat /proc/net/tcp' | grep -i ':1DE6 00000000:0000 0A'
```

**`kaios_termd_start.sh --stop` does not stop it.** `toybox` has no `pkill`; the
script scans `/proc/*/cmdline` for the bridge's command line and kills that pid.
If it was started with a different port, that scan will not match.

**Nothing at all is reachable after an `adb kill-server`.** Re-add the forward
(`adb forward tcp:7654 tcp:7654`) if you want to reach the bridge from the host;
the app on the phone talks to its own loopback and is unaffected.
