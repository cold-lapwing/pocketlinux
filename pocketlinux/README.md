# PocketLinux (WIP)

Debian-based, keyboard-first Linux for the JioPhone F300B (MSM8905/MSM8909), inspired by Bananian.

## Status
Phase 0-4 (environment, hardware, firmware acquisition, analysis, feasibility): Initial documentation complete. No hardware modifications attempted.

## Key findings
- SoC: Qualcomm MSM8905/MSM8909 (ARMv7-A, 32-bit). Product MSM8905.LF.1.3.1, Android LF build.
- Boot format: Android bootimg (kernel+ramdisk), console on ttyHSL0.
- Firmware bundle analyzed (originals preserved). Hashes in docs/ARTIFACTS.md.
- Feasibility: UNKNOWN pending vendor kernel source/DT and bootloader constraints.
- Approach: Prefer adapting vendor kernel (LF.BR.1.2.8.c2) if source available; fall back to mainline with new DT if needed.

## Quick start
```bash
cd pocketlinux
./scripts/check-environment.sh
```

## Docs
See docs/ for ENVIRONMENT, HARDWARE, COMPATIBILITY, FIRMWARE_ACQUISITION, ARTIFACTS, BOOT_CHAIN, FIRMWARE_ANALYSIS, FEASIBILITY, ARCHITECTURE.

## Safety
- Read-only investigation first. No device flashing/writing.
- Evidence before assumptions; unknowns documented.
- All operations follow plan.md principles.
