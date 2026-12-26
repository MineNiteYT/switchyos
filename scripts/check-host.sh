#!/usr/bin/env bash
set -euo pipefail

# Host-Check für Switch-Arch-Distro-Builds.
# Prüft nur, installiert nichts, schreibt nichts auf Blockgeräte.

ok() { printf '[OK]    %s\n' "$*"; }
warn() { printf '[WARN]  %s\n' "$*"; }
bad() { printf '[MISS]  %s\n' "$*"; }

need_cmd() {
  local cmd="$1" note="$2"
  if command -v "$cmd" >/dev/null 2>&1; then
    ok "$cmd gefunden: $(command -v "$cmd") ${note}"
  else
    bad "$cmd fehlt ${note}"
  fi
}

echo "== System =="
uname -a || true
if [[ -r /etc/os-release ]]; then
  . /etc/os-release
  ok "Host: ${PRETTY_NAME:-unknown}"
fi

echo
echo "== Cross-Toolchain (aarch64) =="
# Akzeptiere gängige Namen aus Distro-Paketen oder Linaro/Bootlin.
for c in aarch64-linux-gnu-gcc aarch64-unknown-linux-gnu-gcc aarch64-linux-gnu-g++ aarch64-unknown-linux-gnu-g++; do
  if command -v "$c" >/dev/null 2>&1; then ok "$c: $($c --version | head -1)"; fi
done
if ! command -v aarch64-linux-gnu-gcc >/dev/null 2>&1 && ! command -v aarch64-unknown-linux-gnu-gcc >/dev/null 2>&1; then
  bad "kein aarch64-cross-gcc gefunden (für Kernel/Boot-Artefakte)"
fi
need_cmd make "(Kernel-Build)"
need_cmd bc "(Kernel-Build)"
need_cmd bison "(Kernel-Build)"
need_cmd flex "(Kernel-Build)"
need_cmd dtc "(Device-Tree)"
need_cmd mkimage "(uImage/boot.scr, u-boot-tools)"
need_cmd python3 "(mkdtboimg.py aus L4T-Buildscript)"
need_cmd git "(Quellen)"
need_cmd curl "(Downloads)"
need_cmd bsdtar "(Rootfs-Extraktion, libarchive)"
need_cmd tar "(Archive)"

echo
echo "== QEMU / binfmt (für chroot/rootfs im x86_64-Host) =="
need_cmd qemu-aarch64-static "(aarch64-Userspace ausführen)"
if [[ -d /proc/sys/fs/binfmt_misc ]]; then
  ok "/proc/sys/fs/binfmt_misc vorhanden"
  if [[ -e /proc/sys/fs/binfmt_misc/qemu-aarch64 || -e /proc/sys/fs/binfmt_misc/qemu-aarch64-static ]]; then
    ok "binfmt-Eintrag für qemu-aarch64 gefunden"
  else
    warn "kein qemu-aarch64 binfmt-Eintrag sichtbar (qemu-user-static-binfmt prüfen)"
  fi
else
  warn "binfmt_misc nicht gemountet (nur relevant für chroot/rootfs-Build)"
fi

echo
echo "== Image/FS-Werkzeuge (nur Dateimages, keine Devices) =="
need_cmd losetup "(Loop-Image-Mount)"
need_cmd mkfs.ext4 "(Rootfs-Image)"
need_cmd sgdisk "(GPT für Image)"
need_cmd parted "(Image-Partitionierung)"
need_cmd mksquashfs "(optional, live/image)"

echo
echo "== Speicherplatz =="
avail_kb=$(df -Pk . | awk 'NR==2 {print $4}')
avail_gb=$((avail_kb / 1024 / 1024))
if (( avail_gb >= 30 )); then
  ok "Freier Speicher im Arbeitsverzeichnis: ${avail_gb} GiB (>= 30 GiB)"
else
  warn "Freier Speicher im Arbeitsverzeichnis: ${avail_gb} GiB (< 30 GiB; Kernel+Rootfs+Image brauchen typ. 20-40 GiB)"
fi

echo
echo "== Hinweise =="
echo "- Dieser Check installiert nichts und schreibt nichts."
echo "- Fehlende Pakete auf CachyOS typischerweise: aarch64-linux-gnu-gcc, dtc, uboot-tools, qemu-user-static(-binfmt), parted, gptfdisk, dosfstools, e2fsprogs, libarchive."
