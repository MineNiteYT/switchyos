#!/usr/bin/env bash
set -euo pipefail

# Rebuild ONLY the SwitchyOS initramfs (uImage ramdisk) under out/.
# Intended to be run with sudo because it reads the root-owned build/rootfs and
# uses arch-chroot/bind mounts.
#
# What it does:
#   - default: regenerates out/boot/initramfs from build/rootfs + boot/mkinitcpio.conf
#     using the normal kernel release from out/kernel/BUILDINFO
#   - --gpu: regenerates out/boot-gpu/initramfs from boot/mkinitcpio-gpu.conf
#     using the -gpu kernel release and modules from out/kernel-gpu/ (temporary
#     bind mount into the chroot; build/rootfs is not modified persistently)
#     (isolated GPU-test entry; leaves the working out/boot/initramfs untouched)
#   - updates the corresponding out/SHA256SUMS entry (if present)
#
# What it does NOT do:
#   - does NOT rebuild the kernel
#   - does NOT rebuild out/switch-arch-rootfs.ext4
#   - does NOT write to block devices
#   - does NOT write persistent files to build/rootfs (temporary bind mounts only)
#
# Usage:
#   sudo bash scripts/rebuild-initramfs.sh
#   sudo bash scripts/rebuild-initramfs.sh --gpu

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/out"
BUILD="$ROOT/build"
ROOTFS="$BUILD/rootfs"
KDIR="$OUT/kernel"
KINFO="$KDIR/BUILDINFO"
KDIR_GPU="$OUT/kernel-gpu"
KINFO_GPU="$KDIR_GPU/BUILDINFO"
WIFI_FW_DIR="$ROOT/downloads/wifi"
HCD_NAME="BCM4356A3.nintendo,icosa.hcd"
HCD_DOWNLOAD_NAME="BCM4356A3.hcd"
HCD_ROOTFS_REL="usr/lib/firmware/brcm/$HCD_NAME"

die() {
  echo "Error: $*" >&2
  exit 1
}

need() {
  command -v "$1" >/dev/null 2>&1 || die "MISSING: $1"
}

path_has_mounts() {
  local dir
  dir="$(readlink -f "$1")"
  findmnt -rn -o TARGET | awk -v p="$dir" '$0 == p || index($0, p"/") == 1 { found=1 } END { exit !found }'
}

for c in arch-chroot mkimage lsinitcpio file sha256sum findmnt mountpoint awk sed mount umount tar depmod; do need "$c"; done

[[ -d "$ROOTFS" ]] || die "Missing: $ROOTFS (run sudo scripts/build-rootfs.sh)"
BASE_FW=(
  usr/lib/firmware/nvidia/tegra210/xusb.bin
  usr/lib/firmware/brcm/BCM4356A3.nintendo,icosa.hcd
)
GPU_FW=(
  usr/lib/firmware/nvidia/gm20b/acr/bl.bin
  usr/lib/firmware/nvidia/gm20b/acr/ucode_load.bin
  usr/lib/firmware/nvidia/gm20b/gr/fecs_bl.bin
  usr/lib/firmware/nvidia/gm20b/gr/fecs_data.bin
  usr/lib/firmware/nvidia/gm20b/gr/fecs_inst.bin
  usr/lib/firmware/nvidia/gm20b/gr/fecs_sig.bin
  usr/lib/firmware/nvidia/gm20b/gr/gpccs_data.bin
  usr/lib/firmware/nvidia/gm20b/gr/gpccs_inst.bin
  usr/lib/firmware/nvidia/gm20b/gr/sw_bundle_init.bin
  usr/lib/firmware/nvidia/gm20b/gr/sw_ctx.bin
  usr/lib/firmware/nvidia/gm20b/gr/sw_method_init.bin
  usr/lib/firmware/nvidia/gm20b/gr/sw_nonctx.bin
  usr/lib/firmware/nvidia/gm20b/pmu/desc.bin
  usr/lib/firmware/nvidia/gm20b/pmu/image.bin
  usr/lib/firmware/nvidia/gm20b/pmu/sig.bin
)

MODE="${1:-normal}"
case "$MODE" in
  normal)
    MKINITCPIOCONF="$ROOT/boot/mkinitcpio.conf"
    BOOT_OUT="$OUT/boot"
    SUMS_KEY="boot/initramfs"
    EXTRA_FW=()
    KINFO_USE="$KINFO"
    ;;
  --gpu)
    MKINITCPIOCONF="$ROOT/boot/mkinitcpio-gpu.conf"
    BOOT_OUT="$OUT/boot-gpu"
    SUMS_KEY="boot-gpu/initramfs"
    EXTRA_FW=("${GPU_FW[@]}")
    KINFO_USE="$KINFO_GPU"
    ;;
  *)
    die "Usage: $0 [--gpu]"
    ;;
