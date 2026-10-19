# F300B Reverse-Engineering Report

- Date: 2026-10-19
- Scope: **static, read-only** reverse engineering of the firmware bundle
  `LYF-F300B-001-01-54-100521_RepairMyMobile/` (JioPhone 2, F300B).
- Rule: no flashing, erasing, unlocking, exploiting, or writing to any device
  partition. Everything here is derived from files already on disk.
- Evidence labels: **[VERIFIED]** observed in an artifact; **[INFERRED]** reasoned
  from verified facts; **[UNKNOWN]** not yet determined.

Tooling used (all locally reproducible; see `pocketlinux/scripts/`):

| Tool | Version / source | Purpose |
| --- | --- | --- |
| `dtc` | 1.7.0 (extracted from `device-tree-compiler` .deb, no root) | decompile appended DTB -> DTS |
| `capstone` | 5.0.7 (venv) | ARM disassembly |
| `pyelftools` | venv | ELF program-header parsing |
| `7z` | 23.01 | FAT16 (NON-HLOS) listing |
| `rtk` | 1.0.1 | token-optimized command output |

---

## 1. Analyzed artifacts (SHA-256)

| Artifact | Size | SHA-256 |
| --- | --- | --- |
| `LINUX/android/out/.../boot.img` | 7,518,208 | `3b83bdbece071df5329dca7b2ae9b96e1a993920ca887f4148e907f11552bb00` |
| `LINUX/android/out/.../emmc_appsboot.mbn` (LK) | 660,092 | `caac8ceb3b54929ac965dabe8de9f60e25def64718374aceb611c66c4f4eed78` |
| `boot_images/build/ms/bin/8909/emmc/prog_emmc_firehose_8909_ddr.mbn` | 286,732 | `0ba9a7893c36a309aefab5eb235437a8567e070bb99a2e261e3a161e41f8d3f1` |
| `common/build/gpt_main0.bin` | — | `c83dae29c578929d150262116a0258f01c92481a39e231085fd9c654f0504aba` |
| `common/build/bin/asic/NON-HLOS.bin` | 53,200,384 | `15e4390c6be7f1a36aae93ab86e92c87deab288477ba49bf6522f0a3fa6eb90f` |
| extracted DTB (`dtb_0.dtb`) | 151,802 | `1cb4d561591bee63c0d0a6f81bbbcd5455423b4c568cfbf511412b832b645ea6` |
| decompressed `vmlinux` | 13,795,100 | `fc3b5cfb213fe20ccb5a0070415de690a2f761ba1c82a94bed7041c8204cb554` |
| decompiled DTS (`re/f300b.dts`) | 205,542 | `b036a0adf8dd6cd73c3d03b1c0e719f605bdddf8468f937e19bec0bda6cb5415` |

Generated, reviewable artifacts live in `pocketlinux/re/`:
`f300b.dts`, `KEYMAP.md`, `PARTITION_TABLE.md`, `kernel.config`, `NON-HLOS.txt`,
`aboot_strings.txt`, `aboot_cmdtable.txt`, `aboot_security_xrefs.txt`.

---

## 2. Reproducible method

```bash
# 1. Android boot image -> kernel, ramdisk, appended DTB
python3 scripts/re_extract_bootimg.py boot.img out/       # (see scripts/)
# 2. Device tree -> DTS
dtc -I dtb -O dts -o re/f300b.dts out/dtb_0.dtb
# 3. Partition table
python3 scripts/re_parse_gpt.py common/build/gpt_main0.bin
# 4. Keyboard matrix -> named keys
python3 scripts/re_decode_keymap.py "<linux,keymap cells>"
# 5. ELF (LK/aboot, firehose) analysis
python3 scripts/re_analyze_elf.py strings|table|litref|xref|dis <file> ...
# 6. Kernel embedded config
#    search decompressed vmlinux for IKCFG_ST/IKCFG_ED, gunzip the middle
```

---

## 3. Board identity (device tree)

**[VERIFIED]** Decompiled DTB root properties:

```
model              = "Qualcomm Technologies, Inc. MSM8905 QRD SKUB"
compatible         = "qcom,msm8909-qrd", "qcom,msm8909", "qcom,qrd"
qcom,msm-id        = <0x14b 0x00>          # 331 -> MSM8909 family
qcom,pmic-id       = <0x1000d 0 0 0>       # PM8909
qcom,board-id      = <0x1000b 0x100>       # board 0x1000B, subtype 0x100 (256)
```

