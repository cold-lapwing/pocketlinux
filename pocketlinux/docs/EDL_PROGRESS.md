# F20A EDL progress log

Status: **Firehose works on the F20A.** PBL auth bypass (CVE-2026-25262) in
RAM, plus a BSS-zeroing shim wrapped around the JioPhone 2 loader; the full GPT
was read over EDL on 2026-12-14 with no writes. The ADB authorization goal was
then met by seeding the host key into userdata over the same channel — see
[ADB_AUTHORIZATION.md](ADB_AUTHORIZATION.md) §7–§11. Remaining goal is root:
`/system` is mounted read-only under dm-verity, so the stock apps cannot be
patched in place yet.
Last updated: 2026-12-15
Device: JioPhone 2 **F20A**, MSM8905, HWID `0x000940e100000000`,
PK_HASH `585a4f04deef19030f8198f3d46f432493ae3bb60f18b095e3780f5e82d7223a`,
serial `0x1368e2f8`, Sahara v2.

Constraints for every experiment below: **read-only** on the device (no
partition writes), **no F300B-derived data**, and no loader execution unless the
PBL itself reports `END_TRANSFER status 0`.

## 1. Correction: UP+DOWN does reach EDL

`docs/BOOT_MODE_ENTRY.md` says no key combination can reach EDL. That is wrong
for this unit. Power off, hold **UP+DOWN**, plug USB → `05c6:9008`
(QHSUSB__BULK, Sahara v2). Reproduced several times on 2026-12-13. The old
analysis described the SBL `EMERGENCY_DLOAD` path, not the PBL's own key
sampling.

## 2. Sahara packet decoding (this mattered)

The `END_TRANSFER` packet is `cmd, len, image_id, status` (Qualcomm struct).
Earlier logs in this repo called the *image_id* the status:

```
04 00 00 00 | 10 00 00 00 | 0d 00 00 00 | 00 04 00 00
  END_TRANSFER            image_id=0x0d    status=0x400
```

- `image_id=0x0d` (13) is just the programmer image ID echoed back.
- `status=0x400` is **not** in the standard Sahara NAK table (that ends around
  `0x26`). It is a vendor/PBL-specific refusal code. Meaning still unknown.
- `sahara_trace.py` and `sahara_memread.py` have been corrected to print both
  fields.

## 3. Experiment log

### 3.1 edl.py + CAT B35 loader — 14:01

`HELLO ver=2 ver_min=1 max_cmd_len=1024 mode=0`, then the HELLO_RESP that
edl.py sends (`max_cmd_len=1024`, reserved fields `1..6`, mode 0):

```
<- END_TRANSFER image_id=0x0d status=0x400
```

PBL refused **before requesting one byte** (0 of 155992 bytes transferred).

### 3.2 MEMORY_DEBUG probe — 16:22

HELLO_RESP `mode=2` (memory debug), `max_cmd_len=1024`, reserved zeroed:

```
<- END_TRANSFER image_id=0x0d status=0x400
```

No PBL ROM dump. This closes the read-only "verify Kyopwna offsets first" plan.

### 3.3 USB port reset — 16:31

`dev.reset()` removed the phone from the bus entirely (`lsusb` empty). It acts
as a soft power-cycle: the phone must be power-cycled and EDL re-entered.

### 3.4 HELLO_RESP format test — 16:39 (breakthrough)

Fresh device, qcserial had bound interface 0 (`EBUSY`). `dev.detach_kernel_driver(0)`
works **without root**; after that the interface claims normally.

HELLO_RESP in Kyopwna's deauther format — `max_cmd_len=0`, mode echoed from
HELLO, reserved fields zeroed:

```
-> HELLO_RESP 02 00000030 02000000 01000000 00000000 00000000 + 24 zero bytes
<- READ_DATA id=0xd offset=0x0000 size=0x34
<- READ_DATA id=0xd offset=0x0034 size=0x120
<- READ_DATA id=0xd offset=0x1000 size=0x1000
<- READ_DATA id=0xd offset=0x2000 size=0x0a48
```

Those offsets/sizes match the CAT loader's ELF exactly:

