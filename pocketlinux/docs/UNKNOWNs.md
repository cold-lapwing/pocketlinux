# Unknowns (Phase 1)

## Critical (blocks boot feasibility)
1. Bootloader unlock status and supported boot modes (fastboot, EDL, recovery). How to access?
2. Vendor kernel source matching LF.BR.1.2.8.c2 / MSM8905.LF.1.3.1. Check CodeAurora/CAF, Jio releases, or device-specific trees.
3. Device tree for this exact JioPhone F300B board (panel, keyboard matrix/controller, PMIC, UART mappings).
4. Secure boot state/signature requirements for bootimg.
5. Keyboard controller interface and mapping (physical QWERTY).

## Important
1. Exact partition layout semantics (rawprogram_unsparse.xml + patch0.xml) - can inspect without flashing.
2. Whether ttyHSL0 is exposed via test points or accessible as serial console on the PCB.
3. RAM exact size (512MB assumed). Also storage size.
4. Modem firmware loading (NON-HLOS.bin) - needed for cellular, but not for initial kernel bring-up.

## Nice to have
1. Schematics/board photos to identify test points (serial console).
2. Known community work on F300B Linux/postmarketOS.
3. Any existing kernel defconfig from vendor build.

## Next steps (minimal, safe)
1. Search online for JioPhone F300B kernel source, device tree, flashing info. Document findings with URLs/hashes.
2. Inspect rawprogram_unsparse.xml to understand partition layout (read-only).
3. Try to locate vendor kernel source matching build strings.
4. If device is physically available, document button combos for recovery/download modes and check USB IDs when connected.
