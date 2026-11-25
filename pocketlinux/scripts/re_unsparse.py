#!/usr/bin/env python3
"""Convert an Android sparse image into a raw filesystem image (read-only input).

Usage: re_unsparse.py INPUT_SPARSE OUTPUT_RAW

Android sparse header (v1.0, little endian):
    magic u32 = 0xED26FF3A
    major/minor u16
    file_hdr_sz u16, chunk_hdr_sz u16
    blk_sz u32, total_blks u32, total_chunks u32, image_checksum u32
Chunk header: type u16, reserved u16, chunk_sz u32 (in blocks), total_sz u32.
Chunk types: 0xCAC1 raw, 0xCAC2 fill, 0xCAC3 don't-care, 0xCAC4 CRC32.
"""
import struct
import sys

MAGIC = 0xED26FF3A
RAW, FILL, DONT_CARE, CRC32 = 0xCAC1, 0xCAC2, 0xCAC3, 0xCAC4
NAMES = {RAW: "raw", FILL: "fill", DONT_CARE: "skip", CRC32: "crc32"}


def unsparse(src: str, dst: str) -> None:
    with open(src, "rb") as f, open(dst, "wb") as out:
        hdr = f.read(28)
        if len(hdr) != 28:
            raise ValueError("short sparse header")
        magic, major, minor, fhsz, chsz, blk, blks, chunks, crc = struct.unpack(
            "<IHHHHIIII", hdr
        )
        if magic != MAGIC:
            raise ValueError(f"not a sparse image: magic={magic:#x}")
        if (major, minor) != (1, 0):
            print(f"[warn] version {major}.{minor}", file=sys.stderr)
        f.seek(fhsz)
        print(f"block={blk} total_blks={blks} ({blks*blk/1048576:.1f} MiB) "
              f"chunks={chunks} hdr={fhsz}/{chsz}")

        written = 0
        stats = {}
        for i in range(chunks):
            ch = f.read(chsz)
            if len(ch) != chsz:
                raise ValueError(f"short chunk header at chunk {i}")
            typ, _, chunk_sz, total_sz = struct.unpack("<HHII", ch[:12])
            if typ not in NAMES:
                raise ValueError(f"unknown chunk type {typ:#x} at chunk {i}")
            stats[typ] = stats.get(typ, 0) + 1
            size = chunk_sz * blk
            if typ == RAW:
                data = f.read(size)
                if len(data) != size:
                    raise ValueError(f"short raw data at chunk {i}")
                out.write(data)
            elif typ == FILL:
                val = f.read(4)
                if len(val) != 4:
                    raise ValueError(f"short fill value at chunk {i}")
                # sparse fill pattern is a 32-bit little-endian value
                pattern = val * (blk // 4)
                for _ in range(chunk_sz):
                    out.write(pattern)
            elif typ == DONT_CARE:
                out.write(b"\0" * size)
            elif typ == CRC32:
                f.read(4)
                out.write(b"\0" * size)
            written += size
        got = out.tell()
        expected = blks * blk
        if got != expected:
            print(f"[warn] wrote {got} bytes, header expects {expected}", file=sys.stderr)
        print("chunks: " + ", ".join(f"{NAMES[k]}={v}" for k, v in stats.items()))


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    unsparse(sys.argv[1], sys.argv[2])
