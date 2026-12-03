# Fedora 45 — Microsoft Surface Pro 7 Edition (`bootc` / Atomic)

A custom-built **Fedora 45 Atomic (GNOME / Silverblue `bootc`)** operating system engineered specifically for the **Microsoft Surface Pro 7 (Intel 10th Gen Ice Lake, Model 1866)**, built 100% automatically via GitHub Actions with bootable installer ISOs published to **GitHub Releases** and weekly atomic OS updates published to **GHCR**.

---

## Hardware Support & Optimizations Built In

| Category | What's Included & Tuned for Surface Pro 7 |
|---|---|
| **Latest Surface Kernel** | Latest **`linux-surface` 7.3.x** (`kernel-surface`) replacing the stock Fedora kernel, with early initramfs drivers (`surface_aggregator`, `surface_hid`, `8250_dw`, `intel_lpss`, `i915`) so Type Cover works even at LUKS unlock |
| **Touchscreen, Surface Pen & Touch Fluency** | **`iptsd` v3** (udev-triggered) tuned for zero-lag scroll & selection handle dragging (`PositionThresholdMin=0.02`, `DisableOnPalm=true`, `DisableOnStylus=true`), **GJS OSK** full touch keyboard (with `Ctrl`, `Alt`, `Arrows`, `Tab`, tap/edge-swipe trigger, top-bar quick toggle), **Clipboard Indicator** (1-tap paste from history), `wl-clipboard`, Firefox kinetic APZ touch scrolling & accessible touch carets, Chromium/Electron `WaylandIME` (`text-input-v3`) flags, and **`iio-sensor-proxy`** auto-rotation |
| **Front & Rear Cameras (Intel IPU4P `8086:8a19`)** | Pre-compiled & MOK-signed out-of-tree modules from `RWS-HeNa93/sp7-camera-dkms` (**`intel-ipu6`**, **`intel-ipu6-isys`**, **`ov5693`** front, **`ov8865`** rear, **`dw9719`** rear lens actuator) with `depmod.d` overrides, SHA-256 verified Intel **`ipu4p_fw.bin`** firmware, sensor color tuning YAMLs, horizontal mirror fix, fixed-focus defaults, and **`libcamera` 0.7.2 GPU SoftISP fixes** (eliminating pink scaling lines & broken corner auto-exposure/WB). *Note: Windows Hello IR camera (OV7251) is not supported.* |
| **Internal Microphone Fix (Realtek ALC274)** | Fixes the SP7 `+30 dB` `Internal Mic Boost` severe clipping bug using WirePlumber `api.alsa.soft-mixer = true` + `sp7-audio-fix.service` resetting hardware boost to `0 dB` and `Master` to `100%` unmuted |
| **Thermals (Anti-200 MHz PROCHOT)** | Official `linux-surface` Surface Pro 7 **`thermald`** XML profiles (`x86_pkg_temp` RAPL passive cooling at 68°C) + systemd drop-in removing Fedora's `--adaptive` flag so the SP7 profile is actually honored |
| **Intel Ice Lake Graphics & Media** | `i915.enable_psr=0` (fixes SP7 Ice Lake flicker/wake freezes), `enable_fbc=1`, `fastboot=1`, plus RPM Fusion **`intel-media-driver`** (Gen11 VA-API H.264/HEVC/VP9 hardware decode/encode), **`ffmpeg`**, GStreamer & Vulkan |
| **Power, Sleep & Wi-Fi 6** | `mem_sleep_default=s2idle` (Modern Standby S0ix), `intel_pstate=active`, `intel_idle.max_cstate=9`, Intel AX201 `iwlwifi power_save=0` + `iwlmvm power_scheme=1` (stable Wi-Fi after wake), NVMe APST (`default_ps_max_latency_us=5500`) + `none` I/O scheduler, USB udev rule keeping Microsoft Surface Type Cover (`045e:*`) awake with zero typing lag, `tuned` + `tuned-ppd`, `surface-control` |
| **Memory, Storage & Network** | ZRAM `zstd` (`min(ram, 8192)`), tuned `sysctl` (`vm.swappiness=180`, `vm.page-cluster=0`, `vm.watermark_boost_factor=0`, SSD dirty ratios, TCP **BBR + FQ**, raised `inotify` watches), Btrfs root filesystem, `fstrim.timer`, `systemd-oomd` |
| **GNOME Tablet & HiDPI UX** | Fractional scaling enabled out of the box (`scale-monitor-framebuffer` + `xwayland-native-scaling`) for the 2736×1824 3:2 display, tap-to-click, natural scroll, auto-rotation, battery percentage, GNOME Camera (`snapshot`), and **Flathub** pre-configured |
| **Management CLI (`sp7-ctl`)** | Built-in tool for hardware status, camera testing, live rear focus calibration, Surface performance modes, Secure Boot MOK enrollment, and atomic `bootc` updates/rollbacks |

---

## Download & Install

1. Go to the **[Releases](../../releases/latest)** page and download all assets into one folder.
2. If the ISO is split into `.part.00`, `.part.01`, etc. (due to GitHub's 2 GiB per-file asset limit):
   - **Windows:** Double-click `reassemble-iso.bat`
   - **Linux / macOS:** Run `bash reassemble-iso.sh`
3. Verify the SHA-256 checksum against `SHA256SUMS.txt`.
4. Flash the `.iso` to an 8 GB+ USB drive using **Fedora Media Writer**, **Rufus (DD mode)**, or **Ventoy**.
5. Boot Surface Pro 7 from USB: power off, then hold **Volume Down + Power** until the Surface logo appears.
6. Follow the graphical Anaconda installer (supports full disk or dual-boot alongside Windows).

---

## Post-Install Commands (`sp7-ctl`)

```bash
# Check kernel, touch, cameras, audio fix, thermals, and Secure Boot status
sp7-ctl status

# Test front & rear Intel IPU4P cameras via libcamera
sp7-ctl camera-test

# Calibrate rear camera fixed focus (optional — default is 220 for ~2-3 m)
sp7-ctl focus-calibrate
sp7-ctl focus 260

# Switch Surface Aggregator hardware performance profile
sp7-ctl perf balanced            # low-power | balanced | better-performance | best-performance

# If keeping Secure Boot enabled, enroll both kernel-surface & IPU4P camera MOK keys
sp7-ctl secureboot-enroll

# Pull latest weekly Fedora 45 Surface Pro 7 image atomically (or roll back)
sp7-ctl update
sp7-ctl rollback
```

---

## Credits

Built on top of the incredible open-source work of:
- [linux-surface](https://github.com/linux-surface/linux-surface) (`kernel-surface`, `iptsd`, `surface-control`, `thermald` profiles)
- [RWS-HeNa93/sp7-camera-dkms](https://github.com/RWS-HeNa93/sp7-camera-dkms) & Ruslan Bay's IPU4P RFC v2 series
- [Elefantenjongleur/surface-pro-7-camera](https://github.com/Elefantenjongleur/surface-pro-7-camera) (Realtek ALC274 internal mic fix)
- Fedora Atomic / `bootc` & `bootc-image-builder`
