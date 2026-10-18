# Compatibility (Phase 1)

## SoC and kernel
- MSM8905/MSM8909: Qualcomm Snapdragon 205. Cortex-A7 (ARMv7-A, 32-bit).
- Mainline Linux support for MSM8909 exists in limited form; device-specific drivers vary. PostmarketOS has ports for some MSM8909 devices (e.g. Quectel EG25-based or specific boards), but F300B is a Jio-branded feature phone - no obvious mainline device tree match yet.
- Vendor kernel (LF.BR.1.2.8.c2) is Android-based (3.10-ish era typical for Lollipop/MSM8909). If available, adapting vendor kernel is often easier than mainline bring-up for obscure feature phones.

## Bananian comparison
- Bananian targets Nokia 8110 4G (Qualcomm MSM8905 variant in some models) and provides Debian userspace + kernel integration. Architecture is similar (MSM8905), but board, panel, keyboard, DT are different. Cannot copy DT/config blindly.
- Bananian's approach (Debian rootfs + custom kernel/boot components) is a useful reference for userspace/bootstrap strategy.

## Boot path viability (untested)
Hypotheses:
1. If bootloader accepts Android bootimg, we can test a custom kernel+ramdisk without flashing system partitions (fastboot boot or equivalent). This is the lowest-risk path for initial bring-up.
2. EDL (Emergency Download Mode) may allow flashing but is higher risk; avoid unless necessary.
3. Recovery/download modes unknown. Need physical inspection of device buttons/USB behavior.

Blocking unknowns:
- Bootloader state (locked/unlocked)? Unknown.
- Whether Jio has secure boot enabled. Unknown.
- Custom bootimg signature/verification. Unknown.

Recommendation: Treat feasibility as UNKNOWN until we can test booting a known-safe kernel image or find vendor sources/DT.
