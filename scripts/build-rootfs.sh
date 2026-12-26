#!/usr/bin/env bash
set -euo pipefail

# Phase 2: baut ALARM-aarch64 Rootfs für Switch V1 in build/rootfs (Verzeichnis, kein Blockgerät).
# Muss vom Nutzer nach Prüfung selbst gestartet werden:
#   sudo bash /home/minenitemii/switch-arch-distro/scripts/build-rootfs.sh
#
# - keine Blockgeräte, keine dd/mkfs auf Devices
# - arbeitet nur in build/rootfs
# - prüft vor jedem Löschen auf Mounts (inkl. Mounts unter dem Verzeichnis)
# - prüft ALARM-Tarball erneut per GPG-Signatur (Fingerprint muss exakt passen)
# - extrahiert frisch mit bsdtar --numeric-owner --acls --xattrs
# - nutzt arch-chroot + qemu-aarch64-static für pacman/depmod/passwd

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

need() { command -v "$1" >/dev/null 2>&1 || { echo "FEHLT: $1" >&2; exit 1; }; }

for c in arch-chroot bsdtar gpg curl sha256sum findmnt mountpoint umount chroot qemu-aarch64-static getcap setcap getfattr debugfs sed awk; do
  need "$c"
done

if [[ ${EUID:-$(id -u)} -ne 0 ]]; then
  echo "Bitte als root starten: sudo bash $0" >&2
  exit 1
fi

if [[ ! -f "$KREL_FILE" ]]; then
  echo "Kernel-BUILDINFO fehlt: $KREL_FILE (erst scripts/build-kernel.sh ausführen)" >&2
  exit 1
fi
KREL="$(grep '^KERNEL_RELEASE=' "$KREL_FILE" | cut -d= -f2-)"
MODULES_TAR="$OUT/modules-${KREL}.tar"
[[ -f "$MODULES_TAR" ]] || { echo "Modules-Tar fehlt: $MODULES_TAR" >&2; exit 1; }

mkdir -p "$BUILD" "$DOWNLOADS"

# --- Download falls nötig ---
if [[ ! -f "$TARBALL" || ! -f "$SIG" ]]; then
  echo "==> Lade ALARM-Tarball + Signatur"
  curl -L -o "$TARBALL" "$MIRROR/ArchLinuxARM-aarch64-latest.tar.gz"
  curl -L -o "$SIG" "$MIRROR/ArchLinuxARM-aarch64-latest.tar.gz.sig"
fi

# --- Signaturprüfung (erneut, verpflichtend) ---
echo "==> Prüfe GPG-Signatur (Fingerprint muss exakt passen)"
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
echo "==> Signatur OK (Fingerprint $FPR)"
echo "==> SHA256:"
sha256sum "$TARBALL"

# --- Mount-Schutz vor Löschung (findmnt -R erkennt nicht zuverlässig Nicht-Mountpoints) ---
path_has_mounts() {
  local dir
  dir="$(readlink -f "$1")"
  findmnt -rn -o TARGET | awk -v p="$dir" '$0 == p || index($0, p"/") == 1 { found=1 } END { exit !found }'
}

