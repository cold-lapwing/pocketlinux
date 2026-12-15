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
| soft-right | menu: text size, clear screen, reconnect, help |
| Ctrl-L | clear screen (if the keyboard has Ctrl) |
| Ctrl-C | discard the current line (if the keyboard has Ctrl) |

The F20A has no Ctrl key, so nothing depends on one - the menu is the reliable
path and `Shift+Up` / `Shift+Down` the shortcut.

## Limits

* The shell is not a TTY, so full-screen or interactive commands (`vi`, `top`,
  anything that reads stdin) will not behave. Output, exit-less one-shots and
  pipelines are fine.
* There is no line editing beyond Backspace/history - the terminal keeps its own
  buffer so the IME never interferes with the keyboard.
* Anything typed is executed with the bridge's privileges. Treat the bridge as a
  root shell exposed to every app on the phone: start it only while needed, or
  keep it loopback-bound and accept that any app with `tcp-socket` can use it.
