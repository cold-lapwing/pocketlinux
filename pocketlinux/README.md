# PocketLinux — native Linux on the JioPhone

Investigation into running a real native Linux userspace — and a terminal that
executes actual commands rather than emulating them — on the JioPhone 2 family,
**without replacing the stock KaiOS firmware**.

All work here is static, read-only analysis of vendor firmware, plus host-side
tooling. One partition write has been performed, with explicit operator
approval and a documented backup: the userdata image was seeded with an ADB host
key so `adb` could work at all (see `docs/ADB_AUTHORIZATION.md`). Every other
step that writes to a partition requires the same explicit approval and is gated
behind `scripts/preflight.sh`.

## Device

| | |
|---|---|
| Model | JioPhone 2 — **F20A** (target, older/squarer) and **F300B** (reference image) |
| SoC | Qualcomm MSM8905 / MSM8909, ARMv7-A 32-bit |
| Stock OS | KaiOS 2.5 over Android 6.0.1, Gecko 48.0a2 |
| Build analysed | `LYF-F300B-001-01-54-100521`, `kaios_jio_quoin_2_5_20180731_R2_ER1_production` |
| Storage | eMMC, GPT, dm-verity on `/system` |
| Input | QWERTY keypad via AW9523; **no side volume or power buttons** |

## Findings

| Finding | Status |
|---|---|
| `startUniversalCommand(cmd, true)` runs `/system/bin/sh -c cmd` as **root** via `nsIProcess`, no whitelist. This is the native-exec primitive a terminal app needs. | **VERIFIED** (F300B) |
| `execCmdLE` is a restricted wrapper: fixed command list plus an allowlisted path set, and its argument filter only blocks `>`, leaving `;`, `\|`, `&&` and `$( )` as a latent injection surface. | **VERIFIED** (F300B) |
| `adb` stays `unauthorized` forever because `adbd` asks the **Android framework** for host-key approval, and KaiOS runs `b2g` instead of `system_server`. No consent dialog exists anywhere in the userland. | **VERIFIED** |
| The fix is to pre-seed `/data/misc/adb/adb_keys` in the userdata partition. | **VERIFIED on hardware** — written 2026-12-14, `adb` reports `device` on every boot |
| EDL (`05c6:9008`) **is** reachable by holding **UP+DOWN** while plugging USB; reproduced repeatedly on 2026-12-13. The earlier "no key combination" conclusion was wrong. See `docs/EDL_PROGRESS.md`. | **VERIFIED on hardware** |
| Stock recovery trusts a **Jio OEM RSA key**, not AOSP testkey, so self-signed OTA packages are rejected. | **VERIFIED** (F300B image) |
| Recovery `adbd` accepts a host without authorization and exposes only `sideload:` — no shell, push or reboot. | **VERIFIED** (F20A, on device) |
| LK fastboot is reachable on this unit — `18d1:d00d` was observed enumerating for 14 s — giving a partition-write channel without EDL. | **VERIFIED** (mode reached; key combination still unidentified) |

The full reasoning, evidence and falsification notes are in `docs/`; the
`VERIFIED` / `INFERRED` / `UNKNOWN` labels are used consistently throughout.

## Layout

```
docs/      analysis: architecture, boot chain, ADB authorization, EDL progress,
           app install, boot-mode entry, feasibility, artifacts, hardware,
           environment, unknowns
re/        extracted, human-readable artefacts: partition table, DTS, kernel config,
           bootloader strings, KaiOS build.prop and recovered engine sources
scripts/   host-side tooling (read-only unless a subcommand says otherwise)
ui/        device apps built here (kaios-terminal: a QWERTY terminal app)
```

Firmware binaries are deliberately **not** included. `re/` holds only text
extracts produced from them; provenance and hashes for the original images are
recorded in `docs/ARTIFACTS.md`.

## Scripts

| Script | Purpose |
|---|---|
| `check-environment.sh` | Verify host toolchain prerequisites |
| `re_unsparse.py` | Convert Android sparse images to raw |
| `re_parse_gpt.py` | Decode the GPT from a raw disk image |
| `re_extract_bootimg.py` | Split an Android boot image into kernel, ramdisk, DTB |
| `re_decode_keymap.py` | Decode the keypad matrix mapping |
| `re_analyze_elf.py`, `re_summarize_mbn.py`, `re_find_xrefs.py` | ELF / MBN inspection and string-xref recovery |
| `usb_watch.sh` | Log every USB device add/remove and decode the IDs this phone family uses |
| `preflight.sh` | **Hard gate.** Refuses F300B-derived artefacts, and with `--device` refuses a unit whose Sahara MSM_ID/PK_HASH is not the allowlisted F20A |
| `sahara_identify.py` | Read-only Sahara identity read (HWID, PK_HASH, serial) — no programmer, no firehose command |
| `edl_full_dump.sh` | Read-only EDL dump: GPT, every partition, QFPROM, sha256 manifest |
| `edl_wrap_bss.py` | Wrap a firehose programmer with a BSS-zeroing shim so MSM8905 PBL accepts it |
| `edl_userdata_patch.sh` | **Writes partitions.** `probe` is read-only; `patch`/`verify` act on a local image; `flash`/`restore` require typed confirmation |
| `adb_key_seed.sh` | Build/verify a userdata image carrying `/misc/adb/adb_keys` over the fastboot channel (alternative to the EDL route) |
| `kaios_devtools_install.py` | Install a packaged app over the b2g devtools socket — what WebIDE does, minus WebIDE |
| `kaios_termd.sh` | On-device command bridge: `toybox nc` bound to loopback, one shell per connection |
| `kaios_termd_start.sh` | Start/stop/status that bridge from the host, detached from the adb session |

## Safety rules

- Read-only investigation comes first; originals are preserved unmodified.
- No flashing, raw-partition writes, erase, unlock or exploit without explicit approval.
- Evidence before assumptions — unsupported claims are marked `UNKNOWN`, not guessed.
- No kernel compilation or distro work until a viable boot path is established.

## Status

The device-side channel exists: **EDL works** (UP+DOWN while plugging USB, RAM-only
loader bypass, read-only dumps) and **ADB works** (host key seeded into userdata;
`adb devices` reports `device` on every boot). That closes the original blocker.

What is done with it:

- `ui/kaios-terminal` — a certified KaiOS app that types real shell commands on
  the physical QWERTY keyboard. It cannot spawn a process itself, so it talks to
  a loopback command bridge (`scripts/kaios_termd.sh`, `toybox nc -L`).
- `docs/KAIOS_APP_INSTALL.md` — installing packaged apps over the devtools
  socket, no WebIDE and no `adb install`.

What is still missing:

- **Root.** `adb` gives uid 2000; `/system` is read-only under dm-verity and
  `/data/b2g` is root-only, so the stock apps cannot be patched in place. The
  route under consideration is executing JS in the `b2g` parent (already uid 0)
  through the devtools chrome scope, then `mount -o remount,rw /system`.
- A root bridge, so the terminal is a root shell rather than a `shell` one.

After that the Tier-0 plan applies: a certified app driving
`startUniversalCommand`, with a Debian armhf chroot on microSD for package
breadth.
