#!/usr/bin/env bash
set -euo pipefail

FEDORA_VERSION="${FEDORA_VERSION:-45}"
INCLUDE_IPU4P_FIRMWARE="${INCLUDE_IPU4P_FIRMWARE:-true}"
KVER="$(cat /tmp/sp7-artifacts/kver.txt)"
LIBCAM_MODE="$(cat /tmp/sp7-artifacts/libcamera-mode.txt)"

echo "=== [Stage 2 / Step 3] Enabling RPM Fusion Free & Nonfree for Fedora ${FEDORA_VERSION} ==="
dnf -y install \
    "https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-${FEDORA_VERSION}.noarch.rpm" \
    "https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-${FEDORA_VERSION}.noarch.rpm"

echo "=== [Stage 2 / Step 3] Installing Intel Gen11 VA-API, codecs, thermald, camera & system tools ==="
# Swap ffmpeg-free -> full ffmpeg from RPM Fusion if installed
if rpm -q ffmpeg-free >/dev/null 2>&1; then
    dnf -y swap --allowerasing ffmpeg-free ffmpeg
else
    dnf -y install --allowerasing ffmpeg
fi

dnf -y install --setopt=install_weak_deps=False \
    intel-media-driver \
    libva-utils \
    mesa-vulkan-drivers \
    gstreamer1-plugins-bad-freeworld \
    gstreamer1-plugins-ugly \
    libavcodec-freeworld \
    thermald \
    tuned \
    tuned-ppd \
    powertop \
    iio-sensor-proxy \
    alsa-utils \
    mokutil \
    zram-generator \
    zram-generator-defaults \
    v4l-utils \
    ImageMagick \
    snapshot \
    cabextract \
    lm_sensors \
    nvme-cli \
    btrfs-progs \
    fastfetch \
    wl-clipboard \
    gnome-extensions-app \
    unzip \
    libcamera \
    libcamera-ipa \
    libcamera-tools \
    libcamera-gstreamer \
    pipewire-plugin-libcamera

echo "=== [Stage 2 / Step 3] Installing GNOME 51 tablet extensions (GJS OSK + Clipboard Indicator) ==="
EXT_DIR="/usr/share/gnome-shell/extensions"
mkdir -p "${EXT_DIR}" /tmp/sp7-ext

# 1. GJS OSK (supports GNOME 45-51; full Ctrl/Alt/Arrows/Tab layout, tap trigger, edge swipe, topbar icon)
curl -fsSL "https://github.com/Vishram1123/gjs-osk/releases/latest/download/gjsosk@vishram1123_main.zip" \
    -o /tmp/sp7-ext/gjsosk.zip
mkdir -p "${EXT_DIR}/gjsosk@vishram1123.com"
unzip -q -o /tmp/sp7-ext/gjsosk.zip -d "${EXT_DIR}/gjsosk@vishram1123.com"
if [[ -d "${EXT_DIR}/gjsosk@vishram1123.com/schemas" ]]; then
    glib-compile-schemas "${EXT_DIR}/gjsosk@vishram1123.com/schemas"
    cp -f "${EXT_DIR}/gjsosk@vishram1123.com/schemas/"*.gschema.xml /usr/share/glib-2.0/schemas/
fi

# 2. Clipboard Indicator (supports GNOME 47-51; persistent touch clipboard history + 1-tap paste)
curl -fsSL "https://api.github.com/repos/Tudmotu/gnome-shell-extension-clipboard-indicator/tarball/v44" \
    -o /tmp/sp7-ext/clipboard-indicator.tar.gz
mkdir -p /tmp/sp7-ext/clipboard-src "${EXT_DIR}/clipboard-indicator@tudmotu.com"
tar -xzf /tmp/sp7-ext/clipboard-indicator.tar.gz -C /tmp/sp7-ext/clipboard-src --strip-components=1
cp -a /tmp/sp7-ext/clipboard-src/. "${EXT_DIR}/clipboard-indicator@tudmotu.com/"
if [[ -d "${EXT_DIR}/clipboard-indicator@tudmotu.com/schemas" ]]; then
    glib-compile-schemas "${EXT_DIR}/clipboard-indicator@tudmotu.com/schemas"
    cp -f "${EXT_DIR}/clipboard-indicator@tudmotu.com/schemas/"*.gschema.xml /usr/share/glib-2.0/schemas/
fi

glib-compile-schemas /usr/share/glib-2.0/schemas/
rm -rf /tmp/sp7-ext

