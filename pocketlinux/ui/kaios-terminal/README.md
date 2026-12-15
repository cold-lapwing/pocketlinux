# KaiOS Terminal

A terminal app for the JioPhone-class KaiOS devices in this project. It runs
real shell commands on the device, typed on the physical keyboard.

```
pocketlinux/ui/kaios-terminal/   app source + build script
pocketlinux/scripts/kaios_termd.sh   the command bridge it talks to
```

## Why there is a bridge

A KaiOS app - even a `certified` one - runs in a content process as its own uid
(`u0_aXXXX`). It gets privileged *web* APIs (`tcp-socket`, `settings`, `mozApps`)
but no XPCOM, so no `nsIProcess`: the app cannot spawn a process itself.

Execution is therefore delegated to a bridge that already runs with the
privileges we want:

```sh
toybox nc -s 127.0.0.1 -p 7654 -L /system/bin/sh
```

`toybox netcat` is on every one of these builds, needs no cross-compiled binary,
and its `-L` mode re-executes the given command for each incoming connection
with the socket as stdin/stdout. Bound to `127.0.0.1` it is not reachable from
the network. Started by init, every connection is a root shell; started from
`adb shell` it is an unprivileged one, and the app's status line says which.

## Install

```sh
./build.sh                      # -> out/terminal.zip
adb push out/terminal.zip /sdcard/downloads/terminal.zip
```

Then on the phone: OmniSD -> Rescan -> `terminal.zip` -> Install. The app
appears as **Terminal** (`app://kaios-terminal.local`).

The app installs and runs without root; it will just report `offline` until the
bridge exists.

## Start the bridge

As root (see the boot hook below), or by hand from a root shell:

```sh
cp /sdcard/downloads/termd.sh /system/etc/termd.sh   # or push it
sh /system/etc/termd.sh &
```

To keep it across boots, append to `/system/etc/init.qcom.post_boot.sh`:

```sh
# pocketlinux terminal bridge
[ -x /system/etc/termd.sh ] && sh /system/etc/termd.sh &
```

## Keys

| key | action |
|---|---|
| printable | append to the command line |
| Enter / soft-left | run |
| Backspace | delete last character |
| Up / Down | command history |
| Left / Right | scroll output |
| Shift-Up / Shift-Down | grow / shrink the text size (persisted) |
| soft-right | menu: text size, clear screen, reconnect, help, exit |
| Ctrl-L | clear screen (if the keyboard has Ctrl) |
| Ctrl-C | discard the current line (if the keyboard has Ctrl) |

The F20A has no Ctrl key, so nothing depends on one - the menu is the reliable
path and `Shift+Up` / `Shift+Down` the shortcut.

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
  anything that reads stdin) will not behave. Output, exit-less one-shots and
  pipelines are fine.
* There is no line editing beyond Backspace/history - the terminal keeps its own
  buffer so the IME never interferes with the keyboard.
* Anything typed is executed with the bridge's privileges. Treat the bridge as a
  root shell exposed to every app on the phone: start it only while needed, or
  keep it loopback-bound and accept that any app with `tcp-socket` can use it.

## Troubleshooting

**The app says `no bridge on 127.0.0.1:7654`.** The app is fine; nothing is
listening. It retries every 4 seconds, so start the bridge and it connects by
itself:

```sh
pocketlinux/scripts/kaios_termd_start.sh --status
pocketlinux/scripts/kaios_termd_start.sh
```

The bridge has no boot hook of its own yet - only root can add one - so after a
reboot it has to be started again. That is the single reason the terminal is
useless immediately after boot.

**`--status` says listening but nothing connects.** Check on the device rather
than trusting a command's exit status. This adbd does not propagate it:
`adb shell 'exit 7'` returns 0 on the host, so `if adb shell '...'; then` is
always true. The check has to happen host-side:

```sh
adb shell 'cat /proc/net/tcp' | grep -i ':1DE6 00000000:0000 0A'
```

**`--stop` does not stop it.** `toybox` has no `pkill`; the script scans
`/proc/*/cmdline` for the bridge's command line and kills that pid. If it was
started with a different port, that scan will not match.

**Nothing at all is reachable after an `adb kill-server`.** Re-add the forward
(`adb forward tcp:7654 tcp:7654`) if you want to reach the bridge from the host;
the app on the phone talks to its own loopback and is unaffected.
