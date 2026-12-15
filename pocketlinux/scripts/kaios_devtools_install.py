#!/usr/bin/env python3
"""Install a packaged KaiOS app over the b2g devtools socket (what WebIDE does).

WebIDE is only a GUI over this socket and needs adb to reach the device the
same way, so this talks to the socket directly. No upload actor/bulk protocol
is needed: the webapps actor installs straight from
<tmp>/b2g/<appId>/application.zip, and /data/local/tmp is world-writable.

Transport note (JioPhone 2 F20A): the forwarded unix socket often comes up
stale. adbd then accepts the TCP connection and closes it, so the client sees an
immediate EOF instead of ECONNREFUSED. Restarting the adb server and re-adding
the forward fixes it; that is done lazily here, in a retry loop. Once a session
handshakes, the whole operation is done inside it.

Subcommands:
    list                        show what the app manager reports
    install <appId> <zip>       push and install a packaged app
    uninstall <manifestURL>
    launch <manifestURL>
"""
import argparse
import json
import os
import socket
import subprocess
import sys
import time

DEVTOOLS_PORT = 6000
SOCKET = "/data/local/debugger-socket"


def adb(*args, check=False):
    p = subprocess.run(["adb", *args], capture_output=True, text=True)
    if check and p.returncode != 0:
        sys.exit(f"adb {' '.join(args)} failed: {p.stderr.strip()}")
    return p.stdout


def reset_transport():
    adb("kill-server")
    adb("start-server")
    for _ in range(20):
        if "device" in adb("get-state"):
            break
        time.sleep(1)
    adb("forward", f"tcp:{DEVTOOLS_PORT}", f"localfilesystem:{SOCKET}")


class Client:
    def __init__(self, retries=40):
        self.sock = None
        self.buf = b""
        self.webapps = None
        self._connect(retries)

    def _connect(self, retries):
        last = None
        for _ in range(retries):
            reset_transport()
            try:
                sock = socket.create_connection(("127.0.0.1", DEVTOOLS_PORT), 5)
            except OSError as e:
                last = e
                time.sleep(2)
                continue
            self.sock, self.buf = sock, b""
            self.send({"to": "root", "type": "listTabs"})
            try:
                hello = self._await("root", "webappsActor", budget=30)
            except (EOFError, TimeoutError) as e:
                last = e
                try:
                    sock.close()
                except OSError:
                    pass
                time.sleep(2)
                continue
            self.webapps = hello["webappsActor"]
            return
        raise SystemExit(f"could not reach the devtools listener: {last}")

    def send(self, obj):
        body = json.dumps(obj).encode()
        self.sock.sendall(str(len(body)).encode() + b":" + body)

    def _await(self, actor, key, budget=60):
        end = time.time() + budget
        while time.time() < end:
            if b":" in self.buf:
                i = self.buf.index(b":")
                n = int(self.buf[:i])
                if len(self.buf) >= i + 1 + n:
                    raw = self.buf[i + 1:i + 1 + n]
                    self.buf = self.buf[i + 1 + n:]
                    msg = json.loads(raw)
                    if msg.get("from") == actor and (key in msg or "error" in msg):
                        return msg
                    continue
            try:
                self.sock.settimeout(15)
                d = self.sock.recv(65536)
            except socket.timeout:
                continue
            if not d:
                raise EOFError("closed")
            self.buf += d
        raise TimeoutError(f"no {key!r} reply from {actor}")

    def request(self, obj, key):
        self.send(obj)
        return self._await(obj.get("to"), key)

    def apps(self):
        return self.request({"to": self.webapps, "type": "getAll"}, "apps")["apps"]


def show(apps):
    print(f"{len(apps)} sideloaded app(s) reported")
    for a in apps:
        m = a.get("manifest") or {}
        print(f"  {a.get('origin'):45s} localId={a.get('localId'):<6} "
              f"state={a.get('installState')} enabled={a.get('enabled')} "
              f"name={m.get('name')}")


def cmd_list(args):
    show(Client().apps())
    return 0


def cmd_install(args):
    remote = f"/data/local/tmp/b2g/{args.app_id}"
    adb("shell", f"rm -rf {remote} && mkdir -p {remote}")
    adb("push", args.zip, f"{remote}/application.zip")
    print(adb("shell", f"ls -l {remote}/application.zip").strip())

    c = Client()
    res = c.request({"to": c.webapps, "type": "install", "appId": args.app_id}, "appId")
    print("install reply:", json.dumps(res))
    if "error" in res:
        return 1
    if args.verify:
        for a in c.apps():
            if args.app_id in (a.get("origin") or ""):
                m = a.get("manifest") or {}
                print("registered:", json.dumps(
                    {k: a.get(k) for k in
                     ("origin", "localId", "installState", "enabled", "removable",
                      "sideloaded", "manifestURL")}
                    | {"name": m.get("name"), "type": m.get("type")},
                    sort_keys=True))
    return 0


def cmd_uninstall(args):
    c = Client()
    res = c.request({"to": c.webapps, "type": "uninstall",
                     "manifestURL": args.manifest_url}, "uninstall")
    print("uninstall reply:", json.dumps(res))
    return 0 if "error" not in res else 1


def cmd_launch(args):
    c = Client()
    res = c.request({"to": c.webapps, "type": "launch",
                     "manifestURL": args.manifest_url}, "launch")
    print("launch reply:", json.dumps(res))
    return 0 if "error" not in res else 1


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("list").set_defaults(func=cmd_list)

    p = sub.add_parser("install")
    p.add_argument("app_id")
    p.add_argument("zip")
    p.add_argument("--no-verify", dest="verify", action="store_false")
    p.set_defaults(func=cmd_install)

    for name, func in (("uninstall", cmd_uninstall), ("launch", cmd_launch)):
        p = sub.add_parser(name)
        p.add_argument("manifest_url")
        p.set_defaults(func=func)

    args = ap.parse_args()
    if not os.path.exists(args.zip) if args.cmd == "install" else False:
        sys.exit(f"no such file: {args.zip}")
    sys.exit(args.func(args) or 0)


if __name__ == "__main__":
    main()
