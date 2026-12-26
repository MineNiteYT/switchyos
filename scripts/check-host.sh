#!/usr/bin/env bash
set -euo pipefail

# Host check for Switch-Arch-Distro builds.
# Only checks; installs nothing; writes nothing to block devices.

ok() { printf '[OK]    %s\n' "$*"; }
warn() { printf '[WARN]  %s\n' "$*"; }
bad() { printf '[MISS]  %s\n' "$*"; }

need_cmd() {
  local cmd="$1" note="$2"
  if command -v "$cmd" >/dev/null 2>&1; then
    ok "$cmd found: $(command -v "$cmd") ${note}"
  else
    bad "$cmd missing ${note}"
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
# Accept common names from distro packages or Linaro/Bootlin.
for c in aarch64-linux-gnu-gcc aarch64-unknown-linux-gnu-gcc aarch64-linux-gnu-g++ aarch64-unknown-linux-gnu-g++; do
  if command -v "$c" >/dev/null 2>&1; then ok "$c: $($c --version | head -1)"; fi
done
if ! command -v aarch64-linux-gnu-gcc >/dev/null 2>&1 && ! command -v aarch64-unknown-linux-gnu-gcc >/dev/null 2>&1; then
  bad "no aarch64 cross-gcc found (for kernel/boot artifacts)"
fi
need_cmd make "(kernel build)"
need_cmd bc "(kernel build)"
need_cmd bison "(kernel build)"
need_cmd flex "(kernel build)"
need_cmd dtc "(device tree)"
need_cmd mkimage "(uImage/boot.scr, u-boot-tools)"
need_cmd python3 "(mkdtboimg.py from L4T build script)"
need_cmd git "(sources)"
need_cmd curl "(downloads)"
need_cmd bsdtar "(rootfs extraction, libarchive)"
need_cmd tar "(archives)"

echo
echo "== QEMU / binfmt (for chroot/rootfs on x86_64 host) =="
need_cmd qemu-aarch64-static "(run aarch64 userspace)"
if [[ -d /proc/sys/fs/binfmt_misc ]]; then
  ok "/proc/sys/fs/binfmt_misc present"
  if [[ -e /proc/sys/fs/binfmt_misc/qemu-aarch64 || -e /proc/sys/fs/binfmt_misc/qemu-aarch64-static ]]; then
    ok "binfmt entry for qemu-aarch64 found"
  else
    warn "no qemu-aarch64 binfmt entry visible (check qemu-user-static-binfmt)"
  fi
else
  warn "binfmt_misc not mounted (only relevant for chroot/rootfs build)"
fi

echo
echo "== Image/FS tools (image files only, no devices) =="
need_cmd losetup "(loop image mount)"
need_cmd mkfs.ext4 "(rootfs image)"
need_cmd sgdisk "(GPT for image)"
need_cmd parted "(image partitioning)"
need_cmd mksquashfs "(optional, live/image)"

echo
echo "== Disk space =="
avail_kb=$(df -Pk . | awk 'NR==2 {print $4}')
avail_gb=$((avail_kb / 1024 / 1024))
if (( avail_gb >= 30 )); then
  ok "Free space in working directory: ${avail_gb} GiB (>= 30 GiB)"
else
  warn "Free space in working directory: ${avail_gb} GiB (< 30 GiB; kernel+rootfs+image typically need 20-40 GiB)"
fi

echo
echo "== Notes =="
echo "- This check installs nothing and writes nothing."
echo "- Typical missing packages on CachyOS: aarch64-linux-gnu-gcc, dtc, uboot-tools, qemu-user-static(-binfmt), parted, gptfdisk, dosfstools, e2fsprogs, libarchive."
