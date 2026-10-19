# F300B Boot-Chain and Firmware Research

- Date: 2026-10-19
- Scope: firmware acquisition, boot-chain analysis, and existing kernel-source availability only.
- Rule applied: no flashing, erasing, unlocking, exploiting, or writing to any device partition. All local work here is read-only analysis of already-acquired files.
- Evidence labels: **[VERIFIED]** = observed in an artifact or a primary source; **[INFERRED]** = reasoned from verified facts; **[UNVERIFIED]** = claim from a secondary source or assumption not yet tested; **[CONFLICT]** = sources disagree.

> Note on provenance of the local bundle: the folder `LYF-F300B-001-01-54-100521_RepairMyMobile/` matches the filename `LYF-F300B-001-01-54-100521.rar` (dated 2021-07-14) that is redistributed by BananaHackers community members and by third-party "flash file" sites (nabafiles, amromtech). The name encodes the exact firmware revision, which also appears in the build strings inside the bundle. **[VERIFIED: local + matching third-party listings]**

---

## 1. Verified hardware and software identifiers

### 1.1 System-on-chip

| Property | Value | Evidence | Confidence |
| --- | --- | --- | --- |
| SoC family | Qualcomm MSM8905 (Snapdragon 205 class) | Kernel build path `.../workspace/F300B/msm8905/...`; DTB root model `Qualcomm Technologies, Inc. MSM8905 QRD SKUB`; firehose loader strings `MSM8905` and `MSM8909` | **[VERIFIED]** |
| Related silicon | MSM8909 / PM8909 | `contents.xml` `<chipid>msm8905</chipid>`, `emmc_appsboot.mbn` strings `MSM8909`/`PM8909 is selected`, DTB `pm8909_*` rails | **[VERIFIED]** |
| CPU arch | 32-bit ARMv7-A (Cortex-A7), little-endian | ELF `ARM, EABI5`, kernel `zImage` ARM, Android `msm8909_512` | **[VERIFIED]** (arch) / **[INFERRED]** (Cortex-A7) |
| Product string | `MSM8905.LF.1.3.1` (common), `LF.BR.1.2.8.c2` (apps) | `contents.xml` | **[VERIFIED]** |
| Build id | `MSM8905.LF.1.3.1-13132-STD.PROD-1.334210.2.345022.1` | `contents.xml` | **[VERIFIED]** |

Public corroboration: KaiOS.dev lists the F300B (JioPhone 2) as Qualcomm Snapdragon 205 (`MSM8905`) and BananaHackers lists F300B among Qualcomm models. See Sources.

### 1.2 Board codename

**[VERIFIED]** `LINUX/android/out/target/product/msm8909_512/emmc_appsboot.mbn` (the Qualcomm LK/aboot bootloader) hardcodes the board/platform names:

```
androidboot.hardware.name=F300B_Ceres_V0
androidboot.hardware.name=F300B_Ceres_V1
androidboot.hardware.name=F300B_Ceres_V2
androidboot.hardware.name=F300B_Ceres_V3
androidboot.hardware.name=F310B_CeresP2_V0   (related sibling hardware)
```

So the F300B board family is internally named **"Ceres"** with at least four hardware revisions (V0–V3). This is the board identifier to search for in any vendor kernel/DT source. The board-revision distinction matters: a DT/config that only matches V0 may not bind on V3.

### 1.3 Operating system and kernel

| Property | Value | Evidence |
| --- | --- | --- |
| Kernel | **Linux 3.10.49** (`#1 SMP PREEMPT Mon May 10 12:15:33 IST 2021`), built by `caerus@VTLW014L`, gcc 4.8 | `vmlinux` decompressed from `boot.img` |
| Kernel source path | `/home/caerus/workspace/F300B/msm8905/LINUX/android/kernel/` | embedded strings in `vmlinux` |
| Android base | **6.0.1 (MMB29M)** | `default.prop` build fingerprint |
| Build fingerprint | `qcom/msm8909_512/msm8909_512:6.0.1/MMB29M/caerus05101205:user/dev-keys` | `default.prop` |
| Signing keys | `dev-keys` (developer/test keys) | `default.prop` |
| Userspace runtime | **KaiOS / Boot-to-Gecko** | ramdisk `init.b2g.rc`, service `b2g /system/bin/b2g.sh`, `init.mdm.sh` |
| Security posture | `ro.secure=1`, `ro.debuggable=0`, `ro.adb.secure=1` | `default.prop` |

