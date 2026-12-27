#!/usr/bin/env bash
set -euo pipefail

# Phase 2: creates boot artifacts + rootfs image ONLY as files under out/.
# No block devices, no dd on devices.
#
# Expects: kernel built (out/kernel/*) and rootfs prepared
#          (build/rootfs via sudo scripts/build-rootfs.sh).
#
# Creates under out/:
#   boot/{uImage,initramfs,nx-plat.dtimg,boot.scr,hekate-ipl-arch.ini,bl31.bin,bl33.bin}
#   rootfs.ext4 (image file)
#   SHA256SUMS, MANIFEST.txt

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/out"
BOOT_OUT="$OUT/boot"
BUILD="$ROOT/build"
ROOTFS="$BUILD/rootfs"
KDIR="$OUT/kernel"
KINFO="$KDIR/BUILDINFO"
ARMADA="$ROOT/downloads/armada/extracted/switchroot/armada"

need() { command -v "$1" >/dev/null 2>&1 || { echo "MISSING: $1" >&2; exit 1; }; }
for c in arch-chroot mkimage mkfs.ext4 debugfs sha256sum python3 findmnt lsinitcpio file bsdtar sed awk; do need "$c"; done

[[ -f "$KINFO" ]] || { echo "Missing: $KINFO (build kernel)"; exit 1; }
KREL="$(grep '^KERNEL_RELEASE=' "$KINFO" | cut -d= -f2-)"
[[ -f "$KDIR/Image" ]] || { echo "Missing: $KDIR/Image"; exit 1; }
[[ -f "$KDIR/tegra210-odin.dtb" ]] || { echo "Missing: $KDIR/tegra210-odin.dtb"; exit 1; }
[[ -d "$ROOTFS" ]] || { echo "Missing: $ROOTFS (run sudo scripts/build-rootfs.sh)"; exit 1; }

# Safety: rootfs must not have active mounts (check targets under dir, not dir as mountpoint only)
path_has_mounts() {
  local dir
  dir="$(readlink -f "$1")"
  findmnt -rn -o TARGET | awk -v p="$dir" '$0 == p || index($0, p"/") == 1 { found=1 } END { exit !found }'
}
if path_has_mounts "$ROOTFS"; then
  echo "ABORT: Active mounts under $ROOTFS:" >&2
  findmnt -rn -o TARGET | awk -v p="$(readlink -f "$ROOTFS")" '$0 == p || index($0, p"/") == 1' >&2
  exit 1
fi

mkdir -p "$OUT" "$BOOT_OUT"
TMPDIR_BUILD="$(mktemp -d)"

QEMU_BIND_MOUNTED=0
QEMU_PLACEHOLDER=0
HCD_BIND_MOUNTED=0
HCD_PLACEHOLDER=0
ROOTFS_BIND_MOUNTED=0
ROOTFS_WAS_MOUNTED=0
HCD_NAME="BCM4356A3.nintendo,icosa.hcd"
HCD_ROOTFS_REL="usr/lib/firmware/brcm/$HCD_NAME"

