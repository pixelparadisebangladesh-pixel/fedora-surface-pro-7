#!/usr/bin/env bash
set -euo pipefail

FEDORA_VERSION="${FEDORA_VERSION:-45}"
KVER="$(cat /tmp/sp7-artifacts/kver.txt)"

echo "=== [Stage 2 / Step 4] Installing Surface Pro 7 system configurations & tools ==="
cp -a /tmp/system_files/. /

chmod 0755 /usr/bin/sp7-ctl /usr/libexec/sp7-audio-fix

echo "=== [Stage 2 / Step 4] Configuring GNOME dconf defaults (HiDPI fractional scaling, touch, power) ==="
mkdir -p /etc/dconf/profile
if [[ ! -f /etc/dconf/profile/user ]] || ! grep -q "system-db:local" /etc/dconf/profile/user; then
    cat <<'EOF' > /etc/dconf/profile/user
user-db:user
system-db:local
EOF
fi
dconf update

echo "=== [Stage 2 / Step 4] Pre-configuring Flathub Flatpak repository ==="
mkdir -p /etc/flatpak/remotes.d
curl -fsSL https://dl.flathub.org/repo/flathub.flatpakrepo -o /etc/flatpak/remotes.d/flathub.flatpakrepo

echo "=== [Stage 2 / Step 4] Enabling Surface Pro 7 systemd services & timers ==="
# Note: iptsd v3 is activated automatically per-device by udev (50-iptsd.rules -> iptsd@.service)
systemctl enable thermald.service
systemctl enable tuned.service
systemctl enable tuned-ppd.service
systemctl enable iio-sensor-proxy.service
systemctl enable fstrim.timer
systemctl enable systemd-oomd.service
systemctl enable sp7-camera-firmware.service

# Enable Realtek ALC274 internal microphone clipping fix for all users
mkdir -p /usr/lib/systemd/user/default.target.wants
ln -sf ../sp7-audio-fix.service /usr/lib/systemd/user/default.target.wants/sp7-audio-fix.service

echo "=== [Stage 2 / Step 4] Applying Fedora Surface Pro 7 OS branding ==="
if [[ -f /usr/lib/os-release ]]; then
    sed -i \
        -e "s|^PRETTY_NAME=.*|PRETTY_NAME=\"Fedora Linux ${FEDORA_VERSION} (Surface Pro 7 Edition)\"|" \
        -e "s|^VARIANT=.*|VARIANT=\"Surface Pro 7 Edition\"|" \
        -e "s|^VARIANT_ID=.*|VARIANT_ID=surface-pro-7|" \
        /usr/lib/os-release
fi

echo "=== [Stage 2 / Step 4] Regenerating bootc initramfs for ${KVER} ==="
# Include Surface Aggregator & HID modules early so Type Cover works in LUKS passphrase prompts
mkdir -p /usr/lib/dracut/dracut.conf.d
cat <<'EOF' > /usr/lib/dracut/dracut.conf.d/50-surface-pro-7.conf
add_drivers+=" surface_aggregator surface_aggregator_registry surface_hid_core surface_hid 8250_dw intel_lpss intel_lpss_pci i915 "
EOF

env DRACUT_NO_XATTR=1 dracut \
    --no-hostonly \
    --kver "${KVER}" \
    --reproducible \
    --zstd \
    -v \
    --add ostree \
    -f "/usr/lib/modules/${KVER}/initramfs.img"

chmod 0600 "/usr/lib/modules/${KVER}/initramfs.img"

# Keep /boot clean for bootc/ostree compliance
rm -rf /boot/*
mkdir -p /boot

echo "=== [Stage 2 / Step 4] Cleaning package caches and running bootc container lint ==="
dnf clean all
rm -rf /var/cache/dnf/* /var/cache/libdnf5/* /var/log/dnf* /var/log/hawkey.log

if command -v bootc >/dev/null 2>&1; then
    bootc container lint
fi

echo "=== [Stage 2 / Step 4] Optimizations & initramfs build complete ==="