Combined with the bootloader string `F300B_Ceres_V0..V3` and `F310B_CeresP2_V0..V3`
(the internal board codenames), the F300B is a **MSM8905 "QRD SKUB" platform on a
"Ceres" board**. The DT itself does not name the product; the product match is
done by `qcom,board-id`/`qcom,msm-id` at boot. **[VERIFIED]**

### Memory
`/memory` `reg = <0x0 0x0 0x0 0x0>` — the actual size is filled in at boot by the
bootloader, so the DTB does not state total RAM. Reserved contiguous regions are
declared (modem, ADSP, audio, venus, splash, `external_image__region` at
`0x87900000`). Product name `msm8909_512` and the ramdisk `zram` swap size
(150 MiB) are consistent with **512 MB RAM**. **[INFERRED]**

---

## 4. Peripherals (device tree)

### 4.1 Display — ILI9342C QVGA SPI panel **[VERIFIED]**
Node `qcom,mdss_spi_ares_ili9342c_qvga_cmd` inside `qcom,mdss_spi` (client on
`spi@78b9000` = BLSP QUP5):

```
panel-name = "ares ili9342 yihua qvga command mode spi panel"
width = 0x140 (320)  height = 0xf0 (240)   bpp = 0x10 (16)   framerate = 0x1e (30 fps)
backlight = bl_ctrl_pwm (PMIC PWM), pwm-gpio = <0x8c 0x02>
cont-splash-enabled
on-command = [00 04 c8 ff 93 42 ... 00 01 29 00 01 2c]   # real ILI9342 init sequence
```

This is a **320x240 landscape QVGA SPI panel** driven by the MDSS SPI path — the
single most important display bring-up fact for any custom OS. **[VERIFIED]**

LK (bootloader) additionally carries a panel table listing the candidates it can
drive, recovered from its referenced-string table **[VERIFIED]**:
`qcom,mdss_spi_ares_ili9342c_qvga_cmd`,
`qcom,mdss_spi_ares_ili9342c_yihua_qvga_cmd`,
`qcom,mdss_spi_ares_ili9342c_ivo_qvga_cmd`,
`qcom,mdss_spi_st7789v2_qvga_cmd`, `qcom,mdss_spi_gc9305_qvga_cmd`, plus many
DSI panels (hx8394*, st7701, etc.). The active one is selected by
`androidboot.panelname=` / the DT node.

### 4.2 Keyboard — 7x7 GPIO matrix **[VERIFIED]**
Node `matrix_keypad@0` (`compatible = "gpio-matrix-keypad"`):

```
row-gpios = <&tlmm 0x3a> <0x41> <0x24> <0x5e> <0x5f> <0x60> <0x61>   # 58,65,36,94,95,96,97
col-gpios = <&tlmm 0x06> <0x07> <0x34> <0x38> <0x0f> <0x0e> <0x0c>   # 6,7,52,56,15,14,12
debounce-delay-ms = 5 ; col-scan-delay-us = 2 ; linux,wakeup
```

Full decoded keymap (`re/KEYMAP.md`), cell format `row<<24 | col<<16 | keycode`:

| row | col | code | key | row | col | code | key |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 0 | 0 | 169 | PHONE | 3 | 3 | 33 | F |
| 0 | 1 | 183 | F13 | 3 | 4 | 34 | G |
| 0 | 2 | 105 | LEFT | 3 | 5 | 35 | H |
| 0 | 3 | 103 | UP | 3 | 6 | 36 | J |
| 0 | 4 | 102 | HOME | 4 | 0 | 222 | ALTERASE |
| 0 | 5 | 106 | RIGHT | 4 | 1 | 44 | Z |
| 0 | 6 | 185 | F15 | 4 | 2 | 45 | X |
| 1 | 2 | 184 | F14 | 4 | 3 | 46 | C |
| 1 | 4 | 108 | DOWN | 4 | 4 | 47 | V |
| 1 | 6 | 0x20a | (vendor) | 4 | 5 | 48 | B |
| 2 | 0 | 16 | Q | 4 | 6 | 49 | N |
| 2 | 1 | 17 | W | 5 | 0 | 58 | CAPSLOCK |
| 2 | 2 | 18 | E | 5 | 1 | 11 | 0 |
| 2 | 3 | 19 | R | 5 | 2 | 57 | SPACE |
| 2 | 4 | 20 | T | 5 | 3 | 187 | F17 |
| 2 | 5 | 21 | Y | 5 | 4 | 176 | EDIT |
| 2 | 6 | 22 | U | 5 | 5 | 194 | F24 |
| 3 | 0 | 30 | A | 5 | 6 | 50 | M |
| 3 | 1 | 31 | S | 6 | 0 | 23 | I |
| 3 | 2 | 32 | D | 6 | 1 | 24 | O |
| | | | | 6 | 2 | 25 | P |
| | | | | 6 | 3 | 37 | K |
| | | | | 6 | 4 | 38 | L |
| | | | | 6 | 5 | 111 | DELETE |
| | | | | 6 | 6 | 28 | ENTER |