ensure_unmounted() {
  local dir="$1"
  if [[ -e "$dir" ]] && path_has_mounts "$dir"; then
    echo "ABBRUCH: Unter $dir sind Mounts aktiv:" >&2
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
  echo "==> Lösche altes Rootfs (keine Mounts aktiv)"
  rm -rf "$ROOTFS"
fi
mkdir -p "$ROOTFS"

# --- Frische Extraktion ---
echo "==> Entpacke ALARM-Tarball (mit xattrs/acls)"
bsdtar --numeric-owner --acls --xattrs -xpf "$TARBALL" -C "$ROOTFS"

# Sicherheitscheck: /lib muss Symlink sein (usr-merge)
if [[ ! -L "$ROOTFS/lib" ]]; then
  echo "FEHLER: $ROOTFS/lib ist kein Symlink (erwartet usr-merge). Prüfe Tarball/Layout." >&2
  ls -la "$ROOTFS/lib" | sed -n '1,10p' >&2
  exit 1
fi

# --- qemu für chroot ---
install -Dm755 "$(command -v qemu-aarch64-static)" "$ROOTFS/usr/bin/qemu-aarch64-static"

# --- Rootfs selbst bind-mounten (pacman space-check in arch-chroot) ---
if ! mountpoint -q "$ROOTFS"; then
  mount --bind "$ROOTFS" "$ROOTFS"
fi

# --- ALARM-Kernel VOR pacman -Syu entfernen (erspart Download/Platz) ---
echo "==> Entferne generischen ALARM-Kernel (falls installiert) vor Update"
arch-chroot "$ROOTFS" /usr/bin/bash -lc '
  set -euo pipefail
  if pacman -Q linux-aarch64 >/dev/null 2>&1; then
    pacman -Rdd --noconfirm linux-aarch64
  fi
  rm -f /boot/Image /boot/Image.gz /boot/initramfs-linux.img
  rm -rf /boot/dtbs
'

# --- pacman-key + update + pakete ---
echo "==> pacman-key init/populate (kann dauern)"
arch-chroot "$ROOTFS" /usr/bin/bash -lc '
  set -euo pipefail
  pacman-key --init
  pacman-key --populate archlinuxarm
'
# gpg-Agent/dirmngr im chroot beenden (arch-chroot hinterlässt sonst ggf. Prozesse)
arch-chroot "$ROOTFS" /usr/bin/bash -lc '
  gpgconf --homedir /etc/pacman.d/gnupg --kill all 2>/dev/null || true
  killall -q gpg-agent dirmngr keyboxd 2>/dev/null || true
' || true

echo "==> pacman -Syu + Pakete"
set +e
arch-chroot "$ROOTFS" /usr/bin/bash -lc '
  set -euo pipefail
  pacman -Syu --noconfirm
  pacman -S --noconfirm --needed sudo networkmanager openssh linux-firmware
'
rc=$?
set -e
if [[ $rc -ne 0 ]]; then
  echo "==> pacman fehlgeschlagen (rc=$rc), retry mit --disable-sandbox (nur Flag, keine dauerhafte Config-Änderung)"
  arch-chroot "$ROOTFS" /usr/bin/bash -lc '
    set -euo pipefail
    pacman -Syu --noconfirm --disable-sandbox
    pacman -S --noconfirm --needed --disable-sandbox sudo networkmanager openssh linux-firmware
  '
fi
# ggf. verbliebene pacman-gpg-Prozesse beenden
arch-chroot "$ROOTFS" /usr/bin/bash -lc '
  gpgconf --homedir /etc/pacman.d/gnupg --kill all 2>/dev/null || true
  killall -q gpg-agent dirmngr keyboxd 2>/dev/null || true
' || true

# Broadcom-Firmware prüfen (für Switch WLAN/BT relevant)
echo "==> Broadcom-Firmware (linux-firmware-broadcom) prüfen"
arch-chroot "$ROOTFS" /usr/bin/bash -lc '
  set -euo pipefail
  pacman -Qs linux-firmware-broadcom || true
  ls /usr/lib/firmware/brcm/brcmfmac4356-pcie* 2>/dev/null | sed -n "1,10p" || echo "HINWEIS: brcmfmac4356-pcie nicht gefunden (ggf. board-spezifisch/UNGEPRÜFT)"
  ls /usr/lib/firmware/brcm/BCM4356A3.hcd 2>/dev/null || echo "HINWEIS: BCM4356A3.hcd nicht gefunden (proprietär/board-spezifisch, UNGEPRÜFT)"
'

# --- Eigene Module installieren + depmod (ohne /lib zu beschädigen) ---
echo "==> Installiere eigene Kernel-Module ($KREL)"
rm -rf "$ROOTFS/usr/lib/modules/$KREL"
mkdir -p "$ROOTFS/usr/lib/modules"
TMPMOD="$(mktemp -d)"
tar --numeric-owner -xpf "$MODULES_TAR" -C "$TMPMOD"
# Erwartete Struktur: lib/modules/<krel>/...
if [[ -d "$TMPMOD/lib/modules/$KREL" ]]; then
  cp -a "$TMPMOD/lib/modules/$KREL" "$ROOTFS/usr/lib/modules/"
elif [[ -d "$TMPMOD/usr/lib/modules/$KREL" ]]; then
  cp -a "$TMPMOD/usr/lib/modules/$KREL" "$ROOTFS/usr/lib/modules/"
else
  echo "FEHLER: Konnte modules/$KREL im Tar nicht finden" >&2
  find "$TMPMOD" -maxdepth 4 -type d | sed -n '1,30p' >&2
  rm -rf "$TMPMOD"
  exit 1
fi
rm -rf "$TMPMOD"
chown -R root:root "$ROOTFS/usr/lib/modules/$KREL"

# /lib symlink muss erhalten bleiben
if [[ ! -L "$ROOTFS/lib" ]]; then
  echo "FEHLER: $ROOTFS/lib ist kein Symlink mehr! (Tar hat Symlink ersetzt?)" >&2
  exit 1
fi
# depmod im chroot (nutzt Ziel-tools/Layout)
arch-chroot "$ROOTFS" /usr/bin/bash -lc "depmod '$KREL'"
echo "==> depmod OK"

# --- User/SSH/Root ---
echo "==> Konfiguriere User/SSH"
arch-chroot "$ROOTFS" /usr/bin/bash -lc '
  set -euo pipefail
  # User switch
  if id switch >/dev/null 2>&1; then
    usermod -aG wheel,audio,video,input,storage switch
  else
    useradd -m -G wheel,audio,video,input,storage -s /bin/bash switch
  fi
  # sudo für wheel aktivieren
  if [ -f /etc/sudoers ]; then
    sed -i "s/^# %wheel ALL=(ALL:ALL) ALL/%wheel ALL=(ALL:ALL) ALL/" /etc/sudoers
  fi
  # alarm entfernen
  if id alarm >/dev/null 2>&1; then
    userdel -r alarm || userdel alarm || true
  fi
  # root sperren
  passwd -l root || true
  # SSH: Root-Login aus
  mkdir -p /etc/ssh/sshd_config.d
  printf "PermitRootLogin no\nPasswordAuthentication yes\n" > /etc/ssh/sshd_config.d/10-switch-arch.conf
  # SwitchyOS identity: eigene /etc/os-release (Symlink vorher entfernen) + Hostname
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

echo "==> Passwort für Benutzer 'switch' setzen (interaktiv):"
arch-chroot "$ROOTFS" /usr/bin/passwd switch

# --- resolv.conf: arch-chroot hat bind-mount genutzt; für Zielsystem systemd-resolved-Symlink setzen ---
rm -f "$ROOTFS/etc/resolv.conf"
ln -sf /run/systemd/resolve/resolv.conf "$ROOTFS/etc/resolv.conf"

# --- LSE/Smoke-Test (QEMU_CPU=cortex-a57) ---
# Direkt via qemu-aarch64-static (kein arch-chroot-Mount/umount nötig für Versionschecks).
echo "==> LSE/Smoke-Test mit QEMU_CPU=cortex-a57"
echo "== bash =="
QEMU_CPU=cortex-a57 qemu-aarch64-static -L "$ROOTFS" "$ROOTFS/usr/bin/bash" --version | sed -n '1p'
echo "== pacman =="
QEMU_CPU=cortex-a57 qemu-aarch64-static -L "$ROOTFS" "$ROOTFS/usr/bin/pacman" -Q bash | sed -n '1p'
echo "== systemd =="
QEMU_CPU=cortex-a57 qemu-aarch64-static -L "$ROOTFS" "$ROOTFS/usr/lib/systemd/systemd" --version | sed -n '1p'
echo "== NetworkManager =="
QEMU_CPU=cortex-a57 qemu-aarch64-static -L "$ROOTFS" "$ROOTFS/usr/bin/NetworkManager" --version | sed -n '1p'

echo "== LSE static test (muss SIGILL sein unter cortex-a57) =="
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
echo "lse_exit=$LSE_RC (erwartet 132/SIGILL)"
rm -rf "$TMPTEST"
if [[ "$LSE_RC" != "132" ]]; then
  echo "WARNUNG: Erwarteter SIGILL(132) für ARMv8.1-LSE-Test unter cortex-a57 nicht gesehen (rc=$LSE_RC)." >&2
fi

# --- Caps/ACLs im Rootfs prüfen (Dokumentation) ---
echo "==> Caps/ACLs im Rootfs (nach Extraktion/Paketoperationen)"
getcap "$ROOTFS/usr/bin/newuidmap" "$ROOTFS/usr/bin/newgidmap" 2>&1 || true
getfattr -n security.capability -e hex "$ROOTFS/usr/bin/newuidmap" 2>&1 | sed -n '1,10p' || true
getfattr -n security.capability -e hex "$ROOTFS/usr/bin/newgidmap" 2>&1 | sed -n '1,10p' || true
getfattr -d -m- "$ROOTFS/var/log/journal" 2>&1 | sed -n '1,10p' || true
getfattr -d -m- "$ROOTFS/var/lib/tpm2-tss/system/keystore" 2>&1 | sed -n '1,10p' || true
ls -la "$ROOTFS/usr/bin/unix_chkpwd" 2>&1 | sed -n '1,5p' || true

# --- Cleanup (arch-chroot hat eigene Mounts; sicherstellen dass nichts bleibt) ---
echo "==> Cleanup chroot-Mounts"
arch-chroot "$ROOTFS" /usr/bin/bash -lc 'gpgconf --homedir /etc/pacman.d/gnupg --kill all 2>/dev/null || true; killall -q gpg-agent dirmngr keyboxd 2>/dev/null || true' || true
unmount_under "$ROOTFS" || true
# Falls Rootfs selbst als bind-mount aktiv ist, sauber aushängen
if mountpoint -q "$ROOTFS"; then
  umount "$ROOTFS" || umount -l "$ROOTFS" || true
fi
rm -f "$ROOTFS/usr/bin/qemu-aarch64-static"

echo "==> Rootfs fertig: $ROOTFS"
echo "    (Keine Blockgeräte angefasst. Nächster Schritt: sudo bash scripts/build-image.sh)"
