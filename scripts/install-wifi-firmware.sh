#!/usr/bin/env bash
set -euo pipefail

# Install verified BCM4356A3 Wi-Fi/Bluetooth firmware into a mounted SwitchyOS
# rootfs (SWR-ARCH). No partitioning, no formatting, no device writes.
#
# Usage:
#   scripts/install-wifi-firmware.sh <rootfs-mountpoint>
#
# The mountpoint must be a mounted ext4 filesystem labeled SWR-ARCH.
# Existing files are never overwritten or deleted.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
FW_DIR="${REPO_ROOT}/downloads/wifi"

EXPECTED_LABEL="SWR-ARCH"
EXPECTED_FSTYPE="ext4"
TARGET_DIR_REL="usr/lib/firmware/brcm"

die() {
  echo "Error: $*" >&2
  exit 1
}

usage() {
  echo "Usage: $0 <rootfs-mountpoint>" >&2
  echo "Installs uncompressed BCM4356A3 firmware into a mounted ${EXPECTED_LABEL} ${EXPECTED_FSTYPE} rootfs." >&2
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

need_cmd findmnt
need_cmd install

if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
  die "Run this script with sudo/root (it installs files owned by root into the mounted rootfs)"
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

# Read mount properties (mountpoint itself, not a parent)
MOUNT_SOURCE="$(findmnt -rn -M "$ROOTFS_MOUNT" -o SOURCE)"
MOUNT_FSTYPE="$(findmnt -rn -M "$ROOTFS_MOUNT" -o FSTYPE)"
MOUNT_LABEL="$(findmnt -rn -M "$ROOTFS_MOUNT" -o LABEL)"
MOUNT_TARGET="$(findmnt -rn -M "$ROOTFS_MOUNT" -o TARGET)"

[ -n "$MOUNT_SOURCE" ] || die "Could not determine mount source for $ROOTFS_MOUNT"
[ -n "$MOUNT_TARGET" ] || die "Could not determine mount target for $ROOTFS_MOUNT"

# Do not trust a path that is mounted but resolved unexpectedly
RESOLVED_TARGET="$(resolve_path "$MOUNT_TARGET")"
[ "$ROOTFS_MOUNT" = "$RESOLVED_TARGET" ] || die "Mountpoint resolves to $ROOTFS_MOUNT but findmnt reports $RESOLVED_TARGET"

[ "$MOUNT_FSTYPE" = "$EXPECTED_FSTYPE" ] || die "Refusing: $MOUNT_TARGET is fstype '$MOUNT_FSTYPE', expected '$EXPECTED_FSTYPE'"
[ "$MOUNT_LABEL" = "$EXPECTED_LABEL" ] || die "Refusing: $MOUNT_TARGET has label '${MOUNT_LABEL:-<none>}', expected '$EXPECTED_LABEL'"

TARGET_DIR="$ROOTFS_MOUNT/$TARGET_DIR_REL"
[ -d "$ROOTFS_MOUNT/usr/lib" ] || die "Refusing: $ROOTFS_MOUNT does not look like a root filesystem (missing usr/lib)"

# Source -> destination mapping (Armada set, board-specific names)
# No existing file is overwritten or deleted.
install_one() {
  local src="$1"
  local dest_name="$2"
  local dest="$TARGET_DIR/$dest_name"

  [ -f "$src" ] || die "Missing source file: $src (run scripts/fetch-wifi-firmware.sh first)"
  [ -s "$src" ] || die "Source file is empty: $src"

  if [ -e "$dest" ]; then
    echo "==> Skip (already exists, not overwritten): $dest"
    return 0
  fi

  echo "==> Install: $dest_name"
  install -o root -g root -m 0644 -D "$src" "$dest"
}

echo "==> Target mount: $MOUNT_TARGET"
echo "    Source device: $MOUNT_SOURCE"
echo "    Filesystem:    $MOUNT_FSTYPE"
echo "    Label:         $MOUNT_LABEL"
echo "    Destination:   $TARGET_DIR"
echo

install -d -m 0755 "$TARGET_DIR"

install_one "$FW_DIR/brcmfmac4356-pcie.bin"      "brcmfmac4356-pcie.nintendo,icosa.bin"
install_one "$FW_DIR/brcmfmac4356-pcie.clm_blob" "brcmfmac4356-pcie.nintendo,icosa.clm_blob"
install_one "$FW_DIR/brcmfmac4356A3-pcie.txt"    "brcmfmac4356-pcie.nintendo,icosa.txt"
install_one "$FW_DIR/BCM4356A3.hcd"              "BCM4356A3.nintendo,icosa.hcd"

echo
echo "==> Done. No existing files were overwritten or deleted."
echo "    Verify on the target system after boot (UNVERIFIED):"
echo "      ls -l /usr/lib/firmware/brcm/*nintendo,icosa*"
echo "      dmesg | grep -i brcm"
echo "      ip link"
echo "      nmcli device wifi list"
