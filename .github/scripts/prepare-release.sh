#!/usr/bin/env bash
set -euo pipefail

FEDORA_VER="${1:?FEDORA_VER required}"
IMAGE_TAG="${2:?IMAGE_TAG required}"
KVER="${3:?KVER required}"
LIBCAM_MODE="${4:?LIBCAM_MODE required}"
IMAGE_REF="${5:?IMAGE_REF required}"

ISO_SRC="${PWD}/output/bootiso/install.iso"
ISO_NAME="fedora-${FEDORA_VER}-surface-pro-7-x86_64.iso"
REL_DIR="${PWD}/release-assets"
mkdir -p "${REL_DIR}"

if [[ ! -s "${ISO_SRC}" ]]; then
    echo "ERROR: install.iso was not generated at ${ISO_SRC}!" >&2
    exit 1
fi

ISO_BYTES="$(stat -c%s "${ISO_SRC}")"
ISO_HUMAN="$(du -h "${ISO_SRC}" | awk '{print $1}')"
echo "Generated ISO: ${ISO_HUMAN} (${ISO_BYTES} bytes)"

mv "${ISO_SRC}" "${REL_DIR}/${ISO_NAME}"
(
    cd "${REL_DIR}"
    sha256sum "${ISO_NAME}" > SHA256SUMS.txt

    # GitHub Releases caps individual asset uploads at 2 GiB (2,147,483,648 bytes).
    # If ISO exceeds 1.95 GiB, split cleanly into 1800 MiB parts with 1-click reassembly scripts.
    LIMIT_BYTES=2093796556
    if [[ "${ISO_BYTES}" -gt "${LIMIT_BYTES}" ]]; then
        echo "ISO exceeds 1.95 GiB; splitting into 1800 MiB parts for GitHub Release..."
        split -b 1800M -d -a 2 "${ISO_NAME}" "${ISO_NAME}.part."
        rm -f "${ISO_NAME}"
        sha256sum "${ISO_NAME}".part.* >> SHA256SUMS.txt

        cat <<EOF > reassemble-iso.bat
@echo off
echo Reassembling ${ISO_NAME} from parts...
copy /b "${ISO_NAME}.part.*" "${ISO_NAME}"
if %ERRORLEVEL% EQU 0 (
echo.
echo Done! Verifying SHA-256 checksum...
certutil -hashfile "${ISO_NAME}" SHA256
echo Compare against SHA256SUMS.txt above, then flash ${ISO_NAME} to USB with Rufus or Fedora Media Writer.
) else (
echo ERROR: Make sure all ${ISO_NAME}.part.* files are in this same folder!
)
pause
EOF
        sed -i 's/$/\r/' reassemble-iso.bat

        cat <<EOF > reassemble-iso.sh
#!/usr/bin/env bash
set -euo pipefail
echo "Reassembling ${ISO_NAME} from parts..."
cat ${ISO_NAME}.part.* > "${ISO_NAME}"
echo "Verifying SHA-256 checksum..."
grep " ${ISO_NAME}\$" SHA256SUMS.txt | sha256sum -c -
echo "Ready! Flash ${ISO_NAME} to USB."
EOF
        chmod +x reassemble-iso.sh
    fi
    ls -lh "${REL_DIR}"
)

cat <<EOF > release-notes.md
# Fedora ${FEDORA_VER} — Microsoft Surface Pro 7 Edition (\`${IMAGE_TAG}\`)

Custom Fedora ${FEDORA_VER} Atomic (GNOME / \`bootc\`) build engineered specifically for the **Microsoft Surface Pro 7 (Intel 10th Gen Ice Lake, Model 1866)**.

## Build Summary
- **Base OS:** Fedora ${FEDORA_VER} Silverblue (\`bootc\` / OSTree Atomic)
- **Kernel:** \`${KVER}\` (latest \`linux-surface\` 7.3.x)
- **Touch & Stylus:** \`iptsd\` v3 + palm rejection & stylus priority + \`iio-sensor-proxy\` auto-rotation + GJS OSK (GNOME 51 touch keyboard) + Clipboard Indicator (1-tap paste) + Firefox/Chromium Wayland touch tuning
- **Front & Rear Cameras (Intel IPU4P \`8086:8a19\`):** Pre-built & MOK-signed \`intel-ipu6\`, \`intel-ipu6-isys\`, \`ov5693\`, \`ov8865\`, \`dw9719\` + SHA-256 verified \`ipu4p_fw.bin\` + color tuning + \`libcamera\` GPU SoftISP fix (\`${LIBCAM_MODE}\`)
- **Audio Fix:** Realtek ALC274 \`+30 dB\` internal mic clipping fix (WirePlumber soft-mixer + ALSA reset)
- **Optimizations:** \`thermald\` anti-PROCHOT RAPL config, \`i915\` PSR-off/FBC-on, Intel AX201 Wi-Fi tuning, \`s2idle\` sleep, NVMe APST, USB Type Cover no-autosuspend, Intel Gen11 VA-API (\`intel-media-driver\`), RPM Fusion codecs, ZRAM \`zstd\`, TCP BBR, GNOME HiDPI fractional scaling, Flathub, and \`sp7-ctl\` CLI
- **ISO Size:** ${ISO_HUMAN}
- **OCI Image (for \`bootc switch\` / \`bootc upgrade\`):** \`${IMAGE_REF}\`

## How to Download & Flash
1. Download all release files below into the same folder.
2. **If split into \`.part.00\`, \`.part.01\`, ...**:
   - **Windows:** Double-click \`reassemble-iso.bat\` to combine them into \`fedora-${FEDORA_VER}-surface-pro-7-x86_64.iso\`.
   - **Linux / macOS:** Run \`bash reassemble-iso.sh\`.
3. Flash the \`.iso\` to a USB drive (8 GB+) using **Fedora Media Writer**, **Rufus** (DD image mode), or **Ventoy**.
4. Boot your Surface Pro 7 from USB: hold **Volume Down + Power** until the Surface logo appears.

## Post-Install Quick Checklist
- **Secure Boot:** Either disable Secure Boot in Surface UEFI (**Volume Up + Power**), OR keep Secure Boot enabled and run \`sp7-ctl secureboot-enroll\` once on first boot, then reboot and approve the blue MOK screen.
- **Check everything:** Run \`sp7-ctl status\` and \`sp7-ctl camera-test\`.
- **Calibrate rear camera focus (optional):** Run \`sp7-ctl focus-calibrate\`.
- **Atomic updates:** After offline ISO install, point your system at the registry image once with \`sudo bootc switch ${IMAGE_REF}\`, then run \`sp7-ctl update\` anytime.
EOF
