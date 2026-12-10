#!/usr/bin/env python3
"""Parse a Qualcomm/MSM UEFI GPT image (gpt_main0.bin) into a partition table.

Read-only. Takes an optional --data-start (LBA) for a partition image placed
right after the GPT, used to infer physical sector positions when the GPT in the
bundle was produced against an offset.

Usage: re_parse_gpt.py gpt_main0.bin [--markdown]
"""
import struct
import sys

GUID_LE = "little"
_SECTOR = 512


def guid_to_str(b: bytes) -> str:
    # UEFI mixed-endian GUID
    d1, d2, d3 = struct.unpack("<IHH", b[:8])
    d4 = b[8:10]
    d5 = b[10:16]
    return "%08x-%04x-%04x-%s-%s" % (
        d1, d2, d3, d4.hex(), d5.hex(),
    )


# Convenience: known Android/Qualcomm partition type GUIDs
KNOWN_TYPES = {
    "efi": "C12A7328-F81F-11D2-BA4B-00A0C93EC93B",
    "android_meta": "19A710A2-B3CA-11E4-B026-10604B889DCF",
    "android_ext": "193D1EA4-B3CA-11E4-B075-10604B889DCF",
    "linux_fs": "0FC63DAF-8483-4772-8E79-3D69D8477DE4",
    "qcom": "00000000-0000-0000-0000-000000000000",
}


def parse(path: str):
    data = open(path, "rb").read()
    # GPT header at LBA1 (offset 512)
    hdr = data[_SECTOR:_SECTOR + 92]
    sig = hdr[:8]
    if sig != b"EFI PART":
        raise SystemExit("no EFI PART signature at LBA1; got %r" % sig)
    (rev,) = struct.unpack("<I", hdr[8:12])
    (hsize,) = struct.unpack("<I", hdr[12:16])
    (hcrc,) = struct.unpack("<I", hdr[16:20])
    _res = hdr[20:24]
    cur_lba, bak_lba, first_use, last_use = struct.unpack("<QQQQ", hdr[24:56])
    disk_guid = guid_to_str(hdr[56:72])
    part_lba, num_part, part_size, part_crc = struct.unpack("<QIII", hdr[72:92])
    print("# GPT: %s" % path)
    print("- revision: 0x%08x  header_size: %d" % (rev, hsize))
    print("- current LBA: %d  backup LBA: %d" % (cur_lba, bak_lba))
    print("- usable LBAs: %d..%d" % (first_use, last_use))
    print("- disk GUID: %s" % disk_guid)
    print("- partition entries: %d x %d bytes at LBA %d" % (num_part, part_size, part_lba))
    print("- total sectors (est): %d (%d GiB)" % (last_use + 34, (last_use * _SECTOR) >> 30))
    print()
    entries = []
    base = part_lba * _SECTOR
    for i in range(num_part):
        e = data[base + i * part_size: base + i * part_size + part_size]
        if len(e) < 128:
            break
        type_guid = guid_to_str(e[:16])
        if type_guid == "00000000-0000-0000-0000-000000000000":
            continue
        uniq = guid_to_str(e[16:32])
        first, last = struct.unpack("<QQ", e[32:48])
        (attrs,) = struct.unpack("<Q", e[48:56])
        name = e[56:128].decode("utf-16-le", "replace").rstrip("\x00")
        entries.append((i, name, type_guid, uniq, first, last, attrs))
    print("| # | Name | Start LBA | End LBA | Sectors | Size | Attributes | Type GUID |")
    print("|---|------|-----------|---------|---------|------|------------|-----------|")
    for i, name, tg, ug, first, last, attrs in entries:
        secs = last - first + 1
        size_mb = secs * _SECTOR / (1024 * 1024)
        print(
            "| %d | %s | %d | %d | %d | %.1f MiB | 0x%x | %s |"
            % (i, name, first, last, secs, size_mb, attrs, tg)
        )
    print()
    print("Total partitions: %d" % len(entries))
    return entries


if __name__ == "__main__":
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    parse(sys.argv[1])
