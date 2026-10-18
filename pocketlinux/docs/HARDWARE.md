# Hardware (Phase 1)

## Known from firmware metadata
- Product: MSM8905.LF.1.3.1 (from contents.xml)
- Chipset: MSM8905 (Qualcomm Snapdragon 205/MSM8905 family, ARM Cortex-A7)
- HLOS: LF (Lollipop/Froyo-era naming in this build; build string suggests Android Lollipop-based LF.BR.1.2.8.c2)
- Build IDs:
  - common: MSM8905.LF.1.3.1-13132-STD.PROD-1.334210.2.345022.1
  - apps (LINUX): LF.BR.1.2.8.c2-14300-8x09.0-1.334210.1.345022.1

## From boot.img
- Format: Android bootimg (kernel + ramdisk)
- Page size: 2048 bytes
- Kernel cmdline: console=ttyHSL0,115200,n8 androidboot.console=ttyHSL0 androidboot.hardware=qcom msm_rtb.filter=0x237 ehci-hcd.park=3 ...
- Target: msm8909_512 product (Qualcomm MSM8909 variant; often paired with MSM8905 modem)
- Boot console: ttyHSL0 (Qualcomm's High-Speed UART/serial console, common on MSM SoCs)

## From NON-HLOS.bin
- FAT16 filesystem (DOS/MBR boot sector, FAT16). Contains non-HLOS firmware components (modem, DSP, etc., typical for Qualcomm).

## Observed partition images (sparse)
Sparse Android images present: system_1..system_13, cache_1..cache_3, persist_1.img (others may exist). GPT files: gpt_both0.bin.

## Verified facts
1. SoC family: Qualcomm MSM8905/MSM8909 (ARM Cortex-A7, 32-bit). Architecture: ARMv7-A (inferred).
2. Runs Android Lollipop-era build (LF.BR.1.2.8.c2). HLOS type LF.
3. Boot format is standard Android bootimg (kernel+ramdisk). Bootloader expects Android bootimg format.
4. Console on ttyHSL0 at 115200n8 (hardware serial likely available; useful for bring-up).
5. Firmware bundle contains modem (NON-HLOS.bin FAT16) and Android system images.

## Hypotheses (to verify)
- Bootloader: likely Qualcomm's LK (Little Kernel) or proprietary; Android bootimg suggests standard Android boot flow.
- Storage: eMMC (common for MSM8905 devices). Sparse images + GPT indicate standard eMMC layout.
- Display/keyboard: JioPhone F300B is a feature phone with physical QWERTY keyboard; display is likely MIPI/parallel LCD. Exact panel/driver unknown without DT/kernel source.
- RAM: 512MB (msm8909_512 product name) - matches typical F300B config.

## Unknowns (high priority)
- Exact bootloader unlock/recovery mode (fastboot/EDL?) and whether custom bootimg can be loaded without permanent flash.
- Device tree source for this exact board (board ID, panel, keyboard).
- Kernel source matching build_id LF.BR.1.2.8.c2 / MSM8905.LF.1.3.1-13132. Vendor may have released kernel; need to locate.
- Keyboard controller interface (I2C/Matrix). Bananian targets Nokia 8110 4G (different SoC); not directly portable.
- Partition layout details (rawprogram_unsparse.xml/patch0.xml) - safe to inspect without writing to device.

## Sources
- Extracted firmware bundle (local): contents.xml, boot.img, NON-HLOS.bin, sparse_images/*, gpt_both0.bin
- Build strings from contents.xml
- Android bootimg header via `file`

Confidence: Medium for SoC/architecture; Low for peripherals/bootloader constraints.
