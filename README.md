<div align="center">

# Lenovo Legion Y700 Gen 5 (TB323FU) — Mainline Linux

**Mainline Linux 7.4 · Arch Linux ARM · KDE Plasma Mobile 6.8**  
Snapdragon 8 Elite Gen 5 (`SM8850` / Kaanapali) · Adreno 840 · Hexagon HTP v81 NPU · Native VA-API · Native ARM64 Steam

![Kernel](https://img.shields.io/badge/Kernel-7.4.0--tb323fu--t74f-blue?style=flat-square&logo=linux&logoColor=white)
![SoC](https://img.shields.io/badge/SoC-SM8850%20Snapdragon%208%20Elite%20Gen%205-e60023?style=flat-square)
![Desktop](https://img.shields.io/badge/DE-Plasma%20Mobile%206.8-1d99f3?style=flat-square&logo=kde&logoColor=white)
![GPU](https://img.shields.io/badge/GPU-Adreno%20840%20%C2%B7%20Vulkan%201.4-2e7d32?style=flat-square)
![NPU](https://img.shields.io/badge/NPU-Hexagon%20HTP%20v81%20%C2%B7%20QAIRT%20%2B%20LLMs-8e24aa?style=flat-square)
![Security](https://img.shields.io/badge/LSM-AppArmor%20%2B%20nftables-ff6f00?style=flat-square)
![License](https://img.shields.io/badge/License-GPL--2.0-lightgrey?style=flat-square)

[Hardware & Status](#hardware--feature-status) • [Kernel 7.4 & Security](#linux-74--u880-parity) • [Repository Layout](#repository-layout) • [Safety & Recovery](#safety-rules--recovery) • [Credits & References](#credits--referenced-repositories) • [License](#license)

</div>

---

## Overview

A mainline Linux **`7.4.0`** + **Arch Linux ARM** + **KDE Plasma Mobile 6.8** system for the **Lenovo Legion Y700 Gen 5 / Legion Tab Gen 5** (`TB323FU`, board `baldur`).

### Device Specifications
- **SoC:** Qualcomm Snapdragon 8 Elite Gen 5 (`SM8850` / `soc_id 661` / "kaanapali") — 2× Oryon Gen 3 Prime (up to 4.61 GHz) + 6× Oryon Gen 3 Perf (up to 3.63 GHz)
- **GPU:** Qualcomm Adreno 840
- **NPU:** Qualcomm Hexagon HTP v81 (CDSP FastRPC)
- **Memory:** 16 GB LPDDR5X (`14 GiB` visible to Linux) + configurable ZRAM
- **Storage:** 512 GB UFS 4.1 internal (`baldur-root` ext4 partition alongside untouched stock Android) + microSD card slot (UHS-I)
- **Display:** 8.8" 3040×1904 IPS LCD, 30 / 60 / 90 / 120 / 144 / 164 Hz, DSC 1.2 10-bit
- **Connectivity & I/O:** Wi-Fi 7 (`WCN7860` / `ath12k`), Bluetooth 5.4, dual USB-C ports (USB 3 + DisplayPort Alt-Mode + MST + USB-PD), dual Awinic `AW882xx` speakers, `AW86937` haptics, `AW22127` RGB LED ring, magnetic folio Hall lid switch

This repository holds our tracked userspace configs, daemons, PipeWire DSP, Plasma Mobile KCM & Quick Settings tiles, AppArmor profiles, kernel parity config fragment, patches, security scan scripts, and chronological engineering notes. It does **not** include the upstream Linux source tree, proprietary vendor firmware blobs, boot/partition dumps, or private keys.

> [!CAUTION]
> **Hobby port — use at your own risk.** Flashing `boot_a` or misconfiguring EDL can leave a tablet unbootable until recovered over Qualcomm EDL. Read [Safety Rules & Recovery](#safety-rules--recovery) before touching any partition, and always keep a verified full EDL backup of your own unit.

---

## Hardware & Feature Status

Built for **`7.4.0-tb323fu-t74f`** (Linux 7.4 final; previously verified on `7.4.0-rc6-tb323fu-t74p`), Arch Linux ARM, SDDM + KDE Plasma Mobile 6.8.4.

| Status | Subsystem / Feature | Details |
|---|---|---|
| ✅ | **CPU, cpufreq, cpuidle & Thermals** | 6× Perf + 2× Prime cores, SCMI memlat DDR/LLCC scaling (patch `0250` disables unnecessary CPUCP vote polling), DT cooling maps + `y700-batt-guard` backup thermal/battery guard |
| ✅ | **GPU (Adreno 840)** | `msm` DRM + custom Mesa (`turnip` Vulkan 1.4 / `freedreno` GL), live `y700-gpu-sample` telemetry, `org.y700.gpumon` Plasma widget, and native KDE System Monitor plugin (`tools/adreno-stats/`) |
| ✅ | **Hardware Video (Iris VPU4x + VA-API)** | Patched `qcom-iris` (`patches/kernel-7.4-qcom-iris-vaapi.patch`, baked into 7.4 final) + `radxa-pkg/qcom-va-driver` (`qcom_drv_video.so`): zero-copy DMABUF VA-API decode in **Firefox 162** (RDD sandbox intact) & **`mpv`** (`H.264` 11.6×, `HEVC` 16.4×, `VP9` 10.7×, `AV1` 11.1×, `H.264` encode 9.35×, bit-exact) |
| ✅ | **Hexagon HTP v81 NPU & Local AI** | CDSP FastRPC (`cdsprpcd`, upstream 7.4 release-cycle leak fix), **Qualcomm QAIRT SDK v2.51.0** (`y700-npu-check` DSP unit test passed), `llama.cpp` (`GGML_HEXAGON`) running **Gemma 4 E2B** (`577 tok/s` pp / `41.6 tok/s` tg) & **Qwen3-4B** (`99 tok/s` pp / `27.9 tok/s` tg), lazy-loaded OpenAI API + WebUI (`y700-llm-server.service`), and Vulkan+SME `whisper.cpp` (`y700-whisper`) |
| ✅ | **Display (8.8" 3040×1904)** | Bonded dual-DSI video-mode DSC 1.2 10-bit, 30–164 Hz, `aw99706` backlight, ALS auto-brightness (`y700-autobrightness`), Extra Dim (`y700-extra-dim` integrated into brightness slider), Refresh Rate Quick Setting |
| ✅ | **Touchscreen, Pen & Double-Tap (`NT36536`)** | Multi-touch + Tab Pen Plus, `y700-touch-follow-screen` (~157 mW idle saving), **Double-Tap-to-Wake** (`y700-double-tap-wake` `KEY_WAKEUP` → DPMS-on listener + KCM & Quick Tile) |
| ✅ | **RGB LED Ring (`AW22127`)** | `y700-ledring` CLI + daemon with 7 presets (`off`, `constant`, `pulsing`, `wave`, `gaming`, `audio` PipeWire visualizer, 4-tier battery `charge` halo), configurable Media/Gaming auto-rules, KCM tab & Quick Tile |
| ✅ | **Dual 170 Hz LRA Haptics (`2× AW86937`)** | `feedbackd` dual-motor binding + tuned `lenovo,baldur.json` LRA theme for `plasma-keyboard` OSK & notifications + Left/Right/Both motor tests & strength slider in KCM |
| ✅ | **Wi-Fi 7 (`ath12k` WCN7860)** | Full Wi-Fi 7 support with RX refill ring stability fix; survives `s2idle` cleanly |
| ✅ | **Bluetooth & Audio Redirect** | A2DP, Bluetooth Audio Redirect (`y700-bt-audio-send` + post-sleep auto-reconnect), Auracast controls (`y700-auracast`) |
| ✅ | **Speakers & PipeWire DSP** | Dual `AW882xx` smart amps (out-of-tree driver ported to 7.4), native 10-band LADSPA PipeWire DSP (`tools/y700-dsp/`) with 9 presets, automatic L/R speaker swap on rotation (`y700-speaker-rotate`), Per-App Volume & Output Switcher |
| ✅ | **Sensors, 6-Axis Gyro DSU & Smart Cover** | `hexagonrpcd` + patched `iio-sensor-proxy 3.9`, native kernel `SW_LID` folio Hall switch, and **`y700-gyro`** (`tools/y700-gyro/`, on-demand 0 mW idle DSU UDP `127.0.0.1:26760` + `--evdev` 6-axis IMU for Dolphin/Cemu/Steam) |
| ✅ | **USB-C, DisplayPort & Power** | USB-C host/device, DisplayPort Alt-Mode + MST, hardware Charge Bypass (`tb323fu-ctl bypass`), patched `upower`, `y700-powerlog`, `y700-battmon`, `s2idle` sleep verified |
| ✅ | **Storage & Memory** | Internal UFS 4.1 (`ext4` `baldur-root`), microSD **BH201 202 MHz retimer** (`y700-sd-retimer`: **91.1 MB/s** vs 47.1 MB/s default, +93%), configurable ZRAM (`tb323fu-ctl memory zram`), `earlyoom` |
| ✅ | **Gaming Stack** | Native ARM64 Steam + Gamescope + GameMode + GE-Proton / DroidDeck-Proton ARM64, `y700-fossilize-limit` (pins shader precaching to perf cores 0–5), `y700-game-inhibit` |
| ✅ | **Desktop, Privacy & Y700 Tools** | SDDM custom touch greeter, Plasma Mobile 6.8.4 (Folio, task switcher, `plasma-keyboard`, Quick Settings inline pickers), Kirigami **Y700 Tools** KCM (`tools/y700-tools-kcm/`), Hardware Privacy Kill Switches (Camera / Mic / Location + live access monitor), Ringer/Vibrate/Silent mode, 13 Quick Settings tiles |
| ✅ | **Security & Android Containers** | **AppArmor** enforcing with 10 daemon profiles, **Rust Android Binder** (`CONFIG_ANDROID_BINDER_IPC_RUST=y`) verified with **Droidloom** + Waydroid Quick Tile proxy + idle eviction (`y700-droidloom-idle`), `nftables` default-drop firewall, key-only `sshd`, `sysctl` hardening, `CONFIG_DEVMEM=n`, `CONFIG_LEGACY_TIOCSTI=n`, `CONFIG_KPROBES=n` |

---

## Linux 7.4 & U880 Parity

The kernel (**`7.4.0-tb323fu-t74f`**) is built on upstream `torvalds/linux` **`v7.4`** final with:
1. All `joonhoekim/tb323fu-linux` patches (`0001..0250`, including `s5kjns` 64× analogue gain cap and `memlat` no-poll fix) ported onto `v7.4` final, dropping patches already merged upstream (including `fastrpc.c` interrupted-invoke release cleanup and `ucsi.c` altmode check) and adapting `v7.4` APIs (`gc08a8`, `s5kjns`, `ath12k`, `gunyah`, `aw882xx`, and `cpuidle-psci-domain.c`).
2. **Native VA-API Iris patch** ([patches/kernel-7.4-qcom-iris-vaapi.patch](patches/kernel-7.4-qcom-iris-vaapi.patch)) baked directly into `qcom-iris.ko` (`V4L2_CID_MPEG_VIDEO_DEC_DISPLAY_DELAY[_ENABLE]` / `HFI_PROP_DECODE_ORDER_OUTPUT`).
3. Full parity with our `u880-mainline` 7.4 port via [patches/y700-u880-parity.fragment](patches/y700-u880-parity.fragment):
   - **AppArmor LSM** enabled at boot (`apparmor=1`, `CONFIG_LSM="landlock,lockdown,yama,apparmor,integrity,bpf"`) + 10 daemon profiles under [tablet-rootfs/etc/apparmor.d/](tablet-rootfs/etc/apparmor.d/).
   - **Rust + Rust Android Binder** (`CONFIG_RUST=y`, `CONFIG_ANDROID_BINDER_IPC_RUST=y`, required in Linux 7.4 after C binder removal).
   - **Kernel hardening** (`CONFIG_DEVMEM=n`, `CONFIG_LEGACY_TIOCSTI=n`, `CONFIG_KPROBES=n`).

### Automated Kernel Releases
GitHub Actions ([.github/workflows/build-kernel-release.yml](.github/workflows/build-kernel-release.yml)) checks upstream `torvalds/stable` Linux `v7.4*` tags every 6 hours (and supports manual `workflow_dispatch`), builds `7.4.*-tb323fu-t74f` with `kernel/tb323fu-kernel-delta-7.4.patch`, `patches/kernel-7.4-qcom-iris-vaapi.patch`, `patches/y700-u880-parity.fragment`, out-of-tree `aw882xx`, and a **firmware-free** multiboot initramfs, validates zero vendor firmware blobs via [scripts/package-kernel-release.sh](scripts/package-kernel-release.sh), and publishes `Image`, `Image.gz`, DTB, stripped modules, `.config`, and `SHA256SUMS` to [GitHub Releases](https://github.com/revolverXD/y700-gen5-mainline/releases).

To repack a released kernel `Image` locally into a bootable `boot_a` image using your own stock `boot_b.img` backup (zero proprietary blobs are redistributed):
```bash
REL="https://github.com/revolverXD/y700-gen5-mainline/releases/download/kernel-7.4.0-tb323fu-t74f"
curl -fLO "$REL/SHA256SUMS" -fLO "$REL/Image-7.4.0-tb323fu-t74f"
sha256sum -c --ignore-missing SHA256SUMS
python3 tb323fu-linux/tools/boot-repack-kernel.py stock_boot_b.img Image-7.4.0-tb323fu-t74f boot_7.4.0-tb323fu-t74f.img
```

### Security & Leaks Scan
Run [scripts/security-scan.sh](scripts/security-scan.sh) (also enforced in CI via [.github/workflows/security-scan.yml](.github/workflows/security-scan.yml)) to verify:
- `gitleaks` across full git history and working tree (`0` leaks)
- `bandit -ll` on all Python scripts (`0` medium/high issues)
- `shellcheck -S warning` on all shell scripts (`0` warnings)

---

## Repository Layout

- [AGENT.md](AGENT.md) — Hardware facts, boot chain safety rules, and maintenance conventions
- [NOTES.md](NOTES.md) — Chronological bring-up, debugging, and Linux 7.4 porting log
- [y700_u880_gap.md](y700_u880_gap.md) — Parity tracking between `u880-mainline` and `y700-gen5`
- [kernel/](kernel/) — Linux 7.4 kernel delta patch (`tb323fu-kernel-delta-7.4.patch`) and `aw882xx` Linux 7.4 compatibility patch (`aw882xx-linux-7.4.patch`)
- [patches/](patches/) — Kernel parity config fragment (`y700-u880-parity.fragment`), VA-API Iris patch (`kernel-7.4-qcom-iris-vaapi.patch`), and userspace package patches (`plasma-mobile`, `plasma-keyboard`, `iio-sensor-proxy`, `upower`)
- [tablet-rootfs/](tablet-rootfs/) — Tracked mirror of deployed `/etc`, `/usr/local/bin`, `/usr/share`, systemd units, AppArmor profiles, PipeWire DSP config, SDDM theme, and firewall/SSH/sysctl hardening
- [tools/](tools/) — Native C/C++/Qt6 tools built for the tablet:
  - `tools/y700-dsp/` — Zero-dependency 10-band PipeWire LADSPA EQ plugin
  - `tools/y700-tools-kcm/` — Kirigami System Settings module & standalone app
  - `tools/y700-gyro/` — On-demand 6-Axis IMU DSU UDP (`127.0.0.1:26760`) & `--evdev` motion server
  - `tools/adreno-stats/` — KDE `ksystemstats` Adreno 840 GPU sensor plugin
- [scripts/](scripts/) — Repo automation (`security-scan.sh`, `package-kernel-release.sh`, `usb-pc-link.sh`)
- [.github/workflows/](.github/workflows/) — CI leaks & static security scan (`security-scan.yml`) and automated Linux 7.4 kernel release builder (`build-kernel-release.yml`)

---

## Safety Rules & Recovery

- **Bootloader stays locked** (`verifiedbootstate=green`): stock ABL loads the LTBox-verified `gbl_root_baldur` EFI payload from `efisp`, relaxing verified boot for `boot` only.
- **Partition layout:** `boot_a` holds mainline Linux; `boot_b` holds untouched stock Android.
- **Never write `efisp`, `recovery`, `dtbo`, `vbmeta`, `vendor_boot`, or `super` by hand.**
- **Locked ABL fastboot limits:** Lenovo's locked ABL (`is-userspace: no`) rejects `fastboot flash`, `fastboot boot`, and fastboot-to-EDL reboots.
- **Cold hardware EDL entry (`05c6:9008`):** Power off the tablet completely, unplug USB-C, **hold Volume Up**, plug USB-C into the data port, and keep holding Volume Up for 10–15 s (black screen). Flash **`boot_a` only** using **LTBox** with SM8850 multi-image Sahara (`qsahara_device_programmer.xml`) — host `bkerler/edl` 3.52.1 lacks multi-image Sahara XML support.

---

## Credits & Referenced Repositories

This port builds directly on the work of the Linux mainline and Qualcomm community:

- **[joonhoekim/tb323fu-linux](https://github.com/joonhoekim/tb323fu-linux)** — The foundational Lenovo Legion Y700 Gen 5 (`TB323FU`) mainline Linux kernel patch series, board device trees, `aw882xx` out-of-tree driver, multiboot initramfs, `tb323fu-ctl` helper, and custom Adreno 840 Mesa builds.
- **[kaanapali-mainline/linux](https://github.com/kaanapali-mainline/linux)** & **[infiniti-mainline/linux](https://github.com/infiniti-mainline/linux)** — Qualcomm SM8850 ("kaanapali") community mainline bring-up patches.
- **Alldocube iPlay 70 mini Ultra (`u880-mainline`)** — Sibling mainline Linux 7.4 tablet port from which the PipeWire LADSPA DSP, Kirigami Tools KCM, Quick Settings tiles, `adreno-stats` plugin, `iio-sensor-proxy` startup-race fix, Plasma Mobile / `plasma-keyboard` fixes, thermal/power/gaming daemons, FastRPC leak fix, AppArmor profiles, whitelist `.gitignore`, and security scan were ported.
- **[torvalds/linux](https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git)** — Upstream Linux `v7.4` kernel.
- **[radxa-pkg/qcom-va-driver](https://github.com/radxa-pkg/qcom-va-driver)** — Native VA-API driver (`qcom_drv_video.so`) and upstream Iris display-delay patches enabling zero-copy DMABUF hardware video decode/encode.
- **[Arch Linux ARM](https://archlinuxarm.org/)** & **[KDE Plasma Mobile](https://plasma-mobile.org/)** — Userspace distribution and mobile Wayland desktop stack.
- **[linux-msm/hexagonrpcd](https://github.com/linux-msm/hexagonrpcd)** & **[quic/fastrpc](https://github.com/quic/fastrpc)** — Qualcomm ADSP/CDSP FastRPC daemons for SSC sensors and Hexagon NPU.
- **[ggml-org/llama.cpp](https://github.com/ggml-org/llama.cpp)** — `GGML_HEXAGON` backend enabling local Gemma 4 E2B inference on the Hexagon HTP v81 NPU.
- **LTBox & [KernelSU](https://github.com/tiann/KernelSU)** — Locked-bootloader `efisp` GBL boot chain and SM8850 multi-image Sahara EDL flashing.
- **Valve Steam ARM64, [Gamescope](https://github.com/ValveSoftware/gamescope), GE-Proton / DroidDeck-Proton, and Droidloom** — Native ARM64 PC gaming and Android container support.

---

## License

This repository is licensed under the **GNU General Public License v2.0** ([LICENSE](LICENSE)), matching the Linux kernel. Third-party upstream patches and drivers retain their original SPDX headers and authorship.

### Disclaimer

This is an independent, community/hobby project and is not affiliated with, endorsed by, or supported by Lenovo, Qualcomm, Google, Valve, or KDE. All trademarks belong to their respective owners. Provided **AS IS**, without warranty of any kind.
