#!/usr/bin/env bash
set -euo pipefail

# Build the isolated K1 GPU-test kernel for Nintendo Switch V1 (tegra210-odin).
# Output goes ONLY to out/kernel-gpu/ and work files ONLY to build/kernel-gpu/.
# It never touches out/kernel/, out/boot/, out/boot-gpu/ or the SWR-ARCH rootfs.
#
# Kernel = pinned l4t-community linux-nx baseline + our 14 JumpLink patches
#          + Armada 0013/0014/0015 (mojyack GM20B nouveau fixes)
#          + CONFIG_SECURITY_LANDLOCK=y
#          + CONFIG_LOCALVERSION="-gpu" (CONFIG_LOCALVERSION_AUTO disabled)
# See docs/gpu.md (stage K1) and docs/boot.md for patch provenance.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="${WORK:-$ROOT/build/kernel-gpu}"
OUT="${OUT:-$ROOT/out/kernel-gpu}"
PATCH_SRC="${PATCH_SRC:-$ROOT/build/kernel/patches-src}"
JOBS="${JOBS:-$(nproc)}"

# Same pinned baseline and patch stack as scripts/build-kernel.sh.
KERNEL_REPO="https://gitlab.com/l4t-community/kernel/linux-nx.git"
KERNEL_COMMIT="07e0c419b9f53fd74c82cf918dab939e45484f73" # nx/v7.4
PATCH_REPO="https://github.com/JumpLink/linux-nx.git"
PATCH_COMMIT="95b2e311b03c361c064c0d557e4f60a7405d20eb" # nx-7.4
PATCH_BASE_EXPECTED="07e0c419b9f53fd74c82cf918dab939e45484f73"

SELECTED_PATCHES=(
  0001-watchdog-tegra-bind-the-tegra210-timer.patch
  0002-soc-tegra-r2p-strip-the-newline-before-the-length-check.patch
  0003-soc-tegra-pmc-skip-the-panic-magic-when-rcm-is-armed.patch
  0004-clk-tegra210-emc-switch-source-when-only-the-index-changes.patch
  0005-drm-tegra-dsi-stop-the-dc-stream-before-panel-commands.patch
  0006-drm-tegra-dsi-bring-up-aids.patch
  0007-drm-tegra-dsi-clear-the-host-trigger-after-a-reply.patch
  0008-drm-tegra-match-output-heads-after-all-clients-init.patch
  0009-drm-tegra-dc-offer-premultiplied-and-opaque-blending.patch
  0012-arm64-dts-tegra210-odin-leave-the-joy-con-detect-lines-free.patch
  0013-drm-panel-nx-dsi-turn-the-display-on-after-the-6.2-inch-init.patch
  0014-drm-panel-nx-dsi-take-the-bootloader-panel-id-on-power-off.patch
  0015-input-joycon-serdev-expose-the-bluetooth-pairing.patch
  0016-arm64-defconfig-nintendo-switch-enable-hid-nintendo.patch
)

# Armada kernel patches, 0013/0014/0015 from release switch-2026.12.08
# (https://github.com/ETCHDEV/armada, branch nintendo-switch,
#  devices/nintendo-switch/kernel/patches/). Upstream source commits:
#   0013 https://github.com/mojyack/linux/commit/f3d7307618648da41de8c74b5e1f8fce31d5e81d
#   0014 https://github.com/mojyack/linux/commit/adccd1c895185dd10b13ecfe7d1beea28523ec81
#   0015 https://github.com/mojyack/linux/commit/8a76ac3be7aab2730460a78cce595f5762184deb
# Self-computed SHA256 of our vendored copies (docs/gpu.md):
ARMADA_GPU_PATCHES=(
  "0013-drm-nouveau-gr-count-the-units-before-answering-GETP.patch 1b6a17ea479ff1ed764476c279b0feb4962030c31c43ca33ce6e448544181a27"
  "0014-drm-nouveau-timer-gm20b-measure-in-kernel-time-in-re.patch 6e128d0acc0289ba1167ba47d540952ea152e5a439c9e991b14f86a47927adc2"
  "0015-drm-nouveau-pmu-gm20b-wait-for-the-PMU-to-finish-set.patch eda8c4aa3d43dd577cc66a4062913f80f02932271a08454743570273d4e8d0c6"
)

export ARCH=arm64
export CROSS_COMPILE="${CROSS_COMPILE:-aarch64-linux-gnu-}"

mkdir -p "$WORK" "$OUT"

if [[ ! -d "$WORK/linux-nx/.git" ]]; then
  git init -q "$WORK/linux-nx"
  git -C "$WORK/linux-nx" remote add origin "$KERNEL_REPO"
fi
if [[ "$(git -C "$WORK/linux-nx" rev-parse -q --verify HEAD^{commit} 2>/dev/null || true)" != "$KERNEL_COMMIT" ]]; then
  git -C "$WORK/linux-nx" fetch --depth 1 origin "$KERNEL_COMMIT"
fi
git -C "$WORK/linux-nx" checkout -q --force --detach "$KERNEL_COMMIT"
git -C "$WORK/linux-nx" reset -q --hard "$KERNEL_COMMIT"
git -C "$WORK/linux-nx" clean -q -fd

if [[ ! -d "$PATCH_SRC/.git" ]]; then
  git clone --branch nx-7.4 "$PATCH_REPO" "$PATCH_SRC"
