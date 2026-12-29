#!/usr/bin/env bash
# Cross-compile Armada's patched Mesa 26.3.1 for aarch64 into /opt/mesa-switch.
#
# What it does:
#   - verifies and extracts the pinned Mesa 26.3.1 source tarball
#   - SHA256-verifies and strictly applies all 64 Armada/Mojyack Switch patches
#     (any patch failure aborts the build; no patch is skipped or rewritten)
#   - builds a minimal aarch64 sysroot from GPG-verified Arch Linux ARM packages
#     in build/mesa-switch/sysroot/ (no sudo, no host /usr or /opt changes)
#   - cross-compiles with meson/ninja using the host aarch64-linux-gnu toolchain
#   - stages into build/mesa-switch-stage/opt/mesa-switch and packages
#     out/mesa-switch.tar.xz + out/mesa-switch-SHA256SUMS
#
# The system Mesa is never touched. Copy out/mesa-switch.tar.xz to the Switch's
# SWR-ARCH rootfs yourself (see docs/gpu.md §4.6.1).

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DOWNLOADS="$ROOT/downloads/mesa"
BUILD="$ROOT/build/mesa-switch"
SYSROOT="$BUILD/sysroot"
SRC="$BUILD/src"
BUILD_DIR="$BUILD/build"
HOST_CLC_DEPS="$BUILD/host-clc-deps"
STAGE="$ROOT/build/mesa-switch-stage"
PATCH_DIR="$ROOT/patches/armada-mesa"
OUT="$ROOT/out"

MESA_VERSION="26.3.1"
MESA_URL="https://archive.mesa3d.org/mesa-${MESA_VERSION}.tar.xz"
MESA_SHA256="4e4e438eac7b840a9383988cbb7c08dad8041da544b9319fc26d319fa7348961"
ALARM_MIRROR="https://ca.us.mirror.archlinuxarm.org/aarch64"
ALARM_FPR="68B3537F39A313B3E574D06777193F152BDBE6A6"
ALARM_KEYRING="$ROOT/build/rootfs/usr/share/pacman/keyrings/archlinuxarm.gpg"

# Exact versions/architectures from ALARM core.db.tar.gz / extra.db.tar.gz
# (2026-12-28). Format: repo:pkg-version:arch.
ALARM_PACKAGES=(
  core:expat-2.11.0-1:aarch64
  core:libelf-0.197-1:aarch64
  core:zlib-1:1.4-1:aarch64
  core:zstd-1.6.0-1:aarch64
  core:systemd-libs-263-1:aarch64
  extra:libdrm-2.4.134-1:aarch64
  extra:libglvnd-1.7.1-1:aarch64
  extra:libunwind-1.8.3-1:aarch64
  extra:libx11-1.8.14-1:aarch64
  extra:libxau-1.0.12-1:aarch64
  extra:libxcb-1.17.0-1:aarch64
  extra:libxdamage-1.1.7-1:aarch64
  extra:libxdmcp-1.1.5-2:aarch64
  extra:libxext-1.3.7-1:aarch64
  extra:libxfixes-6.0.2-1:aarch64
  extra:libxshmfence-1.3.3-1:aarch64
  extra:libxxf86vm-1.1.7-1:aarch64
  extra:xcb-util-keysyms-0.4.1-5:aarch64
  extra:xorgproto-2026.1-1:any
  extra:wayland-1.26.0-1:aarch64
  extra:wayland-protocols-1.50-1:any
  extra:vulkan-headers-1:1.4.370.0-1:any
  extra:vulkan-icd-loader-1.4.370.0-1:aarch64
  extra:spirv-tools-1:1.4.370.0-1:aarch64
)

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "Missing host tool: $1"; }

for c in curl gpg tar meson ninja patch sha256sum pkg-config file xz cmake \
         llvm-config aarch64-linux-gnu-gcc aarch64-linux-gnu-g++ \
         aarch64-linux-gnu-ar aarch64-linux-gnu-strip \
         rustc cargo bindgen cbindgen wayland-scanner bison flex; do
  need "$c"
done

