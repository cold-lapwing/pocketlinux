# Artifacts (Phase 2)

## Original bundle
Path: /home/harsh/projects/cyber_deck/LYF-F300B-001-01-54-100521_RepairMyMobile/
Acquisition: Local extract (provided). Untouched originals preserved in git (committed as-is).

## SHA-256 hashes (key artifacts)
- LINUX/android/out/target/product/msm8909_512/boot.img: 3b83bdbece071df5329dca7b2ae9b96e1a993920ca887f4148e907f11552bb00
- common/build/bin/asic/NON-HLOS.bin: 15e4390c6be7f1a36aae93ab86e92c87deab288477ba49bf6522f0a3fa6eb90f
- common/build/bin/asic/sparse_images/system_1.img: 1e4d4d71791313be43bbd2b812c750e01c93ab55830c8420c9128f0cd3de75b1

## Contents (notable)
- boot.img (Android bootimg): kernel+ramdisk, page 2048, cmdline as documented.
- NON-HLOS.bin (FAT16): modem/DSP firmware.
- Sparse system images (system_*.img), cache_*.img, persist_1.img
- GPT: gpt_both0.bin
- Partition XML: rawprogram_unsparse.xml, patch0.xml

## Notes
- Analysis outputs will be kept in pocketlinux/build/ and docs/, separate from originals.
- No credentials/personal data identified in these firmware images from inspection; originals treated as proprietary.
