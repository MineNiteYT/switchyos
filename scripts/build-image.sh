#!/usr/bin/env bash
set -euo pipefail

# Phase 2: erzeugt Boot-Artefakte + Rootfs-Image NUR als Dateien unter out/.
# Keine Blockgeräte, keine dd auf Devices.
#
# Erwartet: Kernel gebaut (out/kernel/*) und Rootfs vorbereitet
#           (build/rootfs via sudo scripts/build-rootfs.sh).
#
# Erzeugt unter out/:
#   boot/{uImage,initramfs,nx-plat.dtimg,boot.scr,hekate-ipl-arch.ini,bl31.bin,bl33.bin}
#   rootfs.ext4 (Image-Datei)
#   SHA256SUMS, MANIFEST.txt

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/out"
BOOT_OUT="$OUT/boot"
BUILD="$ROOT/build"
ROOTFS="$BUILD/rootfs"
KDIR="$OUT/kernel"
KINFO="$KDIR/BUILDINFO"
ARMADA="$ROOT/downloads/armada/extracted/switchroot/armada"

need() { command -v "$1" >/dev/null 2>&1 || { echo "FEHLT: $1" >&2; exit 1; }; }
for c in arch-chroot mkimage mkfs.ext4 debugfs sha256sum python3 findmnt lsinitcpio file bsdtar sed awk; do need "$c"; done

[[ -f "$KINFO" ]] || { echo "Fehlt: $KINFO (Kernel bauen)"; exit 1; }
KREL="$(grep '^KERNEL_RELEASE=' "$KINFO" | cut -d= -f2-)"
[[ -f "$KDIR/Image" ]] || { echo "Fehlt: $KDIR/Image"; exit 1; }
[[ -f "$KDIR/tegra210-odin.dtb" ]] || { echo "Fehlt: $KDIR/tegra210-odin.dtb"; exit 1; }
[[ -d "$ROOTFS" ]] || { echo "Fehlt: $ROOTFS (sudo scripts/build-rootfs.sh ausführen)"; exit 1; }

# Safety: rootfs must not have active mounts (check targets under dir, not dir as mountpoint only)
path_has_mounts() {
  local dir
  dir="$(readlink -f "$1")"
  findmnt -rn -o TARGET | awk -v p="$dir" '$0 == p || index($0, p"/") == 1 { found=1 } END { exit !found }'
}
if path_has_mounts "$ROOTFS"; then
  echo "ABBRUCH: Unter $ROOTFS sind Mounts aktiv:" >&2
  findmnt -rn -o TARGET | awk -v p="$(readlink -f "$ROOTFS")" '$0 == p || index($0, p"/") == 1' >&2
  exit 1
fi

mkdir -p "$OUT" "$BOOT_OUT"
TMPDIR_BUILD="$(mktemp -d)"
cleanup() { rm -rf "$TMPDIR_BUILD"; }
trap cleanup EXIT

# --- Armada-Bootchain-Binärdateien nach out/boot kopieren + SHA256 gegen docs/boot.md prüfen ---
echo "==> Kopiere Armada Bootchain-Binärdateien nach out/boot und prüfe SHA256"
for f in bl31.bin bl33.bin; do
  src="$ARMADA/$f"
  [[ -f "$src" ]] || { echo "Fehlt: $src"; exit 1; }
  cp -f "$src" "$BOOT_OUT/$f"
done
# Erwartete Hashes aus docs/boot.md (bei Abweichung: STOP)
EXPECTED_BL31="27685b5bfc5f465b561c3bef63a919eb3168823ea417f9ecdabe46174fc8e797"
EXPECTED_BL33="8873ba3b3c0a4bde2a3e9bb2c3fe6fa31dff99f14d52458587734d392b2b7a0c"
ACTUAL_BL31="$(sha256sum "$BOOT_OUT/bl31.bin" | awk '{print $1}')"
ACTUAL_BL33="$(sha256sum "$BOOT_OUT/bl33.bin" | awk '{print $1}')"
[[ "$ACTUAL_BL31" == "$EXPECTED_BL31" ]] || { echo "SHA256-MISMATCH bl31.bin: $ACTUAL_BL31 != $EXPECTED_BL31"; exit 1; }
[[ "$ACTUAL_BL33" == "$EXPECTED_BL33" ]] || { echo "SHA256-MISMATCH bl33.bin: $ACTUAL_BL33 != $EXPECTED_BL33"; exit 1; }
echo "  bl31.bin OK ($ACTUAL_BL31)"
echo "  bl33.bin OK ($ACTUAL_BL33)"

