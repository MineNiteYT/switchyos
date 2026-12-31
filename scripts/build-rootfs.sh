#!/usr/bin/env bash
set -euo pipefail

# Phase 2: builds ALARM-aarch64 rootfs for Switch V1 in build/rootfs (directory, not a block device).
# Must be started by the user after review:
#   sudo bash /home/minenitemii/switch-arch-distro/scripts/build-rootfs.sh
#
# - no block devices, no dd/mkfs on devices
# - works only in build/rootfs
# - checks for mounts before any deletion (including mounts under the directory)
# - re-verifies ALARM tarball via GPG signature (fingerprint must match exactly)
# - extracts freshly with bsdtar --numeric-owner --acls --xattrs
# - uses arch-chroot + qemu-aarch64-static for pacman/depmod/passwd

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD="$ROOT/build"
ROOTFS="$BUILD/rootfs"
DOWNLOADS="$ROOT/downloads/alarm"
OUT="$ROOT/out/kernel"
TARBALL="$DOWNLOADS/ArchLinuxARM-aarch64-latest.tar.gz"
SIG="$DOWNLOADS/ArchLinuxARM-aarch64-latest.tar.gz.sig"
MIRROR="https://ca.us.mirror.archlinuxarm.org/os"
EXPECTED_FPR="68B3537F39A313B3E574D06777193F152BDBE6A6"
KREL_FILE="$OUT/BUILDINFO"
LOGO="$ROOT/SwitchyOS Tux.png"
LOGO_SHA256="0ebac020b2d315357fc2dc9b7c4c1534be1a9b0e8255b58c34fdb0fbacbbc30d"
FASTFETCH_CONFIG="$ROOT/config/fastfetch/config.jsonc"
FASTFETCH_LOGO="$ROOT/config/fastfetch/SwitchyOS-logo.txt"
FASTFETCH_LOGO_SHA256="2002b104d5d779a7346aaf9c412719ee838ab337657e1b3e9808f497447a46dc"
WIFI_FW_DIR="$ROOT/downloads/wifi"
AUDIO_UCM_DIR="$ROOT/downloads/audio-ucm"
# Verified Armada BCM4356A3 firmware SHA-256 (scripts/fetch-wifi-firmware.sh, docs/wifi.md)
SHA_BIN="ce4ed5a7389634c37c1920b0d70e12c4be17e43cc6f191800240c3aa02e20ca2"
SHA_CLM="8107aa3926c7a4ec35d8a0c508d5b563fa8b0b4a146aa912d6f3b2b4c06c1e4f"
SHA_NVRAM="b9904e46adf3fed5c45f4d490c907ad5729f253a165d2690546d8882cdca6e11"
SHA_HCD="761a2c26f2bce5b0c4ed6efa8a3dc07e0ccea1dcd284e82cbfdb421907d27cab"

need() { command -v "$1" >/dev/null 2>&1 || { echo "MISSING: $1" >&2; exit 1; }; }

for c in arch-chroot bsdtar gpg curl sha256sum findmnt mountpoint umount chroot qemu-aarch64-static getcap setcap getfattr debugfs sed awk; do
  need "$c"
done

if [[ ${EUID:-$(id -u)} -ne 0 ]]; then
  echo "Please run as root: sudo bash $0" >&2
  exit 1
fi

if [[ ! -f "$KREL_FILE" ]]; then
  echo "Kernel BUILDINFO missing: $KREL_FILE (run scripts/build-kernel.sh first)" >&2
  exit 1
fi
KREL="$(grep '^KERNEL_RELEASE=' "$KREL_FILE" | cut -d= -f2-)"
MODULES_TAR="$OUT/modules-${KREL}.tar"
[[ -f "$MODULES_TAR" ]] || { echo "Modules tar missing: $MODULES_TAR" >&2; exit 1; }

mkdir -p "$BUILD" "$DOWNLOADS"

# --- Download if needed ---
if [[ ! -f "$TARBALL" || ! -f "$SIG" ]]; then
  echo "==> Downloading ALARM tarball + signature"
  curl -L -o "$TARBALL" "$MIRROR/ArchLinuxARM-aarch64-latest.tar.gz"
  curl -L -o "$SIG" "$MIRROR/ArchLinuxARM-aarch64-latest.tar.gz.sig"