echo "=== [Stage 2 / Step 3] Applying SP7 libcamera GPU SoftISP fixes (mode: ${LIBCAM_MODE}) ==="
if [[ "${LIBCAM_MODE}" == "rpm" ]] && compgen -G "/tmp/sp7-artifacts/rpms/libcamera-*.rpm" >/dev/null; then
    echo "Installing natively patched libcamera RPMs..."
    # Only install subpackages matching what is installed/needed (avoid pulling qt/python bloat unless installed)
    PKGS_TO_INSTALL=()
    for pkg in libcamera libcamera-ipa libcamera-tools libcamera-gstreamer; do
        for rpmfile in /tmp/sp7-artifacts/rpms/${pkg}-[0-9]*.rpm; do
            if [[ -f "${rpmfile}" ]]; then
                PKGS_TO_INSTALL+=("${rpmfile}")
            fi
        done
    done
    if [[ ${#PKGS_TO_INSTALL[@]} -gt 0 ]]; then
        dnf -y reinstall --allowerasing "${PKGS_TO_INSTALL[@]}" || dnf -y upgrade --allowerasing "${PKGS_TO_INSTALL[@]}"
        echo "native-rpm" > /etc/sp7-libcamera-mode
    else
        echo "WARN: No matching libcamera RPMs found; falling back to wrapper."
        LIBCAM_MODE="wrapper"
    fi
fi

if [[ "${LIBCAM_MODE}" != "rpm" ]]; then
    echo "Installing system-wide sp7-libcamera-fix WirePlumber drop-in..."
    mkdir -p /usr/share/sp7-libcamera /usr/lib/systemd/user/wireplumber.service.d
    install -Dm644 /tmp/sp7-artifacts/usr/share/sp7-libcamera/bayer_unpacked.frag.stock /usr/share/sp7-libcamera/bayer_unpacked.frag.stock
    install -Dm644 /tmp/sp7-artifacts/usr/share/sp7-libcamera/bayer_unpacked.frag.fixed /usr/share/sp7-libcamera/bayer_unpacked.frag.fixed

    # Adapt sp7-libcamera-fix to read stock/fixed shaders from /usr/share/sp7-libcamera (system-wide for all users!)
    sed "s|DATA = os.path.join(HOME, '.local/share/sp7-libcamera')|DATA = '/usr/share/sp7-libcamera'|" \
        /tmp/sp7-artifacts/usr/share/sp7-libcamera/sp7-libcamera-fix > /usr/bin/sp7-libcamera-fix
    chmod 0755 /usr/bin/sp7-libcamera-fix

    cat <<'EOF' > /usr/lib/systemd/user/wireplumber.service.d/sp7-libcamera.conf
# Surface Pro 7 cameras: apply libcamera GPU SoftISP shader/stats fixes for WirePlumber
[Service]
ExecStartPre=-/usr/bin/sp7-libcamera-fix
Environment=LD_LIBRARY_PATH=%h/.local/lib/libcamera-sp7
EOF
    echo "wireplumber-wrapper" > /etc/sp7-libcamera-mode
fi

echo "=== [Stage 2 / Step 3] Installing pre-built & MOK-signed IPU4P camera modules ==="
MOD_DEST="/usr/lib/modules/${KVER}/extra/sp7-ipu4p"
mkdir -p "${MOD_DEST}"
for mod in intel-ipu6 intel-ipu6-isys ov5693 ov8865 dw9719; do
    install -Dm644 "/tmp/sp7-artifacts/modules/${mod}.ko" "${MOD_DEST}/${mod}.ko"
done

# Explicit depmod overrides so modprobe ALWAYS prefers our patched IPU4P + sensor modules
install -Dm644 /tmp/system_files/usr/lib/depmod.d/sp7-camera.conf /usr/lib/depmod.d/sp7-camera.conf
depmod -a "${KVER}"

echo "Verifying module resolution and X.509 signatures for ${KVER}:"
for mod in intel-ipu6 intel-ipu6-isys ov5693 ov8865 dw9719; do
    resolved="$(modinfo -k "${KVER}" -n "${mod}")"
    signer="$(modinfo -k "${KVER}" -F signer "${mod}" || true)"
    echo "  ${mod} -> ${resolved} [signer: ${signer:-NONE}]"
    if [[ "${resolved}" != *"/extra/sp7-ipu4p/"* ]]; then
        echo "ERROR: ${mod} resolved to ${resolved} instead of /extra/sp7-ipu4p/!" >&2
        exit 1
    fi
    if [[ -z "${signer}" ]]; then
        echo "ERROR: ${mod} is missing MOK signature!" >&2
        exit 1
    fi
done

echo "=== [Stage 2 / Step 3] Installing SP7 camera firmware, tuning files, MOK cert & helpers ==="
install -Dm644 /tmp/sp7-artifacts/etc/sp7-mok/sp7-camera-mok.der /etc/sp7-mok/sp7-camera-mok.der
install -Dm644 /tmp/sp7-artifacts/etc/modprobe.d/sp7-camera.conf /etc/modprobe.d/sp7-camera.conf
install -Dm644 /tmp/sp7-artifacts/etc/libcamera/ipa/simple/ov5693.yaml /etc/libcamera/ipa/simple/ov5693.yaml
install -Dm644 /tmp/sp7-artifacts/etc/libcamera/ipa/simple/ov8865.yaml /etc/libcamera/ipa/simple/ov8865.yaml

mkdir -p /usr/libexec/sp7-camera
cp -a /tmp/sp7-artifacts/usr/libexec/sp7-camera/. /usr/libexec/sp7-camera/
chmod 0755 /usr/libexec/sp7-camera/*

if [[ "${INCLUDE_IPU4P_FIRMWARE}" == "true" ]] && [[ -f /tmp/sp7-artifacts/usr/lib/firmware/intel/ipu/ipu4p_fw.bin ]]; then
    install -Dm644 /tmp/sp7-artifacts/usr/lib/firmware/intel/ipu/ipu4p_fw.bin /usr/lib/firmware/intel/ipu/ipu4p_fw.bin
    echo "Installed /usr/lib/firmware/intel/ipu/ipu4p_fw.bin"
fi

echo "=== [Stage 2 / Step 3] Packages & camera integration complete ==="
