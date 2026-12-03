#!/usr/bin/env bash
set -euo pipefail

FEDORA_VERSION="${FEDORA_VERSION:-45}"
KVER="$(cat /tmp/sp7-artifacts/kver.txt)"
KNVR="${KVER%.x86_64}"

echo "=== [Stage 2 / Step 2] Installing linux-surface repo & kernel ${KVER} ==="
curl -fsSL "https://pkg.surfacelinux.com/fedora/linux-surface.repo" -o /etc/yum.repos.d/linux-surface.repo

# Record existing stock kernel packages before installing kernel-surface
STOCK_KERNELS="$(rpm -qa --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}\n' \
    | grep -E '^kernel($|-core|-modules|-modules-core|-modules-extra|-uki-virt)-' \
    | grep -v '^kernel-surface' || true)"

echo "Existing stock kernel packages:"
echo "${STOCK_KERNELS:-<none>}"

# Install the exact matching linux-surface 7.3.x kernel packages built against in Stage 1
dnf -y install --setopt=install_weak_deps=False \
    "kernel-surface-${KNVR}" \
    "kernel-surface-core-${KNVR}" \
    "kernel-surface-modules-${KNVR}" \
    "kernel-surface-modules-core-${KNVR}" \
    "kernel-surface-modules-extra-${KNVR}"

# Remove stock kernel packages so only kernel-surface remains in the bootc image
if [[ -n "${STOCK_KERNELS}" ]]; then
    echo "Removing stock kernel packages..."
    # shellcheck disable=SC2086
    rpm -e --nodeps ${STOCK_KERNELS}
fi

# Remove any leftover non-surface kernel directories under /usr/lib/modules
for dir in /usr/lib/modules/*; do
    base="$(basename "${dir}")"
    if [[ "${base}" != "${KVER}" ]]; then
        echo "Cleaning leftover kernel directory: ${dir}"
        rm -rf "${dir}"
    fi
done

# Ensure vmlinuz is present at /usr/lib/modules/${KVER}/vmlinuz (required by bootc/ostree)
if [[ ! -f "/usr/lib/modules/${KVER}/vmlinuz" ]]; then
    if [[ -f "/boot/vmlinuz-${KVER}" ]]; then
        cp -a "/boot/vmlinuz-${KVER}" "/usr/lib/modules/${KVER}/vmlinuz"
    else
        echo "ERROR: vmlinuz not found for ${KVER}" >&2
        exit 1
    fi
fi

# Clean stray kernel/initramfs files in /boot (bootc deploys from /usr/lib/modules/$KVER/)
rm -rf /boot/vmlinuz-* /boot/initramfs-* /boot/System.map-* /boot/config-* /boot/symvers-* /boot/.vmlinuz-*

echo "=== [Stage 2 / Step 2] Installing Surface Pro 7 touch, pen & control packages ==="
dnf -y install --setopt=install_weak_deps=False \
    iptsd \
    surface-control

# Install surface-secureboot (extract MOK cert even if %post mokutil cannot run inside container)
dnf -y install --setopt=install_weak_deps=False surface-secureboot || true

# Safely swap libwacom -> libwacom-surface only if it does not remove GNOME Shell
echo "Checking safe libwacom -> libwacom-surface swap..."
if dnf -y swap --setopt=install_weak_deps=False --setopt=strict=False libwacom libwacom-surface; then
    if ! rpm -q gnome-shell >/dev/null 2>&1; then
        echo "ERROR: libwacom-surface swap unexpectedly removed gnome-shell!" >&2
        exit 1
    fi
    echo "libwacom-surface installed cleanly."
else
    echo "WARN: libwacom-surface swap skipped due to F${FEDORA_VERSION} dependency mismatch; stock libwacom retained."
fi

echo "=== [Stage 2 / Step 2] Kernel swap complete: $(ls /usr/lib/modules) ==="