**45 defined keys in a 7x7 (49-position) matrix.** Notable: 26 letters, a
`0` digit, SPACE/ENTER/DELETE/CAPSLOCK/EDIT/ALTERASE/PHONE, four-way navigation,
HOME, and five F-keys (F13/F14/F15/F17/F24) — the F-keys are what KaiOS/feature
phones commonly use for soft keys (camera, volume, "Jio", etc.). Only digit `0` is
in this matrix; **digits 1–9 are not present here** (see 4.3).

### 4.3 Second key device — AW9523 I2C expander **[VERIFIED / ambiguity]**
`aw9523@58` on `i2c@78b5000` (i2c1), `compatible = "qcom,aw9523-keys"`:
`reset-gpio = <&tlmm 0x63>` (99), `irq-gpio = <&tlmm 0x61>` (97).

**Ambiguity/note:** the AW9523 IRQ GPIO (97) is *also* matrix row `0x61`. This is
either intentional sharing, a DT quirk, or the two key devices are alternatives.
The DT gives the AW9523 no keymap, so its key codes are hard-coded in the vendor
driver (not in the DT). It is the most likely provider of the keyboard's
numeric/Fn row that the matrix keymap lacks. **[UNKNOWN — needs hardware/driver check]**

### 4.4 Other key hardware
`gpio_keys`: a single `vol_up` (GPIO 90, `linux,code=0x67`). Camera LED flash on
GPIOs 91/22. Front camera sensors `sp0a09f`/`gc030a` on i2c3. eMMC on
`sdhci@7824000`, removable SD on `sdhci@7864000`. WCNSS (Wi-Fi/BT), PM8909 PMIC,
Tombak audio codec (`msm8909-skub-snd-card`). **[VERIFIED]**

---

## 5. Flash layout (GPT) — `re/PARTITION_TABLE.md`

Parsed from `gpt_main0.bin` (36 entries). Offsets are 512-byte sectors.

| Partition | Start LBA | Size | Notes |
| --- | --- | --- | --- |
| modem | 131072 | 64 MiB | NON-HLOS |
| sbl1 / sbl1bak | 262144 / 263168 | 0.5 MiB ea | secondary bootloader (+backup) |
| aboot / abootbak | 264192 / 266240 | 1 MiB ea | LK bootloader (+backup) |
| rpm / rpmbak | 268288 / 269312 | 0.5 MiB ea | resource/power manager |
| tz / tzbak | 270336 / 274432 | 2 MiB ea | TrustZone |
| devcfg | 278528 | 256 KiB | TZ dev config |
| apdp / pad | 279040 / 279552 | — | debug policy |
| modemst1/2 | 281600 / 284672 | 1.5 MiB ea | modem calibration |
| misc, fsc, ssd | 287744… | small | bootloader control |
| splash | 289810 | 10 MiB | boot logo |
| DDR | 393216 | 32 KiB | DDR training |
| fsg | 393280 | 1.5 MiB | modem fs |
| sec | 396352 | 16 KiB | sec.dat |
| **boot** | **396384** | **32 MiB** | kernel+ramdisk |
| **system** | 461920 | **1024 MiB** | dm-verity (`verify`) |
| persist | 2559072 | 32 MiB | |
| usbmsc | 2752512 | 1000 MiB | |
| cache | 4849664 | 256 MiB | |
| recovery | 5373952 | 32 MiB | |
| devinfo | 5439488 | 1 MiB | lock state / bootloader vars |
| keystore / oem / config | 5505024… | 0.5–64 MiB | keymaster, /frp |
| cmnlib(+bak) | 5767168 | 256 KiB ea | shared lib (TZ) |
| keymaster(+bak) | 5768192 | 0.5 MiB ea | keymaster TA |
| userdata | 5898240 | to end | ext4, `encryptable=footer` |

The `*bak` duplicates, `tz`, `cmnlib`, `keymaster`, `sec` and separate `devinfo`
are the standard **secure-boot-capable MSM8909** layout. **[VERIFIED]**

