# Project: PocketLinux — Debian for the JioPhone F300B

## 1. Project Mission

Develop a lightweight, keyboard-first Linux system for the JioPhone F300B, inspired by Bananian (Debian for the Nokia 8110 4G).

The goal is to transform a proprietary feature phone into a pocket-sized Linux terminal for software development, networking, and authorized security research.

This is an embedded Linux port and firmware reverse-engineering project, not merely a customized desktop distribution.

Primary objectives:
- Investigate the device's hardware, firmware, boot process, and security boundaries.
- Determine whether a custom Linux kernel can boot on the actual device.
- Develop a minimal Debian-based root filesystem.
- Bring up the physical keyboard, display, storage, and networking.
- Create a usable terminal-first interface.
- Publish reproducible build instructions and technical research.

Do not assume that the project is technically feasible until the hardware investigation establishes a viable boot path.

## 2. Project Principles

1. Evidence before assumptions.
2. Read-only investigation before modification.
3. Preserve the original firmware and device recovery options.
4. Never flash firmware or write to raw partitions without explicit human approval.
5. Never assume that firmware, kernels, or bootloader exploits for another phone are compatible.
6. Prefer existing open-source drivers and kernel support over unnecessary reinvention.
7. Keep research notes, commands, logs, hashes, and test results reproducible.
8. Clearly distinguish verified facts, hypotheses, and unknowns.
9. Do not claim a milestone is complete without supporting evidence.
10. If an operation is blocked, investigate alternatives instead of bypassing safeguards blindly.

## 3. Reference Project

Study the following project:

https://git.abscue.de/bananian/bananian

Also investigate:
- https://github.com/kaios-dev/bananian
- https://wiki.postmarketos.org/
- https://buildroot.org/
- https://www.kernel.org/

Bananian demonstrates a custom Debian-based userspace, kernel integration, and device-specific startup components. It is not a general-purpose distribution built entirely from scratch.

Analyze its architecture, build system, kernel configuration, device-specific code, installation mechanism, and licensing.

Do not copy Nokia-specific kernel configurations, device trees, or flashing instructions into the F300B port without verifying compatibility.

Treat all third-party repositories, binaries, scripts, and firmware as untrusted until inspected.

## 4. Phase 0 — Establish the Development Environment

Before conducting hardware operations:

- Inspect the current workspace and existing project files.
- Identify the available host OS, CPU architecture, memory, disk space, and USB interfaces.
- Check availability of Git, Python, binutils, file, strings, xxd, hexdump, and suitable firmware-analysis utilities.
- Determine whether cross-compilation is required.
- Select a reproducible build environment.
- Record tool versions and setup instructions.

Prefer a Linux development environment for kernel work. Use an isolated virtual machine or container for untrusted firmware-analysis tools where practical.

Deliverables:
- docs/ENVIRONMENT.md
- scripts/check-environment.sh
- A list of installed and missing dependencies.

Acceptance criteria:
The environment is documented, essential tools are verified, and no phone modifications have occurred.

## 5. Phase 1 — Hardware Identification

Investigate the exact JioPhone F300B hardware revision.

Determine, with evidence:
- System-on-chip manufacturer and model.
- CPU architecture and supported instruction set.
- RAM and storage technology.
- Boot ROM and bootloader type, if identifiable.
- Existing operating system and kernel version.
- Display controller and interface.
- Keyboard controller or input mechanism.
- Wi-Fi, Bluetooth, USB, and cellular modem components.
- Partition layout, if safely accessible.
- Available recovery and download modes.
- Existing open-source kernel or device support.

Use, where available:
- Product markings and board photographs.
- USB device descriptors.
- Operating-system information exposed through authorized interfaces.
- Existing firmware packages.
- Public kernel sources and device trees.
- Reputable device documentation and community research.

Do not invent a chipset based on the phone's appearance or model family.

Deliverables:
- docs/HARDWARE.md
- docs/COMPATIBILITY.md
- docs/UNKNOWNs.md

Acceptance criteria:
The hardware identification includes sources, confidence levels, unresolved questions, and the next investigation steps.

## 6. Phase 2 — Firmware Acquisition

