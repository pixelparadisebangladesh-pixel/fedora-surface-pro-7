#!/usr/bin/env bash
set -euo pipefail

echo "================================================================"
echo "  Fedora 45 Surface Pro 7 — Automated Container Verification"
echo "================================================================"

FAIL=0
pass() { echo "  [PASS] $*"; }
fail() { echo "  [FAIL] $*" >&2; FAIL=1; }

# 1. Single kernel-surface 7.3.x directory under /usr/lib/modules
MOD_DIRS=(/usr/lib/modules/*)
if [[ ${#MOD_DIRS[@]} -eq 1 ]]; then
    KVER="$(basename "${MOD_DIRS[0]}")"
    if [[ "${KVER}" =~ ^7\.3\..*surface\.fc ]]; then
        pass "Single kernel-surface 7.3.x installed: ${KVER}"
    else
        fail "Unexpected kernel version: ${KVER}"
    fi
else
    fail "Expected exactly 1 kernel dir in /usr/lib/modules, found: ${MOD_DIRS[*]}"
    exit 1
fi

# 2. vmlinuz & initramfs.img
for f in vmlinuz initramfs.img; do
    if [[ -s "/usr/lib/modules/${KVER}/${f}" ]]; then
        pass "/usr/lib/modules/${KVER}/${f} ($(du -h "/usr/lib/modules/${KVER}/${f}" | awk '{print $1}'))"
    else
        fail "Missing or empty /usr/lib/modules/${KVER}/${f}"
    fi
done

# 3. All 5 IPU4P camera modules resolve to extra/sp7-ipu4p and are signed
for mod in intel-ipu6 intel-ipu6-isys ov5693 ov8865 dw9719; do
    path="$(modinfo -k "${KVER}" -n "${mod}" 2>/dev/null || true)"
    signer="$(modinfo -k "${KVER}" -F signer "${mod}" 2>/dev/null || true)"
    if [[ "${path}" == *"/extra/sp7-ipu4p/"* ]] && [[ -n "${signer}" ]]; then
        pass "Camera module ${mod} -> extra/sp7-ipu4p (signed by: ${signer})"
    else
        fail "Camera module ${mod} invalid (path=${path:-NONE}, signer=${signer:-NONE})"
    fi
done

# 4. Intel IPU4P firmware SHA-256
FW="/usr/lib/firmware/intel/ipu/ipu4p_fw.bin"
EXPECTED_SHA="ff2c36cc81a5c726508b22970c2e2538ff06107dc5a72c93401403c227e5157f"
if [[ -f "${FW}" ]]; then
    if echo "${EXPECTED_SHA}  ${FW}" | sha256sum -c --quiet -; then
        pass "Intel IPU4P firmware present & SHA-256 verified"
    else
        fail "Intel IPU4P firmware SHA-256 mismatch!"
    fi
else
    echo "  [INFO] Embedded firmware skipped; checking fallback service..."
    [[ -f /usr/lib/systemd/system/sp7-camera-firmware.service ]] && pass "Fallback firmware fetcher service present" || fail "Missing firmware & fallback service"
fi

# 5. Camera configs, tuning files, MOK cert, libcamera mode
for f in \
    /etc/modprobe.d/sp7-camera.conf \
    /etc/libcamera/ipa/simple/ov5693.yaml \
    /etc/libcamera/ipa/simple/ov8865.yaml \
    /etc/sp7-mok/sp7-camera-mok.der \
    /usr/lib/depmod.d/sp7-camera.conf \
    /etc/iptsd.conf \
    /etc/thermald/thermal-conf.xml \
    /etc/thermald/thermal-cpu-cdev-order.xml \
    /usr/lib/systemd/system/thermald.service.d/10-sp7-manual-config.conf \
    /etc/modprobe.d/sp7-i915.conf \
    /etc/modprobe.d/sp7-iwlwifi.conf \
    /usr/share/wireplumber/wireplumber.conf.d/99-sp7-audio-soft-mixer.conf \
    /usr/libexec/sp7-audio-fix \
    /usr/lib/systemd/user/sp7-audio-fix.service \
    /usr/lib/bootc/kargs.d/20-surface-pro-7.toml \
    /usr/lib/sysctl.d/99-sp7-optimizations.conf \
    /usr/lib/systemd/zram-generator.conf.d/50-sp7-zram.conf \
    /usr/lib/udev/rules.d/81-sp7-power.rules \
    /usr/lib/udev/rules.d/60-sp7-ioscheduler.rules \
    /usr/lib/environment.d/60-sp7-touch-wayland.conf \
    /usr/share/gnome-shell/extensions/gjsosk@vishram1123.com/metadata.json \
    /usr/share/gnome-shell/extensions/clipboard-indicator@tudmotu.com/metadata.json \
    /usr/lib64/firefox/browser/defaults/preferences/sp7-touch.js \
    /etc/skel/.config/chromium-flags.conf \
    /usr/bin/sp7-ctl; do
    if [[ -e "${f}" ]]; then
        pass "File present: ${f}"
    else
        fail "Missing file: ${f}"
    fi
done

if [[ -e /usr/lib/systemd/system/iptsd@.service || -e /etc/systemd/system/iptsd@.service ]]; then
    pass "iptsd@.service template unit present"
else
    fail "Missing iptsd@.service"
fi

# 6. Key packages installed
for pkg in iptsd surface-control thermald tuned tuned-ppd intel-media-driver wl-clipboard gnome-extensions-app libcamera libcamera-ipa libcamera-tools pipewire-plugin-libcamera snapshot gnome-shell; do
    if rpm -q "${pkg}" >/dev/null 2>&1; then
        pass "Package installed: $(rpm -q "${pkg}")"
    else
        fail "Missing package: ${pkg}"
    fi
done

# 7. Enabled systemd services (iptsd@.service is udev-triggered dynamically)
for svc in thermald.service tuned.service tuned-ppd.service iio-sensor-proxy.service fstrim.timer; do
    if systemctl is-enabled "${svc}" >/dev/null 2>&1; then
        pass "Service enabled: ${svc}"
    else
        fail "Service NOT enabled: ${svc}"
    fi
done

# 8. bootc container lint
if bootc container lint; then
    pass "bootc container lint passed"
else
    fail "bootc container lint failed"
fi

echo "  [INFO] libcamera fix mode: $(cat /etc/sp7-libcamera-mode 2>/dev/null || echo unknown)"

if [[ "${FAIL}" -ne 0 ]]; then
    echo "================================================================"
    echo "  VERIFICATION FAILED!"
    echo "================================================================"
    exit 1
fi

echo "================================================================"
echo "  ALL VERIFICATION CHECKS PASSED!"
echo "================================================================"
