# Boot Chain (Phase 3)

## Verified from artifacts
- Boot image format: Android bootimg (standard). Contains kernel + ramdisk, 2048-byte pages.
- Kernel cmdline indicates Android/qcom boot (androidboot.hardware=qcom, ttyHSL0 console).
- SoC: Qualcomm MSM8905/MSM8909. Typical Android boot: PBL → SBL → LK/ABL → kernel + initramfs/ramdisk.

## Inferred boot stages (hypotheses)
1. Power-on → Boot ROM (PBL) on MSM SoC
2. Secondary Bootloader (SBL)
3. Little Kernel/Apps Bootloader (LK) or ABL - loads Android bootimg
4. Kernel (from boot.img) + ramdisk → Android init / userspace

Confidence: Hypothetical; needs verification against hardware behavior and vendor docs.

## Inspection possibilities (read-only)
- boot.img can be unpacked to extract kernel zImage/Image and ramdisk (using unpack_bootimg/mkbootimg tools). Currently not installed but installable if needed.
- rawprogram_unsparse.xml reveals partition layout/order (read-only analysis safe).
- GPT files show partition table structure.

## Linux entry points
- If bootloader accepts Android bootimg, temporary boot via `fastboot boot custom-boot.img` is plausible (if fastboot mode exists and bootloader allows it). Untested.
- Alternative: EDL mode for flashing - higher risk, avoid for exploration.

## Restrictions/unknowns
- Bootloader locked/unlocked status unknown.
- Secure boot/signature verification unknown.
- Custom kernel image format requirements unknown (may need specific DTB, cmdline, base addresses).

## Recovery
- Keep stock boot.img/system intact. If testing custom bootimg via fastboot boot (temporary), it does not persist across reboot. This is the safest exploratory path if available.
- Document rollback procedure before any persistent modification.