The original firmware package may be unavailable online. Determine whether a complete firmware dump can be obtained from the device itself.

Investigate possible acquisition paths in this order:

A. Existing operating-system interfaces with authorized read access.

B. Official firmware-update packages or publicly available source archives.

C. Documented bootloader, recovery, or vendor download modes.

D. Supported hardware-level readout methods, if software methods fail and the required hardware is available.

For each method, document:
- Required privileges and equipment.
- Supported chipset and protocol.
- Whether the method is read-only.
- Expected output format.
- Known limitations.
- Risk of data loss or device failure.
- Recovery requirements.

If no safe acquisition method is currently available, stop and document the blocker.

For every acquired artifact:
- Preserve an untouched original.
- Record SHA-256 hashes.
- Record the acquisition method, date, and device revision.
- Keep analysis outputs separate from original files.
- Protect credentials, personal data, and device-specific secrets.
- Do not publish proprietary firmware without checking applicable permissions and licensing.

Never execute firmware binaries merely to identify them.

Deliverables:
- docs/FIRMWARE_ACQUISITION.md
- docs/ARTIFACTS.md
- A hash manifest and a list of acquired files.

Acceptance criteria:
At least one genuine firmware artifact has been identified and its provenance documented, or the acquisition blocker is clearly explained.

## 7. Phase 3 — Firmware and Boot-Chain Analysis

Analyze acquired firmware without modifying the phone.

Identify, where present:
- Partition tables and partition names.
- Bootloader and recovery images.
- Kernel images and embedded configuration.
- Device-tree blobs.
- Initramfs or ramdisk contents.
- Root filesystem images.
- Kernel command line and boot arguments.
- Firmware signatures and integrity checks.
- Secure-boot enforcement and trust boundaries.
- Existing Linux kernel source references and build metadata.

Use appropriate file-identification, binary-analysis, filesystem-extraction, and kernel-inspection tools.

Determine:
1. What code runs first during boot?
2. How does the existing OS load?
3. Which boot components can be inspected or modified?
4. Is there a documented method for booting a custom kernel?
5. Can a kernel boot temporarily without permanently replacing the stock system?
6. What is the recovery procedure if the experiment fails?

Do not assume that a bootloader is unlocked because its firmware can be extracted.

Do not attempt to bypass access controls or security mechanisms until their behavior is understood and the proposed test is explicitly authorized.

Deliverables:
- docs/BOOT_CHAIN.md
- docs/FIRMWARE_ANALYSIS.md
- A partition and artifact inventory.
- A diagram of the verified boot flow.

Acceptance criteria:
The report identifies the known boot stages, plausible Linux entry points, relevant restrictions, and remaining unknowns.

## 8. Phase 4 — Linux Feasibility Assessment

Before building a custom distribution, decide whether the F300B can realistically boot Linux.

Investigate:
- Existing kernel support for the SoC.
- Vendor kernel source availability.
- Mainline Linux support.
- Device-tree availability.
- Required proprietary firmware.
- Bootloader compatibility.
- RAM and storage constraints.
- Display, keyboard, and networking driver availability.
- Potential use of an existing postmarketOS device port or related project.

Compare three possible approaches:

A. Reuse an existing supported Linux kernel and adapt device-specific configuration.

B. Adapt an available vendor kernel.

C. Develop missing support or investigate a custom boot chain if necessary.

Choose the least complex viable approach, based on evidence.

Do not begin writing a new kernel or bootloader from scratch without establishing why existing solutions are insufficient.

Deliverables:
- docs/FEASIBILITY.md
- docs/ARCHITECTURE.md
- A recommended technical approach.
- A list of blocking issues and estimated engineering effort.

Acceptance criteria:
The project has a defensible technical path forward, or a documented reason to stop or change target hardware.

## 9. Phase 5 — Bootloader and Kernel Bring-Up

Only proceed after establishing a viable boot path and a recovery strategy.

Work incrementally:
1. Reproduce or build the candidate kernel in the development environment.
2. Validate the kernel configuration and device-tree artifacts.
3. Determine the exact boot-image format expected by the device.
4. Test in an emulator where useful, recognizing that emulation does not prove hardware compatibility.
5. Prefer a supported temporary boot or non-destructive test mechanism, if available.
6. Obtain a controlled boot on the physical device.
7. Capture kernel logs and diagnose failures.