# --- mkimage-Header/Parameter von Armada-Referenz auslesen (Begründung) ---
echo "==> Armada mkimage-Header (Referenz)"
echo "--- uImage (ref) ---"; mkimage -l "$ARMADA/uImage" | sed -n '1,20p'
echo "--- initramfs (ref) ---"; mkimage -l "$ARMADA/initramfs" | sed -n '1,20p'
echo "--- boot.scr (ref) ---"; mkimage -l "$ARMADA/boot.scr" | sed -n '1,20p'
# Wir übernehmen aus der Referenz:
#  - uImage: AArch64 Linux Kernel Image (uncompressed), Load=0x80200000 Entry=0x80200000
#  - initramfs: AArch64 Linux RAMDisk Image, Compression "uncompressed" im Header obwohl Payload zstd ist
#    (Armada macht das ebenso; U-Boot liest/entpackt entsprechend). Wir bleiben bei -C none für Kompatibilität
#    mit dem beobachteten Armada-Header und dokumentieren das.
#  - boot.scr: AArch64 Linux Script (gzip compressed) / mkimage -T script -C gzip

echo "==> nx-plat.dtimg (ODIN) erzeugen"
python3 "$ROOT/scripts/mk_nx_dtimg.py" "$KDIR/tegra210-odin.dtb" - "$BOOT_OUT/nx-plat.dtimg"

echo "==> Kernel als U-Boot uImage verpacken (Load/Entry wie Armada: 0x80200000)"
mkimage -A arm64 -T kernel -C none -n "switch-arch-${KREL}" \
  -a 0x80200000 -e 0x80200000 -d "$KDIR/Image" "$BOOT_OUT/uImage"

echo "==> initramfs im aarch64-chroot mit mkinitcpio bauen"
# mkinitcpio im Ziel-Rootfs ausführen, damit Binaries aus aarch64-Rootfs kommen.
# Kein autodetect (Host-Hardware != Switch).
# NICHT $ROOTFS/tmp verwenden: arch-chroot mountet dort ein tmpfs.
CHROOT_TMP="/var/tmp/switch-build"
HOST_CHROOT_TMP="$ROOTFS$CHROOT_TMP"
mkdir -p "$HOST_CHROOT_TMP"
install -Dm644 "$ROOT/boot/mkinitcpio.conf" "$HOST_CHROOT_TMP/mkinitcpio.conf"
# sicherstellen, dass qemu im chroot vorhanden ist (build-rootfs.sh räumt es weg)
if [[ ! -x "$ROOTFS/usr/bin/qemu-aarch64-static" ]]; then
  install -Dm755 "$(command -v qemu-aarch64-static)" "$ROOTFS/usr/bin/qemu-aarch64-static"
  QEMU_COPIED=1
else
  QEMU_COPIED=0
fi
# Rootfs selbst bind-mounten, falls nicht schon aktiv (pacman/mkinitcpio space-check)
ROOTFS_WAS_MOUNTED=0
if mountpoint -q "$ROOTFS"; then
  ROOTFS_WAS_MOUNTED=1
else
  mount --bind "$ROOTFS" "$ROOTFS"
fi

arch-chroot "$ROOTFS" /usr/bin/bash -lc "
  set -euo pipefail
  mkinitcpio -c '$CHROOT_TMP/mkinitcpio.conf' -k '$KREL' -g '$CHROOT_TMP/switch-initramfs.raw' -z zstd
"
cp -f "$HOST_CHROOT_TMP/switch-initramfs.raw" "$TMPDIR_BUILD/initramfs.raw"
rm -f "$HOST_CHROOT_TMP/switch-initramfs.raw" "$HOST_CHROOT_TMP/mkinitcpio.conf"
rmdir "$HOST_CHROOT_TMP" 2>/dev/null || true
if [[ "$QEMU_COPIED" == "1" ]]; then
  rm -f "$ROOTFS/usr/bin/qemu-aarch64-static"
fi
if [[ "$ROOTFS_WAS_MOUNTED" == "0" ]]; then
  umount "$ROOTFS" || umount -l "$ROOTFS" || true
fi

echo "==> initramfs-Inhalt prüfen (aarch64 binaries)"
# lsinitcpio kann gzip/zstd/cpio; prüfen auf busybox/init und Architektur
lsinitcpio "$TMPDIR_BUILD/initramfs.raw" | sed -n '1,20p'
# Extrahiere busybox oder init zum Architekturcheck
mkdir -p "$TMPDIR_BUILD/initrd"
bsdtar -xf "$TMPDIR_BUILD/initramfs.raw" -C "$TMPDIR_BUILD/initrd" 2>/dev/null || \
  (zstd -dc "$TMPDIR_BUILD/initramfs.raw" | bsdtar -xf - -C "$TMPDIR_BUILD/initrd") 2>/dev/null || true