esac
[[ -f "$MKINITCPIOCONF" ]] || die "Missing: $MKINITCPIOCONF"
[[ -f "$KINFO_USE" ]] || die "Missing: $KINFO_USE (kernel must be built first)"
KREL="$(grep '^KERNEL_RELEASE=' "$KINFO_USE" | cut -d= -f2-)"
[[ -n "$KREL" ]] || die "Could not read KERNEL_RELEASE from $KINFO_USE"
if [[ "$MODE" == "--gpu" ]]; then
  [[ "$KREL" == *-gpu* ]] || die "Expected -gpu kernel release in $KINFO_USE, got '$KREL'"
  GPU_MODULES_TAR="$KDIR_GPU/modules-${KREL}.tar"
  [[ -f "$GPU_MODULES_TAR" ]] || die "Missing: $GPU_MODULES_TAR (run scripts/build-kernel-gpu.sh first)"
fi

if path_has_mounts "$ROOTFS"; then
  echo "ABORT: Active mounts under $ROOTFS:" >&2
  findmnt -rn -o TARGET | awk -v p="$(readlink -f "$ROOTFS")" '$0 == p || index($0, p"/") == 1' >&2
  exit 1
fi

mkdir -p "$OUT" "$BOOT_OUT"

if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
  die "Run this script with sudo/root (it uses bind mounts and arch-chroot)"
fi

TMPDIR_BUILD="$(mktemp -d "$OUT/.tmp-rebuild-initramfs.XXXXXX")"

QEMU_BIND_MOUNTED=0
QEMU_PLACEHOLDER=0
HCD_BIND_MOUNTED=0
HCD_PLACEHOLDER=0
ROOTFS_BIND_MOUNTED=0
CHROOT_TMP_MOUNTED=0
ROOTFS_WAS_MOUNTED=0
GPU_MOD_BIND_MOUNTED=0
GPU_MOD_PLACEHOLDER=0
HOST_CHROOT_TMP=""

cleanup() {
  set +e
  # Unmount in reverse order of mounting.
  if [[ "$GPU_MOD_BIND_MOUNTED" == "1" ]]; then
    umount "$ROOTFS/usr/lib/modules/$KREL" 2>/dev/null || umount -l "$ROOTFS/usr/lib/modules/$KREL" 2>/dev/null || true
  fi
  if [[ "$GPU_MOD_PLACEHOLDER" == "1" ]]; then
    rmdir "$ROOTFS/usr/lib/modules/$KREL" 2>/dev/null || true
  fi
  if [[ "$CHROOT_TMP_MOUNTED" == "1" && -n "$HOST_CHROOT_TMP" ]]; then
    umount "$HOST_CHROOT_TMP" 2>/dev/null || umount -l "$HOST_CHROOT_TMP" 2>/dev/null || true
  fi
  if [[ "$HCD_BIND_MOUNTED" == "1" ]]; then
    umount "$ROOTFS/$HCD_ROOTFS_REL" 2>/dev/null || umount -l "$ROOTFS/$HCD_ROOTFS_REL" 2>/dev/null || true
  fi
  if [[ "$QEMU_BIND_MOUNTED" == "1" ]]; then
    umount "$ROOTFS/usr/bin/qemu-aarch64-static" 2>/dev/null || umount -l "$ROOTFS/usr/bin/qemu-aarch64-static" 2>/dev/null || true
  fi
  if [[ "$ROOTFS_BIND_MOUNTED" == "1" ]] && [[ "$ROOTFS_WAS_MOUNTED" == "0" ]]; then
    umount "$ROOTFS" 2>/dev/null || umount -l "$ROOTFS" 2>/dev/null || true
  fi
  # Remove placeholder files created only for bind-mount targets.
  if [[ "$HCD_PLACEHOLDER" == "1" ]]; then
    rm -f "$ROOTFS/$HCD_ROOTFS_REL" 2>/dev/null || true
    rmdir "$(dirname "$ROOTFS/$HCD_ROOTFS_REL")" 2>/dev/null || true
  fi
  if [[ "$QEMU_PLACEHOLDER" == "1" ]]; then
    rm -f "$ROOTFS/usr/bin/qemu-aarch64-static" 2>/dev/null || true
  fi
  rm -rf "$TMPDIR_BUILD"
}
trap cleanup EXIT

