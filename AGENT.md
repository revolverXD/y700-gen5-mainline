# AGENT.md — Lenovo Legion Y700 Gen 5 (TB323FU) Mainline Linux

Working instructions and live hardware facts for agents working in `/home/david/External/Blinding/src/y700-gen5/`.

## 1. Device & Current State
- **Tablet:** Lenovo Legion Y700 Gen 5 / Legion Tab Gen 5 (`TB323FU`, board `baldur`, serial `HA2GS9HR`)
- **SoC:** Qualcomm Snapdragon 8 Elite Gen 5 (`SM8850` / `soc_id 661` / `CANOEP` / "kaanapali") — 2× Oryon Gen 3 Prime (up to 4.61 GHz) + 6× Oryon Gen 3 Perf (up to 3.63 GHz), Adreno 840 GPU, Hexagon HTP v81 NPU
- **RAM / Swap:** 16 GB LPDDR5X (`14 GiB` visible to Linux) + `14.8 GiB` ZRAM (`/dev/zram0`)
- **Display:** 8.8" 3040×1904 IPS LCD, 30/60/90/120/144/164 Hz, DSC 1.2 10-bit (`/dev/dri/by-path/platform-9801000.display-controller-card`)
- **OS & Kernel:** Arch Linux ARM running **`7.4.0-tb323fu-t74f`** (upstream Linux `v7.4` final + `tb323fu` 0001..0250 + baked-in VA-API `qcom-iris` + AppArmor enforcing + Rust Android Binder + `DEVMEM=n` + `LEGACY_TIOCSTI=n` + `KPROBES=n` + out-of-tree `aw882xx`) with **SDDM** (`y700` touch theme + `plasma-keyboard`) + **Plasma Mobile 6.8.4**
- **Storage (Internal UFS 4.1 `/dev/sda`, 472.5 GiB):**
  - `/dev/sda16` (`userdata`): `64.0 GiB` (Android 16 ROW `ZUI_18.0.12.104_260711`)
  - `/dev/sda17` (`baldur-root`): `385.9 GiB` (`ext4`, mounted at `/`, `PARTLABEL=baldur-root`)
  - LUN 0 GPT backup: `backups/lun0-gpt.bak` (pre-shrink original)
- **microSD (`/dev/mmcblk0`, 931.8 GiB):** Single `ext4` partition (`PARTLABEL=y700-sd`, mounted at `/sd`, owned by `david:david`, symlinked at `/home/david/sd`) for Steam games & Proton builds; runs at **202 MHz (~91 MB/s)** via `y700-sd-retimer.service` (BH201 retimer).
- **Deployed hardware & userspace stack (already live — do not duplicate or break):**
  - **Hardware Video (VA-API):** `qcom-iris` VPU4x (`patches/kernel-7.4-qcom-iris-vaapi.patch` baked into `7.4.0-tb323fu-t74f`) + `radxa-pkg/qcom-va-driver` (`qcom_drv_video.so`). Zero-copy VA-API in Firefox & `mpv` (`hwdec=vaapi,vaapi-copy,v4l2m2m-copy`). Note: old runtime override `y700-iris-vaapi-mod.service` and duplicate `y700-rotate-suggest` have been removed.
  - **Hexagon HTP v81 NPU & Local AI:** Qualcomm QAIRT SDK `v2.51.0` in `/opt/qairt` (`y700-npu-check` needs `LD_LIBRARY_PATH="$QNN_SDK_ROOT/lib/aarch64-oe-linux-gcc11.2"`), `llama.cpp` (`GGML_HEXAGON`) with Gemma 4 E2B & Qwen3-4B, lazy-loaded `y700-llm-server.service` (`http://127.0.0.1:8080`, `Y700_LLM_IDLE_SEC=300`), Vulkan+SME `whisper.cpp` (`/opt/whisper-y700/`, `y700-whisper`).
  - **RGB Ring (`AW22127`):** `y700-ledring` CLI + `y700-ledring.service` (7 presets incl. audio visualizer & 4-tier battery charge halo, configurable Media/Gaming auto-rules, Quick Tile `org.y700.quicksetting.ledring`).
  - **Dual 170 Hz LRA Haptics (`2× AW86937`):** `feedbackd` + `/etc/feedbackd/themes/lenovo,baldur.json` + KCM tests/strength slider.
  - **Double-Tap-to-Wake (`NT36536`):** `y700-double-tap-wake` (`select()` on `KEY_WAKEUP` → `kscreen-doctor --dpms on`) + KCM switch + Quick Tile `org.y700.quicksetting.doubletapwake`.
  - **6-Axis Gyroscope DSU:** `tools/y700-gyro/` (`/usr/local/bin/y700-gyro`, `y700-gyro.service`, on-demand 0 mW idle, UDP `127.0.0.1:26760` + `--evdev`).
  - **Audio / DSP / BT:** Dual `AW882xx` amps, 10-band PipeWire LADSPA (`tools/y700-dsp/`), `y700-speaker-rotate`, `y700-bt-audio-send`, `y700-auracast`.
  - **Desktop / KCM / Android Container:** Kirigami **Y700 Tools** KCM (`tools/y700-tools-kcm/`), `tools/adreno-stats/`, Hardware Privacy Kill Switches, **Droidloom** on Rust Android Binder + `y700-droidloom-idle`.
  - **Steam/thermal guards:** `earlyoom`, `y700-batt-guard`, `y700-fossilize-limit` (pins `fossilize_replay` to perf cores 0–5, primes 6–7 free), and `y700-game-inhibit`. Leave Steam's global "Enable Shader Pre-caching" **off** (hours of all-core replays).