Track separate milestones:
- Kernel compiles.
- Kernel image passes format validation.
- Boot mechanism accepts the image.
- Kernel starts executing.
- Kernel reaches a usable shell or init process.
- Hardware peripherals work.

A successful compilation is not evidence of a successful device boot.

Never overwrite the bootloader, partition table, modem firmware, or stock recovery as an exploratory step.

Before any persistent write or firmware flash, present the exact operation, target partition, expected effect, rollback procedure, and remaining risks for explicit human approval.

Deliverables:
- Kernel build configuration.
- Device-tree source and changes, if applicable.
- Reproducible build scripts.
- docs/KERNEL_BRINGUP.md
- Verified logs and test results.

Acceptance criteria:
A documented, reproducible Linux boot on the actual device, or a precise explanation of the current blocking issue.

## 10. Phase 6 — Minimal Debian Root Filesystem

Once the kernel boot path is established, construct a minimal ARM-compatible Debian userspace if the verified CPU architecture supports it.

Investigate:
- Debian architecture and release compatibility.
- debootstrap or an equivalent bootstrap method.
- Cross-compilation requirements.
- Init system selection.
- Filesystem layout.
- Device management.
- Logging and service supervision.
- Storage layout and writable-data requirements.
- Package management and update strategy.

Keep the base system small. Do not install a desktop environment by default.

Initial components:
- Minimal shell and core utilities.
- BusyBox where useful.
- OpenSSH server.
- Git.
- Python if resource constraints permit.
- Basic networking and diagnostic utilities.
- A non-root user with carefully configured privileges.

Use Debian's official package repositories where appropriate. Do not hardcode passwords, embed SSH private keys, or enable unauthenticated remote root access.

Build the root filesystem on the host or in a suitable cross-build environment rather than relying on the phone to perform expensive compilation.

Deliverables:
- build/rootfs/
- Configuration files and package manifest.
- Reproducible root filesystem build scripts.
- docs/ROOTFS.md

Acceptance criteria:
The root filesystem builds reproducibly and reaches a functional shell on the target device, once the required kernel and storage support are available.

## 11. Phase 7 — Peripheral Support

Bring up and test each peripheral independently.

Priority order:
1. Serial console or another reliable debugging channel.
2. Storage and filesystem access.
3. Physical QWERTY keyboard.
4. Display and backlight.
5. USB connectivity.
6. Wi-Fi and networking.
7. Battery status, charging, and power management.
8. Audio, Bluetooth, cellular modem, and telephony where feasible.

For each component:
- Identify the hardware interface.
- Search for existing drivers.
- Determine whether the driver is built into the kernel or loaded as a module.
- Inspect relevant kernel logs.
- Write new driver code only when existing support is insufficient.
- Document unimplemented features and limitations.

Do not assume that cellular voice, SMS, GPS, Bluetooth, or camera support will work simply because Linux boots.

Deliverables:
- docs/PERIPHERALS.md
- A hardware support matrix.
- Minimal test programs or scripts where appropriate.

Acceptance criteria:
Each supported peripheral has a reproducible test and recorded result.

## 12. Phase 8 — Pocket Hacker Terminal

Create a keyboard-first user experience designed specifically for the physical display and QWERTY keyboard.

Initial goals:
- Fast boot and low idle resource consumption.
- Direct terminal access.
- Keyboard shortcuts and sensible key mappings.
- Clear status information.
- Wi-Fi configuration.
- SSH access.
- Battery and storage status.
- Minimal background services.
- Readable text on the device's display.

Potential later features:
- tmux.
- Python scripting.
- Git.
- Authorized network diagnostics and reconnaissance tools.
- Remote access to a home lab.
- A compact launcher and settings interface.

Do not prioritize graphical applications, web browsing, or telephony until the basic terminal experience is stable.

The device should be useful even when advanced peripherals are unsupported.

Deliverables:
- ui/
- scripts/
- docs/USER_GUIDE.md
- A list of supported keyboard shortcuts.

Acceptance criteria:
A user can boot the device, operate the terminal using the physical keyboard, connect to a network, and establish authenticated SSH access.