| request | ELF meaning |
|---|---|
| `0x0 + 0x34` | ELF header (52 bytes) |
| `0x34 + 0x120` | 9 program headers × 32 bytes |
| `0x1000 + 0x1000` and `0x2000 + 0xa48` | hash segment, phdr[1] `p_offset=0x1000`, `p_filesz=0x1a48` |

All four requests were answered with the file contents. Then the PBL went
**silent**: no `END_TRANSFER` (neither success nor `0x21` hash-table failure),
no re-enumeration, and a firehose `<nop/>` XML got no reply. The device still
enumerates as `05c6:9008` but does not answer. A fresh EDL entry is needed.

**Conclusion:** the blocker was the HELLO_RESP contents, not the device's
signature policy. With `max_cmd_len=0` + zeroed reserved fields the PBL enters
image transfer and parses an external ELF hash segment. The attack surface
Kyopwna targets is reachable on this PBL.

### 3.5 First Kyopwna attempt — 16:47 (did not run)

The phone had not been power-cycled; `lsusb` still showed the same wedged
device (address 066, string descriptors failing). `firehose-deauther.py`
connected but its first bulk read failed with `EIO` instead of a HELLO, so the
payload was never sent. `clear_halt` on both endpoints also failed. A battery
pull is required before the next attempt.

### 3.6 Kyopwna deauther on MSM8905 — 16:58 (SUCCESS)

Fresh EDL session, `firehose-deauther.py` with **no flags**:

```
Connected (EP_IN=0x81, EP_OUT=0x01)
Waiting for HELLO...
HELLO: version=2, mode=0
END_TRANSFER: success (19 transfers)
fin
PWNED! USB will re-enumerate shortly.
```

The crafted ELF was accepted, the hash-table write executed, the auth pointers
were patched in PBL RAM, and the USB re-enumerated. **CVE-2026-25262 works on
MSM8905 even though the chip is not in the published affected list.** RAM only;
no eMMC write, no `--disable-wp`.

### 3.7 Loader upload — auth bypass confirmed end-to-end

With `edl.py` (HELLO_RESP reserved fields zeroed) and
`kyopwna/images/KyopwnaLoader.mbn`:

```
sahara - Uploading loader /tmp/opencode/kyopwna/images/KyopwnaLoader.mbn ...
sahara - 32-Bit mode detected.
sahara - Loader successfully uploaded.
```

The test-signed loader that the fused PK_HASH would normally reject went
through. But the loader is an E4610/MSM8909 build and dies on this device:

```
DeviceClass - USBError(19, 'No such device')
Loader didn't respond to configure even with SkipStorageInit=1,
it seems to be incompatible with this device.
```

The phone then rebooted to KaiOS and the RAM patch was lost (expected — it never
persists). Remaining step: a **JioPhone 2 (F20A/MSM8905) firehose programmer**,
e.g. `prog_emmc_firehose_8909_ddr.mbn` posted to the BananaHackers MSM8905/8909
loader thread in 2019.

### 3.8 ADB came up after the reboot

`adb devices` now lists `a10dd11  unauthorized` over `05c6:9091` — adbd is
running on the phone and is asking for an RSA authorization. Host key
fingerprint: `35:BD:06:67:61:B1:62:72:BC:57:8E:55:49:C8:96:FB`. Accepting the
on-device prompt would give the ADB channel the OmniSD/WebIDE route needs.

### 3.9 Loader crash root cause: the PBL does not zero .bss — 2026-12-14

