#!/usr/bin/env python3
"""Summarize a Qualcomm boot-chain image (.mbn) statically.

Read-only. For each file given, print:
  - file size and ELF machine/type (if ELF)
  - QC_IMAGE_VERSION_STRING / OEM_IMAGE_VERSION_STRING (if embedded)
  - the certificate/root-CA identity strings (SW_ID / OEM_ID / DEBUG / CN)
  - a note when a matching .../unsigned/... sibling exists (signature delta)

Usage: re_summarize_mbn.py <image.mbn> [image2.mbn ...]
"""
import os
import re
import struct
import sys

VERSION_RE = {
    "QC": re.compile(rb"QC_IMAGE_VERSION_STRING=([\x20-\x7e]+)"),
    "OEM": re.compile(rb"OEM_IMAGE_VERSION_STRING=([\x20-\x7e]+)"),
}
ID_RE = re.compile(rb"([0-9A-F]{2}) ([0-9A-F]{16}) (SW_ID|OEM_ID|DEBUG|MODEL_ID)")
CN_RE = re.compile(rb"(QPSA[^\x00]{0,60}|QCT Root CA[0-9]?|Generated Test Root CA[0-9]?)")


def strings(b, n=5):
    out, cur = [], bytearray()
    for c in b:
        if 32 <= c < 127:
            cur.append(c)
        else:
            if len(cur) >= n:
                out.append(bytes(cur))
            cur = bytearray()
    if len(cur) >= n:
        out.append(bytes(cur))
    return out


def elf_info(b):
    if b[:4] != b"\x7fELF":
        return "not an ELF"
    ei_class, ei_data, _, _, _, ei_osabi = struct.unpack("6B", b[4:10])
    machine = struct.unpack_from("<H", b, 18)[0]
    names = {0x28: "ARM"}
    return "ELF%d %s machine=0x%x" % (32 if ei_class == 1 else 64,
                                      "LSB" if ei_data == 1 else "MSB",
                                      machine)


def unsigned_sibling(path):
    d, f = os.path.split(path)
    cand = os.path.join(d, "unsigned", f)
    return cand if os.path.exists(cand) else None


def main(argv):
    for path in argv[1:]:
        b = open(path, "rb").read()
        print("### %s  (%d bytes)" % (path, len(b)))
        print("    %s" % elf_info(b))
        ss = strings(b)
        for k, rx in VERSION_RE.items():
            for s in ss:
                m = rx.search(s)
                if m:
                    print("    %s_IMAGE_VERSION_STRING = %s" % (k, m.group(1).decode()))
                    break
        ids = set()
        for s in ss:
            m = ID_RE.search(s)
            if m:
                ids.add("%s=0x%s (field %s)" % (m.group(3).decode(),
                                                m.group(2).decode(),
                                                m.group(1).decode()))
        for i in sorted(ids):
            print("    " + i)
        cns = set()
        for s in ss:
            for m in CN_RE.finditer(s):
                cns.add(m.group(1).decode())
        cns = {c for c in cns if len(c) > 8}
        for c in sorted(cns)[:6]:
            print("    root/CA CN: %s" % c)
        sib = unsigned_sibling(path)
        if sib:
            d = len(b) - os.path.getsize(sib)
            print("    unsigned sibling delta = %d bytes" % d)
        print()


if __name__ == "__main__":
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    main(sys.argv)