---

## 6. Bootloader (LK / aboot) — static analysis

`emmc_appsboot.mbn`: ELF32 ARM, entry `0x8f600000`, no section headers (program
headers only):
`R 0x8f5ff000`, `R-E 0x8f600000+0x49d58`, `R-W 0x8f649d58+0x53524`.

### 6.1 Crypto & verification present **[VERIFIED]**
The string table shows a **full OpenSSL/X509/RSA stack compiled in** plus the
Qualcomm verified-boot logic:

```
boot_verifier.c ; boot_verifier: Signature decrypt failed! Signature invalid = %d
RSA is null from the embedded certificate ; Invalid n/e value from rsa_from_cert
ERROR: Image Invalid, X509_Certificate is NULL!
ERROR: Image Invalid! signature check failed! ret %d
VERIFIED_BOOT_SIG ; KEYSTORE ; bootselect
androidboot.verifiedbootstate=      ->  green / orange / yellow / red
secure_boot_enabled=true|false
SCM_SVC_FUSE.SCM_QFPROM_READ_ROW_ID ; scm call to check secure boot fuses failed
RPMB: Save kernel hash ; RPMB read/write (rollback protection)
Device is unlocked! Skipping verification...
Device unlocked: %s / Device critical unlocked: %s / Device tampered: %s
get_unlock_ability: %d ; oem unlock is not allowed
Need wipe userdata. Do 'fastboot oem unlock-go'
Partition flashing is not allowed ; Critical partition flashing is not allowed
```

Interpretation: LK implements **Qualcomm verified boot** (X.509 + RSA-PKCS#1
signature over the boot image, `VERIFIED_BOOT_SIG`, RPMB-backed version/rollback),
reads the **secure-boot fuses via SCM**, and exposes a **fastboot unlock path**.
Whether enforcement is active on a given unit depends on the device fuses
(PK_HASH), not on this file. **[VERIFIED strings / INFERRED enforcement]**

### 6.2 Reference mechanism — an anomaly worth recording **[VERIFIED observation]**
Most LK strings are referenced through literal pools holding **absolute vaddrs**:
a scan found **1,588 strings** referenced this way (including the whole OpenSSL
table and the panel-driver names). **However**, a contiguous ~5.7 KB string block
(`0x8f650000`–`0x8f6516c0`) that contains the *unlock / verified-boot / boot-image
error* messages has **no absolute pointer anywhere in the image** (checked
little- and big-endian, at every byte offset, plus `movw`/`movt` forms).

Consequence, stated honestly: those specific messages cannot be reached by
pointer-xref, so the **unlock control flow could not be recovered by direct
disassembly of this artifact**. It does not change the conclusions in 6.1 (those
rest on the strings, the sectools config, and the partition layout), but it means
an attempt to patch/redirect the unlock path would require first resolving why the
message block is orphaned (possible causes: a separately-relocated sub-image, a
partially-relocated link-time artifact, or a build whose referencing unit was not
finally linked). **[VERIFIED: absent refs / UNKNOWN: cause]**

### 6.3 Fastboot
Bootloader carries `app/aboot/fastboot.c`, `app/aboot/recovery.c`, `getvar:`,
`download:`, `boot-recovery`, `FOTA`, `reset-device-info`, `root-detect`,
`ffbm-`. A pointer table for `{"aboot", 0x8f6262fc}` was located; LK otherwise
registers commands dynamically (no static name/handler table), which is why a
simple table scan yields one entry. **[VERIFIED]**

---

## 7. Firehose programmer (EDL) — `prog_emmc_firehose_8909_ddr.mbn`

ELF32 ARM, entry `0x80087b0`; multiple load regions (loader at `0x08006000`,
Sahara/DDR helpers). **[VERIFIED]**

Advertised capabilities (from its own strings):
`configure`, `program`, `patch`, `erase`, `read`, `read_back_verify`,
`MemoryName` (eMMC/UFS selection), `MaxPayloadSizeToTargetInBytes` /
`MaxPayloadSizeFromTargetInBytes`, ZLP-aware, `SHA1`, `SHA256`,
`getsha256digest`, `getcrc16digest`.

Security-relevant strings:
```
Calling pbl_secboot_ftbl_ptr->secboot_authenticate with image_info.signature_len = 0x%X
ERROR: Failed to authenticate Digital Signature
Reset validation state. Expecting Digital signature
```
=> the programmer invokes **PBL's secure-boot authentication** on images. If the
device is fused, only signed images are accepted over EDL. This is the technical
basis for the earlier warning that "EDL access does not guarantee unrestricted
read/write". **[VERIFIED strings / INFERRED effect]**