[shuumaku's 805SH write-up](https://blog.shuumaku.net/posts/cve-2026-25262-sharp-805sh/)
documents the same failure on another MSM8909: the PBL copies the programmer's
ELF segments but never zeroes the `memsz - filesz` tail, so the programmer's
`.bss` contains stale SRAM/DDR and it raises a data abort during early init
(`DFSR=1`, faulting pointer read out of `.bss`). The fix is a shim that zeroes
the non-DDR `.bss` ranges from the program headers, then jumps to the real
entry. On the F20A every loader so far fails the same way, which fits:

| loader | .bss ranges it needs zeroed |
|---|---|
| `uhwid_jio2.mbn` | `0x08046000-0x0804c000`, `0x080518a0-0x0805c7c0`, `0x00223978-0x00223bb4` |
| `prog_emmc_firehose_8909_ddr.mbn` | same |
| `generic msm8909 fhprg_peek` | `0x00205000-0x0020e000`, `0x08046000-0x0804c000`, `0x080506e0-0x08057854`, `0x00223868-0x00223888` |

DDR ranges (`0x80000000`, `0x87c00000`) must **not** be touched: DDR is not up
yet when the PBL hands over.

`scripts/edl_wrap_bss.py` adds the shim (14 ARM instructions + range table) as
an extra `PT_LOAD` segment at `0x0805D000` (the page above this loader family's
`.bss`; the deauther shellcode already executes from `0x0805C000`) and points
`e_entry` at it. Candidates built 2026-12-14:

| file | built from | real entry |
|---|---|---|
| `/tmp/opencode/prog/out/uhwid_jio2_bssfix.mbn` | `uhwid_jio2.mbn` (JioPhone 2 community loader) | `0x080087b0` |
| `/tmp/opencode/prog/out/prog_emmc_firehose_8909_ddr_bssfix.mbn` | the F300B-derived loader already in the repo | `0x080087b0` |
| `/tmp/opencode/prog/out/generic_peek_bssfix.mbn` | bkerler `msm8909/…_fhprg_peek.bin` | `0x08008710` |

Shim instructions match the published `msm8909.CVE-2026-25262.zbss_mmuon.mbn`
byte for byte apart from the patched addresses. Emulated under Unicorn (ARM)
for each candidate: every listed range ends up zero, DDR is untouched, and
control lands on the real entry. **Not yet executed on the phone.**

Run order stays read-only: battery pull → UP+DOWN → battery+USB →
`firehose-deauther.py` (no flags) → `edl.py --loader=<bssfix> printgpt`.

### 3.10 First successful firehose session — 2026-12-14 (READ-ONLY)

EDL entered with battery pull → hold UP+DOWN → battery + USB. Deauther with no
flags: `END_TRANSFER: success (19 transfers)` / `PWNED!`. After re-enumeration:

```
$ edl.py --loader=/tmp/opencode/prog/out/uhwid_jio2_bssfix.mbn printgpt
sahara - Loader successfully uploaded.
main - Trying to connect to firehose loader ...
firehose - Nop succeeded.
firehose - TargetName=MSM8909
firehose - MemoryName=eMMC
firehose - Version=1
```

Full GPT parsed (transcript: `re/gpt_f20a_2026-12-14.txt`). 36 partitions,
total disk `0xE2000000` (3.5 GiB): boot 32 MiB @ `0x0c18c000`, system 800 MiB @
`0x0e18c000`, userdata `0x3dffbe00` @ `0xa4000000`, recovery 32 MiB, devinfo
1 MiB.

Two harmless client complaints:
- no `--memory`, so edl.py assumed UFS; the device reported eMMC. Pass
  `--memory=emmc` on future commands.
- `sector size in XML 4096 does not match disk sector size 512`; the GPT still
  parsed correctly as 512-byte sectors.

No partition was written. The auth patch and the shimmed loader exist in RAM
only — a reboot returns the phone to stock KaiOS.

### 3.11 First write — userdata ADB key seed, 2026-12-14 (APPROVED)

Operator explicitly approved exactly one write: the `userdata` partition, with
the stock contents plus `/misc/adb/adb_keys`.

1. `r userdata` → `userdata_stock.img` (2031583 sectors, 992 MiB, read-only).
2. Dump had a dirty journal (`needs_recovery`), so `e2fsck -fy` replayed it on
   the copy; a follow-up `e2fsck -fn` returned 0.
3. `debugfs`: wrote `~/.android/adbkey.pub` to `/misc/adb/adb_keys`
   (0640, uid 0, gid 2000); `e2fsck -fn` returned 0 again.
4. `w userdata userdata_seeded.img` → `Wrote ... to sector 5373952`, rc=0.
   No other partition was touched.
5. `reset` — device dropped off USB and booted KaiOS.

Result: `adb devices` reports `a10dd11 device` with no authorization prompt.
Full record in `docs/ADB_AUTHORIZATION.md` §7–§8.

## 4. What this means for Kyopwna

`firehose-deauther.py` (CVE-2026-25262) sends exactly the HELLO_RESP format that
just worked. Its ELF puts the crafted hash payload at `0x08003500`, shellcode at
`0x0805C000`, and a fake vtable at `0x08003518` → `0x08003520` filled with the
`return 1` gadget `0x00100B40`; the shellcode patches auth pointers at
`0x00083054` → `0x00106524` and calls PBL functions `0x00084EE0`,
`0x0004458C`, `0x00084A00`, `0x0006447C`.

Open risks:

- Every one of those addresses is from the **Kyocera E4610 (MSM8909)** PBL.
  This unit is MSM8905 and MSM8905 is not in the published CVE affected list.
- The PBL's silence after the CAT loader's hash segment could be a failed
  signature check with no NAK, or a parser hang. Either way, a mismatched
  Kyopwna payload will probably hang the same way.
- Failure mode is a hang + battery pull. The deauther writes **RAM only**; it
  never calls CMD6/CMD29 and never touches eMMC (that is only the
  `--disable-wp` variants, which must not be used).

## 5. Next steps

**ADB (unblocks the original goal):**

1. Accept the on-device "Allow USB debugging" prompt (fingerprint
   `35:BD:06:67:61:B1:62:72:BC:57:8E:55:49:C8:96:FB`). If no prompt appears,
   unlock the phone and check Settings → Device → Developer → ADB debugging.
2. Then `adb shell`, and continue with the OmniSD / WebIDE install.

**EDL (done 2026-12-14, kept for reference):**

1. Build the wrapper for a loader you have: `scripts/edl_wrap_bss.py <loader> <out>`
   (see §3.9 for the candidates already built).
2. Power-cycle, re-enter EDL (power off → hold UP+DOWN → battery+USB).
3. Run `firehose-deauther.py` with no flags (RAM-only auth bypass).
4. `edl.py --memory=emmc --loader=<out> printgpt`, then only read-only `r` dumps.
5. No writes without a separate decision. Never `--disable-wp`.

Never run: `flasher.py`, `exploit.py`, `--disable-wp`, `--disable-wp-sharp`,
`edl w/wl/wf/ws`.

## 6. Tooling

`/tmp` was wiped mid-session, so the 16:39 scripts and the CAT loader are gone.
Current working copies:

| Path | Purpose |
|---|---|
| `/tmp/opencode/kyopwna/scripts/firehose-deauther.py` | RAM-only PBL auth deauther (E4610 payload) — works on this unit |
| `/tmp/opencode/kyopwna/images/KyopwnaLoader.mbn` | E4610/MSM8909 programmer; uploads but crashes at firehose init here |
| `/tmp/opencode/edl/edl.py` | bkerler EDL client, cloned 2026-12-13 |
| `/tmp/opencode/venv` | venv with edl requirements, keystone, unicorn |
| `scripts/edl_wrap_bss.py` | adds the .bss-zeroing shim to any loader ELF |
| `/tmp/opencode/prog/out/*_bssfix.mbn` | shimmed loaders used on 2026-12-14 (regenerate with the script) |

Local patches applied to the edl clone (both required on this unit):

1. `edlclient/Library/sahara.py` `cmd_hello`: reserved fields `1..6` → `0`.
2. `edlclient/Library/Connection/seriallib.py`: move/duplicate
   `from types import ModuleType` above the first annotation (the 2026-12-14
   clone imports it *after* `termios: ModuleType | None`, so import dies with
   `NameError` on Python 3.12).

## 7. Practical notes

- `qcserial` + ModemManager bind interface 0 of a fresh `05c6:9008`; every claim
  fails with `EBUSY` until `dev.detach_kernel_driver(0)` is called. That call
  worked as the normal user.
- A USB port reset (`dev.reset()`) is a soft power-cycle and drops the phone off
  the bus. Re-entering EDL is always required after a failed Sahara session.
- The PBL is silent (not `END_TRANSFER`) after the hash segment of an untrusted
  loader. Do not interpret silence as success.
