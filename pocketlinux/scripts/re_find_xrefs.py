#!/usr/bin/env python3
"""Find ARM code references to strings in an ELF and disassemble around them.

Usage: re_find_xrefs.py ELF STRING [STRING ...]

Works by locating string bytes in the file, translating file offsets to virtual
addresses via PT_LOAD segments (or SHT_PROGBITS sections), then scanning .text
for 4-byte literal-pool values equal to each string address. Capstone is used
to disassemble a window around each hit (ARM mode by default; -t thumb for T32).
"""
import argparse
import struct
import sys

from capstone import Cs, CS_ARCH_ARM, CS_MODE_ARM, CS_MODE_THUMB
from elftools.elf.elffile import ELFFile


def offset_to_va(elf, off):
    for seg in elf.iter_segments():
        if seg["p_type"] == "PT_LOAD":
            lo, hi = seg["p_offset"], seg["p_offset"] + seg["p_filesz"]
            if lo <= off < hi:
                return seg["p_vaddr"] + (off - lo)
    for sec in elf.iter_sections():
        if sec["sh_type"] == "SHT_PROGBITS":
            lo, hi = sec["sh_offset"], sec["sh_offset"] + sec["sh_size"]
            if lo <= off < hi:
                return sec["sh_addr"] + (off - lo)
    return None


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("elf")
    ap.add_argument("strings", nargs="+")
    ap.add_argument("-t", "--thumb", action="store_true")
    ap.add_argument("-w", "--window", type=int, default=256)
    args = ap.parse_args()

    data = open(args.elf, "rb").read()
    md = Cs(CS_ARCH_ARM, CS_MODE_THUMB if args.thumb else CS_MODE_ARM)
    md.detail = False

    with open(args.elf, "rb") as f:
        elf = ELFFile(f)
        text = elf.get_section_by_name(".text")
        t_off, t_va, t_sz = text["sh_offset"], text["sh_addr"], text["sh_size"]
        code = data[t_off:t_off + t_sz]
        target_vas = {}
        for s in args.strings:
            needle = s.encode()
            start = 0
            while True:
                i = data.find(needle, start)
                if i < 0:
                    break
                va = offset_to_va(elf, i)
                if va is not None:
                    target_vas.setdefault(va, []).append((s, i))
                start = i + 1
        # literal-pool scan (ARM code uses `ldr rX, [pc,#imm]` to load a VA)
        for va, srcs in target_vas.items():
            pat = struct.pack("<I", va)
            hits = []
            pos = 0
            while True:
                j = code.find(pat, pos)
                if j < 0:
                    break
                hits.append(t_va + j)
                pos = j + 1
            print(f"\n=== {srcs} VA={va:#x} literal hits={len(hits)} ===")
            for h in hits:
                fo = t_off + (h - t_va)
                lo = max(0, fo - args.window)
                win = data[lo:fo + args.window]
                print(f"  -- literal at code VA {h:#x} --")
                for ins in md.disasm(win, t_va + lo):
                    mark = "=>" if ins.address == h else "  "
                    print(f"{mark} {ins.address:08x}  {ins.mnemonic:8s} {ins.op_str}")


if __name__ == "__main__":
    main()