fi

# --- Signature verification (mandatory, repeated) ---
echo "==> Checking GPG signature (fingerprint must match exactly)"
TMPGPG="$(mktemp -d)"
cleanup_gpg() { rm -rf "$TMPGPG"; }
trap cleanup_gpg EXIT
export GNUPGHOME="$TMPGPG"
chmod 700 "$GNUPGHOME"
gpg --batch --keyserver keyserver.ubuntu.com --recv-keys "$EXPECTED_FPR"
FPR="$(gpg --batch --with-colons --fingerprint "$EXPECTED_FPR" | awk -F: '/^fpr:/{print $10; exit}')"
if [[ "$FPR" != "$EXPECTED_FPR" ]]; then
  echo "FINGERPRINT-MISMATCH: $FPR != $EXPECTED_FPR" >&2
  exit 1
fi
gpg --batch --verify "$SIG" "$TARBALL"
echo "==> Signature OK (fingerprint $FPR)"
echo "==> SHA256:"
sha256sum "$TARBALL"

# --- Mount guard before deletion (findmnt -R does not reliably detect non-mountpoints) ---
path_has_mounts() {
  local dir
  dir="$(readlink -f "$1")"
  findmnt -rn -o TARGET | awk -v p="$dir" '$0 == p || index($0, p"/") == 1 { found=1 } END { exit !found }'
}

ensure_unmounted() {
  local dir="$1"
  if [[ -e "$dir" ]] && path_has_mounts "$dir"; then
    echo "ABORT: Active mounts under $dir:" >&2
    findmnt -rn -o TARGET | awk -v p="$(readlink -f "$dir")" '$0 == p || index($0, p"/") == 1' >&2
    exit 1
  fi
}

unmount_under() {
  local dir
  dir="$(readlink -f "$1")"
  # Unmount deepest-first
  while path_has_mounts "$dir"; do
    local m
    m="$(findmnt -rn -o TARGET | awk -v p="$dir" '$0 == p || index($0, p"/") == 1' | sort -r | sed -n '1p')"
    [[ -n "$m" ]] || break
    umount "$m" || umount -l "$m"
  done
}

cleanup_mounts() {
  if [[ -d "$ROOTFS" ]]; then
    unmount_under "$ROOTFS" || true
  fi
}
trap 'cleanup_mounts; cleanup_gpg' EXIT

ensure_unmounted "$ROOTFS"
if [[ -d "$ROOTFS" ]]; then
  echo "==> Removing old rootfs (no active mounts)"
  rm -rf "$ROOTFS"
fi
mkdir -p "$ROOTFS"

# --- Fresh extraction ---
echo "==> Extracting ALARM tarball (with xattrs/acls)"
bsdtar --numeric-owner --acls --xattrs -xpf "$TARBALL" -C "$ROOTFS"

# Safety check: /lib must be a symlink (usr-merge)
if [[ ! -L "$ROOTFS/lib" ]]; then
  echo "ERROR: $ROOTFS/lib is not a symlink (expected usr-merge). Check tarball/layout." >&2
  ls -la "$ROOTFS/lib" | sed -n '1,10p' >&2
  exit 1
fi

# --- qemu for chroot ---
install -Dm755 "$(command -v qemu-aarch64-static)" "$ROOTFS/usr/bin/qemu-aarch64-static"

# --- Bind-mount rootfs onto itself (pacman space-check in arch-chroot) ---
if ! mountpoint -q "$ROOTFS"; then
  mount --bind "$ROOTFS" "$ROOTFS"
fi

# --- Remove ALARM kernel BEFORE pacman -Syu (saves download/space) ---
echo "==> Removing generic ALARM kernel (if installed) before update"
arch-chroot "$ROOTFS" /usr/bin/bash -lc '
  set -euo pipefail
  if pacman -Q linux-aarch64 >/dev/null 2>&1; then
    pacman -Rdd --noconfirm linux-aarch64
  fi
  rm -f /boot/Image /boot/Image.gz /boot/initramfs-linux.img
  rm -rf /boot/dtbs
'

# --- pacman-key + update + packages ---
echo "==> pacman-key init/populate (may take a while)"
arch-chroot "$ROOTFS" /usr/bin/bash -lc '
  set -euo pipefail
  pacman-key --init
  pacman-key --populate archlinuxarm
