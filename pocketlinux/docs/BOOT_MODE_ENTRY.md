# Boot-mode entry on the JioPhone 2 (F20A / F300B)

Status: **superseded** — EDL *is* reachable by holding UP+DOWN (verified on hardware)
Last updated: 2026-12-13

> **Correction (2026-12-13):** the "no key combination" conclusion below is
> wrong for this unit. Power off, hold **UP+DOWN**, plug USB → `05c6:9008`;
> reproduced repeatedly. See [EDL_PROGRESS.md](EDL_PROGRESS.md) for the current
> state of EDL work. Section 1 is kept as history only.

## 1. Why no button combination will ever reach EDL **[DISPROVEN — see banner]**

The bootloader's download-mode path is stock LK code:

```c
if (keys_get_state(KEY_VOLUMEUP) && keys_get_state(KEY_VOLUMEDOWN))
{
    dprintf(ALWAYS, "dload mode key sequence detected\n");
    if (set_download_mode(EMERGENCY_DLOAD))
        dprintf(CRITICAL, "dload mode not supported by target\n");
}
```

Both strings are present verbatim in the F300B `emmc_appsboot.mbn`:

```
0x555b8  dload mode key sequence detected
0x555dc  dload mode not supported by target
0x55600  Failed to reboot into dload mode
0x55624  Press Qkey+PWR into fastboot TRUE
```

The condition requires **both volume keys**. The JioPhone 2 has none:

> "The JioPhone 2 has no power or volume buttons on the sides."
> — Beebom, JioPhone 2 hands-on

`KEY_VOLUMEUP` and `KEY_VOLUMEDOWN` are therefore unreachable, the branch can
never be taken, and **EDL (Sahara / `05c6:9008`) cannot be entered by holding
keys on this hardware**. Every failed attempt produced `05c6:f000` (pre-boot)
followed by `05c6:9091` (normal boot), which is exactly what this predicts.

`EMERGENCY_DLOAD` is the same state as QDLoader 9008: the PBL stops and waits
for a firehose programmer over USB.

### Consequence

Options that remain for EDL:

| Method | Notes |
|---|---|
| Deep-flash / EDL cable | Shorts D+ to GND (or via ~1–10 kΩ) at plug-in, forcing the PBL into download mode. Hardware only. |
| PCB test point | Short the EDL/DL pin pair while powering on. Needs board access. |
| Software trigger | `adb reboot edl` or a fastboot `oem` command — both need a working channel first. |

## 2. The OEM added a QWERTY-based fastboot path **[VERIFIED on hardware]**

`Press Qkey+PWR into fastboot TRUE` is not upstream LK text; it is a Quoin/Jio
addition. On a QWERTY JioPhone 2, "Qkey" is plausibly the literal **Q** key and
"PWR" the power (end-call) key.

A USB watcher captured the fastboot identity while the unit was power-cycled:

```
22:08:24  + ID 18d1:d00d
22:08:38  - ID 18d1:d00d
```

`18d1:d00d` is LK fastboot, so the vendor addition is **live, not dead code** —
some button combination does reach fastboot on this device. It remained
enumerated for 14 s and then disappeared, meaning the phone was reset before any
host command was issued (fastboot does not time out on its own). The exact
combination still has to be pinned down; Q + power is the candidate.

Fastboot gives a direct partition-write channel **without EDL**, which is the
better outcome: see section 3.

## 3. What fastboot would allow **[VERIFIED from strings]**

`emmc_appsboot.mbn` contains the standard LK gating messages:

```
Critical partition flashing is not allowed
Partition flashing is not allowed
device is locked. Cannot erase
unlock device to flash keystore
unlock device to use this command
oem unlock is not allowed
Need wipe userdata. Do 'fastboot oem unlock-go'
Device is unlocked! Skipping verification...
```

LK distinguishes **critical** partitions (boot, recovery, aboot, sbl1, …) from
ordinary ones. On a locked device the critical set is refused, but `userdata`
is normally flashable. That is exactly the partition this project needs.

Probe order once `fastboot devices` responds:

```
fastboot getvar all
fastboot oem device-info        # lock state, unlock ability
fastboot flash userdata <patched-userdata.img>
fastboot reboot
```

Do **not** run `fastboot oem unlock-go` first: it requires wiping userdata and
may be refused outright (`oem unlock is not allowed`). Flashing `userdata`
directly is both smaller and reversible.

## 4. Routes ruled out

### Recovery OTA **[VERIFIED dead]**

`recovery.img` from the F300B bundle carries its trust anchor at `/res/keys`:

```
v2 {64,0x0cb0ca51,{...64 words...},{...64 words...}}
```

Parsed to a 2048-bit RSA modulus starting `9a2021db182b3de638…`. This is **not**
the AOSP `testkey` (`d6931904dec60b24…`). No private key for it exists in the
bundle, and Qualcomm secboot example keys are unrelated. A self-signed OTA is
rejected by the stock verifier, matching community reports of
`failed to verify whole-file signature` on JioPhone recovery.

The bundle does contain a usable ARM `updater` (`OTA/bin/updater`,
`recovery_api_version=3`, edify: `mount`, `package_extract_file`, `run_program`,
`set_metadata`), so the OTA format itself is not the obstacle — only the key.

### Browser → root exec **[VERIFIED dead]**

W2D (w2d.js.org) is a plain web page. "Open Developer menu" works because it
uses `MozActivity`, which any page may fire. Its "Set ADB port to 5555" button
requires `navigator.engmodeExtension` / `jrdExtension` / `kaiosExtension`
permission, which the Browser app does not hold on this build — hence
"failed to set adbd properties". No web page can reach a command API.

## 5. Observability

`pocketlinux/scripts/usb_watch.sh [seconds]` logs every USB device add/remove
with its vendor:product ID and decodes the IDs this phone family uses:

| ID | Meaning |
|---|---|
| `05c6:9008` | EDL / Sahara — EDL tool proceeds automatically |
| `18d1:d00d`, `05c6:9006` | LK fastboot |
| `05c6:f000` | pre-boot composite (no key held at power-on) |
| `05c6:900e` | Qualcomm diag only, not EDL |
| `05c6:f003` | Android diag, no adb |
| `05c6:9091` | Android composite, booted normally |
| `05c6:9039` | Android composite with adb service |
