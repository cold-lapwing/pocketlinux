#!/usr/bin/env python3
"""Wrap a Qualcomm firehose programmer with a BSS-zeroing shim.

The MSM8905/MSM8909 PBL copies an ELF programmer's segments but does not zero
the `memsz - filesz` tail of a PT_LOAD segment. A programmer built for a
platform whose PBL does zero it will then read stale SRAM/DDR as its .bss and
raise a data abort during early init: the loader runs for a few seconds, USB
drops, and the phone reboots without ever reaching firehose.

This inserts a tiny ARM shim as an extra PT_LOAD segment, points e_entry at it,
and stores the .bss ranges it has to clear. The shim runs before the real entry:

    zero each [start, end) word range   ; table ends with a 0 start
    bx    real entry

Ranges inside DDR (>= 0x80000000) are skipped on purpose: DDR is not
initialised yet when the PBL hands over, so touching it would fault. The
programmer's own DDR init owns that area.

Read-only with respect to the device; the input file is never modified.

Usage: edl_wrap_bss.py <in.mbn> <out.mbn> [--entry ADDR] [--shim ADDR]
"""
import argparse
import struct
import sys

from keystone import KS_ARCH_ARM, KS_MODE_ARM, Ks

PT_LOAD = 1
DDR_BASE = 0x80000000
# IMEM above this loader family's .bss; the deauther shellcode executes from
# 0x0805C000, so the page above it is known-good executable SRAM.
DEFAULT_SHIM = 0x0805D000


def read_phdrs(data):
    phoff = struct.unpack_from("<I", data, 0x1C)[0]
    phnum = struct.unpack_from("<H", data, 0x2C)[0]
    return phoff, phnum, [
        list(struct.unpack_from("<8I", data, phoff + i * 32)) for i in range(phnum)
    ]


def bss_ranges(segments):
    ranges = []
    for p_type, _off, vaddr, _paddr, filesz, memsz, _flags, _align in segments:
        if p_type != PT_LOAD or memsz <= filesz or vaddr >= DDR_BASE:
            continue
        ranges.append((vaddr + filesz, vaddr + memsz))
    return ranges


def build_shim(shim_addr, entry, ranges):
    table = shim_addr + 14 * 4  # 14 fixed-size ARM instructions
    source = f"""
        movw r5, #{table & 0xFFFF}
        movt r5, #{table >> 16}
        mov  r8, #0
    loop:
        ldr  r6, [r5], #4
        ldr  r7, [r5], #4
        cmp  r6, #0
        beq  done
    next:
        cmp  r6, r7
        bhs  loop
        str  r8, [r6], #4
        b    next
    done:
        movw r4, #{entry & 0xFFFF}
        movt r4, #{entry >> 16}
        bx   r4
    """
    code, _ = Ks(KS_ARCH_ARM, KS_MODE_ARM).asm(source, shim_addr)
    code = bytes(code)
    if len(code) != 14 * 4:
        raise SystemExit(f"unexpected shim length {len(code)}")
    table_bytes = b"".join(struct.pack("<II", s, e) for s, e in ranges)
    return code + table_bytes + struct.pack("<II", 0, 0)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("src")
    ap.add_argument("dst")
    ap.add_argument("--entry", default=None, help="real entry (default: e_entry)")
    ap.add_argument("--shim", default=hex(DEFAULT_SHIM), help="shim load address")
    args = ap.parse_args()

    data = bytearray(open(args.src, "rb").read())
    if data[:4] != b"\x7fELF" or data[4] != 1 or data[5] != 1:
        sys.exit("not ELF32 LE")

    entry = int(args.entry, 0) if args.entry else struct.unpack_from("<I", data, 0x18)[0]
    shim_addr = int(args.shim, 0)

    phoff, phnum, segments = read_phdrs(data)
    for _t, _off, vaddr, _pa, filesz, memsz, _fl, _al in segments:
        if vaddr <= shim_addr < vaddr + max(memsz, filesz):
            sys.exit(f"shim address 0x{shim_addr:x} overlaps segment 0x{vaddr:x}")

    ranges = bss_ranges(segments)
    shim = build_shim(shim_addr, entry, ranges)

    new_phdr = phoff + phnum * 32
    first_data = min(
        (off for _t, off, _v, _p, fs, _ms, _fl, _al in segments if fs and off),
        default=len(data),
    )
    if new_phdr + 32 > first_data:
        sys.exit(f"no header slack for an extra phdr ({new_phdr + 32:#x} > {first_data:#x})")

    while len(data) % 4:
        data.append(0)
    offset = len(data)
    data += shim
    struct.pack_into(
        "<8I", data, new_phdr, PT_LOAD, offset, shim_addr, shim_addr,
        len(shim), len(shim), 7, 4,
    )
    struct.pack_into("<H", data, 0x2C, phnum + 1)
    struct.pack_into("<I", data, 0x18, shim_addr)
    open(args.dst, "wb").write(data)

    print(f"{args.dst}: entry 0x{shim_addr:08x} -> 0x{entry:08x}, "
          f"phdrs {phnum} -> {phnum + 1}, shim at file 0x{offset:x}")
    for start, end in ranges:
        print(f"  zero 0x{start:08x}..0x{end:08x} (0x{end - start:x} bytes)")


if __name__ == "__main__":
    main()