'
# Stop gpg-agent/dirmngr in chroot (arch-chroot may otherwise leave processes behind)
arch-chroot "$ROOTFS" /usr/bin/bash -lc '
  gpgconf --homedir /etc/pacman.d/gnupg --kill all 2>/dev/null || true
  killall -q gpg-agent dirmngr keyboxd 2>/dev/null || true
' || true

echo "==> pacman -Syu + packages"
set +e
arch-chroot "$ROOTFS" /usr/bin/bash -lc '
  set -euo pipefail
  pacman -Syu --noconfirm
  pacman -S --noconfirm --needed \
    sudo networkmanager openssh linux-firmware \
    xorg-server xorg-xinit xorg-xrandr xfce4 lightdm lightdm-gtk-greeter \
    network-manager-applet noto-fonts \
    fastfetch chafa imagemagick \
    pipewire pipewire-pulse pipewire-alsa wireplumber \
    alsa-utils pavucontrol xfce4-pulseaudio-plugin
'
rc=$?
set -e
if [[ $rc -ne 0 ]]; then
  echo "==> pacman failed (rc=$rc), retrying with --disable-sandbox (flag only, no permanent config change)"
  arch-chroot "$ROOTFS" /usr/bin/bash -lc '
    set -euo pipefail
    pacman -Syu --noconfirm --disable-sandbox
    pacman -S --noconfirm --needed --disable-sandbox \
      sudo networkmanager openssh linux-firmware \
      xorg-server xorg-xinit xorg-xrandr xfce4 lightdm lightdm-gtk-greeter \
      network-manager-applet noto-fonts \
      fastfetch chafa imagemagick \
      pipewire pipewire-pulse pipewire-alsa wireplumber \
      alsa-utils pavucontrol xfce4-pulseaudio-plugin
  '
fi
# Stop any remaining pacman-gpg processes
arch-chroot "$ROOTFS" /usr/bin/bash -lc '
  gpgconf --homedir /etc/pacman.d/gnupg --kill all 2>/dev/null || true
  killall -q gpg-agent dirmngr keyboxd 2>/dev/null || true
' || true

# Check Broadcom firmware (relevant for Switch WLAN/BT)
echo "==> Checking Broadcom firmware (linux-firmware-broadcom)"
arch-chroot "$ROOTFS" /usr/bin/bash -lc '
  set -euo pipefail
  pacman -Qs linux-firmware-broadcom || true
  ls /usr/lib/firmware/brcm/brcmfmac4356-pcie* 2>/dev/null | sed -n "1,10p" || echo "NOTE: brcmfmac4356-pcie not found (possibly board-specific/UNVERIFIED)"
  ls /usr/lib/firmware/brcm/BCM4356A3.hcd 2>/dev/null || echo "NOTE: BCM4356A3.hcd not found (proprietary/board-specific, UNVERIFIED)"
'

# --- Install verified Wi-Fi/BT firmware from downloads/wifi/ (names/checks as in install-wifi-firmware.sh) ---
# No firmware is committed to git (downloads/ is gitignored); run scripts/fetch-wifi-firmware.sh first.
echo "==> Installing verified BCM4356A3 Wi-Fi/BT firmware from downloads/wifi/"
check_fw() {
  local src="$1" expected="$2" actual
  [[ -f "$src" && -s "$src" ]] || { echo "Missing/empty firmware: $src (run scripts/fetch-wifi-firmware.sh first)" >&2; exit 1; }
  actual="$(sha256sum "$src" | awk '{print $1}')"
  [[ "$actual" == "$expected" ]] || { echo "SHA256 mismatch for $src: $actual != $expected" >&2; exit 1; }
  echo "  OK SHA256: $(basename "$src")"
}
check_fw "$WIFI_FW_DIR/brcmfmac4356-pcie.bin"      "$SHA_BIN"
check_fw "$WIFI_FW_DIR/brcmfmac4356-pcie.clm_blob" "$SHA_CLM"
check_fw "$WIFI_FW_DIR/brcmfmac4356A3-pcie.txt"    "$SHA_NVRAM"
check_fw "$WIFI_FW_DIR/BCM4356A3.hcd"              "$SHA_HCD"