It also contains DDR training self-tests and `MSM8905`/`MSM8909` target strings —
consistent with a shared 8909/8905 DDR programmer. **[VERIFIED]**

---

## 8. Modem firmware (NON-HLOS.bin) — FAT16

`NON-HLOS.bin` is a **FAT16 filesystem** (51 MiB used of 64 MiB; OEM ID string
`12345678`) containing Qualcomm firmware images (`re/NON-HLOS.txt`). Module
families present **[VERIFIED]**:

| Module | Purpose |
| --- | --- |
| `modem` (`modem.b00..bNN`, `modem.mdt`) | QDSP6 modem firmware |
| `mba` | modem boot authenticator |
| `wcnss` | Wi-Fi/BT (pronto) firmware |
| `cmnlib` | shared TZ library |
| `keymaste(r)` | keymaster TrustZone app |

Each module is split into `.b00…bNN` fragments plus a `.mdt` manifest (352 files
total), dated 2021-05-10 — the standard **pil-split** layout loaded by LK via the
PIL loader. **[VERIFIED]**

---

## 9. Kernel

- **Linux 3.10.49**, `#1 SMP PREEMPT Mon May 10 12:15:33 IST 2021`, gcc 4.8,
  built by `caerus@VTLW014L` from `/home/caerus/workspace/F300B/msm8905/...`.
  Android 6.0.1 (MMB29M), fingerprint `...:user/dev-keys`. **[VERIFIED]**
- Embedded config recovered (`re/kernel.config`, 3,745 lines). Relevant settings:
  `CONFIG_ARCH_MSM8909=y`, `CONFIG_MSM_CORTEX_A7=y`, `CONFIG_FB_MSM=y`,
  `CONFIG_FB_MSM_MDSS=y`, `CONFIG_FB_MSM_MDSS_COMMON=y`,
  **`CONFIG_FB_MSM_MDSS_SPI_PANEL=y`**, `CONFIG_FB_MSM_MDSS_MDP3=y`,
  `CONFIG_INPUT_MATRIXKMAP=y`, `CONFIG_INPUT_EVDEV=y`, `CONFIG_KEYBOARD_GPIO=y`,
  `CONFIG_MMC=y`/`MMC_BLOCK=y`, `CONFIG_USB_GADGET=y`, `CONFIG_QSEECOM=y`,
  `CONFIG_DM_VERITY=y`, `CONFIG_SWAP=y`, `CONFIG_WCNSS_CORE_PRONTO=y`.
  **[VERIFIED]**
- The DTB is **appended to the zImage** (`dt_size=0`, one FDT found at the tail);
  the boot image carries no separate `second`/dt image and no AVB footer
  (`trailing = 0` → the shipped `boot.img` is unsigned). **[VERIFIED]**

---

## 10. Userspace (ramdisk = KaiOS)

The `boot.img` ramdisk (gzip cpio) is a KaiOS/B2G rootfs. **[VERIFIED]**

- `init.b2g.rc` services: `b2g`, `gonksched`, `fakeappops`, `rilproxy`, `nfcd`,
  `metrics-daemon /system/kaios/metrics_daemon`, `api-daemon /system/kaios/api-daemon`,
  plus logging toggles (`persist.sys.kaiosdmesg/logcat/…`).
- `fstab.qcom`: `system` with **dm-verity** (`wait,verify`),
  `userdata` `encryptable=footer`, `config` -> `/frp`, zram swap 150 MiB,
  SD via `voldmanaged`.
- `default.prop`: `ro.secure=1`, `ro.debuggable=0`, `ro.adb.secure=1`.

---

## 11. Consolidated findings

| # | Finding | Confidence |
| --- | --- | --- |
| 1 | SoC = Qualcomm **MSM8905** (MSM8909/PM8909 class), ARMv7-A, board **F300B "Ceres"** | High |
| 2 | Display = **ILI9342C 320x240 SPI** panel (MDSS SPI, PMIC-PWM backlight) | High |
| 3 | Keyboard = **7x7 GPIO matrix**, 45 keys (full map above) + **AW9523** I2C key expander | High / medium (AW9523 role) |
| 4 | Secure-boot-capable flash layout; LK has X.509/RSA verified boot, RPMB, unlock path | High |
| 5 | Shipped images are `dev-keys`/unsigned; sectools signed firmware with **QPSA test keys** | High |
| 6 | EDL firehose → PBL `secboot_authenticate`; EDL ≠ unrestricted access | High |
| 7 | Modem/Wi-Fi/TZ firmware in NON-HLOS (modem, mba, wcnss, cmnlib, keymaster) | High |
| 8 | Kernel 3.10.49 with MDSS SPI panel + matrix keypad + dm-verity enabled | High |
| 9 | ~5.7 KB of unlock/verify strings in LK are not pointer-referenced in the artifact | High (observation) / Unknown (cause) |
| 10 | Per-unit fuse state, PK_HASH, unlockability | **Unknown — needs the device** |