All **[VERIFIED]** from local artifacts.

### 1.4 Peripherals (from the appended device tree, `dtb_0.dtb`, 151,802 bytes)

| Subsystem | Detail | DT evidence | Confidence |
| --- | --- | --- | --- |
| Display | **ILI9342C QVGA (240x320) SPI command-mode panel**; MDSS SPI controller; PMIC-PWM backlight | `qcom,mdss_spi_ares_ili9342c_qvga_cmd`, `ares ili9342 yihua qvga command mode spi panel` | **[VERIFIED]** |
| Keyboard | **AW9523 I2C GPIO/key expander @ 0x58** plus a GPIO matrix keypad; keyboard backlight | `aw9523@58`, `qcom,aw9523-keys`, `gpio-matrix-keypad`, `keyboard-backlight` | **[VERIFIED]** |
| Storage | eMMC via `sdhci@7824000`; GPT; `system`/`userdata` ext4; dm-verity on `/system`; `userdata encryptable=footer` | DTB + `fstab.qcom` | **[VERIFIED]** |
| PMIC | PM8909 | DTB `pm8909_l*` rails | **[VERIFIED]** |
| Wi-Fi/BT | WCNSS ("pronto") | DTB `wcnss`, `pronto` | **[VERIFIED]** |
| Modem | NON-HLOS (FAT16) with MBA/QDSP6 | `NON-HLOS.bin`, `qdsp6sw.mbn`, `mba.mbn` | **[VERIFIED]** |
| USB | HSUSB / `android_usb` | DTB `hsusb`, `android_usb@086000c8` | **[VERIFIED]** |
| Serial console | `ttyHSL0,115200,n8` | `boot.img` cmdline | **[VERIFIED]** |

### 1.5 Partition layout (from `rawprogram_unsparse.xml`, physical partition 0, 512-byte sectors)

**[VERIFIED]** Ordered partitions include: `modem` (NON-HLOS), `sbl1`/`sbl1bak`, `aboot`/`abootbak`, `rpm`/`rpmbak`, `tz`/`tzbak`, `devcfg`, `apdp`, `pad`, `modemst1`/`modemst2`, `misc`, `fsc`, `ssd`, `splash`, `DDR`, `fsg`, `sec`, `system`, `persist`, `usbmsc`, `cache`, `boot`, `recovery`, `devinfo`, `keystore`, `oem`, `config` (/frp), `cmnlib`/`cmnlibbak`, `keymaster`/`keymasterbak`, `userdata`, `PrimaryGPT`, `BackupGPT`. The presence of `cmnlib`, `keymaster`, `tz`, `sec`, and duplicates (`*bak`) is standard for a secure-boot-capable MSM8909 layout.

---

## 2. Chipset conflict: Spreadtrum vs Qualcomm

**[CONFLICT]**

- BananaHackers **wiki** states the F300B "with Spreadtrum chipset" and lists F300B under **Spreadtrum**.
- The same BananaHackers **model page** and the `edl.bananahackers.net` table list F300B under **Qualcomm (Snapdragon 205)**, and provide a Qualcomm firehose loader for the JioPhone 2.
- KaiOS.dev lists F300B as Qualcomm Snapdragon 205.
- Some third-party "flash file" sites describe flashing an F300B image with the **SPD/Spreadtrum** upgrade tool.

**Resolution with our evidence: [VERIFIED]** The bundle named `LYF-F300B-001-01-54-100521` is a **complete Qualcomm MSM8905 BSP** (LK/aboot, SBL1, TZ, RPM, PM8909, msm8909_512, MSM8905 QRD SKUB DT). Therefore **the F300B for this firmware revision is Qualcomm MSM8905.**

