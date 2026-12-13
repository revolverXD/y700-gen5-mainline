# AGENT.md — Lenovo Legion Y700 Gen 5 (TB323FU) Mainline Linux

Working instructions and live hardware facts for agents working in `/home/david/External/Blinding/src/y700-gen5/`.

## 1. Device & Current State
- **Tablet:** Lenovo Legion Y700 Gen 5 / Legion Tab Gen 5 (`TB323FU`, board `baldur`, serial `HA2GS9HR`)
- **SoC:** Qualcomm Snapdragon 8 Elite Gen 5 (`SM8850` / `soc_id 661` / `CANOEP` / "kaanapali") — 2× Oryon Gen 3 Prime + 6× Oryon Gen 3 Perf, Adreno 840 GPU
- **RAM / Swap:** 16 GB LPDDR5X (`14 GiB` visible to Linux) + `14.8 GiB` ZRAM (`/dev/zram0`)
- **Display:** 8.8" 3040×1904 IPS LCD, 30/60/90/120/144/164 Hz, DSC 1.2 10-bit (`/dev/dri/by-path/platform-9801000.display-controller-card`)
- **OS:** Arch Linux ARM (`Linux 7.4.0-rc6-tb323fu-t74p` with AppArmor, Rust Android Binder, FastRPC leak fix, `DEVMEM=n`) with **SDDM** (`y700` touch theme + `plasma-keyboard`) + **Plasma Mobile 6.8.4**
- **Storage (Internal UFS 4.1 `/dev/sda`, 472.5 GiB):**
  - `/dev/sda16` (`userdata`): `64.0 GiB` (Android 16 ROW `ZUI_18.0.12.104_260711`)
  - `/dev/sda17` (`baldur-root`): `385.9 GiB` (`ext4`, mounted at `/`, `PARTLABEL=baldur-root`)
  - LUN 0 GPT backup: `backups/lun0-gpt.bak` (pre-shrink original)
- **microSD (`/dev/mmcblk0`, 931.8 GiB):** Single `ext4` partition (`PARTLABEL=y700-sd`, mounted at `/sd`, `907 GiB` free, owned by `david:david`, symlinked at `/home/david/sd`) for Steam games & Proton builds.
- **Steam/thermal guards (installed 2026-12-11):** `earlyoom` (system service, defaults), user services `y700-fossilize-limit` (pins `fossilize_replay` to perf cores 0–5, primes 6–7 free) and `y700-game-inhibit` (keeps screen awake while a Steam game runs). Leave Steam's global "Enable Shader Pre-caching" **off** — hours of all-core replays (u880 lesson).
- **Gotchas:** Plasma 6 idle/DPMS policy lives in `~/.config/powerdevilrc` (not `powermanagementprofilesrc`); NetworkManager power-save settings break if duplicated across conf files; in `su - user -c 'A=1 cmd1 && cmd2'` the env prefix applies only to `cmd1` — use `export`.

## 2. Boot Chain & Safety Rules (CRITICAL)
- **This is a Linux tablet, ever.** Never touch the Android side at all: do not write `boot_b`, any Android system partition, or Android data, and do not use Android as the working system. User rule of 2026-12-12, repeated emphatically ("i don't want you ever touch android on this tablet ever!") after a stock-Android `boot_a` restore during kexec testing drew objections. Linux must be the booted system; `boot_a` (Linux kernel) is the only partition we normally write.
- **Experiments go on an SD card.** Never test kernels/root changes on `baldur-root` or other internal partitions; ask the user to insert an SD card and experiment there (`baldur-root-sd`). `baldur-root` itself stays as is.
- **Bootloader stays locked (`ro.boot.flash.locked=1`, `verifiedbootstate=green`)**; stock ABL loads the LTBox-verified `gbl_root_baldur` EFI payload from `efisp`, which relaxes verified boot for `boot` **only**.
- **`boot_a`** = Mainline Linux kernel (`7.3.0-tb323fu-t71`), **`boot_b`** = Stock Android boot image.
- **Emergency return to Android:** Hold **Volume Up + Volume Down for 10 seconds** in Linux to restore `boot_b` and reboot to Android.
- **NEVER write to `efisp`, `recovery`, `dtbo`, `vbmeta`, `vendor_boot`, or `super` by hand.** A bad `recovery` or unverified `efisp` GBL can mark the slot unbootable or permanently break Play Integrity / Widevine L1.
- **Never write `boot_a` without explicit user permission** (added 2026-12-12 night, with the Android rule above): kernel test changes go to the SD card (`baldur-root-sd` / an SD-based test root), not to `boot_a` or `baldur-root`.
- **Any modification to, or booting into, Android requires explicit user permission** (user rule 2026-12-12): ask before writing any Android-side partition, before `switch-to-android`/back-to-android, and before any reboot that lands in Android. Linux (boot_a) work continues without asking each time.
- **NEVER flash partitions, repartition storage, wipe data, or reboot the tablet without explicit user approval.**
- **Recovery kit:** Full 23-partition EDL dump + Sahara loader + LTBox live in `/home/david/External/Blinding/Y700/` (also mirrored in `/home/david/External/Data/Y700/`).
- **EDL flashing MUST use LTBox, NOT `bkerler/edl`:** SM8850 (`kaanapali`) requires multi-image Sahara (`edl-loader/qsahara_device_programmer.xml`). Host `edl` 3.52.1 has **no** `<sahara_config>` XML support in `sahara.py` and hangs until timeout without writing. Run `distrobox enter dist -- ltbox` and pick `qsahara_device_programmer.xml`. (If a prior failed `edl` attempt left Sahara wedged, power-cycle into a fresh EDL session first.)
- **EDL entry from fastboot:** Do **NOT** use LTBox's "boot to EDL" from locked ABL fastboot — ABL ignores it and reboots into `boot_a` (if broken, it lands in a half-EDL/crashdump state). Instead, select **Power off** on the fastboot screen, unplug USB-C, **hold Volume Up**, plug USB-C back into the fastboot port, and keep holding Volume Up for 10–15 s (black screen) until the host sees `05c6:9008`.
- **Fastboot quirk & limits:** Real ABL fastboot (`is-userspace: no`) only enumerates on the **second** USB-C port (`18d1:d00d`) on this NixOS host, and Lenovo's locked ABL rejects `fastboot flash` and `fastboot boot` (`unknown command`).
- **Verify every `boot_a` backup before flashing:** Always check exact partition size (`100663296` bytes / `96 MiB`), `ANDROID!` magic at offset `0x0`, and `AVBf` footer at the end (`head -c 64 ... | hexdump -C`). Never combine text output (e.g. `blockdev --getsize64`) with `dd` on the same SSH stdout stream — `backup-2026-12-11/boot_a-t71.img` had 10 stray bytes (`100663296\n`) prepended; use `boot_a-t71-clean.img` (`sha256: ebb1e348…`) instead.
- **Custom kernel initramfs (`-a` hash):** Always verify the live `boot_b` hash (`sha256sum /dev/disk/by-partlabel/boot_b`) before passing `-a` to `kernel/initramfs/build.sh`; a stale backup hash disables the Vol-Up+Vol-Down emergency restore chord.

