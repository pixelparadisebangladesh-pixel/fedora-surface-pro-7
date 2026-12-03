#!/usr/bin/env bash
set -euo pipefail

FEDORA_VERSION="${FEDORA_VERSION:-45}"
INCLUDE_IPU4P_FIRMWARE="${INCLUDE_IPU4P_FIRMWARE:-true}"
SP7_CAMERA_REF="${SP7_CAMERA_REF:-main}"
FW_SHA256="ff2c36cc81a5c726508b22970c2e2538ff06107dc5a72c93401403c227e5157f"

echo "=== [Stage 1] Setting up linux-surface repo for Fedora ${FEDORA_VERSION} ==="
curl -fsSL "https://pkg.surfacelinux.com/fedora/linux-surface.repo" -o /etc/yum.repos.d/linux-surface.repo

echo "=== [Stage 1] Installing kernel-surface-devel (latest 7.3.x) and build tools ==="
dnf -y install --setopt=install_weak_deps=False \
    "kernel-surface-devel-7.3.*" \
    gcc \
    make \
    elfutils-libelf-devel \
    openssl \
    cabextract \
    git \
    curl \
    python3 \
    patch \
    kmod \
    rpm-build \
    dnf5-plugins

KVER="$(basename "$(ls -d /usr/src/kernels/7.3.*.surface.fc${FEDORA_VERSION}.x86_64 | sort -V | tail -n 1)")"
KDIR="/usr/src/kernels/${KVER}"
echo "=== [Stage 1] Target kernel-surface version: ${KVER} ==="

mkdir -p /build /out/modules /out/etc/sp7-mok /out/etc/modprobe.d /out/etc/libcamera/ipa/simple \
         /out/usr/libexec/sp7-camera /out/usr/share/sp7-libcamera /out/rpms
echo "${KVER}" > /out/kver.txt

echo "=== [Stage 1] Cloning RWS-HeNa93/sp7-camera-dkms (${SP7_CAMERA_REF}) ==="
git clone --depth 1 --branch "${SP7_CAMERA_REF}" \
    https://github.com/RWS-HeNa93/sp7-camera-dkms.git /build/sp7-camera-dkms

echo "=== [Stage 1] Compiling Intel IPU4P + sensor kernel modules for ${KVER} ==="
make -C "${KDIR}" M=/build/sp7-camera-dkms/dkms -j"$(nproc)" modules

MODULES=(intel-ipu6 intel-ipu6-isys ov5693 ov8865 dw9719)
for mod in "${MODULES[@]}"; do
    ko="/build/sp7-camera-dkms/dkms/${mod}.ko"
    if [[ ! -f "${ko}" ]]; then
        echo "ERROR: Expected built module missing: ${ko}" >&2
        exit 1
    fi
done

echo "=== [Stage 1] Generating MOK keypair & signing all 5 camera kernel modules ==="
mkdir -p /tmp/mok
openssl req -new -x509 -newkey rsa:4096 -nodes -days 36500 \
    -subj "/CN=Fedora Surface Pro 7 IPU4P Camera MOK/" \
    -keyout /tmp/mok/sp7-camera-mok.key \
    -out /tmp/mok/sp7-camera-mok.der \
    -outform DER

SIGN_FILE="${KDIR}/scripts/sign-file"
if [[ ! -x "${SIGN_FILE}" ]]; then
    echo "ERROR: Kernel sign-file script not found at ${SIGN_FILE}" >&2
    exit 1
fi

for mod in "${MODULES[@]}"; do
    ko="/build/sp7-camera-dkms/dkms/${mod}.ko"
    "${SIGN_FILE}" sha256 /tmp/mok/sp7-camera-mok.key /tmp/mok/sp7-camera-mok.der "${ko}"
    signer="$(modinfo -F signer "${ko}" || true)"
    echo "  Signed ${mod}.ko -> signer: ${signer:-NONE}"
    if [[ -z "${signer}" ]]; then
        echo "ERROR: Failed to verify signature on ${ko}" >&2
        exit 1
    fi
    install -Dm644 "${ko}" "/out/modules/${mod}.ko"
done

install -Dm644 /tmp/mok/sp7-camera-mok.der /out/etc/sp7-mok/sp7-camera-mok.der
rm -rf /tmp/mok

echo "=== [Stage 1] Copying SP7 camera configs, color tuning files & calibration helpers ==="
install -Dm644 /build/sp7-camera-dkms/etc/modprobe.d/sp7-camera.conf /out/etc/modprobe.d/sp7-camera.conf
install -Dm644 /build/sp7-camera-dkms/etc/libcamera/ipa/simple/ov5693.yaml /out/etc/libcamera/ipa/simple/ov5693.yaml
install -Dm644 /build/sp7-camera-dkms/etc/libcamera/ipa/simple/ov8865.yaml /out/etc/libcamera/ipa/simple/ov8865.yaml