- **Gotchas:** Plasma 6 idle/DPMS policy lives in `~/.config/powerdevilrc` (not `powermanagementprofilesrc`); NetworkManager power-save settings break if duplicated across conf files; in `su - user -c 'A=1 cmd1 && cmd2'` the env prefix applies only to `cmd1` — use `export`.

## 2. Boot Chain & Safety Rules (CRITICAL)
- **This is a Linux tablet, ever.** Never touch the Android side at all: do not write `boot_b`, any Android system partition, or Android data, and do not use Android as the working system. User rule of 2026-12-12, repeated emphatically ("i don't want you ever touch android on this tablet ever!"). Linux must be the booted system; `boot_a` (Linux kernel) is the only partition we normally write.
- **Experiments go on an SD card.** Never test kernels/root changes on `baldur-root` or other internal partitions; ask the user to insert an SD card and experiment there (`baldur-root-sd`). `baldur-root` itself stays as is.
- **Bootloader stays locked (`ro.boot.flash.locked=1`, `verifiedbootstate=green`)**; stock ABL loads the LTBox-verified `gbl_root_baldur` EFI payload from `efisp`, which relaxes verified boot for `boot` **only**.
- **`boot_a`** (`/dev/sde12`) = Mainline Linux kernel (**`7.4.0-tb323fu-t74f`**; backup of previous `7.4.0-rc6-tb323fu-t74p` in `backups/boot_a-t74p-2026-12-21.img` and tablet `/root/boot_a-t74p-backup.img`), **`boot_b`** = Stock Android boot image.
- **Emergency return to Android:** Hold **Volume Up + Volume Down for 10 seconds** in Linux to restore `boot_b` and reboot to Android.
- **NEVER write to `efisp`, `recovery`, `dtbo`, `vbmeta`, `vendor_boot`, or `super` by hand.** A bad `recovery` or unverified `efisp` GBL can mark the slot unbootable or permanently break Play Integrity / Widevine L1.
- **Never write `boot_a` without explicit user permission** (added 2026-12-12 night): kernel test changes go to the SD card (`baldur-root-sd` / an SD-based test root), not to `boot_a` or `baldur-root`.
- **Any modification to, or booting into, Android requires explicit user permission** (user rule 2026-12-12): ask before writing any Android-side partition, before `switch-to-android`/back-to-android, and before any reboot that lands in Android.
- **NEVER flash partitions, repartition storage, wipe data, or reboot the tablet without explicit user approval.**
- **Recovery kit:** Full 23-partition EDL dump + Sahara loader + LTBox live in `/home/david/External/Blinding/Y700/` (also mirrored in `/home/david/External/Data/Y700/`).
- **EDL flashing MUST use LTBox, NOT `bkerler/edl`:** SM8850 (`kaanapali`) requires multi-image Sahara (`edl-loader/qsahara_device_programmer.xml`). Host `edl` 3.52.1 has **no** `<sahara_config>` XML support in `sahara.py` and hangs until timeout without writing. Run `distrobox enter dist -- ltbox` and pick `qsahara_device_programmer.xml`. (If a prior failed `edl` attempt left Sahara wedged, power-cycle into a fresh EDL session first.)
- **EDL entry from fastboot:** Do **NOT** use LTBox's "boot to EDL" from locked ABL fastboot — ABL ignores it and reboots into `boot_a` (if broken, it lands in a half-EDL/crashdump state). Instead, select **Power off** on the fastboot screen, unplug USB-C, **hold Volume Up**, plug USB-C back into the fastboot port, and keep holding Volume Up for 10–15 s (black screen) until the host sees `05c6:9008`.
- **Fastboot quirk & limits:** Real ABL fastboot (`is-userspace: no`) only enumerates on the **second** USB-C port (`18d1:d00d`) on this NixOS host, and Lenovo's locked ABL rejects `fastboot flash` and `fastboot boot` (`unknown command`).
- **Verify every `boot_a` backup before flashing:** Always check exact partition size (`100663296` bytes / `96 MiB`), `ANDROID!` magic at offset `0x0`, and `AVBf` footer at the end (`head -c 64 ... | hexdump -C`). Never combine text output (e.g. `blockdev --getsize64`) with `dd` on the same SSH stdout stream.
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

