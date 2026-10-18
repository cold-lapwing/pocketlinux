# Firmware Analysis (Phase 3)

## Read-only analysis performed
- Inspected contents.xml for build metadata, chipid (msm8905), product (MSM8905.LF.1.3.1).
- Identified partition images (sparse), GPT, rawprogram files.
- boot.img: Android bootimg format confirmed (file + metadata).
- NON-HLOS.bin: FAT16 containing non-HLOS firmware.

## Next analysis (safe, host-only)
1. Unpack boot.img to extract kernel and ramdisk (requires unpack_bootimg or manual parsing). Can do after installing tools.
2. Parse rawprogram_unsparse.xml to map partition names/offsets (human-readable). Useful for understanding layout.
3. Examine strings/kernel version from extracted kernel if possible.
4. Look for device tree blobs in kernel/boot components.
5. Search for board name/DT references in extracted ramdisk/init scripts.

## Tools needed
- unpack_bootimg (Android SDK tools, or standalone python scripts) - can install.
- abootimg, magiskboot - alternatives. Also Android platform tools not required.
