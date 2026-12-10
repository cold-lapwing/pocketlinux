#!/usr/bin/env python3
"""Static analysis helper for ARM LK/aboot and other ELF 'mbn' images.

Uses pyelftools (segments) + capstone (ARM disassembly). Read-only.

Subcommands:
  strings  <file> [minlen]            list strings with virtual addresses
  table    <file>                     find {char *name; codeptr fn} pointer tables
  xref     <file> <hexvaddr>          find code/data references to a vaddr
  dis      <file> <hexvaddr> [n]      disassemble n instructions at vaddr

Note: Qualcomm .mbn images are ELF EXEC with no section headers, only program
headers. Addresses are virtual addresses from the LOAD segments.
"""
import struct
import sys
from elftools.elf.elffile import ELFFile
import capstone


def load(path):
    f = ELFFile(open(path, "rb"))
    segs = []
    for ph in f.iter_segments():
        if ph["p_type"] != "PT_LOAD":
            continue
        va = ph["p_vaddr"]
        sz = ph["p_filesz"]
        off = ph["p_offset"]
        segs.append((va, off, sz, ph["p_flags"]))
    blob = open(path, "rb").read()
    return blob, segs


def va2off(segs, va):
    for sva, off, sz, _ in segs:
        if sva <= va < sva + sz:
            return off + (va - sva)
    return None


def off2va(segs, off):
    for sva, soff, sz, _ in segs:
        if soff <= off < soff + sz:
            return sva + (off - soff)
    return None


def is_code(segs, va):
    for sva, off, sz, fl in segs:
        if sva <= va < sva + sz:
            return bool(fl & 1)  # PF_X
    return False


def is_data(segs, va):
    for sva, off, sz, fl in segs:
        if sva <= va < sva + sz:
            return True
    return False


def read_va(blob, segs, va, n):
    off = va2off(segs, va)
    if off is None:
        return None
    return blob[off:off + n]


def r32(blob, segs, va):
    b = read_va(blob, segs, va, 4)
    return struct.unpack("<I", b)[0] if b and len(b) == 4 else None


def cstr(blob, segs, va, maxlen=64):
    off = va2off(segs, va)
    if off is None:
        return None
    end = blob.find(b"\x00", off, off + maxlen)
    if end < 0:
        return None
    s = blob[off:end]
    if all(32 <= c < 127 for c in s) and len(s) >= 1:
        return s.decode()
    return None


def cmd_strings(args):
    path = args[0]
    minlen = int(args[1]) if len(args) > 1 else 4
    blob, segs = load(path)
    for sva, off, sz, fl in segs:
        if fl & 1:
            continue  # skip executable segments for strings
        data = blob[off:off + sz]
        cur = b""
        start = 0
        for i, ch in enumerate(data):
            if 32 <= ch < 127:
                if not cur:
                    start = i
                cur += bytes([ch])
            else:
                if len(cur) >= minlen:
                    print("0x%08x  %s" % (sva + start, cur.decode()))
                cur = b""
        if len(cur) >= minlen:
            print("0x%08x  %s" % (sva + start, cur.decode()))


def cmd_table(args):
    """Find (name_ptr, fn_ptr) pairs where name_ptr -> rodata string and
    fn_ptr -> executable code. Prints candidate command tables."""
    path = args[0]
    blob, segs = load(path)
    hits = []
    for off in range(0, len(blob) - 8, 4):
        va = off2va(segs, off)
        if va is None:
            continue
        nptr, fptr = struct.unpack("<II", blob[off:off + 8])
        if not (is_data(segs, nptr) and is_code(segs, fptr)):
            continue
        name = cstr(blob, segs, nptr, 32)
        if name is None:
            continue
        # require name to be a plausible command token
        if not name.replace("-", "").replace("_", "").isalnum():
            continue
        if not (2 <= len(name) <= 24):
            continue
        hits.append((va, name, fptr))
    # group consecutive entries (tables are contiguous, stride 8 or 16)
    for va, name, fptr in hits:
        print("0x%08x  %-24s -> 0x%08x" % (va, name, fptr))
    print("\n# %d candidate entries" % len(hits))


def cmd_xref(args):
    path, target = args[0], int(args[1], 16)
    blob, segs = load(path)
    for off in range(0, len(blob) - 4, 4):
        val = struct.unpack("<I", blob[off:off + 4])[0]
        if val == target:
            va = off2va(segs, off)
            print("xref at 0x%08x (code=%s)" % (va, is_code(segs, va)))


def disasm_at(blob, segs, va, count, out=sys.stdout):
    off = va2off(segs, va)
    if off is None:
        print("vaddr 0x%08x not mapped" % va)
        return
    md = capstone.Cs(capstone.CS_ARCH_ARM, capstone.CS_MODE_ARM)
    md.detail = True
    for insn in md.disasm(blob[off:off + count * 4], va):
        line = "0x%08x  %-8s %s" % (insn.address, insn.mnemonic, insn.op_str)
        # annotate branch targets that land on strings
        if insn.mnemonic.startswith("b") or insn.mnemonic in ("blx", "bx"):
            try:
                tgt = insn.operands[0].imm
                s = cstr(blob, segs, tgt, 48)
                if s:
                    line += "   ; \"%s\"" % s
            except Exception:
                pass
        # annotate PC-relative literal loads: ldr rX, [pc, #imm]
        if insn.mnemonic == "ldr":
            for op in insn.operands:
                if op.type == capstone.arm.ARM_OP_MEM and \
                        op.mem.base == capstone.arm.ARM_REG_PC:
                    lit = insn.address + 8 + op.mem.disp
                    val = r32(blob, segs, lit)
                    if val is not None:
                        s = cstr(blob, segs, val, 48)
                        line += "   ; lit[0x%08x]=0x%08x" % (lit, val)
                        if s:
                            line += " \"%s\"" % s
        print(line, file=out)


def cmd_dis(args):
    path, va = args[0], int(args[1], 16)
    count = int(args[2]) if len(args) > 2 else 40
    blob, segs = load(path)
    # resolve literal-pool loads to strings for annotation
    disasm_at(blob, segs, va, count)


def cmd_litref(args):
    """Find every ldr rX,[pc,#imm] whose literal value == the given vaddr."""
    path, target = args[0], int(args[1], 16)
    blob, segs = load(path)
    md = capstone.Cs(capstone.CS_ARCH_ARM, capstone.CS_MODE_ARM)
    md.detail = True
    for sva, off, sz, fl in segs:
        if not (fl & 1):
            continue
        for insn in md.disasm(blob[off:off + sz], sva):
            if insn.mnemonic != "ldr":
                continue
            for op in insn.operands:
                if op.type == capstone.arm.ARM_OP_MEM and \
                        op.mem.base == capstone.arm.ARM_REG_PC:
                    lit = insn.address + 8 + op.mem.disp
                    val = r32(blob, segs, lit)
                    if val == target:
                        print("ref @ 0x%08x : %s %s  (lit 0x%08x)"
                              % (insn.address, insn.mnemonic, insn.op_str, lit))


if __name__ == "__main__":
    cmds = {
        "strings": cmd_strings,
        "table": cmd_table,
        "xref": cmd_xref,
        "dis": cmd_dis,
        "litref": cmd_litref,
    }
    if len(sys.argv) < 2 or sys.argv[1] not in cmds:
        raise SystemExit(__doc__)
    cmds[sys.argv[1]](sys.argv[2:])
