#!/usr/bin/env bash
set -euo pipefail

# Install the -gpu kernel modules from out/kernel-gpu/ into a mounted
# SwitchyOS ext4 rootfs (LABEL=SWR-ARCH), under their own version directory
# /usr/lib/modules/<KREL>-gpu. Existing module versions are never modified.
# No partitioning, no formatting, no block-device writes.
#
# Usage:
#   sudo bash scripts/install-gpu-modules.sh <rootfs-mountpoint>
#
# Needed for the isolated [SwitchyOS GPU test] entry: brcmfmac is a module,
# so without /usr/lib/modules/<KREL>-gpu there is no Wi-Fi and no SSH.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
KDIR="${REPO_ROOT}/out/kernel-gpu"
KINFO="${KDIR}/BUILDINFO"

EXPECTED_LABEL="SWR-ARCH"
EXPECTED_FSTYPE="ext4"

die() {
  echo "Error: $*" >&2
  exit 1
}

usage() {
  echo "Usage: $0 <rootfs-mountpoint>" >&2
  echo "Installs -gpu kernel modules into a mounted ${EXPECTED_LABEL} ${EXPECTED_FSTYPE} rootfs." >&2
  exit 2
}

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "Missing command: $1"
}

resolve_path() {
  local path="$1"
  if command -v realpath >/dev/null 2>&1; then
    realpath -e -- "$path"
  else
    (cd -- "$path" && pwd -P)
  fi
}

[ "${1:-}" = "" ] && usage
[ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ] && usage
[ "$#" -eq 1 ] || usage

need_cmd findmnt tar cp rm install depmod sha256sum awk

if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
  die "Run this script with sudo/root (it installs root-owned files into the mounted rootfs)"
fi

ROOTFS_MOUNT="$(resolve_path "$1")" || die "Mountpoint does not exist or is not accessible: $1"

# Refuse obvious unsafe targets
case "$ROOTFS_MOUNT" in
  /|/boot|/efi|/usr|/var|/etc|/home|/opt|/srv)
    die "Refusing unsafe mountpoint: $ROOTFS_MOUNT"
    ;;
esac

[ -d "$ROOTFS_MOUNT" ] || die "Mountpoint is not a directory: $ROOTFS_MOUNT"
findmnt -rn -M "$ROOTFS_MOUNT" >/dev/null 2>&1 || die "Path is not a mountpoint: $ROOTFS_MOUNT"

MOUNT_SOURCE="$(findmnt -rn -M "$ROOTFS_MOUNT" -o SOURCE)"
MOUNT_FSTYPE="$(findmnt -rn -M "$ROOTFS_MOUNT" -o FSTYPE)"
MOUNT_LABEL="$(findmnt -rn -M "$ROOTFS_MOUNT" -o LABEL)"
MOUNT_TARGET="$(findmnt -rn -M "$ROOTFS_MOUNT" -o TARGET)"

[ -n "$MOUNT_SOURCE" ] || die "Could not determine mount source for $ROOTFS_MOUNT"
[ -n "$MOUNT_TARGET" ] || die "Could not determine mount target for $ROOTFS_MOUNT"

RESOLVED_TARGET="$(resolve_path "$MOUNT_TARGET")"
[ "$ROOTFS_MOUNT" = "$RESOLVED_TARGET" ] || die "Mountpoint resolves to $ROOTFS_MOUNT but findmnt reports $RESOLVED_TARGET"

[ "$MOUNT_FSTYPE" = "$EXPECTED_FSTYPE" ] || die "Refusing: $MOUNT_TARGET is fstype '$MOUNT_FSTYPE', expected '$EXPECTED_FSTYPE'"
[ "$MOUNT_LABEL" = "$EXPECTED_LABEL" ] || die "Refusing: $MOUNT_TARGET has label '${MOUNT_LABEL:-<none>}', expected '$EXPECTED_LABEL'"
[ -d "$ROOTFS_MOUNT/usr/lib/modules" ] || die "Refusing: $ROOTFS_MOUNT does not look like a root filesystem (missing usr/lib/modules)"
[ -L "$ROOTFS_MOUNT/lib" ] || die "Refusing: $ROOTFS_MOUNT/lib is not the expected usr/lib symlink"

