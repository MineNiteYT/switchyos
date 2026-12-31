#!/usr/bin/env bash
set -euo pipefail

# Download and verify pinned Armada ALSA UCM2 files for the Switch APE card
# (tegra-ape, "Nintendo Switch", rt5640 codec with "x " control prefix).
# See docs/audio.md for provenance, licenses and volume/dB calculations.
#
# No sudo, no device writes. Output: downloads/audio-ucm/ (gitignored).

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
OUT_DIR="${REPO_ROOT}/downloads/audio-ucm"

BASE_URL="https://raw.githubusercontent.com/ETCHDEV/armada/switch-2026.12.08/devices/nintendo-switch/system_files/usr/share/alsa/ucm2"

# Pinned upstream SHA-256 (Armada tag switch-2026.12.08)
SHA_MAIN="d97640ddcf998e2a380c81bd31d5d991708493941cb096ad532f3ead3da25652"
SHA_HIFI_UPSTREAM="4e8554cac26c08065081756552a69144b01a7d41ea3de208d50437eb4dee21f8"
SHA_CONFD_LINK="708c01509d3d1c913e24bde7ccfbd4c5fc49f7f447adf79e83832d2dae03efed"
# After the safe-volume cap below (x Speaker Playback Volume 35 -> 30)
SHA_HIFI_SAFE="053e219a3d2f627a7df1fb81be3a2c861cb8760cccef8d61e447f5fdf407ec09"

die() {
  echo "Error: $*" >&2
  exit 1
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
  actual="$(sha256_file "$file")"
  if [ "$actual" != "$expected" ]; then
    die "SHA-256 mismatch for $file: expected $expected, got $actual"
  fi
  echo "  OK SHA-256: $actual  $(basename "$file")"
}

download() {
  local url="$1"
  local dest="$2"
  echo "==> Download: $dest"
  curl -fsSL --retry 3 -o "$dest" "$url"
}

need_cmd curl
need_cmd sha256sum
need_cmd sed
need_cmd grep

mkdir -p "$OUT_DIR/Tegra/rt5640" "$OUT_DIR/conf.d/tegra-ape"

echo "==> Armada UCM2 download (pinned tag switch-2026.12.08)"
echo "    Output: $OUT_DIR"

MAIN="$OUT_DIR/Tegra/rt5640/Nintendo-Switch.conf"
HIFI="$OUT_DIR/Tegra/rt5640/Nintendo-Switch-HiFi.conf"
LINK1="$OUT_DIR/conf.d/tegra-ape/Nintendo Switch.conf"
LINK2="$OUT_DIR/conf.d/tegra-ape/Nintendo Switch APE.conf"

download "${BASE_URL}/Tegra/rt5640/Nintendo-Switch.conf" "$MAIN"
check_sha256 "$MAIN" "$SHA_MAIN"

download "${BASE_URL}/Tegra/rt5640/Nintendo-Switch-HiFi.conf" "$HIFI"
check_sha256 "$HIFI" "$SHA_HIFI_UPSTREAM"

# Upstream Git stores the two conf.d/tegra-ape entries as symlink blobs
# (no trailing newline), both pointing to ../../Tegra/rt5640/Nintendo-Switch.conf.
download "${BASE_URL}/conf.d/tegra-ape/Nintendo%20Switch.conf" "$LINK1"
check_sha256 "$LINK1" "$SHA_CONFD_LINK"
download "${BASE_URL}/conf.d/tegra-ape/Nintendo%20Switch%20APE.conf" "$LINK2"
check_sha256 "$LINK2" "$SHA_CONFD_LINK"

# Safe-volume cap: rt5640 out_vol_tlv is -46.50 dB + 1.50 dB * raw (0..39),
# so raw 31 = 0 dB, upstream raw 35 = +6.00 dB (too loud), raw 30 = -1.50 dB.
# Only the EnableSequence default is changed; UCM volume controls remain intact.
echo "==> Apply safe-volume cap: 'x Speaker Playback Volume' 35 -> 30 (+6.00 dB -> -1.50 dB)"
sed -i "s/cset \"name='x Speaker Playback Volume' 35\"/cset \"name='x Speaker Playback Volume' 30\"/" "$HIFI"
[ "$(grep -c "name='x Speaker Playback Volume' 30" "$HIFI")" -eq 1 ] || die "Safe-volume cap did not apply exactly once"
[ "$(grep -c "name='x Speaker Playback Volume' 35" "$HIFI")" -eq 0 ] || die "Unsafe speaker volume still present"
check_sha256 "$HIFI" "$SHA_HIFI_SAFE"

echo
echo "==> Done. Verified files:"
printf '  %s\n' "$MAIN" "$HIFI" "$LINK1" "$LINK2"
echo
echo "Next: scripts/install-audio-ucm.sh <rootfs> (or scripts/build-rootfs.sh)."
echo "Armada UCM2 is documented in docs/audio.md; no proprietary firmware is committed."
