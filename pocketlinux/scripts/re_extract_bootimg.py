#!/usr/bin/env python3
"""Extract an Android boot image (v0) and decompile its appended device tree.

Read-only. Produces, in the output directory:
  boot_kernel      - the kernel (zImage or Image)
  boot_ramdisk     - the ramdisk (gzip cpio)
  boot_second      - the second-stage image, if present
  dtb_N.dtb        - each appended (appended-DTB / QCDT) device tree blob
  vmlinux          - the decompressed kernel, if a gzip payload is found

Usage: re_extract_bootimg.py <boot.img> <outdir>
"""
import gzip
import os
import struct
import sys
import zlib

DTB_MAGIC = b"\xd0\x0d\xfe\xed"


def align(n, page):
    return (n + page - 1) // page * page


def main(argv):
    if len(argv) < 3:
        raise SystemExit(__doc__)
    boot, outdir = argv[1], argv[2]
    os.makedirs(outdir, exist_ok=True)
    d = open(boot, "rb").read()

    if d[:8] != b"ANDROID!":
        raise SystemExit("not an Android boot image: %r" % d[:8])
    ks, ka, rs, ra, ss, sa, ta, ps, dt = struct.unpack("<9I", d[8:44])
    print("kernel=%d ramdisk=%d second=%d page=%d dt=%d" % (ks, rs, ss, ps, dt))

    off = ps
    ker = d[off:off + ks]; off += align(ks, ps)
    rds = d[off:off + rs]; off += align(rs, ps)
    sec = d[off:off + ss] if ss else b""
    off += align(ss, ps)
    dtb = d[off:off + dt] if dt else b""

    open(os.path.join(outdir, "boot_kernel"), "wb").write(ker)
    open(os.path.join(outdir, "boot_ramdisk"), "wb").write(rds)
    if sec:
        open(os.path.join(outdir, "boot_second"), "wb").write(sec)
    if dtb:
        open(os.path.join(outdir, "dtb_0.dtb"), "wb").write(dtb)
        print("separate dt image: %d bytes" % len(dtb))

    # appended DTBs inside the kernel (Qualcomm appends the DTB to the zImage)
    n = 0
    i = 0
    while True:
        j = ker.find(DTB_MAGIC, i)
        if j < 0:
            break
        if j + 8 <= len(ker):
            tot = struct.unpack(">I", ker[j + 4:j + 8])[0]
            if 1000 < tot <= len(ker) - j:
                open(os.path.join(outdir, "dtb_%d.dtb" % n), "wb").write(ker[j:j + tot])
                print("appended dtb_%d: offset %d size %d" % (n, j, tot))
                n += 1
                i = j + tot
                continue
        i = j + 1

    # decompress a gzip kernel payload (zImage) to recover vmlinux/config strings
    gz = ker.find(b"\x1f\x8b\x08")
    if gz >= 0:
        try:
            o = zlib.decompressobj(31)
            out = o.decompress(ker[gz:]) + o.flush()
            if len(out) > 100000:
                open(os.path.join(outdir, "vmlinux"), "wb").write(out)
                print("vmlinux: %d bytes (gzip payload at %d)" % (len(out), gz))
        except Exception as e:  # noqa
            print("kernel gzip decompress failed:", e)

    # kernel embedded config (IKCFG_ST .. IKCFG_ED)
    vp = os.path.join(outdir, "vmlinux")
    if os.path.exists(vp):
        v = open(vp, "rb").read()
        a, b = v.find(b"IKCFG_ST"), v.find(b"IKCFG_ED")
        if 0 <= a < b:
            try:
                cfg = zlib.decompress(v[a + 8:b], 31)
                open(os.path.join(outdir, "kernel.config"), "wb").write(cfg)
                print("kernel.config: %d bytes" % len(cfg))
            except Exception as e:  # noqa
                print("ikconfig decode failed:", e)


if __name__ == "__main__":
    main(sys.argv)