Caution retained: it is still possible that (a) the "Spreadtrum" wiki line is simply wrong, or (b) a Spreadtrum-based sibling/rebadge exists under a similar name. We have **no** artifact proving a Spreadtrum F300B. The SPD-tool instructions on SEO download sites are **[UNVERIFIED]** and are likely mislabeled or copied boilerplate. Do not flash a Spreadtrum PAC onto a Qualcomm device.

---

## 3. EDL / Firehose resource at BananaHackers (investigation)

### 3.1 The resource

- Page: `https://edl.bananahackers.net/` — "EDL/Firehose loader database for KaiOS phones."
- F300B / JioPhone 2 entry: **HWID "No info"**, file **`loaders/uhwid_jio2.mbn`**, comment "May be compatible with other JioPhone variants." ("uhwid_jio2" ≈ *unknown-HWID, Jio 2*.)
- Origin thread: BananaHackers Google Group "All MSM8905/8909 (Qualcomm 205/210) firehose loader collection initiative" (Luxferre, 2019‑07). A member ("Sylvain BLOT", 2019‑07‑21) posted the JioPhone 2 programmer as **`prog_emmc_firehose_8909_ddr.mbn`**.

### 3.2 What it is

It is a **Qualcomm Firehose programmer** (Sahara/Firehose EDL loader) — the binary uploaded to a device already in EDL (Emergency Download) mode so that the host can issue `configure` / `program` / `patch` / `read` / `erase` commands over USB. **[VERIFIED: project description + firehose tooling docs]**

### 3.3 Intended chipset

**[VERIFIED: our local artifact]** The uploaded filename is `..._8909_...`, i.e. MSM8909 family (which includes MSM8905). Our local programmer's strings confirm dual support: it prints `MSM8905`, `MSM8909`, and platform `8909A-DAADANAZA-40000000`.

### 3.4 Downloaded loader vs the local one (provenance check)

We downloaded the published loader and hashed it. **It is a different build** from the one shipped in our firmware bundle:

| File | Size (bytes) | SHA-256 |
| --- | --- | --- |
| BananaHackers `uhwid_jio2.mbn` | 286,284 | `dad690b6d99eee988e6233a4ff4aa800f10912999a2e565f31b3225c20c722d8` |
| Local `prog_emmc_firehose_8909_ddr.mbn` | 286,732 | `0ba9a7893c36a309aefab5eb235437a8567e070bb99a2e261e3a161e41f8d3f1` |
| Local `validated_emmc_firehose_8909_ddr.mbn` | 286,732 | `ea2a36eb6e019264effb1d34b29f68ed180458973ddaa41484107ffaf8e4ef56` |

Both are `ELF 32-bit LSB executable, ARM, EABI5, statically linked`. **[VERIFIED]** So there are at least two distinct MSM8909 firehose programmers in circulation; neither is guaranteed identical to the other.

### 3.5 Supported operations and known limitations

**[VERIFIED / project-documented]**

