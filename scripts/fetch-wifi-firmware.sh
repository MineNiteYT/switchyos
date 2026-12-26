#!/usr/bin/env bash
set -euo pipefail

# Download and verify BCM4356A3 Wi-Fi/Bluetooth firmware for nintendo,icosa
# (Armada set, documented in docs/wifi.md). No sudo, no device writes.
# Files are stored in downloads/wifi/ (gitignored).

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
OUT_DIR="${REPO_ROOT}/downloads/wifi"

# Pinned upstream sources
LF_REPO="https://git.kernel.org/pub/scm/linux/kernel/git/firmware/linux-firmware.git/plain"
LF_COMMIT="6569e83cfaab540272bc7ae4a28957a00e9f8d1a"
L4T_REPO="https://gitlab.com/api/v4/projects/l4t-community%2Fkernel%2Fl4t-kernel-4.9/repository/files"
L4T_COMMIT="6500d468184d6e5b9e32609cf20716867af75a75"
L4S_REPO="https://gitlab.com/l4t-community/gnu-linux/l4s-pipeline/-/raw"
L4S_COMMIT="d4b5857969f044f421d52cce3143aa31adbd7c0d"
L4S_NVRAM_PATH="switch-l4t-configs/network/switch-wireless-nvram/usr/lib/firmware/brcm/brcmfmac4356A3-pcie.txt"

# Expected SHA-256 (from docs/wifi.md, verified 2026-12-26)
SHA_BIN="ce4ed5a7389634c37c1920b0d70e12c4be17e43cc6f191800240c3aa02e20ca2"
SHA_CLM="8107aa3926c7a4ec35d8a0c508d5b563fa8b0b4a146aa912d6f3b2b4c06c1e4f"
SHA_NVRAM="b9904e46adf3fed5c45f4d490c907ad5729f253a165d2690546d8882cdca6e11"
SHA_HCD_IHEX="3a364c3bd0893acd864e315a581fee27b36f2d5f07d4671f18e96a3bf01e2f66"
SHA_HCD="761a2c26f2bce5b0c4ed6efa8a3dc07e0ccea1dcd284e82cbfdb421907d27cab"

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
  echo "  OK SHA-256: $(basename "$file")"
}

download() {
  local url="$1"
  local dest="$2"
  echo "==> Download: $(basename "$dest")"
  curl -fsSL --retry 3 -o "$dest" "$url"
}

need_cmd curl
need_cmd sha256sum
need_cmd python3

mkdir -p "$OUT_DIR"

echo "==> Wi-Fi/Bluetooth firmware download (Armada set, nintendo,icosa)"
echo "    Output: $OUT_DIR"
echo "    Sources are pinned; SHA-256 is verified for every file."

# 1) Generic BCM4356 PCIe firmware (.bin) from linux-firmware (Cypress)
BIN_FILE="$OUT_DIR/brcmfmac4356-pcie.bin"
download "${LF_REPO}/cypress/cyfmac4356-pcie.bin?id=${LF_COMMIT}" "$BIN_FILE"
check_sha256 "$BIN_FILE" "$SHA_BIN"

# 2) Generic BCM4356 PCIe CLM blob (.clm_blob) from linux-firmware (Cypress)
CLM_FILE="$OUT_DIR/brcmfmac4356-pcie.clm_blob"
download "${LF_REPO}/cypress/cyfmac4356-pcie.clm_blob?id=${LF_COMMIT}" "$CLM_FILE"
check_sha256 "$CLM_FILE" "$SHA_CLM"

# 3) Switch-specific NVRAM from L4S BSP (Armada uses this file)
NVRAM_FILE="$OUT_DIR/brcmfmac4356A3-pcie.txt"
download "${L4S_REPO}/${L4S_COMMIT}/${L4S_NVRAM_PATH}" "$NVRAM_FILE"
check_sha256 "$NVRAM_FILE" "$SHA_NVRAM"

# 4) BCM4356A3 Bluetooth HCD from l4t-kernel-4.9 (Intel HEX), convert to .hcd
HCD_IHEX="$OUT_DIR/BCM4356A3.hcd.ihex"
HCD_FILE="$OUT_DIR/BCM4356A3.hcd"
download "${L4T_REPO}/firmware%2Fbrcm%2FBCM4356A3.hcd.ihex/raw?ref=${L4T_COMMIT}" "$HCD_IHEX"
check_sha256 "$HCD_IHEX" "$SHA_HCD_IHEX"

echo "==> Convert Intel HEX -> HCD: $(basename "$HCD_FILE")"
python3 - "$HCD_IHEX" "$HCD_FILE" <<'PY'
import sys

src, dst = sys.argv[1], sys.argv[2]
mem = {}
base = 0
for line in open(src, encoding="utf-8"):
    line = line.strip()
    if not line.startswith(":"):
        continue
    b = bytes.fromhex(line[1:])
    assert sum(b) & 0xFF == 0, "Intel HEX checksum mismatch"
    n, addr, kind, data = b[0], (b[1] << 8) | b[2], b[3], b[4:4 + b[0]]
    if kind == 0x00:
        for i, x in enumerate(data):
            mem[base + addr + i] = x
    elif kind == 0x04:
        base = ((data[0] << 8) | data[1]) << 16
    elif kind == 0x01:
        break
    # other record types are ignored (not present in this file)
if not mem:
    raise SystemExit("Intel HEX conversion produced no data")
open(dst, "wb").write(bytes(mem.get(i, 0) for i in range(min(mem), max(mem) + 1)))
PY
check_sha256 "$HCD_FILE" "$SHA_HCD"

echo
echo "==> Done. Verified files:"
printf '  %s\n' \
  "$BIN_FILE" \
  "$CLM_FILE" \
  "$NVRAM_FILE" \
  "$HCD_FILE"
echo
echo "Proprietary firmware blobs are NOT committed to git (downloads/ is gitignored)."
echo "See docs/wifi.md for licenses, provenance and UNVERIFIED hardware notes."