---

## 12. Open questions and the next safe step

1. **AW9523 role** — does it provide the keyboard's missing digits 1–9 / Fn row, or
   is it for other keys? Resolve by reading `qcom,aw9523-keys` driver behaviour (in
   the kernel) or reading the I2C device on hardware.
2. **LK orphan string block** — determine why the unlock/verify messages have no
   static reference (sub-image relocation? partial link?). Only relevant if a
   bootloader-level change is ever contemplated; **not** required for a custom OS.
3. **Per-unit security state** — the single blocker for any custom boot image:
   read (read-only) `MSM_ID/OEM_ID/MODEL_ID/PK_HASH` via Sahara and check
   `get_unlock_ability` / `verifiedbootstate`.

**Next required experiment (unchanged from `BOOTCHAIN_RESEARCH.md`):** read-only
**device** identification in EDL/fastboot — no writes. That result decides whether
a custom kernel can boot (test-key/unlocked) or the target must change
(production-fused).

No device was modified during this work; all original artifacts remain intact.

---

# Part II — Boot-chain images, signing, and the flash procedure

Second pass over the bundle: the individual boot-chain images (`sbl1`, `tz`,
`rpm`, `devcfg`, `cmnlib`, `keymaster`), the master metadata (`contents.xml`),
the sectools signing/fuse configuration, the recovery image, and the flash map.

## 13. Build identities (`contents.xml`)

The bundle is a complete Qualcomm "LF" (Linux/Android feature-phone) release for
`msm8905`. Master metadata (`contents.xml`) reports one build per subsystem
**[VERIFIED]**:

| Subsystem | Build ID | Role |
| --- | --- | --- |
| product | `MSM8905.LF.1.3.1` (chipid `msm8905`, HLOS `LF`) | — |
| common | `MSM8905.LF.1.3.1-13132-STD.PROD-1.334210.2.345022.1` | common |
| apps | `LF.BR.1.2.8.c2-14300-8x09.0-1.334210.1.345022.1` | apps (Android/KaiOS) |
| modem | `MPSS.JO.3.0.c4-00114-8909_GEN_PACK-1.334210.4` | modem |
| boot | `BOOT.BF.3.1.2.c2.2-00016-M8909AAAAANAZB-1` | sbl1 + firehose |
| tz | `TZ.BF.4.0.9-00057-M8909AAAAANAZT-1` | TrustZone |
| rpm | `RPM.BF.2.1.1.c5-00004-M8909AAAAANAZR-2` | RPM |
| wcnss | `CNSS.PR.2.0.2.c3.1-00038-M8909BAAAANAZW-1` | Wi-Fi/BT |

The `ANAZ*` tokens are the per-image hardware/anti-rollback identifiers. The
bundle also ships the OEM tooling (`fatgen`, `fatadd`, `pil-splitter.py`,
`ptool`, `checksparse`, `trace32`, `qpst`, `qxdm`), and the signing log exposes
the OEM build workspace `/home/caerus/workspace/F300B/msm8905/…` **[VERIFIED]**.

## 14. Boot-chain images

Each stage is a standalone ELF32-ARM image. Both the **signed** and **unsigned**
(`…/unsigned/…`) forms ship in the bundle **[VERIFIED]**:

| Image | Signed size | Unsigned size | Signed − unsigned |
| --- | --- | --- | --- |
| `sbl1.mbn` | 254,780 | 250,684 | **4,096** (signature blob) |
| `rpm.mbn` | 162,004 | 157,908 | **4,096** |
| `tz.mbn` | 1,006,576 | 1,006,576 | **0 (identical file)** |

