#!/usr/bin/env bash
# Select /opt/mesa-switch for the CURRENT shell session only (no files changed).
#
# Usage (source it, do not execute):
#   source scripts/mesa-switch-env.sh                     # GL driver: nouveau
#   MESA_SWITCH_GL=zink source scripts/mesa-switch-env.sh # GL driver: zink
#
# Start the compositor/session from the same shell, e.g. after stopping
# LightDM: sudo systemctl stop lightdm, then source this file and run
# startplasma-wayland or weston. Nothing here alters the system Mesa.

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  printf 'This script must be sourced: source %s\n' "${BASH_SOURCE[0]}" >&2
  exit 2
fi

MESA_SWITCH_PREFIX="/opt/mesa-switch"
MESA_SWITCH_GL="${MESA_SWITCH_GL:-nouveau}"

case "$MESA_SWITCH_GL" in
  nouveau|zink) ;;
  *)
    printf 'ERROR: MESA_SWITCH_GL must be "nouveau" or "zink", got "%s"\n' \
      "$MESA_SWITCH_GL" >&2
    return 1
    ;;
esac

[[ -d "$MESA_SWITCH_PREFIX/lib" ]] || {
  printf 'ERROR: %s not installed\n' "$MESA_SWITCH_PREFIX" >&2
  return 1
}

# GLX/EGL vendor libraries (libglvnd 1.7.1).
export LD_LIBRARY_PATH="$MESA_SWITCH_PREFIX/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export __GLX_VENDOR_LIBRARY_NAME="switchyos"
export __EGL_VENDOR_LIBRARY_FILENAMES="$MESA_SWITCH_PREFIX/share/glvnd/egl_vendor.d/50_switchyos.json"

# Mesa libgbm (src/gbm/main/backend.c): GBM_BACKEND takes a backend NAME
# ("dri"), GBM_BACKENDS_PATH is the directory searched for <name>_gbm.so.
export GBM_BACKENDS_PATH="$MESA_SWITCH_PREFIX/lib/gbm"
export GBM_BACKEND="dri"

# DRI driver selection: nouveau_dri.so (native nouveau GL) or zink_dri.so
# (GL over NVK Vulkan). Default is nouveau; zink is opt-in.
export LIBGL_DRIVERS_PATH="$MESA_SWITCH_PREFIX/lib/dri"
export MESA_LOADER_DRIVER_OVERRIDE="$MESA_SWITCH_GL"
if [[ "$MESA_SWITCH_GL" == "zink" ]]; then
  export GALLIUM_DRIVER="zink"
else
  unset GALLIUM_DRIVER
fi

# NVK ICD for zink / Vulkan clients (patch 1075 removes the env requirement,
# but keeping it is harmless).
export VK_ICD_FILENAMES="$MESA_SWITCH_PREFIX/share/vulkan/icd.d/nouveau_icd.aarch64.json"
export VK_DRIVER_FILES="$VK_ICD_FILENAMES"
export NVK_I_WANT_A_BROKEN_VULKAN_DRIVER=1

printf 'mesa-switch: %s (GL driver: %s)\n' "$MESA_SWITCH_PREFIX" "$MESA_SWITCH_GL"