# Bind-mount rootfs onto itself first if not already active (mkinitcpio/pacman checks).
# This must happen BEFORE any bind mounts inside $ROOTFS, otherwise a non-recursive
# self-bind would hide those inner mounts.
if mountpoint -q "$ROOTFS"; then
  ROOTFS_WAS_MOUNTED=1
else
  mount --bind "$ROOTFS" "$ROOTFS"
  ROOTFS_BIND_MOUNTED=1
fi

# For --gpu: mkinitcpio -k <KREL>-gpu must find modules for that exact release.
# Stage them from out/kernel-gpu/modules-<KREL>.tar and bind-mount into the
# chroot temporarily, so build/rootfs and all existing module versions stay untouched.
if [[ "$MODE" == "--gpu" ]]; then
  GPU_MOD_STAGE="$TMPDIR_BUILD/gpu-modules"
  mkdir -p "$GPU_MOD_STAGE"
  tar --numeric-owner -xpf "$GPU_MODULES_TAR" -C "$GPU_MOD_STAGE"
  STAGED_MOD_DIR="$GPU_MOD_STAGE/lib/modules/$KREL"
  [[ -d "$STAGED_MOD_DIR" ]] || die "Could not find lib/modules/$KREL in $GPU_MODULES_TAR"
  rm -f "$STAGED_MOD_DIR/build" "$STAGED_MOD_DIR/source"
  depmod -b "$GPU_MOD_STAGE" "$KREL"
  [[ -f "$STAGED_MOD_DIR/modules.dep" ]] || die "depmod failed for staged $KREL modules"
  CHROOT_MOD_DIR="$ROOTFS/usr/lib/modules/$KREL"
  if [[ -e "$CHROOT_MOD_DIR" ]]; then
    die "Refusing to overwrite existing $CHROOT_MOD_DIR in build/rootfs"
  fi
  mkdir -p "$CHROOT_MOD_DIR"
  GPU_MOD_PLACEHOLDER=1
  mount --bind "$STAGED_MOD_DIR" "$CHROOT_MOD_DIR"
  GPU_MOD_BIND_MOUNTED=1
  echo "==> Temporarily bind-mounted $KREL modules from $GPU_MODULES_TAR"
fi

# qemu-aarch64-static must be available inside chroot for mkinitcpio hooks.
# Bind-mount it temporarily (no persistent copy to rootfs).
if [[ ! -x "$ROOTFS/usr/bin/qemu-aarch64-static" ]]; then
  QEMU_HOST="$(command -v qemu-aarch64-static || true)"
  [[ -n "$QEMU_HOST" ]] || die "qemu-aarch64-static not found on host and not present in rootfs"
  touch "$ROOTFS/usr/bin/qemu-aarch64-static"
  QEMU_PLACEHOLDER=1
  mount --bind "$QEMU_HOST" "$ROOTFS/usr/bin/qemu-aarch64-static"
  QEMU_BIND_MOUNTED=1
  echo "==> Temporarily bind-mounted qemu-aarch64-static into chroot"
fi

# If the BCM4356A3 HCD is missing from the build rootfs, use the verified copy
# from downloads/wifi/ via a temporary bind mount (no persistent write to rootfs).
HCD_ROOTFS_PATH="$ROOTFS/$HCD_ROOTFS_REL"
HCD_FALLBACK="$WIFI_FW_DIR/$HCD_DOWNLOAD_NAME"
HCD_EXPECTED_SHA256="761a2c26f2bce5b0c4ed6efa8a3dc07e0ccea1dcd284e82cbfdb421907d27cab"
if [[ ! -f "$HCD_ROOTFS_PATH" ]]; then
  [[ -f "$HCD_FALLBACK" ]] || die "Missing HCD in rootfs ($HCD_ROOTFS_PATH) and no fallback at $HCD_FALLBACK. Run scripts/fetch-wifi-firmware.sh first."
  mkdir -p "$(dirname "$HCD_ROOTFS_PATH")"
  touch "$HCD_ROOTFS_PATH"
  HCD_PLACEHOLDER=1
  mount --bind "$HCD_FALLBACK" "$HCD_ROOTFS_PATH"
  HCD_BIND_MOUNTED=1
  echo "==> BCM4356A3 HCD missing from rootfs; temporarily bind-mounted fallback from downloads/wifi/"
fi

# Use a work dir under out/ and bind-mount it into the chroot temp location.
# Do NOT use $ROOTFS/tmp (arch-chroot mounts a tmpfs there).
CHROOT_TMP="/var/tmp/switch-build"
HOST_CHROOT_TMP="$ROOTFS$CHROOT_TMP"
mkdir -p "$HOST_CHROOT_TMP"
mkdir -p "$TMPDIR_BUILD/chroot-work"
mount --bind "$TMPDIR_BUILD/chroot-work" "$HOST_CHROOT_TMP"
CHROOT_TMP_MOUNTED=1