install -d -m 0755 "$ROOTFS/usr/lib/firmware/brcm"
install -o root -g root -m 0644 "$WIFI_FW_DIR/brcmfmac4356-pcie.bin" \
  "$ROOTFS/usr/lib/firmware/brcm/brcmfmac4356-pcie.nintendo,icosa.bin"
install -o root -g root -m 0644 "$WIFI_FW_DIR/brcmfmac4356-pcie.clm_blob" \
  "$ROOTFS/usr/lib/firmware/brcm/brcmfmac4356-pcie.nintendo,icosa.clm_blob"
install -o root -g root -m 0644 "$WIFI_FW_DIR/brcmfmac4356A3-pcie.txt" \
  "$ROOTFS/usr/lib/firmware/brcm/brcmfmac4356-pcie.nintendo,icosa.txt"
install -o root -g root -m 0644 "$WIFI_FW_DIR/BCM4356A3.hcd" \
  "$ROOTFS/usr/lib/firmware/brcm/BCM4356A3.nintendo,icosa.hcd"

# --- Install verified Armada ALSA UCM2 for tegra-ape (docs/audio.md) ---
# No proprietary firmware; upstream pinned and SHA-256 verified by fetch-audio-ucm.sh.
echo "==> Fetching/verifying Armada ALSA UCM2 (audio)"
bash "$ROOT/scripts/fetch-audio-ucm.sh"
bash "$ROOT/scripts/install-audio-ucm.sh" "$ROOTFS"

# --- Install own kernel modules + depmod (without breaking /lib) ---
echo "==> Installing own kernel modules ($KREL)"
rm -rf "$ROOTFS/usr/lib/modules/$KREL"
mkdir -p "$ROOTFS/usr/lib/modules"
TMPMOD="$(mktemp -d)"
tar --numeric-owner -xpf "$MODULES_TAR" -C "$TMPMOD"
# Expected structure: lib/modules/<krel>/...
if [[ -d "$TMPMOD/lib/modules/$KREL" ]]; then
  cp -a "$TMPMOD/lib/modules/$KREL" "$ROOTFS/usr/lib/modules/"
elif [[ -d "$TMPMOD/usr/lib/modules/$KREL" ]]; then
  cp -a "$TMPMOD/usr/lib/modules/$KREL" "$ROOTFS/usr/lib/modules/"
else
  echo "ERROR: Could not find modules/$KREL in tar" >&2
  find "$TMPMOD" -maxdepth 4 -type d | sed -n '1,30p' >&2
  rm -rf "$TMPMOD"
  exit 1
fi
rm -rf "$TMPMOD"
chown -R root:root "$ROOTFS/usr/lib/modules/$KREL"

# /lib symlink must be preserved
if [[ ! -L "$ROOTFS/lib" ]]; then
  echo "ERROR: $ROOTFS/lib is no longer a symlink! (Did tar replace the symlink?)" >&2
  exit 1
fi
# depmod in chroot (uses target tools/layout)
arch-chroot "$ROOTFS" /usr/bin/bash -lc "depmod '$KREL'"
echo "==> depmod OK"

# --- User/SSH/Root ---
echo "==> Configuring user/SSH"
arch-chroot "$ROOTFS" /usr/bin/bash -lc '
  set -euo pipefail
  # User switch
  if id switch >/dev/null 2>&1; then
    usermod -aG wheel,audio,video,input,storage switch
  else
    useradd -m -G wheel,audio,video,input,storage -s /bin/bash switch
  fi
  # Enable sudo for wheel
  if [ -f /etc/sudoers ]; then
    sed -i "s/^# %wheel ALL=(ALL:ALL) ALL/%wheel ALL=(ALL:ALL) ALL/" /etc/sudoers
  fi
  # Remove alarm
  if id alarm >/dev/null 2>&1; then
    userdel -r alarm || userdel alarm || true
  fi
  # Lock root
  passwd -l root || true
  # SSH: disable root login
  mkdir -p /etc/ssh/sshd_config.d
  printf "PermitRootLogin no\nPasswordAuthentication yes\n" > /etc/ssh/sshd_config.d/10-switch-arch.conf
  # SwitchyOS identity: own /etc/os-release (remove symlink first) + hostname
  if [ -L /etc/os-release ]; then
    rm -f /etc/os-release
  fi
  printf "%s\n" \
    "NAME=\"SwitchyOS\"" \
    "PRETTY_NAME=\"SwitchyOS\"" \
    "ID=switchyos" \
    "ID_LIKE=\"arch archarm\"" > /etc/os-release
  printf "switchy\n" > /etc/hostname
  systemctl enable NetworkManager sshd systemd-resolved || true