for helper in fetch-firmware.sh set-focus.sh focus-calibrate.sh focus-sweep.sh focus-metric.py; do
    if [[ -f "/build/sp7-camera-dkms/scripts/${helper}" ]]; then
        install -Dm755 "/build/sp7-camera-dkms/scripts/${helper}" "/out/usr/libexec/sp7-camera/${helper}"
    fi
done

for asset in bayer_unpacked.frag.stock bayer_unpacked.frag.fixed sp7-libcamera-fix; do
    if [[ -f "/build/sp7-camera-dkms/libcamera-fix/${asset}" ]]; then
        install -Dm644 "/build/sp7-camera-dkms/libcamera-fix/${asset}" "/out/usr/share/sp7-libcamera/${asset}"
    fi
done

if [[ "${INCLUDE_IPU4P_FIRMWARE}" == "true" ]]; then
    echo "=== [Stage 1] Fetching & SHA-256 verifying Intel IPU4P firmware (ipu4p_fw.bin) ==="
    mkdir -p /out/usr/lib/firmware/intel/ipu
    bash /build/sp7-camera-dkms/scripts/fetch-firmware.sh /out/usr/lib/firmware/intel/ipu/ipu4p_fw.bin
    echo "${FW_SHA256}  /out/usr/lib/firmware/intel/ipu/ipu4p_fw.bin" | sha256sum -c -
else
    echo "=== [Stage 1] Skipping embedded ipu4p_fw.bin (INCLUDE_IPU4P_FIRMWARE=${INCLUDE_IPU4P_FIRMWARE}) ==="
fi

echo "=== [Stage 1] Building patched Fedora ${FEDORA_VERSION} libcamera RPMs (shader + stats window fixes) ==="
build_patched_libcamera() {
    local workdir="/build/libcamera-srpm"
    mkdir -p "${workdir}"
    cd "${workdir}"

    if ! dnf -y download --source --enablerepo=fedora-source,updates-source libcamera; then
        echo "WARN: Could not download libcamera SRPM; will use WirePlumber wrapper fallback."
        return 1
    fi

    local srpm
    srpm="$(ls -1 libcamera-*.src.rpm | head -n 1)"
    echo "  Downloaded SRPM: ${srpm}"
    if [[ "${srpm}" != libcamera-0.7.2-* ]]; then
        echo "WARN: SRPM ${srpm} is not 0.7.2; skipping source patches and using fallback."
        return 1
    fi

    rpm -ivh --define "_topdir ${workdir}/rpmbuild" "${srpm}"
    cp /build/sp7-camera-dkms/libcamera-fix/patches/libcamera-0.7.2-shader.patch "${workdir}/rpmbuild/SOURCES/"
    cp /build/sp7-camera-dkms/libcamera-fix/patches/libcamera-0.7.2-stats-window.patch "${workdir}/rpmbuild/SOURCES/"

    local spec="${workdir}/rpmbuild/SPECS/libcamera.spec"
    python3 - "${spec}" <<'PYEOF'
import re, sys
path = sys.argv[1]
with open(path, 'r', encoding='utf-8') as f:
    text = f.read()

# Inject Patch9901 & Patch9902 right after Source0 (or first Source line)
patch_decl = (
    "\nPatch9901: libcamera-0.7.2-shader.patch\n"
    "Patch9902: libcamera-0.7.2-stats-window.patch\n"
)
m = re.search(r'^(Source0?:[^\n]*)$', text, flags=re.M)
if not m:
    raise SystemExit("Could not locate Source line in libcamera.spec")
text = text[:m.end()] + patch_decl + text[m.end():]

# Note: Fedora uses %autosetup -p1 which automatically applies all Patch* tags.
# Verify %autosetup is present; if plain %setup is used instead, append explicit %patch lines.
if '%autosetup' not in text:
    sm = re.search(r'^(%setup[^\n]*)$', text, flags=re.M)
    if not sm:
        raise SystemExit("Could not locate %autosetup or %setup in libcamera.spec")
    text = text[:sm.end()] + "\n%patch -P 9901 -p1\n%patch -P 9902 -p1\n" + text[sm.end():]

with open(path, 'w', encoding='utf-8') as f:
    f.write(text)
print("Successfully injected SP7 patches into", path)
PYEOF

    dnf -y builddep "${spec}"
    rpmbuild -bb --nocheck --define "_topdir ${workdir}/rpmbuild" "${spec}"

    find "${workdir}/rpmbuild/RPMS" -name "*.rpm" \
        ! -name "*-debuginfo-*" \
        ! -name "*-debugsource-*" \
        ! -name "*-doc-*" \
        -exec cp -v {} /out/rpms/ \;

    ls -la /out/rpms/
    return 0
}

if build_patched_libcamera; then
    echo "rpm" > /out/libcamera-mode.txt
    echo "=== [Stage 1] Native patched libcamera RPMs built successfully! ==="
else
    echo "wrapper" > /out/libcamera-mode.txt
    echo "=== [Stage 1] Using system-wide sp7-libcamera-fix WirePlumber wrapper mode ==="
fi

echo "=== [Stage 1] Complete ==="