## 3. Tablet Access (SSH via `ssh-agent`)
- **Tablet Wi-Fi IP:** `192.168.50.141` (hostname `tb323fu-arch`)
- **SSH Auth:** Key-only (`PasswordAuthentication no`). Use the host's persistent `ssh-agent` socket:
  ```bash
  export SSH_AUTH_SOCK=/run/user/1000/ssh-agent.socket
  ssh -o BatchMode=yes root@192.168.50.141 '<cmd>'
  ssh -o BatchMode=yes david@192.168.50.141 '<cmd>'
  ```
- **Desktop user:** `david` (`uid=1000`, `gid=1000`). For user systemd / D-Bus commands run from `root`:
  ```bash
  su - david -c 'XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus <cmd>'
  ```

## 4. Security Baseline (Maintain At All Times)
- **Firewall:** `/etc/nftables.conf` (`table inet y700_firewall`, `nftables.service` enabled) — default-drop `input`, allows `lo`, `established/related`, ICMP/ICMPv6, DHCPv6, mDNS, `dlh*` (Droidloom), and LAN-only SSH (`22`), KDE Connect (`1714–1764`), Steam (`27031–27036`). Never run `flush ruleset` in scripts so container/Droidloom tables survive.
- **SSH:** `/etc/ssh/sshd_config.d/10-y700-hardening.conf` (key-only, `PermitRootLogin prohibit-password`, `MaxAuthTries 3`, `X11Forwarding no`).
- **Sysctl:** `/etc/sysctl.d/90-y700-hardening.conf` (`kptr_restrict=1`, `dmesg_restrict=1`, `suid_dumpable=0`, `protected_fifos=2`, `protected_regular=2`, `rp_filter=2`).
- **Ownership:** Every file deployed to `/etc/` or `/usr/local/bin/` MUST be `chown root:root` (`644` for configs, `755` for scripts). Never `source` user/group-writable config files from root scripts.

## 5. Reference Repositories & Reusable Assets
- **`tb323fu-linux/` (local clone, gitignored):** Upstream `joonhoekim/tb323fu-linux` kernel port, `tb323fu-ctl` / Open Device Helper, hardware status (`docs/hardware-status.md`), custom Mesa for Adreno 840 Vulkan/OpenCL, and kernel update scripts (`tools/flash-boot.sh`).
- **`/home/david/External/Blinding/src/mainline/` (Alldocube U880 repo):** Proven userspace code ready to port/adapt here:
  - `tools/u880-dsp/` — Native zero-dependency 10-band PipeWire LADSPA DSP (`u880_dsp.so`) + 9 MIT/custom presets (`tablet-rootfs/usr/share/u880/dsp-presets/`)
  - `tablet-rootfs/usr/local/bin/u880-osk-auto` — Auto-hide Plasma OSK when a USB/BT keyboard connects
  - `tablet-rootfs/usr/local/bin/u880-bt-audio-send` — Bluetooth Audio Redirect (Opus default)
  - `tablet-rootfs/usr/local/bin/u880-plug-watch` — Plug-In Automation + battery %/voltage-gated Auto Charge Bypass
  - `tablet-rootfs/usr/local/bin/u880-compat-setup` — Steam ARM64, Proton ARM64, FEX-Emu, DXVK, VKD3D setup
  - `tablet-rootfs/usr/local/bin/waydroid` — Droidloom ↔ Waydroid Quick Tile proxy
  - `tools/u880-tools-kcm/` — Modular Plasma Mobile KCM template

## 6. Repo & Workflow Conventions
- Mirror every config/script deployed to the tablet under `tablet-rootfs/` (same path layout).
- Never commit private keys, firmware blobs, `.bak`/`.img` dumps, or `backups/`.
- Verify every live change on the tablet before reporting success.
- Log meaningful changes and findings in `NOTES.md`.
- Do not `git push` unless explicitly requested; include `Co-Authored-By: Antigravity <noreply@google.com>` in commits.