- Supported: the full Firehose command set the programmer advertises — read, program (write), patch, erase, configure; used via QFIL, `qdl`, `bkerler/edl`, `edl-ng`, etc.
- Loader requirements (from the collection thread): must be MSM8909-compatible and **unencrypted** (starts with an ELF header or the `data ddc` signature).
- **Limitations / risks:**
  - A firehose programmer is **not** a full flash package; it only enables the protocol. You still need partition images and correct XML.
  - **Edited loader acceptance depends on signature/PK_HASH, not HWID.** A community member reported that HWID-matching loaders were rejected on Nokia 800/2720 with "signature of loader wasn't accepted", and Luxferre's response was that **"the PK_HASH is what matters, not HWID."** **[VERIFIED: quoted in thread]**
  - Whether the JioPhone 2 entry was cryptographically verified (not merely reported working) is **not stated** on the page. **[UNVERIFIED]**
  - EDL gives low-level access but does **not** by itself guarantee unrestricted read of every partition (some devices gate reads behind the programmer's capabilities, RPMB, or fuse-dependent policies).
  - **Do not assume a firehose programmer is compatible.** Compatibility must be confirmed by matching the device's Sahara-returned `MSM_ID`/`OEM_ID`/`MODEL_ID`/`PK_HASH`, and by a read-only handshake.

### 3.6 EDL entry method

Reported button combinations (secondary sources, **[UNVERIFIED]** for the exact F300B):
- "Hold `*` and `#` while plugging the USB cable" (stated for MSM8909 KaiOS devices in the loader thread).
- "Hold `*` and `Power`" (stated on the BananaHackers QUALCOMM-BASED page).

Both are cheap, non-destructive to test. Confirm on hardware (see §7).

---

## 4. Public kernel-source availability

### 4.1 Vendor kernel (exact match)

- Build strings show the exact tree: `msm8905`, Linux **3.10.49**, Android 6.0.1, F300B, built 2021-05-10 by `caerus@VTLW014L`. **[VERIFIED]**
- **No public repository containing this exact F300B/Ceres tree, its device tree, or its defconfig was found.** Searches for the board codename (`F300B_Ceres`, `CeresP2`) and the build ids (`MSM8905.LF.1.3.1`, `LF.BR.1.2.8.c2`) returned no vendor source drop. **[VERIFIED: negative result]**
- **No source code is present in the local bundle** — it ships compiled binaries plus tools only (`find` for `Kconfig`/`*.dts(i)`/`kernel*` source returned nothing; `LINUX/android` contains only `out/`). **[VERIFIED]**

### 4.2 Upstream / CAF base (adaptable starting point)

- CAF's downstream **`msm-3.10`** branch is public at `android.googlesource.com/kernel/msm` and contains MSM8909 support/configs (e.g. commits touching `defconfig: msm8909`). This is the correct *base* kernel generation for a vendor-style bring-up, but it does **not** contain the F300B/Ceres board, panel, or keypad DT. **[VERIFIED: branch exists / INFERRED: base only]**
- Mainline **MSM8909/8916/8939** forks exist (e.g. `msm8916-mainline`, `ermproject/msm8909-linux`). These are useful references for mainline-style bring-up but again are not board-specific to F300B. **[VERIFIED: repos exist]**
- **No F300B device tree is known to be public.** The DT we have was extracted from the shipped `boot.img` and is the authoritative board description (see §1.4). **[VERIFIED]**

---

## 5. Boot chain (evidence-based)

```
[VERIFIED artifact:  sbl1.mbn (ELF), sec.dat, rawprogram_unsparse.xml]
   Power-on
     └─ PBL (Boot ROM, in SoC)                [INFERRED: standard for MSM]
          └─ SBL1  (sbl1.mbn, signed ELF)     [VERIFIED artifact exists & is flashed to 'sbl1']
               └─ LK / aboot  (emmc_appsboot.mbn, 660,092 bytes, ELF)  [VERIFIED]
                    ├─ verifies boot/recovery via 'boot_verifier' (X.509 + RSA PKCS#1)   [VERIFIED strings]
                    ├─ RPMB-backed rollback protection ("Save kernel hash", RPMB read/write) [VERIFIED strings]
                    ├─ fastboot: 'oem unlock', 'get_unlock_ability', partition flashes gated  [VERIFIED strings]
                    └─ loads Android boot image (boot.img) -> Kernel 3.10.49 + ramdisk -> /init -> b2g (KaiOS) [VERIFIED]
```

Key LK/aboot evidence strings (`emmc_appsboot.mbn`):

```
boot_verifier: Signature decrypt failed! Signature invalid = %d
ERROR: Image Invalid! Signature check failed! ret %d
ERROR: Image Invalid, X509_Certificate is NULL!
ERROR: Boot Invalid, RSA_KEY is NULL!
Device is unlocked! Skipping verification...
Device unlocked: %s
Critical partition flashing is not allowed
Partition flashing is not allowed
oem unlock is not allowed
Need wipe userdata. Do 'fastboot oem unlock-go'
Your device has been unlocked and can't be trusted.
```

Interpretation **[INFERRED]**:
1. The device supports a **signed-boot (secure boot) verification path** with an **unlock escape hatch**. If verified boot is enforced, only images whose signature chains to the fused root are accepted; if unlocked, "Skipping verification."
2. Whether secure boot is actually **enforced on a given unit** depends on the device's fuses (PK_HASH) — i.e., on that specific unit's factory state, not just the firmware.

Boot-image format **[VERIFIED]**: classic Android v0 bootimg, page size 2048, `dt_size=0`, no appended signature (kernel + ramdisk only, `trailing=0`). The DTB is appended to the kernel `zImage` (single FDT at the tail; `qcom,msm-id`/`qcom,board-id` present in the DTB header region). Cmdline: `console=ttyHSL0,115200,n8 androidboot.console=ttyHSL0 androidboot.hardware=qcom msm_rtb.filter=0x237 ehci-hcd.park=3 ...`.

---

## 6. What establishes image-verification requirements and secure-boot behavior

The following artifacts (all in the local bundle) are the ones that define **how the bootloader decides whether to accept an image**:

1. **`emmc_appsboot.mbn` (LK/aboot)** — defines the actual runtime policy: `boot_verifier` (X.509 + RSA PKCS#1 signature check), RPMB rollback protection, and fastboot gating (`oem unlock`, `get_unlock_ability`, "Critical partition flashing is not allowed"). **[VERIFIED]**
2. **`sbl1.mbn`** — the first mutable stage; signed as an attested image. Its acceptance is governed by SBL/PBL fuses. **[VERIFIED artifact / INFERRED policy]**
3. **`common/tools/sectools/config/8909/8909_secimage.xml`** — the signing profile actually used for this chipset:
   `msm_part=0x000940E1`, `oem_id=0x0139`, `model_id=0x0002`, `debug=0x2`, `cass_capability=secboot_sha2_root`, `selected_cert_config=qti_presigned_certs`, key size 2048, exponent 3, `num_root_certs=1`. **[VERIFIED]**
   This yields **HW_ID = `0x000940E101390002`** (matches the `04 0139` / `OEM_ID1` tokens also present in the firehose and aboot binaries).
4. **`common/build/bin/asic/pil_split_bins/SecImage_log.txt`** — shows images were OEM-signed using the **Qualcomm QPSA *test* root** (`resources/.../OEM-KEYS/qpsa_rootca.key`, `qpsa_attestca.key`), signing mbn images with a generated attestation certificate. **[VERIFIED]**
   Implication: the released tree was signed with **test/dev keys**, which is consistent with the `dev-keys`/`user` fingerprint and with the firehose loader containing OEM_ID `0x0139`.
5. **`sec.dat`** (428 bytes) — the security data blob referenced by `contents.xml` (`sec_dat="sec.dat"`). Native analysis: contains `"default dat file"`. **[VERIFIED: file + string]** Purpose (hash/version binding) **[INFERRED]**.
6. **`common/build/bin/asic/gpt_{main,backup,both}0.bin` + `patch0.xml`** — UEFI GPT with header/array CRCs; LK separately checks GPT signatures ("GPT: Primary/Backup signatures invalid"). **[VERIFIED]**
7. **The firehose programmers** (`prog_emmc_firehose_8909_{ddr,lite}.mbn`, and `validated_*` variants) — determine what the Sahara/Firehose stages will accept in EDL; acceptance depends on the unit's fused PK_HASH. **[VERIFIED artifacts / INFERRED acceptance]**

**What these do NOT tell us (must be read from the device):** the actual fuses/policy of a specific unit — i.e. whether secure boot is on, whether the bootloader is unlockable, and **the device's real `PK_HASH`**. Those are one-time-programmable values independent of this firmware and are only observable by querying the device (read-only) in EDL/Sahara or fastboot `getvar`.

---

## 7. Safe, read-only firmware-acquisition plan

Goal: obtain a **complete, byte-for-byte backup of the unit's own partitions** and read its security identifiers, without writing anything.

### 7.1 Prerequisites (host)

- `bkerler/edl` (Python 3) or `strongtz/edl-ng` (cross-platform, `read-part` / `dump-rawprogram`).
- `android-tools` / `fastboot` for `fastboot getvar` (if a fastboot mode is reachable).
- The **firehose programmer** appropriate to the unit. Start with the **stock** programmer from this bundle (`prog_emmc_firehose_8909_ddr.mbn`); compare against the BananaHackers loader only after the device identifies itself.
- `usbutils` (`lsusb`) and, on Linux, a udev rule so the EDL device is accessible without root-wide access.
- Ample scratch space: dump the whole device (sum of partitions in §1.5 ≈ tens of GB with `userdata`); dump at least `boot`, `recovery`, `aboot`, `sbl1`, `tz`, `devinfo`, `modemst1/2`, `persist`, `oem`, `keystore`.
- SHA-256 of every dump; keep originals read-only.

### 7.2 Procedure (read-only first)

1. **Identify, don't write.** Enter EDL and let Sahara **report** `MSM_ID`, `OEM_ID`, `MODEL_ID`, `PK_HASH`, serial, SBL version. Compare against §6 (`MSM_ID 0x000940E1`, `OEM_ID 0x0139`, `MODEL_ID 0x0002`) and against the unit's expected values **before** uploading any programmer.
2. Upload a programmer **only** to read. Expect `MSM_ID 0x000940E1`. If the programmer is rejected ("signature of loader wasn't accepted"), stop — do not try to defeat the check.
3. `edl printgpt` / `edl-ng gpt` to read the **actual** on-device GPT (compare with `gpt_main0.bin` in the bundle).
4. Dump partitions to a scratch dir with `edl rl <dir> --genxml` (or `edl-ng dump-rawprogram <dir>`), **skipping `userdata` first** to reduce time/space and privacy exposure.
5. Hash and record everything; keep a separate `docs/ARTIFACTS.md` entry per file (device revision, date, tool version, command line).
6. If fastboot is reachable instead, use **`fastboot getvar all`** / `fastboot oem device-info` to read lock state (`get_unlock_ability`) — **read-only**; do **not** run `oem unlock`.

### 7.3 Recovery prerequisites (before anything else)

- Full stock bundle preserved and hashed (already true locally).
- A verified whole-device dump (§7.2 step 4) **before** any experiment.
- Know the stock reflash path (`rawprogram_unsparse.xml` + `patch0.xml` + all images) and confirm it is complete.
- Confirm battery charge sufficient for a long dump.

### 7.4 Explicit non-actions

No `edl w`, no `fastboot flash`, no `oem unlock`, no `erase`, no GPT rewrite, no fuse operations. Nothing in this plan writes to the device.

---

## 8. Confidence summary

| Claim | Confidence |
| --- | --- |
| SoC = Qualcomm MSM8905 (MSM8909/PM8909 class), ARMv7-A | **High** (local artifacts) |
| Board = F300B "Ceres" (V0–V3), sibling F310B "CeresP2" | **High** (LK strings) |
| OS = KaiOS over Android 6.0.1 / kernel 3.10.49 | **High** |
| Display = ILI9342C QVGA SPI; keyboard = AW9523 + matrix | **High** (DT) |
| Boot chain = PBL→SBL1→LK(aboot)→kernel, with signed-boot support + unlock path | **High** (artifacts) / **Medium** (exact policy per unit) |
| Released images signed with QPSA **test** keys | **High** (SecImage_log) |
| Public vendor kernel/DT for this exact board exists | **None found** (negative result) |
| Existing unit's secure-boot state, PK_HASH, unlockability | **Unknown** — device-dependent |
| BananaHackers F300B loader works on this unit | **Unknown** — must be verified read-only |
| A Spreadtrum F300B variant exists | **Unverified** (contradicts our evidence) |

**Hard blocker to a custom-Linux path:** we do not yet know the **specific unit's** boot-verification state and PK_HASH. Until that is read (read-only), we cannot know whether an unsigned/custom kernel image can be made to boot, nor whether EDL will accept a community programmer.

---

## 9. Next required experiment (single, safe)

**Read-only device identification in EDL (or fastboot) — no writes.**

1. With human approval and the device in hand, enter EDL (try `*`+`#`-while-plugging, then `*`+`Power`).
2. Run only the identification/read path:
   - `edl` Sahara handshake → record `MSM_ID`, `OEM_ID`, `MODEL_ID`, `PK_HASH`, serial.
   - If it succeeds: `edl printgpt`, then dump `boot`, `aboot`, `sbl1`, `devinfo`, `oem` (never `userdata` first).
3. Compare: `PK_HASH` vs the QPSA test-root hash implied by `SecImage_log.txt`; GPT vs `gpt_main0.bin`; `boot` dump vs our `boot.img` hash `3b83bdbe...`.
4. Record `fastboot getvar all` / `oem device-info` if fastboot is reachable.

**Decision gate after this experiment:**
- If the unit reports a **test/dev PK_HASH** (or is unlockable), a vendor-kernel-based bring-up with temporary/non-persistent boot is plausible → proceed to Phase 5 planning.
- If the unit is **fused to a production key** and not unlockable, a custom kernel requires either a signing key we do not have or a bootloader exploit — treat as a likely **hard stop / change-of-target**, documented honestly.

Stop condition met: this report is analysis only. No flashing, erasing, unlocking, exploiting, or partition writes were performed.

---

## 10. Sources

Primary (local artifacts, read-only):
- `LYF-F300B-001-01-54-100521_RepairMyMobile/contents.xml`, `common/build/bin/asic/sparse_images/rawprogram_unsparse.xml`, `common/build/patch0.xml`
- `.../LINUX/android/out/target/product/msm8909_512/{boot.img,recovery.img,emmc_appsboot.mbn}`
- `.../boot_images/build/ms/bin/8909/emmc/{sbl1.mbn,prog_emmc_firehose_8909_ddr.mbn,validated_emmc_firehose_8909_ddr.mbn}`
- `.../common/tools/sectools/config/8909/8909_secimage.xml`, `.../common/build/bin/asic/pil_split_bins/SecImage_log.txt`, `.../common/tools/sectools/resources/build/sec.dat`
- Extracted `vmlinux` (Linux 3.10.49) and appended DTB (`dtb_0.dtb`) from `boot.img`

External:
- BananaHackers EDL/Firehose loader database — https://edl.bananahackers.net/
- BananaHackers Google Group, "All MSM8905/8909 (Qualcomm 205/210) firehose loader collection initiative" — https://groups.google.com/g/bananahackers/c/T2RmKKGvGNI
- BananaHackers wiki, JioPhone devices — https://wiki.bananahackers.net/en/devices/jio-phone
- BananaHackers model page — https://bananahackers.net/Jio%20Phone.html
- BananaHackers EDL tools / cross-platform EDL usage — https://bananahackers.net/edl.html
- KaiOS.dev, "What's Next for the JioPhone?" — https://kaios.dev/2023/08/whats-next-for-the-jiophone/
- BananaHackers Google Group, "[FIRMWARE] Jio All Models firmware Request thread" (references `LYF-F300B-001-01-54-100521.rar`, 2021-07-14) — https://groups.google.com/g/bananahackers/c/ybRmzJLN_8Y
- CAF downstream kernel base `msm-3.10` — https://android.googlesource.com/kernel/msm/
- `bkerler/edl` — https://github.com/bkerler/edl ; `strongtz/edl-ng` — https://github.com/strongtz/edl-ng
- Mainline MSM8909/8916 references — https://github.com/msm8916-mainline (and forks)
