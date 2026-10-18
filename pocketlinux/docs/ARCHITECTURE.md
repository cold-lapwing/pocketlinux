# Architecture (Phase 4)

## Target
PocketLinux = Debian-based minimal rootfs running on JioPhone F300B, keyboard-first terminal.

## High-level
- Bootloader (unknown type/state) loads Android bootimg (kernel+ramdisk)
- Kernel: candidate vendor kernel (LF.BR.1.2.8.c2) or mainline MSM8909 if adapted
- Initramfs/ramdisk: minimal init to mount rootfs, bring up console, start services
- Rootfs: Debian (armhf/armel depending on toolchain; MSM8905 is 32-bit ARMv7-A) via debootstrap/cross-compile
- Userspace: minimal shell + sshd + network utils + tmux + git as needed

## Bananian reference (lessons)
- Bananian demonstrates: Debian userspace on feature phone (8110 4G), custom startup, integration with device-specific kernel bits. Good template for structure, not for hardware specifics.
- Build system produces kernel+rootfs artifacts for target. Similar pattern applicable if we adapt.

## Components
- kernel/: kernel source/config/patches (if obtained)
- device/: DT, board-specific config, keymaps
- rootfs/: debootstrap scripts, packages, configs
- ui/: terminal-first UX (scripts, tmux config)
- build/: build automation, reproducible scripts
