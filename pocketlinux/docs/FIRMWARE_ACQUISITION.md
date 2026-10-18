# Firmware Acquisition Plan (Phase 2)

## Current state
We have a complete firmware bundle extracted locally:
- Path: /home/harsh/projects/cyber_deck/LYF-F300B-001-01-54-100521_RepairMyMobile/
- Contents include: boot.img, NON-HLOS.bin, sparse_images/*.img, gpt_both0.bin, rawprogram_unsparse.xml, patch0.xml, common/LINUX trees.

This appears to be a full firmware package (QPST/fastboot style). Provenance: local extract; hash manifest to be created.

## Acquisition order (per plan)
A. Existing OS interfaces with authorized read access - N/A if not connected to live device.
B. Official firmware-update packages or publicly available source archives - search for "JioPhone F300B firmware" / build IDs.
C. Documented bootloader/recovery/download modes - investigate if device available.
D. Hardware-level readout - only if software methods fail and hardware available; not planned now.

## Safe practices
- Keep original bundle untouched; work on copies in build/analysis dirs.
- Compute SHA-256 for all images/binaries.
- Do not execute firmware binaries.
- Do not flash/write to device partitions.
- Separate analysis outputs from originals.