- **SBL1** (`boot_images/build/ms/bin/8909/emmc/sbl1.mbn`): scanning, DDR
  training (`DDRCS0.BIN`/`DDRCS1.BIN`, `sbl1_ddr_set_params`,
  `sbl1_wait_for_ddr_training`), Sahara/EDL download (`boot_dload.c`,
  `sbl1_sahara.c`, `"Sahara: Hello pkt sent"`), and **rollback protection**
  (`boot_rollback_version.c`). **[VERIFIED]**
- **Certificates**: SBL1 `SW_ID=0x0000000100000000`, `DEBUG=0x2`,
  `OEM_ID=0x0139`; TZ `SW_ID=…0007`, `OEM_ID=0x0139`; RPM `SW_ID=…000A`,
  `OEM_ID=0x0000`. Root CA string present in all: **“QPSA GENERAL TEST ROOT”**
  (`O=QUALCOMM`, `OU=… General Use Test Key (for testing only)`, expires 2033).
  **[VERIFIED]**
- **Devcfg** (`devcfg_8909.mbn`): TZ device configuration (secure-IO / channel
  policy), 37,020 B. **cmnlib** and **keymaster** ship as ARM *shared objects*
  (TZ trustlets). **[VERIFIED]**
- `tz.mbn` signed and unsigned are byte-identical, i.e. this bundle's `tz.mbn` is
  **not** wrapped with a detached signature blob (unlike sbl1/rpm). **[VERIFIED]**

## 15. Signing and intended fuse configuration (sectools)

The bundle contains the whole Qualcomm **sectools** drop for 8909, including the
QPSA key/cert material under
`common/tools/sectools/resources/data_prov_assets/Signing/Local/`
(≈950 `.key` + ≈950 `.cer` files: `qpsa_rootca*`, `qpsa_attestca*`, MRC and
`qti_presigned_certs-*` variants). **[VERIFIED]**

`SecImage_log.txt` shows the actual signing chain **[VERIFIED]**:

```
Using a predefined Root certificate and a predefined key
  Key  : .../Signing/Local/OEM-KEYS/qpsa_rootca.key
  Cert : .../Signing/Local/OEM-KEYS/qpsa_rootca.cer
Using a predefined Attestation CA certificate and a predefined key
  Key  : .../Signing/Local/OEM-KEYS/qpsa_attestca.key
  Cert : .../Signing/Local/OEM-KEYS/qpsa_attestca.cer
Size of signature   = 256   (RSA-2048)
Size of one cert    = 2048
Num of certs in cert chain = 3   (Number of root certs = 1)
```

Note: the `OEM-KEYS/` directory referenced by the log is **not present** in the
bundle (only the QTI example certs are), so the exact OEM root certificate — and
therefore the exact `PK_HASH` — cannot be recomputed from the bundle alone.
**[VERIFIED: absent / UNKNOWN: value]**

### Intended fuse plan — `config/8909/8909_fuseblower_USER.xml` **[VERIFIED]**

```xml
root_cert_file                 = .../OEM-KEYS/qpsa_rootca.cer
SEC_BOOT1_PK_Hash_in_Fuse      = true      # Apps
SEC_BOOT2_PK_Hash_in_Fuse      = true      # MBA
SEC_BOOT3_PK_Hash_in_Fuse      = true      # MPSS
SEC_BOOT{1,2,3}_rom_pk_hash_index = 0
oem_hw_id                      = 0x0139
oem_product_id                 = 0x0002
apps_debug_disabled            = true
watchdog_enable                = true
mrc_cert_count                 = 0
```

The QTI/QTI-vs-OEM/USER templates differ in *how* the root is provided
(predefined vs generated); the OEM root is a **QPSA general test key**, not a
production Qualcomm key. `fuseblower_output/v1/sec.dat` and the shipped
`resources/build/sec.dat` are both 428-byte **stubs** (`"default dat file"`),
i.e. **no device-specific fuse file is shipped**. **[VERIFIED]**

**Read together**, this means: the provisioned firmware is *test-key signed* and
the recipe *intends* to blow the Apps/MBA/MPSS PK_HASH into fuse. Whether this
specific handset actually has those fuses blown (and with which key) is a
**per-unit** property that cannot be read from the bundle — it is exactly the
device-side question in §12. **[INFERRED]**

## 16. Flash procedure (PTool) — `rawprogram0.xml` / `patch0.xml`

`common/build/` is a **PTool** flash package. `rawprogram0.xml` maps every
partition to its image and LBA; the interesting entries beyond §5
**[VERIFIED]**:

| Partition | start_sector | Image | Notes |
| --- | --- | --- | --- |
| modem | 131072 | `NON-HLOS.bin` | |
| sbl1(+bak) | 262144 | `sbl1.mbn` | |
| aboot(+bak) | 264192 | `emmc_appsboot.mbn` | LK |
| rpm/tz/devcfg | 268288… | `rpm.mbn`/`tz.mbn`/`devcfg.mbn` | |
| fsg | 393280 | `fs_image.tar.gz.mbn.img` | |
| sec | 396352 | `sec.dat` | 16 KiB |
| boot | 396384 | `boot.img` | |
| system | 461920 | `system.img` (sparse) | 1 GiB |
| recovery | 5373952 | `recovery.img` | |
| **devinfo** | 5439488 | *(empty)* | **never written** — unlock state preserved |
| oem/config/keystore | 5505024… | *(empty)* | |
| cmnlib/keymaster | 5767168… | `.mbn` | |
| gpt | 0 / `NUM_DISK_SECTORS-33` | `gpt_main0.bin` / `gpt_backup0.bin` | |

`patch0.xml` contains **only GPT header/CRC fix-ups** (LastUseableLBA, backup-GPT
location, partition-array CRC, header CRC) — no writes to `devinfo`, `misc`, or
any unlock/boot-state field. The `wipe_rawprogram_PHY*.xml` files only zero the
MBR + primary/backup GPT. **[VERIFIED]**

**Consequence:** the vendor's own flashing flow is a plain full-GPT reflash that
deliberately leaves `devinfo` (and `persist`, `modemst1/2`) untouched — the
standard package used to restore a unit to stock. **[VERIFIED]**

## 17. Recovery image and the system image

- **`recovery.img`** uses the **same kernel and the same appended DTB** as
  `boot.img` (kernel 6,502,138 B; appended DTB 151,802 B; `vmlinux` hash
  `fc3b5cfb…`). Only the ramdisk differs. **[VERIFIED]**
  The recovery ramdisk is a stock **AOSP recovery** (not B2G): `init.rc` starts
  `recovery`, `adbd --device_banner=recovery`, `healthd -r`; `/sbin` holds
  `recovery`, `adbd`, `mkfs.f2fs`, `ubinfo`/`ubiupdatevol`; `verity_key` (524 B)
  and `sepolicy` are present. Mounting via `import /init.recovery.${ro.hardware}.rc`.
  **[VERIFIED]**
- **`system.img`** is an **Android sparse image** (magic `0xED26FF3A`, v1.0,
  block size 4096, 262,128 blocks → **1 GiB**, 2,027 chunks), matching the
  `system` partition size and its `dm-verity` `verify` flag. **[VERIFIED]**
- `ramdisk-recovery.img` (1,535,944 B) and `ramdisk.img` (1,013,382 B) are the
  raw gzip ramdisks for the two boot images. **[VERIFIED]**

## 18. Part II findings

| # | Finding | Confidence |
| --- | --- | --- |
| 11 | Full Qualcomm LF release for `msm8905`; exact build IDs in §13 | High |
| 12 | Every boot-chain stage shipped both signed and unsigned (sbl1/rpm +4096 B; tz identical) | High |
| 13 | All stages signed with the **QPSA general test root** (`QCT Root CA`), not production | High |
| 14 | sectools intends `PK_Hash_in_Fuse=true` for Apps/MBA/MPSS, `oem_hw_id=0x139`, `apps_debug_disabled=true` | High (plan) |
| 15 | Device-specific fuse file / OEM-KEYS are **not** in the bundle → exact `PK_HASH` unknown | High |
| 16 | Vendor flash flow = full GPT reflash; `patch0.xml` touches GPT only; `devinfo` left intact | High |
| 17 | `recovery.img` = same kernel+DT, stock AOSP recovery ramdisk | High |
| 18 | `system.img` = Android sparse, 1 GiB, dm-verity | High |

## 19. Updated next steps

Nothing here changes the single blocking question (§12): the **per-unit fuse
state / PK_HASH / unlock-ability** must be read (read-only) from the device. The
signing evidence now makes that question sharper and more decidable:

- If the unit's `PK_HASH` equals the **QPSA test root** (or fuses are unblown),
  the shipped test-signed boot chain is the *compliant* one and an unsigned
  `boot.img` may still boot only via an unlocked/verified-boot-orange path.
- If the unit is **production-fused**, none of this bundle's images (nor any
  locally built unsigned image) will authenticate — the target changes.

Both outcomes are decided by the read-only Sahara/`fastboot getvar` query; no
write is required to answer it.

No device was modified during this work; all original artifacts remain intact.
