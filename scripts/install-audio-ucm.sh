#!/usr/bin/env bash
set -euo pipefail

# Install verified Armada ALSA UCM2 files for tegra-ape ("Nintendo Switch")
# into a SwitchyOS rootfs. No partitioning, no formatting, no block-device writes.
#
# Usage:
#   scripts/install-audio-ucm.sh <rootfs>
#
# <rootfs> may be build/rootfs (rootless build tree) or '/' on the running
# Switch (requires ext4 + SWR-ARCH label + ID=switchyos in /etc/os-release).
# Existing files are NEVER overwritten without a timestamped backup.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
UCM_DIR="${AUDIO_UCM_DIR:-${REPO_ROOT}/downloads/audio-ucm}"

EXPECTED_LABEL="SWR-ARCH"
EXPECTED_FSTYPE="ext4"
TARGET_DIR_REL="usr/share/alsa/ucm2"

SHA_MAIN="d97640ddcf998e2a380c81bd31d5d991708493941cb096ad532f3ead3da25652"
SHA_HIFI_SAFE="053e219a3d2f627a7df1fb81be3a2c861cb8760cccef8d61e447f5fdf407ec09"
SHA_CONFD_LINK="708c01509d3d1c913e24bde7ccfbd4c5fc49f7f447adf79e83832d2dae03efed"
EXPECTED_LINK_TARGET="../../Tegra/rt5640/Nintendo-Switch.conf"

die() {
  echo "Error: $*" >&2
  exit 1
}

usage() {
  echo "Usage: $0 <rootfs>" >&2
  echo "Installs verified Armada ALSA UCM2 files for tegra-ape into a SwitchyOS rootfs." >&2
  echo "Examples: build/rootfs  |  / (on the running Switch with sudo)" >&2
  exit 2
}

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "Missing command: $1"
}

sha256_file() {
  sha256sum "$1" | awk '{print $1}'
}

check_sha256() {
  local file="$1"
  local expected="$2"
  local actual
  [ -f "$file" ] || die "Missing source file: $file (run scripts/fetch-audio-ucm.sh first)"
  actual="$(sha256_file "$file")"
  if [ "$actual" != "$expected" ]; then
    die "SHA-256 mismatch for $file: expected $expected, got $actual (run scripts/fetch-audio-ucm.sh)"
  fi
  echo "  OK SHA-256: $actual  $(basename "$file")"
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

need_cmd sha256sum
need_cmd install
need_cmd cp
need_cmd ln
need_cmd findmnt
need_cmd grep

if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
  die "Run this script with sudo/root (it installs root-owned files into $1)"
fi

ROOTFS="$(resolve_path "$1")" || die "Rootfs path does not exist or is not accessible: $1"
[ -d "$ROOTFS" ] || die "Rootfs path is not a directory: $ROOTFS"

case "$ROOTFS" in
  /boot|/efi|/usr|/var|/etc|/home|/opt|/srv|/tmp|/root|/run|/dev|/proc|/sys)
    die "Refusing unsafe target: $ROOTFS"
    ;;
esac

if [ "$ROOTFS" = "/" ]; then
  FSTYPE="$(findmnt -rn -M / -o FSTYPE)"
  LABEL="$(findmnt -rn -M / -o LABEL)"
  [ "$FSTYPE" = "$EXPECTED_FSTYPE" ] || die "Refusing '/': fstype '$FSTYPE', expected '$EXPECTED_FSTYPE'"
  [ "$LABEL" = "$EXPECTED_LABEL" ] || die "Refusing '/': label '${LABEL:-<none>}', expected '$EXPECTED_LABEL'"
  if ! grep -q '^ID=switchyos' /etc/os-release; then
    echo "==> NOTE: '/etc/os-release' has no ID=switchyos (older live rootfs);" >&2
    echo "    proceeding because ext4 + label ${EXPECTED_LABEL} matched." >&2
  fi
  [ -d /usr/share/alsa ] || die "Refusing '/': /usr/share/alsa is missing"
