# Environment (Phase 0)

- Date: 2026-10-18
- Host: Linux harsh 7.0.0-38-generic #38~24.04.4-Ubuntu SMP PREEMPT_DYNAMIC Mon Sep 14 16:37:11 UTC 2 (x86_64)
- Working dir: /home/harsh/projects/cyber_deck/pocketlinux
- Disk: ~223GB free (~73% used on root)

## Core tooling
Available: git, python3, file, strings, xxd, hexdump, objdump, readelf, fdisk, sgdisk, parted
Missing: python2, binwalk, unpack_bootimg, mkbootimg

## Notes
- Cross-compilation will be required for ARM target (MSM8905 is ARM-based per firmware metadata).
- binwalk/unpack_bootimg/mkbootimg are useful for firmware extraction/bootimg handling. They can be installed if/when needed; no device modification has occurred.
- Development environment is a standard Linux x86_64 host with adequate disk/RAM.