[[ -f "$KINFO" ]] || die "Missing: $KINFO (run scripts/build-kernel-gpu.sh first)"
KREL="$(grep '^KERNEL_RELEASE=' "$KINFO" | cut -d= -f2-)"
[[ "$KREL" == *-gpu* ]] || die "Expected a -gpu kernel release in $KINFO, got '$KREL'"
MODULES_TAR="${KDIR}/modules-${KREL}.tar"
[[ -f "$MODULES_TAR" ]] || die "Missing: $MODULES_TAR"

# Check tar integrity against out/kernel-gpu/SHA256SUMS when available.
if [[ -f "${KDIR}/SHA256SUMS" ]]; then
  EXPECTED_SHA="$(awk -v f="modules-${KREL}.tar" '$2 == f { print $1 }' "${KDIR}/SHA256SUMS")"
  [[ -n "$EXPECTED_SHA" ]] || die "Missing SHA256SUMS entry for modules-${KREL}.tar"
  ACTUAL_SHA="$(sha256sum "$MODULES_TAR" | awk '{print $1}')"
  [[ "$ACTUAL_SHA" == "$EXPECTED_SHA" ]] || die "SHA256 mismatch for $MODULES_TAR: $ACTUAL_SHA != $EXPECTED_SHA"
fi

TARGET_MOD_DIR="$ROOTFS_MOUNT/usr/lib/modules/$KREL"

echo "==> Target mount:  $MOUNT_TARGET"
echo "    Source device: $MOUNT_SOURCE"
echo "    Filesystem:    $MOUNT_FSTYPE (label $MOUNT_LABEL)"
echo "    Kernel release: $KREL"
echo "    Destination:   $TARGET_MOD_DIR"

if [[ -e "$TARGET_MOD_DIR" ]]; then
  # Idempotent and non-destructive: never overwrite an existing version directory.
  if [[ -f "$TARGET_MOD_DIR/kernel/drivers/net/wireless/broadcom/brcm80211/brcmfmac/brcmfmac.ko" ]]; then
    echo "==> Already installed (brcmfmac.ko present): $TARGET_MOD_DIR"
    echo "    Nothing changed."
    exit 0
  fi
  die "Version directory already exists but looks incomplete: $TARGET_MOD_DIR (not overwriting)"
fi

TMPMOD="$(mktemp -d)"
INSTALL_STARTED=0
cleanup() {
  set +e
  rm -rf "$TMPMOD"
  # Roll back a partial install; never touch any other version directory.
  if [[ "$INSTALL_STARTED" == "1" ]]; then
    rm -rf "$TARGET_MOD_DIR"
  fi
}
trap cleanup EXIT

tar --numeric-owner -xpf "$MODULES_TAR" -C "$TMPMOD"
STAGED_MOD_DIR="$TMPMOD/lib/modules/$KREL"
[[ -d "$STAGED_MOD_DIR" ]] || die "Could not find lib/modules/$KREL in $MODULES_TAR"

# Drop host-specific build/source symlinks (they point into the build host).
rm -f "$STAGED_MOD_DIR/build" "$STAGED_MOD_DIR/source"

# Copy only the new version directory; /lib stays a symlink to usr/lib.
INSTALL_STARTED=1
cp -a "$STAGED_MOD_DIR" "$ROOTFS_MOUNT/usr/lib/modules/"
chown -R root:root "$TARGET_MOD_DIR"

# Generate depmod indexes inside the new version directory only.
depmod -b "$ROOTFS_MOUNT" "$KREL"

[[ -L "$ROOTFS_MOUNT/lib" ]] || die "$ROOTFS_MOUNT/lib is no longer a symlink!"

BRCMFMAC_KO="$TARGET_MOD_DIR/kernel/drivers/net/wireless/broadcom/brcm80211/brcmfmac/brcmfmac.ko"
[[ -f "$BRCMFMAC_KO" ]] || die "brcmfmac.ko missing after install: $BRCMFMAC_KO"
grep -q 'brcmfmac.ko' "$TARGET_MOD_DIR/modules.dep" || die "brcmfmac.ko missing from modules.dep"
INSTALL_STARTED=0

echo
echo "==> Done. Installed only $TARGET_MOD_DIR; existing module versions untouched."
echo "    Verify on the target system after boot (UNVERIFIED):"
echo "      uname -r"
echo "      ls -l /usr/lib/modules/\$(uname -r)/kernel/drivers/net/wireless/broadcom/brcm80211/brcmfmac/brcmfmac.ko"
echo "      dmesg | grep -i brcm"
echo "      ip link"
