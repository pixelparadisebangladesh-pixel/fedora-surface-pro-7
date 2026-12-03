# syntax=docker/dockerfile:1
# ==============================================================================
# Fedora 45 Atomic (Silverblue / bootc) — Microsoft Surface Pro 7 (Model 1866)
# ==============================================================================
# Features:
#   - Latest linux-surface 7.3.x kernel (Surface Aggregator, IPTS touch & pen, battery/lid/buttons)
#   - Pre-built & MOK-signed Intel IPU4P camera modules (Front OV5693 + Rear OV8865 + DW9719)
#   - Intel IPU4P firmware (ipu4p_fw.bin) verified by SHA-256 (optional via build-arg)
#   - Patched libcamera 0.7.2 (GPU SoftISP shader pink-line fix + full-frame stats window fix)
#   - Realtek ALC274 internal microphone +30 dB clipping fix (WirePlumber soft-mixer + ALSA fix)
#   - Intel Ice Lake thermald anti-PROCHOT RAPL config, i915 PSR-off/FBC-on, AX201 Wi-Fi tuning
#   - S0ix s2idle sleep tuning, USB Type Cover no-autosuspend, NVMe APST, ZRAM zstd, TCP BBR
#   - Intel Gen11 VA-API hardware decode/encode (intel-media-driver), full RPM Fusion codecs
#   - GNOME HiDPI fractional scaling (2736x1824), auto-rotation, palm rejection, sp7-ctl CLI
# ==============================================================================

ARG FEDORA_VERSION=45
ARG INCLUDE_IPU4P_FIRMWARE=true
ARG SP7_CAMERA_REF=main

# ------------------------------------------------------------------------------
# Stage 1: Build IPU4P camera kernel modules (MOK-signed), firmware, & libcamera
# ------------------------------------------------------------------------------
FROM registry.fedoraproject.org/fedora:${FEDORA_VERSION} AS sp7-builder

ARG FEDORA_VERSION
ARG INCLUDE_IPU4P_FIRMWARE
ARG SP7_CAMERA_REF

COPY build_files/01-build-sp7-camera.sh /tmp/01-build-sp7-camera.sh
RUN chmod +x /tmp/01-build-sp7-camera.sh \
    && FEDORA_VERSION="${FEDORA_VERSION}" \
       INCLUDE_IPU4P_FIRMWARE="${INCLUDE_IPU4P_FIRMWARE}" \
       SP7_CAMERA_REF="${SP7_CAMERA_REF}" \
       /tmp/01-build-sp7-camera.sh

# ------------------------------------------------------------------------------
# Stage 2: Final Bootable Fedora 45 Silverblue (bootc) OS Image for Surface Pro 7
# ------------------------------------------------------------------------------
FROM quay.io/fedora/fedora-silverblue:${FEDORA_VERSION}

ARG FEDORA_VERSION
ARG INCLUDE_IPU4P_FIRMWARE

LABEL org.opencontainers.image.title="Fedora ${FEDORA_VERSION} — Surface Pro 7 Edition" \
      org.opencontainers.image.description="Custom Fedora ${FEDORA_VERSION} Atomic (GNOME/bootc) optimized for Microsoft Surface Pro 7 (Model 1866) with linux-surface 7.3.x kernel, IPTS touch/pen, Intel IPU4P front & rear cameras, ALC274 audio fix, thermald anti-PROCHOT, and VA-API codecs." \
      org.opencontainers.image.licenses="GPL-2.0-only" \
      containers.bootc="1"

# Copy pre-built Stage 1 artifacts (kernel modules, MOK cert, firmware, configs, patched libcamera)
COPY --from=sp7-builder /out /tmp/sp7-artifacts

# Copy build scripts & static system configuration overlays
COPY build_files/ /tmp/build_files/
COPY system_files/ /tmp/system_files/

RUN chmod +x /tmp/build_files/*.sh \
    && FEDORA_VERSION="${FEDORA_VERSION}" /tmp/build_files/02-install-surface-kernel.sh \
    && FEDORA_VERSION="${FEDORA_VERSION}" INCLUDE_IPU4P_FIRMWARE="${INCLUDE_IPU4P_FIRMWARE}" /tmp/build_files/03-install-packages-and-camera.sh \
    && FEDORA_VERSION="${FEDORA_VERSION}" /tmp/build_files/04-apply-optimizations.sh \
    && rm -rf /tmp/sp7-artifacts /tmp/build_files /tmp/system_files /var/tmp/* /var/cache/dnf/* \
    && if command -v ostree >/dev/null 2>&1; then ostree container commit; fi