'

# --- Desktop: XFCE + LightDM on X11 (verified on V1 with software rendering) ---
# Verified on real V1: XFCE via LightDM on X11 works with software rendering,
# touchscreen works, and DSI-1 rotated left via 10-rotate.conf.
echo "==> Configuring X11 (German layout, DSI-1 rotate) and LightDM"
[[ -f "$LOGO" ]] || { echo "Logo missing: $LOGO" >&2; exit 1; }
ACTUAL_LOGO_SHA256="$(sha256sum "$LOGO" | awk '{print $1}')"
[[ "$ACTUAL_LOGO_SHA256" == "$LOGO_SHA256" ]] || { echo "Logo SHA256 mismatch: $ACTUAL_LOGO_SHA256" >&2; exit 1; }
install -Dm644 "$LOGO" "$ROOTFS/usr/share/pixmaps/SwitchyOS-Tux.png"
# Compact colored ASCII Tux for fastfetch (logo.type = "file", $1/$2/$3 color tags), 19x27
[[ -f "$FASTFETCH_LOGO" ]] || { echo "Missing: $FASTFETCH_LOGO" >&2; exit 1; }
ACTUAL_FASTFETCH_LOGO_SHA256="$(sha256sum "$FASTFETCH_LOGO" | awk '{print $1}')"
[[ "$ACTUAL_FASTFETCH_LOGO_SHA256" == "$FASTFETCH_LOGO_SHA256" ]] || { echo "Fastfetch logo SHA256 mismatch: $ACTUAL_FASTFETCH_LOGO_SHA256" >&2; exit 1; }
install -Dm644 "$FASTFETCH_LOGO" "$ROOTFS/usr/share/switchyos/SwitchyOS-logo.txt"
# System-wide fastfetch config (/etc/xdg/fastfetch/config.jsonc; verified in fastfetch
# upstream FFPlatform_unix.c / fastfetch.c --list-config-paths). User config wins.
[[ -f "$FASTFETCH_CONFIG" ]] || { echo "Missing: $FASTFETCH_CONFIG" >&2; exit 1; }
install -Dm644 "$FASTFETCH_CONFIG" "$ROOTFS/etc/xdg/fastfetch/config.jsonc"
arch-chroot "$ROOTFS" /usr/bin/bash -lc '
  set -euo pipefail
  mkdir -p /etc/X11/xorg.conf.d /etc/lightdm
  cat > /etc/X11/xorg.conf.d/10-keyboard.conf << "EOF"
Section "InputClass"
    Identifier "system-keyboard"
    MatchIsKeyboard "on"
    Option "XkbLayout" "de"
EndSection
EOF
  cat > /etc/X11/xorg.conf.d/10-rotate.conf << "EOF"
Section "Monitor"
    Identifier "DSI-1"
    Option "Rotate" "left"
EndSection
EOF
  printf "KEYMAP=de\n" > /etc/vconsole.conf
  cat > /etc/lightdm/lightdm-gtk-greeter.conf << "EOF"
[greeter]
background=/usr/share/pixmaps/SwitchyOS-Tux.png
user-background=false
EOF
  systemctl enable lightdm
'

echo "==> Set password for user 'switch' (interactive):"
arch-chroot "$ROOTFS" /usr/bin/passwd switch

# --- resolv.conf: arch-chroot used a bind-mount; set systemd-resolved symlink for target system ---
rm -f "$ROOTFS/etc/resolv.conf"
ln -sf /run/systemd/resolve/resolv.conf "$ROOTFS/etc/resolv.conf"

