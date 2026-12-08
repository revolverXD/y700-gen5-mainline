# Lenovo Legion Y700 Gen 5 (TB323FU) — Arch Linux ARM

Mainline Linux (Arch Linux ARM) setup, tools, and hardening for the **Lenovo Legion Y700 Gen 5 / Legion Tab Gen 5** (`TB323FU`, Snapdragon 8 Elite Gen 5 / `SM8850` "kaanapali", Adreno 840, 16 GB RAM).

## Hardware & Base Firmware
- **Device:** `TB323FU` (16 GB RAM, 512 GB UFS 4.1, microSD, dual USB-C)
- **Android Base:** `TB323FU_ROW_OPEN_USER_Q00020.0_A16_ZUI_18.0.12.104_ST_260711` (Android 16, locked bootloader + LTBox `efisp` GBL + KernelSU)
- **Kernel Port Reference:** `tb323fu-linux/` (cloned from `joonhoekim/tb323fu-linux`)
- **Recovery / EDL Kit:** `/home/david/External/Blinding/Y700/` (23-partition EDL dump + Sahara loader + LTBox)

## Layout
- `backups/` — Local partition table backups (e.g. `lun0-gpt.bak`, gitignored)
- `scripts/` — Helper & deployment scripts
- `tablet-rootfs/` — Tracked rootfs configs, daemons, PipeWire DSP, and Linux security hardening
- `NOTES.md` — Chronological bring-up & tuning log