[[ -f "$ALARM_KEYRING" ]] || die "Missing ALARM keyring: $ALARM_KEYRING (build the rootfs first)"
[[ -f "$PATCH_DIR/SHA256SUMS" ]] || die "Missing $PATCH_DIR/SHA256SUMS"
mapfile -t PATCHES < <(find "$PATCH_DIR" -maxdepth 1 -name '*.patch' | sort)
(( ${#PATCHES[@]} == 64 )) || die "Expected 64 Armada Mesa patches, found ${#PATCHES[@]}"

mkdir -p "$DOWNLOADS" "$BUILD" "$STAGE" "$OUT"

# 1. Verify patches and source archive before touching any work tree.
(
  cd "$PATCH_DIR"
  sha256sum --check --status --strict SHA256SUMS
) || die "Armada Mesa patch SHA256 verification failed"

TARBALL="$DOWNLOADS/mesa-${MESA_VERSION}.tar.xz"
if [[ -f "$TARBALL" ]]; then
  printf '%s  %s\n' "$MESA_SHA256" "$TARBALL" | sha256sum --check --status --strict \
    || die "Cached Mesa tarball has wrong SHA256: $TARBALL"
else
  curl --fail --location --retry 3 "$MESA_URL" -o "$TARBALL"
  printf '%s  %s\n' "$MESA_SHA256" "$TARBALL" | sha256sum --check --status --strict \
    || die "Downloaded Mesa tarball has wrong SHA256"
fi

# 2. Extract pristine source and apply every patch strictly, in numeric order.
rm -rf "$SRC" "$BUILD_DIR"
mkdir -p "$SRC"
tar -xJf "$TARBALL" -C "$SRC" --strip-components=1

# Apply sequentially (one pass only: patch --dry-run does not carry earlier
# patches' edits forward, so a dry-run preflight of a stacked series is invalid).
for p in "${PATCHES[@]}"; do
  if ! patch -d "$SRC" -p1 --fuzz=0 --forward --no-backup-if-mismatch <"$p" \
       >"$BUILD/patch.log" 2>&1; then
    cat "$BUILD/patch.log" >&2
    die "Patch failed: ${p##*/} — aborting, no patches dropped"
  fi
done
printf 'Applied %d Armada Mesa patches cleanly.\n' "${#PATCHES[@]}"

# 3. Minimal aarch64 sysroot from GPG-verified ALARM packages (no sudo).
TMPGPG="$(mktemp -d "$BUILD/gpg.XXXXXX")"
cleanup() { rm -rf "$TMPGPG"; }
trap cleanup EXIT
gpg --homedir "$TMPGPG" --batch --quiet --import "$ALARM_KEYRING"
FPR="$(gpg --homedir "$TMPGPG" --batch --with-colons --fingerprint |
       awk -F: '/^fpr:/{print $10; exit}')"
[[ "$FPR" == "$ALARM_FPR" ]] || die "Unexpected ALARM key fingerprint: $FPR"
printf '%s:6:\n' "$FPR" | gpg --homedir "$TMPGPG" --batch --import-ownertrust

rm -rf "$SYSROOT"
mkdir -p "$SYSROOT/usr/include" "$SYSROOT/usr/lib" "$SYSROOT/usr/share"

TMPPKG="$(mktemp -d "$BUILD/pkg.XXXXXX")"
for spec in "${ALARM_PACKAGES[@]}"; do
  repo="${spec%%:*}"
  rest="${spec#*:}"
  arch="${rest##*:}"
  pkg="${rest%:*}-${arch}.pkg.tar.xz"
  pkg_file="$DOWNLOADS/$pkg"
  if [[ ! -f "$pkg_file" ]]; then
    curl --fail --location --retry 3 "$ALARM_MIRROR/$repo/$pkg" -o "$pkg_file"
  fi
  gpg --homedir "$TMPGPG" --batch --verify "$pkg_file.sig" "$pkg_file" 2>/dev/null \
    || { curl --fail --location --retry 3 "$ALARM_MIRROR/$repo/$pkg.sig" -o "$pkg_file.sig"
         gpg --homedir "$TMPGPG" --batch --verify "$pkg_file.sig" "$pkg_file" 2>/dev/null \
           || die "GPG verification failed for $pkg"; }
  rm -rf "$TMPPKG"
  mkdir -p "$TMPPKG"
  tar -xJf "$pkg_file" -C "$TMPPKG"
  for sub in include lib share; do
    [[ -d "$TMPPKG/usr/$sub" ]] || continue
    cp -a "$TMPPKG/usr/$sub/." "$SYSROOT/usr/$sub/"
  done
  printf 'sysroot: %s\n' "$pkg"
done
rm -rf "$TMPPKG"
printf 'Built aarch64 sysroot: %s\n' "$SYSROOT"

# 3b. NVK in Mesa 26.3.1 requires mesa-clc (a build-time native tool that
# links LLVM + LLVMSPIRVLib + SPIRV-Tools). Build LLVMSPIRVLib locally into
# build/mesa-switch/host-clc-deps if the host does not provide it (no sudo).
if [[ ! -f "$HOST_CLC_DEPS/lib/pkgconfig/LLVMSPIRVLib.pc" ]]; then
  TRANS_VER="23.1.4"
  TRANS_URL="https://github.com/KhronosGroup/SPIRV-LLVM-Translator/archive/refs/tags/v${TRANS_VER}.tar.gz"
  TRANS_TAR="$DOWNLOADS/SPIRV-LLVM-Translator-${TRANS_VER}.tar.gz"
  [[ -f "$TRANS_TAR" ]] || curl --fail --location --retry 3 "$TRANS_URL" -o "$TRANS_TAR"
  rm -rf "$BUILD/translator"
  mkdir -p "$BUILD/translator"
  tar -xzf "$TRANS_TAR" -C "$BUILD/translator"
  HEADERS_COMMIT="$(cat "$BUILD/translator/SPIRV-LLVM-Translator-${TRANS_VER}/spirv-headers-tag.conf")"
  HEADERS_TAR="$DOWNLOADS/SPIRV-Headers-${HEADERS_COMMIT}.tar.gz"
  [[ -f "$HEADERS_TAR" ]] || curl --fail --location --retry 3 \
    "https://github.com/KhronosGroup/SPIRV-Headers/archive/${HEADERS_COMMIT}.tar.gz" -o "$HEADERS_TAR"
  tar -xzf "$HEADERS_TAR" -C "$BUILD/translator"
  cmake -S "$BUILD/translator/SPIRV-LLVM-Translator-${TRANS_VER}" \
    -B "$BUILD/translator/build" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$HOST_CLC_DEPS" \
    -DLLVM_CONFIG="$(command -v llvm-config)" \
    -DLLVM_EXTERNAL_SPIRV_HEADERS_SOURCE_DIR="$BUILD/translator/SPIRV-Headers-${HEADERS_COMMIT}" \
    -DBUILD_SHARED_LIBS=ON -DLLVM_SPIRV_INCLUDE_TESTS=OFF \
    -DLLVM_SPIRV_ENABLE_LIBSPIRV_DIS=OFF -DCMAKE_POSITION_INDEPENDENT_CODE=ON
  cmake --build "$BUILD/translator/build"
  cmake --install "$BUILD/translator/build"
fi
[[ -f "$HOST_CLC_DEPS/lib/pkgconfig/LLVMSPIRVLib.pc" ]] || die "LLVMSPIRVLib build failed"

# 3c. Build native (x86_64) mesa_clc and vtn_bindgen2 from the same patched
# Mesa source. NVK's build-time SPIR-V builtins need these tools; -Dmesa-clc=system
# lets the aarch64 cross build use them without cross-linking host LLVM/clang.
CLC_BIN="$BUILD/clc-native-bin"
if [[ ! -x "$CLC_BIN/mesa_clc" || ! -x "$CLC_BIN/vtn_bindgen2" ]]; then
  rm -rf "$BUILD/clc-native" "$BUILD/clc-native-stage" "$CLC_BIN"
  PKG_CONFIG_LIBDIR="$HOST_CLC_DEPS/lib/pkgconfig:/usr/lib/pkgconfig:/usr/share/pkgconfig" \
  PKG_CONFIG_SYSROOT_DIR="" \
  LD_LIBRARY_PATH="$HOST_CLC_DEPS/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" \
    meson setup "$BUILD/clc-native" "$SRC" --buildtype release \
      --prefix=/opt/mesa-clc-native \
      -Dgallium-drivers= -Dvulkan-drivers= -Dplatforms= \
      -Dglx=disabled -Degl=disabled -Dgbm=disabled \
      -Dllvm=enabled -Dmesa-clc=enabled -Dinstall-mesa-clc=true -Dtools=
  PKG_CONFIG_LIBDIR="$HOST_CLC_DEPS/lib/pkgconfig:/usr/lib/pkgconfig:/usr/share/pkgconfig" \
  LD_LIBRARY_PATH="$HOST_CLC_DEPS/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" \
    ninja -C "$BUILD/clc-native"
  DESTDIR="$BUILD/clc-native-stage" ninja -C "$BUILD/clc-native" install
  mkdir -p "$CLC_BIN"
  cp -a "$BUILD/clc-native-stage/opt/mesa-clc-native/bin/." "$CLC_BIN/"
fi
[[ -x "$CLC_BIN/mesa_clc" && -x "$CLC_BIN/vtn_bindgen2" ]] || die "Native mesa-clc tools build failed"

# 4. Meson cross/native files. No sys_root= in the cross file: Debian's
#    cross-libc linker script uses absolute /lib/... paths that would break
#    under --sysroot. Instead pkg-config supplies the sysroot include/lib dirs.
CROSS_FILE="$BUILD/aarch64.ini"
NATIVE_FILE="$BUILD/native.ini"
BINDGEN="$(command -v bindgen)"
CBINDGEN="$(command -v cbindgen)"
WAYLAND_SCANNER="$(command -v wayland-scanner)"
cat >"$CROSS_FILE" <<EOF
[binaries]
c = 'aarch64-linux-gnu-gcc'
cpp = 'aarch64-linux-gnu-g++'
ar = 'aarch64-linux-gnu-ar'
strip = 'aarch64-linux-gnu-strip'
pkg-config = 'pkg-config'
rust = ['rustc', '--target=aarch64-unknown-linux-gnu']
rustc = ['rustc', '--target=aarch64-unknown-linux-gnu']
cargo = 'cargo'
bindgen = '${BINDGEN}'
wayland-scanner = '${WAYLAND_SCANNER}'

[properties]
pkg_config_libdir = ['${SYSROOT}/usr/lib/pkgconfig', '${SYSROOT}/usr/share/pkgconfig', '/usr/lib/pkgconfig', '/usr/share/pkgconfig']

[built-in options]
c_args = ['-I${SYSROOT}/usr/include']
cpp_args = ['-I${SYSROOT}/usr/include']
c_link_args = ['-L${SYSROOT}/usr/lib']
cpp_link_args = ['-L${SYSROOT}/usr/lib']

[host_machine]
system = 'linux'
cpu_family = 'aarch64'
cpu = 'aarch64'
endian = 'little'
EOF
cat >"$NATIVE_FILE" <<EOF
[binaries]
wayland-scanner = '${WAYLAND_SCANNER}'
pkg-config = 'pkg-config'
mesa_clc = '${CLC_BIN}/mesa_clc'
vtn_bindgen2 = '${CLC_BIN}/vtn_bindgen2'
cbindgen = '${CBINDGEN}'
EOF

export PKG_CONFIG_SYSROOT_DIR="$SYSROOT"
# Native/build-machine deps (LLVMSPIRVLib for mesa_clc) + target sysroot deps.
export PKG_CONFIG_LIBDIR="$HOST_CLC_DEPS/lib/pkgconfig:$SYSROOT/usr/lib/pkgconfig:$SYSROOT/usr/share/pkgconfig"
export PKG_CONFIG_PATH=""
export LD_LIBRARY_PATH="$HOST_CLC_DEPS/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export LIBCLANG_PATH="/usr/lib"
export BINDGEN_EXTRA_CLANG_ARGS="--target=aarch64-unknown-linux-gnu -I${SYSROOT}/usr/include"
export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU_LINKER=aarch64-linux-gnu-gcc
export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU_AR=aarch64-linux-gnu-ar

rm -rf "$BUILD_DIR"
meson setup "$BUILD_DIR" "$SRC" \
  --cross-file "$CROSS_FILE" --native-file "$NATIVE_FILE" \
  --buildtype release \
  --prefix=/opt/mesa-switch --libdir=lib \
  -Dgallium-drivers=nouveau,tegra,zink \
  -Dvulkan-drivers=nouveau \
  -Dplatforms=x11,wayland \
  -Dglx=dri -Degl=enabled -Dgbm=enabled \
  -Dglvnd=enabled -Dglvnd-vendor-name=switchyos \
  -Dllvm=disabled -Dmesa-clc=system -Dteflon=false \
  -Dvideo-codecs= -Dgallium-va=disabled -Dlmsensors=disabled \
  -Dvalgrind=disabled -Dlibunwind=disabled \
  -Ddisplay-info=disabled -Dgles1=disabled -Dgles2=enabled \
  -Dgallium-extra-hud=false -Dxlib-lease=disabled \
  -Dvulkan-layers= -Dtools=

ninja -C "$BUILD_DIR"

rm -rf "$STAGE"
DESTDIR="$STAGE" ninja -C "$BUILD_DIR" install

# 5. Verify staged install is complete and purely aarch64.
STAGED="$STAGE/opt/mesa-switch"
for f in \
  lib/libEGL_switchyos.so.0 lib/libGLX_switchyos.so.0 \
  lib/libgbm.so.1 lib/gbm/dri_gbm.so \
  lib/dri/nouveau_dri.so lib/dri/tegra_dri.so lib/dri/zink_dri.so \
  lib/libvulkan_nouveau.so \
  share/glvnd/egl_vendor.d/50_switchyos.json \
  share/vulkan/icd.d/nouveau_icd.aarch64.json; do
  [[ -e "$STAGED/$f" ]] || die "Missing expected staged file: $f"
done
while IFS= read -r -d '' so; do
  file "$so" | grep -q 'ARM aarch64' || die "Not an aarch64 ELF: $so"
done < <(find "$STAGED" -type f \( -name '*.so*' -o -name '*_gbm.so' \) -print0)

TAR="$OUT/mesa-switch.tar.xz"
rm -f "$TAR" "$OUT/mesa-switch-SHA256SUMS"
tar -cJf "$TAR" -C "$STAGE" opt/mesa-switch
sha256sum "$TAR" >"$OUT/mesa-switch-SHA256SUMS"
printf 'Staged: %s\nPackage: %s\n' "$STAGED" "$TAR"
cat "$OUT/mesa-switch-SHA256SUMS"