fi
git -C "$PATCH_SRC" fetch origin nx-7.4 || true
git -C "$PATCH_SRC" cat-file -e "${PATCH_COMMIT}^{commit}" 2>/dev/null || git -C "$PATCH_SRC" fetch --unshallow origin nx-7.4 || true
git -C "$PATCH_SRC" checkout -q --force --detach "$PATCH_COMMIT"
BASE_LINE="$(tr -d '\r' < "$PATCH_SRC/BASE")"
echo "Patch BASE: $BASE_LINE"
echo "$BASE_LINE" | grep -q "$PATCH_BASE_EXPECTED" || { echo "BASE does not match expected commit"; exit 1; }

for p in "${SELECTED_PATCHES[@]}"; do
  f="$PATCH_SRC/patches/$p"
  test -f "$f" || { echo "Patch missing: $p"; exit 1; }
  git -C "$WORK/linux-nx" apply --check "$f"
  git -C "$WORK/linux-nx" apply "$f"
  echo "applied: $p"
done

for entry in "${ARMADA_GPU_PATCHES[@]}"; do
  read -r p expected_sha <<< "$entry"
  f="$ROOT/patches/armada-gpu/$p"
  [[ -f "$f" ]] || { echo "Patch missing: $f"; exit 1; }
  actual_sha="$(sha256sum "$f" | awk '{print $1}')"
  [[ "$actual_sha" == "$expected_sha" ]] || { echo "SHA256 mismatch for $p: $actual_sha"; exit 1; }
  git -C "$WORK/linux-nx" apply --check "$f"
  git -C "$WORK/linux-nx" apply "$f"
  echo "applied (Armada K1): $p [SHA256 $actual_sha]"
done

cd "$WORK/linux-nx"
make nintendo_switch_defconfig
# GPIO_SHARED_PROXY: backlight/DC chain (JumpLink build.sh).
# SECURITY_LANDLOCK: pacman on V1 fails without it (defconfig already lists landlock in CONFIG_LSM).
# LOCALVERSION "-gpu" + LOCALVERSION_AUTO disabled: stable release 7.4.0-rc1-gpu,
# so -gpu modules live in their own /usr/lib/modules/7.4.0-rc1-gpu directory.
./scripts/config --file .config \
  -e GPIO_SHARED_PROXY -e SECURITY_LANDLOCK \
  -d LOCALVERSION_AUTO --set-str LOCALVERSION -gpu
if ! grep -q '^CONFIG_LSM=".*landlock' .config; then
  ./scripts/config --file .config --set-str LSM '"landlock,lockdown,yama,loadpin,safesetid,selinux,smack,tomoyo,apparmor,ipe,bpf"'
fi
make olddefconfig
grep -q '^CONFIG_GPIO_SHARED_PROXY=y$' .config || { echo "CONFIG_GPIO_SHARED_PROXY not set"; exit 1; }
grep -q '^CONFIG_SECURITY_LANDLOCK=y$' .config || { echo "CONFIG_SECURITY_LANDLOCK not set"; exit 1; }
grep -q '^CONFIG_LSM=".*landlock' .config || { echo "landlock not in CONFIG_LSM"; exit 1; }
grep -q '^CONFIG_LOCALVERSION="-gpu"$' .config || { echo "CONFIG_LOCALVERSION not -gpu"; exit 1; }
! grep -q '^CONFIG_LOCALVERSION_AUTO=y$' .config || { echo "CONFIG_LOCALVERSION_AUTO should be disabled"; exit 1; }
grep -q '^CONFIG_DRM_NOUVEAU=y$' .config || { echo "CONFIG_DRM_NOUVEAU not built in"; exit 1; }

make -j"$JOBS" Image dtbs modules
make -j"$JOBS" modules_install INSTALL_MOD_PATH="$WORK/modules"

mkdir -p "$OUT"
cp -v arch/arm64/boot/Image "$OUT/Image"
cp -v arch/arm64/boot/dts/nvidia/tegra210-odin.dtb "$OUT/tegra210-odin.dtb"
cp -v .config "$OUT/config"
KREL="$(make -s kernelrelease)"
[[ "$KREL" == *-gpu* ]] || { echo "Unexpected kernelrelease: $KREL"; exit 1; }
[[ "$KREL" != "7.4.0-rc1-g07e0c419b9f5-dirty" ]] || { echo "Kernelrelease matches the normal build: $KREL"; exit 1; }

tar -C "$WORK/modules" --owner=0 --group=0 --numeric-owner --sort=name -cf "$OUT/modules-${KREL}.tar" lib

# Ready-to-copy GPU-test boot artifacts (never written to out/boot/ or out/boot-gpu/).
mkimage -A arm64 -T kernel -C none -n "switch-arch-${KREL}" \
  -a 0x80200000 -e 0x80200000 -d "$OUT/Image" "$OUT/uImage"
python3 "$ROOT/scripts/mk_nx_dtimg.py" "$OUT/tegra210-odin.dtb" - "$OUT/nx-plat.dtimg"

(
  cd "$OUT"
  sha256sum Image tegra210-odin.dtb config "modules-${KREL}.tar" uImage nx-plat.dtimg > SHA256SUMS
)
printf 'KERNEL_RELEASE=%s\nKERNEL_COMMIT=%s\nPATCH_COMMIT=%s\n' "$KREL" "$KERNEL_COMMIT" "$PATCH_COMMIT" > "$OUT/BUILDINFO"
echo "Done: $OUT (kernelrelease=$KREL)"