# --- LSE/smoke test (QEMU_CPU=cortex-a57) ---
# Directly via qemu-aarch64-static (no arch-chroot mount/umount needed for version checks).
echo "==> LSE/smoke test with QEMU_CPU=cortex-a57"
echo "== bash =="
QEMU_CPU=cortex-a57 qemu-aarch64-static -L "$ROOTFS" "$ROOTFS/usr/bin/bash" --version | sed -n '1p'
echo "== pacman =="
QEMU_CPU=cortex-a57 qemu-aarch64-static -L "$ROOTFS" "$ROOTFS/usr/bin/pacman" -Q bash | sed -n '1p'
echo "== systemd =="
QEMU_CPU=cortex-a57 qemu-aarch64-static -L "$ROOTFS" "$ROOTFS/usr/lib/systemd/systemd" --version | sed -n '1p'
echo "== NetworkManager =="
QEMU_CPU=cortex-a57 qemu-aarch64-static -L "$ROOTFS" "$ROOTFS/usr/bin/NetworkManager" --version | sed -n '1p'
echo "== Xorg =="
QEMU_CPU=cortex-a57 qemu-aarch64-static -L "$ROOTFS" "$ROOTFS/usr/bin/Xorg" -version | sed -n '1p'
echo "== fastfetch =="
QEMU_CPU=cortex-a57 qemu-aarch64-static -L "$ROOTFS" "$ROOTFS/usr/bin/fastfetch" --version | sed -n '1p'
echo "== pipewire =="
QEMU_CPU=cortex-a57 qemu-aarch64-static -L "$ROOTFS" "$ROOTFS/usr/bin/pipewire" --version | sed -n '1p'
echo "== wireplumber =="
QEMU_CPU=cortex-a57 qemu-aarch64-static -L "$ROOTFS" "$ROOTFS/usr/bin/wireplumber" --version | sed -n '1p'

echo "== LSE static test (must be SIGILL under cortex-a57) =="
TMPTEST="$(mktemp -d)"
cat > "$TMPTEST/lse.c" << 'C'
#include <stdio.h>
int main(void){ int x=0; __atomic_add_fetch(&x,1,__ATOMIC_SEQ_CST); printf("%d\n",x); return 0; }
C
aarch64-linux-gnu-gcc -static -O2 -march=armv8.1-a -o "$TMPTEST/lse" "$TMPTEST/lse.c"
set +e
QEMU_CPU=cortex-a57 qemu-aarch64-static "$TMPTEST/lse" >/dev/null 2>&1
LSE_RC=$?
set -e
echo "lse_exit=$LSE_RC (expected 132/SIGILL)"
rm -rf "$TMPTEST"
if [[ "$LSE_RC" != "132" ]]; then
  echo "WARNING: Expected SIGILL(132) for ARMv8.1 LSE test under cortex-a57 not seen (rc=$LSE_RC)." >&2
fi

# --- Check caps/ACLs in rootfs (documentation) ---
echo "==> Caps/ACLs in rootfs (after extraction/package operations)"
getcap "$ROOTFS/usr/bin/newuidmap" "$ROOTFS/usr/bin/newgidmap" 2>&1 || true
getfattr -n security.capability -e hex "$ROOTFS/usr/bin/newuidmap" 2>&1 | sed -n '1,10p' || true
getfattr -n security.capability -e hex "$ROOTFS/usr/bin/newgidmap" 2>&1 | sed -n '1,10p' || true
getfattr -d -m- "$ROOTFS/var/log/journal" 2>&1 | sed -n '1,10p' || true
getfattr -d -m- "$ROOTFS/var/lib/tpm2-tss/system/keystore" 2>&1 | sed -n '1,10p' || true
ls -la "$ROOTFS/usr/bin/unix_chkpwd" 2>&1 | sed -n '1,5p' || true

# --- Cleanup (arch-chroot has its own mounts; make sure none remain) ---
echo "==> Cleaning up chroot mounts"
arch-chroot "$ROOTFS" /usr/bin/bash -lc 'gpgconf --homedir /etc/pacman.d/gnupg --kill all 2>/dev/null || true; killall -q gpg-agent dirmngr keyboxd 2>/dev/null || true' || true
unmount_under "$ROOTFS" || true
# If rootfs itself is still an active bind-mount, unmount cleanly
if mountpoint -q "$ROOTFS"; then
  umount "$ROOTFS" || umount -l "$ROOTFS" || true
fi
rm -f "$ROOTFS/usr/bin/qemu-aarch64-static"

echo "==> Rootfs ready: $ROOTFS"
echo "    (No block devices touched. Next step: sudo bash scripts/build-image.sh)"