install -Dm644 "$MKINITCPIOCONF" "$HOST_CHROOT_TMP/mkinitcpio.conf"

echo "==> Building initramfs in aarch64 chroot with mkinitcpio (kernel $KREL)"
arch-chroot "$ROOTFS" /usr/bin/bash -lc "
  set -euo pipefail
  mkinitcpio -c '$CHROOT_TMP/mkinitcpio.conf' -k '$KREL' -g '$CHROOT_TMP/switch-initramfs.raw' -z zstd
"

cp -f "$HOST_CHROOT_TMP/switch-initramfs.raw" "$TMPDIR_BUILD/initramfs.raw"

# Unmount chroot workdir early so cleanup is simple.
umount "$HOST_CHROOT_TMP"
CHROOT_TMP_MOUNTED=0
rmdir "$HOST_CHROOT_TMP" 2>/dev/null || true

echo "==> Checking initramfs contents (aarch64 binaries)"
lsinitcpio "$TMPDIR_BUILD/initramfs.raw" > "$TMPDIR_BUILD/initramfs.list"
sed -n '1,20p' "$TMPDIR_BUILD/initramfs.list"

# bsdtar only sees the early CPIO; lsinitcpio -x extracts all CPIO archives.
mkdir -p "$TMPDIR_BUILD/initrd"
( cd "$TMPDIR_BUILD/initrd" && lsinitcpio -x "$TMPDIR_BUILD/initramfs.raw" )

BUSYBOX_IN_INITRAMFS="$TMPDIR_BUILD/initrd/usr/bin/busybox"
[[ -f "$BUSYBOX_IN_INITRAMFS" ]] || die "Missing usr/bin/busybox in initramfs"
BUSYBOX_FILE_INFO="$(file "$BUSYBOX_IN_INITRAMFS")"
echo "==> $BUSYBOX_FILE_INFO"
[[ "$BUSYBOX_FILE_INFO" == *aarch64* || "$BUSYBOX_FILE_INFO" == *"ARM aarch64"* ]] || die "initramfs usr/bin/busybox is not aarch64!"

# Verify requested early-boot firmware is present in the initramfs.
echo "==> Verifying early-boot firmware inside initramfs ($MODE)"
for f in "${BASE_FW[@]}" "${EXTRA_FW[@]}"; do
  if ! grep -Fxq "$f" "$TMPDIR_BUILD/initramfs.list"; then
    die "Missing in initramfs: $f"
  fi
  echo "  OK: $f"
done

# Verify the HCD payload by extracting it and comparing SHA256 (not just the name).
HCD_IN_INITRAMFS="$TMPDIR_BUILD/initrd/usr/lib/firmware/brcm/BCM4356A3.nintendo,icosa.hcd"
[[ -f "$HCD_IN_INITRAMFS" ]] || die "HCD file missing after extraction: $HCD_IN_INITRAMFS"
HCD_ACTUAL_SHA256="$(sha256sum "$HCD_IN_INITRAMFS" | awk '{print $1}')"
[[ "$HCD_ACTUAL_SHA256" == "$HCD_EXPECTED_SHA256" ]] || die "HCD SHA256 mismatch in initramfs: $HCD_ACTUAL_SHA256 != $HCD_EXPECTED_SHA256"
echo "  OK: BCM4356A3 HCD SHA256 verified ($HCD_ACTUAL_SHA256)"

echo "==> Packaging initramfs as U-Boot ramdisk (AArch64, uncompressed header like Armada)"
mkimage -A arm64 -T ramdisk -C none -n "switch-arch-initramfs" \
  -d "$TMPDIR_BUILD/initramfs.raw" "$BOOT_OUT/initramfs"

# Update only the initramfs checksum line in out/SHA256SUMS when present.
if [[ -f "$OUT/SHA256SUMS" ]]; then
  echo "==> Updating $SUMS_KEY checksum in $OUT/SHA256SUMS"
  tmp_sums="$(mktemp "$OUT/.SHA256SUMS.XXXXXX")"
  grep -v "  $SUMS_KEY\$" "$OUT/SHA256SUMS" > "$tmp_sums" || true
  (cd "$OUT" && sha256sum "$SUMS_KEY") >> "$tmp_sums"
  mv -f "$tmp_sums" "$OUT/SHA256SUMS"
fi

echo "==> Done. Rebuilt only: $BOOT_OUT/initramfs"
ls -lh "$BOOT_OUT/initramfs"