elif findmnt -rn -M "$ROOTFS" >/dev/null 2>&1; then
  FSTYPE="$(findmnt -rn -M "$ROOTFS" -o FSTYPE)"
  LABEL="$(findmnt -rn -M "$ROOTFS" -o LABEL)"
  [ "$FSTYPE" = "$EXPECTED_FSTYPE" ] || die "Refusing mount '$ROOTFS': fstype '$FSTYPE', expected '$EXPECTED_FSTYPE'"
  [ "$LABEL" = "$EXPECTED_LABEL" ] || die "Refusing mount '$ROOTFS': label '${LABEL:-<none>}', expected '$EXPECTED_LABEL'"
  [ -d "$ROOTFS/usr/share/alsa" ] || die "Refusing '$ROOTFS': /usr/share/alsa is missing"
else
  [ -d "$ROOTFS/usr/share/alsa" ] || die "Refusing '$ROOTFS': /usr/share/alsa is missing (not a SwitchyOS rootfs?)"
fi

MAIN_SRC="$UCM_DIR/Tegra/rt5640/Nintendo-Switch.conf"
HIFI_SRC="$UCM_DIR/Tegra/rt5640/Nintendo-Switch-HiFi.conf"
LINK1_SRC="$UCM_DIR/conf.d/tegra-ape/Nintendo Switch.conf"
LINK2_SRC="$UCM_DIR/conf.d/tegra-ape/Nintendo Switch APE.conf"

echo "==> Verifying source UCM2 files in $UCM_DIR"
check_sha256 "$MAIN_SRC" "$SHA_MAIN"
check_sha256 "$HIFI_SRC" "$SHA_HIFI_SAFE"
check_sha256 "$LINK1_SRC" "$SHA_CONFD_LINK"
check_sha256 "$LINK2_SRC" "$SHA_CONFD_LINK"

# Derive the symlink target from the verified Armada symlink blob (no trailing newline).
LINK_TARGET="$(cat -- "$LINK1_SRC")"
[ "$LINK_TARGET" = "$EXPECTED_LINK_TARGET" ] || die "Unexpected symlink target: '$LINK_TARGET'"
[ "$(cat -- "$LINK2_SRC")" = "$EXPECTED_LINK_TARGET" ] || die "Unexpected second symlink target"

TARGET="$ROOTFS/$TARGET_DIR_REL"
STAMP="$(date +%Y%m%d-%H%M%S)"

echo "==> Target: $TARGET"
echo "    Backup suffix: .bak.$STAMP"

backup_if_present() {
  local dest="$1"
  local bak="${dest}.bak.${STAMP}"
  local n=1
  if [ -d "$dest" ] && [ ! -L "$dest" ]; then
    die "Refusing to replace directory: $dest"
  fi
  if [ -e "$dest" ] || [ -L "$dest" ]; then
    while [ -e "$bak" ] || [ -L "$bak" ]; do
      bak="${dest}.bak.${STAMP}-${n}"
      n=$((n + 1))
    done
    cp -a -- "$dest" "$bak"
    echo "==> Backup: $dest -> $bak"
    rm -f -- "$dest"
  fi
}

install_file() {
  local src="$1"
  local rel="$2"
  local dest="$TARGET/$rel"
  backup_if_present "$dest"
  echo "==> Install: $dest"
  install -o root -g root -m 0644 -D -- "$src" "$dest"
}

install_symlink() {
  local rel="$1"
  local dest="$TARGET/$rel"
  backup_if_present "$dest"
  echo "==> Symlink: $dest -> $LINK_TARGET"
  mkdir -p -- "$(dirname -- "$dest")"
  ln -s -- "$LINK_TARGET" "$dest"
  chown -h root:root -- "$dest"
}

install_file "$MAIN_SRC" "Tegra/rt5640/Nintendo-Switch.conf"
install_file "$HIFI_SRC" "Tegra/rt5640/Nintendo-Switch-HiFi.conf"
install_symlink "conf.d/tegra-ape/Nintendo Switch.conf"
install_symlink "conf.d/tegra-ape/Nintendo Switch APE.conf"

echo
echo "==> Done. Armada UCM2 installed for tegra-ape (speaker default -1.50 dB, HP -3.00 dB)."
echo "    Existing files were backed up before replacement; nothing else was touched."
echo "    Verify on the target system after boot (UNVERIFIED on V1):"
echo "      amixer -c 0 scontrols | grep 'x Speaker Playback Volume'"
echo "      pactl list cards | grep -A3 'Nintendo Switch'"
echo "      wpctl status"