# Finde ein ELF-Binary zum Prüfen
CHECK_BIN=""
for cand in "$TMPDIR_BUILD/initrd/usr/lib/systemd/systemd" "$TMPDIR_BUILD/initrd/init" "$TMPDIR_BUILD/initrd/usr/bin/busybox" "$TMPDIR_BUILD/initrd/bin/busybox"; do
  if [[ -f "$cand" ]]; then CHECK_BIN="$cand"; break; fi
done
if [[ -z "$CHECK_BIN" ]]; then
  # irgendein ELF
  CHECK_BIN="$(find "$TMPDIR_BUILD/initrd" -type f -size +10k -print0 | xargs -0 file 2>/dev/null | grep 'ELF' | sed -n '1p' | cut -d: -f1 || true)"
fi
if [[ -n "$CHECK_BIN" ]]; then
  echo "==> file $CHECK_BIN"
  file "$CHECK_BIN"
  file "$CHECK_BIN" | grep -q 'aarch64\|ARM aarch64' || { echo "FEHLER: initramfs-Binary ist nicht aarch64!"; exit 1; }
else
  echo "WARNUNG: Kein ELF-Binary in initramfs zum Architekturcheck gefunden (UNGEPRÜFT)." >&2
fi

echo "==> initramfs als U-Boot ramdisk verpacken"
# Armada-Referenz zeigt "Linux RAMDisk Image (uncompressed)" im Header trotz zstd-Payload.
# Wir verwenden -C none, um denselben Header-Typ wie die beobachtete Armada-Datei zu erzeugen.
mkimage -A arm64 -T ramdisk -C none -n "switch-arch-initramfs" \
  -d "$TMPDIR_BUILD/initramfs.raw" "$BOOT_OUT/initramfs"

echo "==> boot.scr aus boot/boot.cmd erzeugen"
# Referenz: AArch64 Linux Script (gzip compressed)
mkimage -A arm64 -T script -C gzip -O linux -d "$ROOT/boot/boot.cmd" "$BOOT_OUT/boot.scr"
cp -v "$ROOT/boot/hekate-ipl-arch.ini" "$BOOT_OUT/hekate-ipl-arch.ini"

echo "==> Rootfs ext4-Image erzeugen (nur Datei in out/)"
ROOTFS_SIZE_MB=$(du -sm "$ROOTFS" | awk '{print $1}')
IMAGE_SIZE_MB=$((ROOTFS_SIZE_MB + 1536))
IMAGE="$OUT/switch-arch-rootfs.ext4"
rm -f "$IMAGE"
truncate -s "${IMAGE_SIZE_MB}M" "$IMAGE"
if [[ ${EUID:-$(id -u)} -ne 0 ]]; then
  echo "HINWEIS: mkfs.ext4 -d benötigt Leserechte auf root-eigenes Rootfs." >&2
  echo "        Falls es fehlschlägt: sudo bash scripts/build-image.sh" >&2
fi
mkfs.ext4 -F -L SWR-ARCH -d "$ROOTFS" "$IMAGE"

echo "==> Caps/ACLs im Image prüfen (debugfs)"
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
Switch Arch Linux (Erista) - Phase 2 build output
Generated: $(date -u +%Y-%m-%dT%H:%M:%SZ)
Kernel commit: $(grep '^KERNEL_COMMIT=' "$KINFO" | cut -d= -f2-)
Kernel release: $KREL
Patch commit: $(grep '^PATCH_COMMIT=' "$KINFO" | cut -d= -f2-)
Rootfs label: SWR-ARCH
Rootfs image: switch-arch-rootfs.ext4 (${IMAGE_SIZE_MB} MiB)

Boot files (copy to SD FAT32 under /switchroot/arch/):
  boot/bl31.bin (Armada release, SHA256 geprüft)
  boot/bl33.bin (Armada release, SHA256 geprüft)
  boot/uImage
  boot/initramfs
  boot/nx-plat.dtimg
  boot/boot.scr
  boot/hekate-ipl-arch.ini (merge into hekate_ipl.ini)

Bootchain provenance: docs/boot.md
No block devices were written. No eMMC touched.
EOF

echo "==> Fertig. Ausgabe unter: $OUT"
ls -lh "$OUT" "$BOOT_OUT"