cleanup() {
  set +e
  # Unmount in reverse order of mounting (only if mounts were created).
  if [[ "$HCD_BIND_MOUNTED" == "1" ]]; then
    umount "$ROOTFS/$HCD_ROOTFS_REL" 2>/dev/null || umount -l "$ROOTFS/$HCD_ROOTFS_REL" 2>/dev/null || true
  fi
  if [[ "$QEMU_BIND_MOUNTED" == "1" ]]; then
    umount "$ROOTFS/usr/bin/qemu-aarch64-static" 2>/dev/null || umount -l "$ROOTFS/usr/bin/qemu-aarch64-static" 2>/dev/null || true
  fi
  if [[ "$ROOTFS_BIND_MOUNTED" == "1" ]] && [[ "$ROOTFS_WAS_MOUNTED" == "0" ]]; then
    umount "$ROOTFS" 2>/dev/null || umount -l "$ROOTFS" 2>/dev/null || true
  fi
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

# --- Copy Armada bootchain binaries to out/boot + verify SHA256 against docs/boot.md ---
echo "==> Copying Armada bootchain binaries to out/boot and verifying SHA256"
for f in bl31.bin bl33.bin; do
  src="$ARMADA/$f"
  [[ -f "$src" ]] || { echo "Missing: $src"; exit 1; }
  cp -f "$src" "$BOOT_OUT/$f"
done
# Expected hashes from docs/boot.md (on mismatch: STOP)
EXPECTED_BL31="27685b5bfc5f465b561c3bef63a919eb3168823ea417f9ecdabe46174fc8e797"
EXPECTED_BL33="8873ba3b3c0a4bde2a3e9bb2c3fe6fa31dff99f14d52458587734d392b2b7a0c"
ACTUAL_BL31="$(sha256sum "$BOOT_OUT/bl31.bin" | awk '{print $1}')"
ACTUAL_BL33="$(sha256sum "$BOOT_OUT/bl33.bin" | awk '{print $1}')"
[[ "$ACTUAL_BL31" == "$EXPECTED_BL31" ]] || { echo "SHA256-MISMATCH bl31.bin: $ACTUAL_BL31 != $EXPECTED_BL31"; exit 1; }
[[ "$ACTUAL_BL33" == "$EXPECTED_BL33" ]] || { echo "SHA256-MISMATCH bl33.bin: $ACTUAL_BL33 != $EXPECTED_BL33"; exit 1; }
echo "  bl31.bin OK ($ACTUAL_BL31)"
echo "  bl33.bin OK ($ACTUAL_BL33)"

# --- Read mkimage header/parameters from Armada reference (rationale) ---
echo "==> Armada mkimage headers (reference)"
echo "--- uImage (ref) ---"; mkimage -l "$ARMADA/uImage" | sed -n '1,20p'
echo "--- initramfs (ref) ---"; mkimage -l "$ARMADA/initramfs" | sed -n '1,20p'
echo "--- boot.scr (ref) ---"; mkimage -l "$ARMADA/boot.scr" | sed -n '1,20p'
# We adopt from the reference:
#  - uImage: AArch64 Linux Kernel Image (uncompressed), Load=0x80200000 Entry=0x80200000
#  - initramfs: AArch64 Linux RAMDisk Image, compression "uncompressed" in header although payload is zstd
#    (Armada does the same; U-Boot reads/decompresses accordingly). We keep -C none for compatibility
#    with the observed Armada header and document this.
#  - boot.scr: AArch64 Linux Script (gzip compressed) / mkimage -T script -C gzip

echo "==> Generating nx-plat.dtimg (ODIN)"
python3 "$ROOT/scripts/mk_nx_dtimg.py" "$KDIR/tegra210-odin.dtb" - "$BOOT_OUT/nx-plat.dtimg"

echo "==> Packaging kernel as U-Boot uImage (load/entry as in Armada: 0x80200000)"
mkimage -A arm64 -T kernel -C none -n "switch-arch-${KREL}" \
  -a 0x80200000 -e 0x80200000 -d "$KDIR/Image" "$BOOT_OUT/uImage"

echo "==> Building initramfs in aarch64 chroot with mkinitcpio"
# Run mkinitcpio in target rootfs so binaries come from the aarch64 rootfs.
# No autodetect (host hardware != Switch).
# Do NOT use $ROOTFS/tmp: arch-chroot mounts a tmpfs there.
CHROOT_TMP="/var/tmp/switch-build"
HOST_CHROOT_TMP="$ROOTFS$CHROOT_TMP"
mkdir -p "$HOST_CHROOT_TMP"
install -Dm644 "$ROOT/boot/mkinitcpio.conf" "$HOST_CHROOT_TMP/mkinitcpio.conf"

QEMU_BIND_MOUNTED=0
QEMU_PLACEHOLDER=0
HCD_BIND_MOUNTED=0
HCD_PLACEHOLDER=0
ROOTFS_WAS_MOUNTED=0
ROOTFS_BIND_MOUNTED=0
HCD_DOWNLOAD_NAME="BCM4356A3.hcd"
HCD_ROOTFS_PATH="$ROOTFS/$HCD_ROOTFS_REL"
HCD_FALLBACK="$ROOT/downloads/wifi/$HCD_DOWNLOAD_NAME"
HCD_EXPECTED_SHA256="761a2c26f2bce5b0c4ed6efa8a3dc07e0ccea1dcd284e82cbfdb421907d27cab"

# Bind-mount rootfs onto itself first if not already active (pacman/mkinitcpio space-check).
# This must happen BEFORE any bind mounts inside $ROOTFS, otherwise a non-recursive
# self-bind would hide those inner mounts.
if mountpoint -q "$ROOTFS"; then
  ROOTFS_WAS_MOUNTED=1
else
  mount --bind "$ROOTFS" "$ROOTFS"
  ROOTFS_BIND_MOUNTED=1
fi

# ensure qemu is present in chroot (build-rootfs.sh removes it)
# Bind-mount it temporarily so build/rootfs is not modified permanently.
if [[ ! -x "$ROOTFS/usr/bin/qemu-aarch64-static" ]]; then
  QEMU_HOST="$(command -v qemu-aarch64-static || true)"
  [[ -n "$QEMU_HOST" ]] || { echo "Missing: qemu-aarch64-static (host)"; exit 1; }
  touch "$ROOTFS/usr/bin/qemu-aarch64-static"
  QEMU_PLACEHOLDER=1
  mount --bind "$QEMU_HOST" "$ROOTFS/usr/bin/qemu-aarch64-static"
  QEMU_BIND_MOUNTED=1
fi

# If the BCM4356A3 HCD is missing from the build rootfs, use the verified copy
# from downloads/wifi/ via a temporary bind mount (no persistent write to rootfs).
if [[ ! -f "$HCD_ROOTFS_PATH" ]]; then
  [[ -f "$HCD_FALLBACK" ]] || { echo "Missing: $HCD_ROOTFS_PATH and no fallback $HCD_FALLBACK (run scripts/fetch-wifi-firmware.sh)"; exit 1; }
  mkdir -p "$(dirname "$HCD_ROOTFS_PATH")"
  touch "$HCD_ROOTFS_PATH"
  HCD_PLACEHOLDER=1
  mount --bind "$HCD_FALLBACK" "$HCD_ROOTFS_PATH"
  HCD_BIND_MOUNTED=1
  echo "==> BCM4356A3 HCD missing from rootfs; temporarily bind-mounted fallback from downloads/wifi/"
fi

arch-chroot "$ROOTFS" /usr/bin/bash -lc "
  set -euo pipefail
  mkinitcpio -c '$CHROOT_TMP/mkinitcpio.conf' -k '$KREL' -g '$CHROOT_TMP/switch-initramfs.raw' -z zstd
"
cp -f "$HOST_CHROOT_TMP/switch-initramfs.raw" "$TMPDIR_BUILD/initramfs.raw"
rm -f "$HOST_CHROOT_TMP/switch-initramfs.raw" "$HOST_CHROOT_TMP/mkinitcpio.conf"
rmdir "$HOST_CHROOT_TMP" 2>/dev/null || true

# Unmount in reverse order of mounting.
if [[ "$HCD_BIND_MOUNTED" == "1" ]]; then
  umount "$ROOTFS/$HCD_ROOTFS_REL" || umount -l "$ROOTFS/$HCD_ROOTFS_REL" || true
fi
if [[ "$QEMU_BIND_MOUNTED" == "1" ]]; then
  umount "$ROOTFS/usr/bin/qemu-aarch64-static" || umount -l "$ROOTFS/usr/bin/qemu-aarch64-static" || true
fi
if [[ "$ROOTFS_BIND_MOUNTED" == "1" ]] && [[ "$ROOTFS_WAS_MOUNTED" == "0" ]]; then
  umount "$ROOTFS" || umount -l "$ROOTFS" || true
fi
# Remove placeholder files created only for bind-mount targets.
if [[ "$HCD_PLACEHOLDER" == "1" ]]; then
  rm -f "$ROOTFS/$HCD_ROOTFS_REL" || true
  rmdir "$(dirname "$ROOTFS/$HCD_ROOTFS_REL")" 2>/dev/null || true
fi
if [[ "$QEMU_PLACEHOLDER" == "1" ]]; then
  rm -f "$ROOTFS/usr/bin/qemu-aarch64-static" || true
fi

echo "==> Checking initramfs contents (aarch64 binaries)"
# lsinitcpio can handle gzip/zstd/cpio; check for busybox/init and architecture
lsinitcpio "$TMPDIR_BUILD/initramfs.raw" > "$TMPDIR_BUILD/initramfs.list"
sed -n '1,20p' "$TMPDIR_BUILD/initramfs.list"
# Extract busybox or init for architecture check
mkdir -p "$TMPDIR_BUILD/initrd"
bsdtar -xf "$TMPDIR_BUILD/initramfs.raw" -C "$TMPDIR_BUILD/initrd" 2>/dev/null || \
  (zstd -dc "$TMPDIR_BUILD/initramfs.raw" | bsdtar -xf - -C "$TMPDIR_BUILD/initrd") 2>/dev/null || true
# Find an ELF binary to check
CHECK_BIN=""
for cand in "$TMPDIR_BUILD/initrd/usr/lib/systemd/systemd" "$TMPDIR_BUILD/initrd/init" "$TMPDIR_BUILD/initrd/usr/bin/busybox" "$TMPDIR_BUILD/initrd/bin/busybox"; do
  if [[ -f "$cand" ]]; then CHECK_BIN="$cand"; break; fi
done
if [[ -z "$CHECK_BIN" ]]; then
  # any ELF
  CHECK_BIN="$(find "$TMPDIR_BUILD/initrd" -type f -size +10k -print0 | xargs -0 file 2>/dev/null | grep 'ELF' | sed -n '1p' | cut -d: -f1 || true)"
fi
if [[ -n "$CHECK_BIN" ]]; then
  echo "==> file $CHECK_BIN"
  file "$CHECK_BIN"
  file "$CHECK_BIN" | grep -q 'aarch64\|ARM aarch64' || { echo "ERROR: initramfs binary is not aarch64!"; exit 1; }
else
  echo "WARNING: No ELF binary found in initramfs for architecture check (UNVERIFIED)." >&2
fi

echo "==> Verifying early-boot firmware inside initramfs"
for f in \
  usr/lib/firmware/nvidia/tegra210/xusb.bin \
  usr/lib/firmware/brcm/BCM4356A3.nintendo,icosa.hcd \
  usr/lib/firmware/nvidia/gm20b/acr/bl.bin \
  usr/lib/firmware/nvidia/gm20b/acr/ucode_load.bin \
  usr/lib/firmware/nvidia/gm20b/gr/fecs_bl.bin \
  usr/lib/firmware/nvidia/gm20b/gr/fecs_inst.bin \
  usr/lib/firmware/nvidia/gm20b/gr/fecs_data.bin \
  usr/lib/firmware/nvidia/gm20b/gr/fecs_sig.bin \
  usr/lib/firmware/nvidia/gm20b/gr/gpccs_inst.bin \
  usr/lib/firmware/nvidia/gm20b/gr/gpccs_data.bin \
  usr/lib/firmware/nvidia/gm20b/gr/sw_ctx.bin \
  usr/lib/firmware/nvidia/gm20b/gr/sw_nonctx.bin \
  usr/lib/firmware/nvidia/gm20b/gr/sw_bundle_init.bin \
  usr/lib/firmware/nvidia/gm20b/pmu/desc.bin \
  usr/lib/firmware/nvidia/gm20b/pmu/image.bin \
  usr/lib/firmware/nvidia/gm20b/pmu/sig.bin; do
  if ! grep -Fxq "$f" "$TMPDIR_BUILD/initramfs.list"; then
    echo "ERROR: Missing in initramfs: $f"; exit 1
  fi
  echo "  OK: $f"
done

# Verify the HCD payload by extracting it and comparing SHA256 (not just the name).
HCD_IN_INITRAMFS="$TMPDIR_BUILD/initrd/usr/lib/firmware/brcm/BCM4356A3.nintendo,icosa.hcd"
[[ -f "$HCD_IN_INITRAMFS" ]] || { echo "ERROR: HCD file missing after extraction: $HCD_IN_INITRAMFS"; exit 1; }
HCD_ACTUAL_SHA256="$(sha256sum "$HCD_IN_INITRAMFS" | awk '{print $1}')"
[[ "$HCD_ACTUAL_SHA256" == "$HCD_EXPECTED_SHA256" ]] || { echo "ERROR: HCD SHA256 mismatch in initramfs: $HCD_ACTUAL_SHA256 != $HCD_EXPECTED_SHA256"; exit 1; }
echo "  OK: BCM4356A3 HCD SHA256 verified ($HCD_ACTUAL_SHA256)" 

echo "==> Packaging initramfs as U-Boot ramdisk"
# Armada reference shows "Linux RAMDisk Image (uncompressed)" in header despite zstd payload.
# We use -C none to produce the same header type as the observed Armada file.
mkimage -A arm64 -T ramdisk -C none -n "switch-arch-initramfs" \
  -d "$TMPDIR_BUILD/initramfs.raw" "$BOOT_OUT/initramfs"

echo "==> Generating boot.scr from boot/boot.cmd"
# Reference: AArch64 Linux Script (gzip compressed)
mkimage -A arm64 -T script -C gzip -O linux -d "$ROOT/boot/boot.cmd" "$BOOT_OUT/boot.scr"
cp -v "$ROOT/boot/hekate-ipl-arch.ini" "$BOOT_OUT/hekate-ipl-arch.ini"

echo "==> Creating rootfs ext4 image (file only in out/)"
ROOTFS_SIZE_MB=$(du -sm "$ROOTFS" | awk '{print $1}')
IMAGE_SIZE_MB=$((ROOTFS_SIZE_MB + 1536))
IMAGE="$OUT/switch-arch-rootfs.ext4"
rm -f "$IMAGE"
truncate -s "${IMAGE_SIZE_MB}M" "$IMAGE"
if [[ ${EUID:-$(id -u)} -ne 0 ]]; then
  echo "NOTE: mkfs.ext4 -d needs read access to root-owned rootfs." >&2
  echo "      If it fails: sudo bash scripts/build-image.sh" >&2
fi
mkfs.ext4 -F -L SWR-ARCH -d "$ROOTFS" "$IMAGE"

echo "==> Checking caps/ACLs in image (debugfs)"
for p in /usr/bin/newuidmap /usr/bin/newgidmap /var/log/journal /var/lib/tpm2-tss/system/keystore; do
  echo "--- stat $p ---"
  debugfs -R "stat $p" "$IMAGE" 2>&1 | sed -n '1,25p' || true
  echo "--- ea_list $p ---"
  debugfs -R "ea_list $p" "$IMAGE" 2>&1 | sed -n '1,20p' || true
done

echo "==> Manifest + SHA256"
(
  cd "$OUT"
  find boot -type f -print0 | sort -z | xargs -0 sha256sum
  sha256sum switch-arch-rootfs.ext4
  echo "---"
  sha256sum kernel/Image kernel/tegra210-odin.dtb kernel/modules-*.tar kernel/config
) > "$OUT/SHA256SUMS"

cat > "$OUT/MANIFEST.txt" << EOF
SwitchyOS (Erista) - Phase 2 build output
Generated: $(date -u +%Y-%m-%dT%H:%M:%SZ)
Kernel commit: $(grep '^KERNEL_COMMIT=' "$KINFO" | cut -d= -f2-)
Kernel release: $KREL
Patch commit: $(grep '^PATCH_COMMIT=' "$KINFO" | cut -d= -f2-)
Rootfs label: SWR-ARCH
Rootfs image: switch-arch-rootfs.ext4 (${IMAGE_SIZE_MB} MiB)

Boot files (copy to SD FAT32 under /switchroot/arch/):
  boot/bl31.bin (Armada release, SHA256 verified)
  boot/bl33.bin (Armada release, SHA256 verified)
  boot/uImage
  boot/initramfs
  boot/nx-plat.dtimg
  boot/boot.scr
  boot/hekate-ipl-arch.ini (merge into hekate_ipl.ini)

Bootchain provenance: docs/boot.md
No block devices were written. No eMMC touched.
EOF

echo "==> Done. Output under: $OUT"
ls -lh "$OUT" "$BOOT_OUT"