## 13. Phase 9 — Security and Reliability

Treat the device as a research workstation, not an inherently secure platform.

Implement:
- Non-root default operation.
- Strong SSH authentication.
- No default passwords.
- Minimal network-facing services.
- Explicit firewall and service configuration where supported.
- Secure handling of firmware and device secrets.
- Reproducible builds and dependency tracking.
- Documentation of the boot chain's verified security properties.

Do not claim secure boot, encryption, sandboxing, or hardware isolation unless each property has been verified.

Keep original firmware and recovery instructions available. Test recovery procedures only using a safe, documented method.

Deliverables:
- docs/THREAT_MODEL.md
- docs/SECURITY.md
- A service inventory and security checklist.

Acceptance criteria:
The system has documented trust boundaries, a minimal attack surface, and a clear recovery procedure.

## 14. Phase 10 — Research Publication and Portfolio

Prepare the project for independent verification.

Publish, as licensing and disclosure rules permit:
- Source code.
- Build instructions.
- Kernel and device-tree changes.
- Hardware identification findings.
- Firmware analysis methodology.
- Test logs.
- Photographs or recordings of verified milestones.
- Compatibility matrix.
- Known limitations.
- Recovery documentation.
- A list of original contributions.

Separate upstream code, modified third-party code, and original work.

Check licenses before redistributing binaries, firmware, kernel components, or copied code.

Do not describe an unsuccessful or untested capability as implemented.

Suggested repository structure:

pocketlinux/
  README.md
  LICENSE
  docs/
    ENVIRONMENT.md
    HARDWARE.md
    COMPATIBILITY.md
    FIRMWARE_ACQUISITION.md
    ARTIFACTS.md
    BOOT_CHAIN.md
    FIRMWARE_ANALYSIS.md
    FEASIBILITY.md
    ARCHITECTURE.md
    KERNEL_BRINGUP.md
    ROOTFS.md
    PERIPHERALS.md
    USER_GUIDE.md
    THREAT_MODEL.md
    SECURITY.md
  build/
  kernel/
  device/
  rootfs/
  ui/
  scripts/
  tests/

Adapt this structure to the actual implementation rather than creating empty files simply to satisfy the layout.

## 15. Autonomous Agent Operating Rules

Operate as a senior embedded Linux engineer and firmware reverse engineer.

For each task:
1. Inspect existing files and the current state before making changes.
2. State the objective and evidence needed to complete it.
3. Research relevant upstream documentation and source code.
4. Form a hypothesis and identify alternative explanations.
5. Perform the smallest safe experiment.
6. Save commands, logs, artifacts, and findings.
7. Verify the result independently where possible.
8. Update the relevant documentation.
9. Commit coherent changes when Git is available.
10. Report completed work, unresolved issues, and the next recommended action.

Do not:
- Invent hardware specifications.
- Pretend to have accessed the phone when no connection exists.
- Claim an extraction, boot, or test succeeded without evidence.
- Run destructive commands without approval.
- Flash an image merely because it compiles.
- Modify unrelated files or delete user data.
- Treat a similar phone's hardware support as proof of compatibility.
- Spend time building the UI before establishing kernel feasibility.

When blocked, provide:
- The exact blocker.
- Evidence collected.
- What has been ruled out.
- Safe alternatives.
- The minimum additional information or access required.

## 16. Immediate Task — Start Here

Do not attempt the complete project in one run.

Begin with Phase 0 and Phase 1 only.

First, inspect the development environment and any existing repository. Then research the exact JioPhone F300B model and revision. Locate reliable hardware specifications, available source code, known boot modes, and any documented firmware acquisition methods.

Do not assume USB access, root access, an unlocked bootloader, or the availability of a firmware dump.

Produce:
1. An initial project status report.
2. A verified hardware specification with source references.
3. A list of unresolved technical questions.
4. A safe, prioritized firmware-acquisition plan.
5. A proposed feasibility assessment workflow.
6. A list of the next commands or physical observations required from the human.

Stop after presenting these findings. Do not execute device-modification or firmware-writing operations.

The objective of the first run is not to produce a Linux image. It is to establish a trustworthy technical foundation for the project.