## 4. Kernel 7.4 Build, Packaging & GitHub Releases
- **Canonical kernel inputs (tracked in this repo):**
  - `kernel/tb323fu-kernel-delta-7.4.patch` — `joonhoekim/tb323fu-linux` patches `0001..0250` ported onto upstream Linux `v7.4` final (upstreamed `fastrpc` and `ucsi` patches dropped).
  - `patches/kernel-7.4-qcom-iris-vaapi.patch` — native VA-API `display_delay` / `decode_order` support for `qcom-iris.ko`.
  - `patches/y700-u880-parity.fragment` — AppArmor (`apparmor=1`), `CONFIG_RUST=y`, `CONFIG_ANDROID_BINDER_IPC_RUST=y`, and kernel hardening (`DEVMEM=n`, `LEGACY_TIOCSTI=n`, `KPROBES=n`).
  - `kernel/aw882xx-linux-7.4.patch` — 2-hunk Linux 7.4 compatibility patch for `tb323fu-linux/kernel/out-of-tree/aw882xx/aw882xx.c`.
- **Local build directory (gitignored, outside repo):** `/home/david/External/Blinding/src/k74-y700/` (`build_t74f.sh`, `linux-7.4/`, `out-t74f/`, `mods-t74f/`).
- **Automated CI & GitHub Releases:**
  - `.github/workflows/build-kernel-release.yml` checks `git.kernel.org` every 6 hours (and supports `workflow_dispatch`) for `v7.4*` tags, compiles `7.4.*-tb323fu-t74f` (`LLVM=-18`, Rust + `bindgen-cli`, pinned `joonhoekim/tb323fu-linux` commit `6556eb0`, firmware-free initramfs with embedded `lib/modules/<rel>.sqfs`), packages via `scripts/package-kernel-release.sh`, and publishes GPL-2.0 release assets (`Image`, `Image.gz`, `kaanapali-lenovo-baldur-display.dtb`, `modules-*.tar.zst`, sanitized `config-*`, `SHA256SUMS`).
  - `scripts/package-kernel-release.sh` aborts if required modules (`nt36536_ts`, `ath12k`, `qcom_q6v5_pas`, `fastrpc`, `snd-soc-aw882xx`, `qcom-iris`) are missing, `vermagic` mismatches, or **any** proprietary vendor firmware blob exists in either `modules` or the embedded initramfs.
  - **Whenever updating the kernel patch or parity fragment:** validate `patch -p1 --dry-run` against pristine upstream `v7.4` before committing so CI never breaks.

## 5. Security Baseline (Maintain At All Times)
- **AppArmor:** Enforcing at boot (`apparmor=1`, 10 custom daemon profiles under `tablet-rootfs/etc/apparmor.d/`). Verify `cat /sys/module/apparmor/parameters/enabled` is `Y` after kernel updates.
- **Firewall:** `/etc/nftables.conf` (`table inet y700_firewall`, `nftables.service` enabled) — default-drop `input`, allows `lo`, `established/related`, ICMP/ICMPv6, DHCPv6, mDNS, `dlh*` (Droidloom), and LAN-only SSH (`22`), KDE Connect (`1714–1764`), Steam (`27031–27036`). Never run `flush ruleset` in scripts so container/Droidloom tables survive.
- **SSH:** `/etc/ssh/sshd_config.d/10-y700-hardening.conf` (key-only, `PermitRootLogin prohibit-password`, `MaxAuthTries 3`, `X11Forwarding no`).
- **Sysctl:** `/etc/sysctl.d/90-y700-hardening.conf` (`kptr_restrict=1`, `dmesg_restrict=1`, `suid_dumpable=0`, `protected_fifos=2`, `protected_regular=2`, `rp_filter=2`).
- **Ownership:** Every file deployed to `/etc/` or `/usr/local/bin/` MUST be `chown root:root` (`644` for configs, `755` for scripts). Never `source` user/group-writable config files from root scripts.

## 6. Reference Repositories
- **`tb323fu-linux/` (local clone, gitignored):** Upstream `joonhoekim/tb323fu-linux` kernel port, `tb323fu-ctl` / Open Device Helper, hardware status (`docs/hardware-status.md`), custom Mesa for Adreno 840 Vulkan/OpenCL, `tools/boot-repack-kernel.py`, and `kernel/initramfs/build.sh`.
- **`/home/david/External/Blinding/src/mainline/` (Alldocube U880 sibling port):** Shared architecture & parity reference (DSP, KCM, Quick Settings, Adreno stats, gyro DSU, AppArmor profiles, kernel 7.4 release CI — already ported to `y700-*`).

## 7. Repo & Workflow Conventions
- Mirror every config/script deployed to the tablet under `tablet-rootfs/` (same path layout).
- Never commit or release private keys, proprietary vendor firmware blobs, QAIRT/LLM weights, `.bak`/`.img` dumps, or `backups/` (`.gitignore` is a whitelist).
- Always run `./scripts/security-scan.sh` (`gitleaks`, `bandit -ll`, `shellcheck -S warning`) before committing or pushing — enforced in CI by `.github/workflows/security-scan.yml`.
- Verify every live change on the tablet before reporting success; report exact commands and outputs truthfully.
- Log meaningful changes and findings in `NOTES.md`.
- Do not `git push` unless explicitly requested; include `Co-Authored-By: Antigravity <noreply@google.com>` in commits.
