# GM20B GPU investigation (Switch V1 / Erista)

Research-only document. No build scripts, boot files or images were changed for
this investigation. All findings are from upstream source inspection unless
marked as reported by hardware testing.

## 1. Observed state on V1 (reported 2026-12-27, GPU test entry)

Using the isolated `[SwitchyOS GPU test]` entry (`boot_prefixes=/switchroot/arch-gpu/`,
nouveau enabled, `loglevel=8`, 15 GM20B firmware files in `boot-gpu/initramfs`):

- **Weston on zink + NVK works** with
  `NVK_I_WANT_A_BROKEN_VULKAN_DRIVER=1` (GM20B).
- **KDE Plasma Wayland** (`kwin_wayland`) starts, then nouveau logs
  `fifo: fault READ ... reason PTE` for `kwin_wayland`, followed by
  `channel killed`; KWin hangs.
- **Xorg and Weston segfault in `libgallium`** when using the `tegra` GL driver.
- **Stage K1 hardware test (2026-12-28):** with kernel `7.4.0-rc1-gpu+`
  (baseline + 14 JumpLink patches + Armada `0013`/`0014`/`0015` +
  `CONFIG_SECURITY_LANDLOCK=y`), `kwin_wayland` still produces the same
  `fifo: fault READ ... reason PTE` (followed by `channel killed`). K1 does
  **not** fix the PTE fault; Armada's GRAPH_UNITS, GM20B PTIMER and PMU-WPR
  fixes are not sufficient on V1.

Interpretation (hypothesis, **UNVERIFIED**): two distinct failure domains are
visible. The `libgallium`/`tegra` segfault is a user-space Mesa bug matching
Armada's `1001`–`1010` `t210-tegra-*` series (1001 explicitly fixes a NULL
function-pointer jump in `tegra` when creating any GL context on top of
`nouveau`). The `fifo: fault READ ... reason PTE` / `channel killed` under
KWin is a GPU virtual-address/MMU or channel-submission fault in the
nouveau + kernel stack (see sections 2–3).

Known firmware status: `boot/mkinitcpio-gpu.conf` lists 15 GM20B files,
including `gr/sw_method_init.bin`. In `build/rootfs` this file is a symlink
`nvidia/gm20b/gr/sw_method_init.bin -> ../../gm200/gr/sw_method_init.bin`
whose SHA-256 was verified as
`6372e2f6f547d7bd086beb066ce46ac379795f95c38eeeedd9e13c7b32515b24`
(Armada's value). The stale comment in `boot/mkinitcpio-gpu.conf` saying it is
missing is **UNVERIFIED/outdated** for the current `build/rootfs`.

## 2. Does Armada ship a patched Mesa for Tegra X1?

**Yes.** Armada's Nintendo Switch port builds a Switch-specific Mesa with 64
patches applied on top of its regular Mesa build.

Sources (all pinned in the Armada repo `https://github.com/ETCHDEV/armada`,
branch `nintendo-switch`, release `switch-2026.12.08`):

- Base Mesa: `packages/mesa/BASE.env` → `SRPM=mesa-26.3.1-1.fc46`,
  `VERSION=26.3.1`, `SOURCE_URL=https://archive.mesa3d.org/mesa-26.3.1.tar.xz`,
  `SOURCE_SHA256=4e4e438eac7b840a9383988cbb7c08dad8041da544b9319fc26d319fa7348961`.
  `packages/mesa/build.sh` builds the subpackages
  `mesa-filesystem mesa-libgbm mesa-dri-drivers mesa-vulkan-drivers mesa-libGL mesa-libEGL`
  for `fc44.armada`; `devices/nintendo-switch/build-packages.sh` stages the
  Switch patches and rebuilds `mesa` with `ARMADA_MARCH_OVERRIDE="-march=armv8-a+crc -mtune=cortex-a57"`.
- Patch list and per-patch upstream commit URLs:
  `devices/nintendo-switch/packages/mesa/PATCHES.md` and
  `devices/nintendo-switch/packages/mesa/patches/`.
- Provenance: from **mojyack's `t210-develop` branch**
  (`https://gitlab.freedesktop.org/mojyack/mesa/-/commits/t210-develop`),
  rebased on Mesa 26.3.1. Deliberately excluded: the GL compiler patches and
  two texture-compression patches, which garbled rendering on the Switch OLED.

### 2.1 Patch families (64 files, numbered 1001–1075 with gaps)

Each patch has a pinned `gitlab.freedesktop.org/mojyack/mesa/-/commit/<sha>`
URL in `PATCHES.md`; the numbered list below uses the local filenames there.

- **`1001`–`1010` (10 patches) — `t210-tegra-*` gallium wrapper fixes.**
  Directly relevant to the reported `libgallium` segfault with the `tegra`
  driver. `1001` ("tegra: leave optional hooks NULL when the GPU driver does")
  states that creating *any* GL context on top of tegra+nouveau segfaults via a
  NULL `nouveau` hook (`st_install_device_reset_callback` → `eglCreateContext`).
  Others unwrap resources behind de-pointerized `pipe_sampler_view` (`1002`,
  `1003`, `1006`, `1007`, `1008`), forward scissor/patch-vertex state (`1004`,
  `1005`), gate modifier queries (`1009`), and close both device descriptors
  (`1010`).
- **`1011`–`1026`, `1031`, `1034`–`1050`, `1059`, `1064`, `1072`, `1073` —
  `nouveau` / `nvc0` / `nv50` Gallium GL.** Includes channel and submit-path
  changes relevant to FIFO faults and `channel killed`:
  - `1011` nouveau: apply the plane offset of an imported dma-buf (wrong
    offsets on imported buffers → bad GPU addresses).
  - `1034` winsys: let pushbufs on different channels run in submission order;
    `1035` nvc0: give each context its own channel (fixes stale hardware state,
    TIC/TSC and code-heap reuse while another context's commands are pending).
  - `1036` kick the pushbuf once per flush; `1037` write GPU L2 back before the
    fence reports; `1038`/`1042`/`1043` write-combined mappings and
    `NOUVEAU_GEM_DOMAIN_WC`; `1039` recycle buffer objects; `1040` do not submit
    empty pushbufs; `1041` grow pushbuf/scratch rings; `1044` fail the work of a
    pushbuf the kernel rejected (previously discarded batches counted as
    signalled); `1045` submit through `VM_BIND`/`EXEC` on nvc0 with a
    `util_vma_heap` GPU VA space below `1 << 39`; `1046` check scratch space
    without overflowing.
  - `1015` keep compute resources fenced; `1026` invalidate texture cache
    after CPU writes; `1031` do not compress shared resources without VRAM;
    `1064` read graph units after creating a 3D context; `1072` clear stale
    per-instance vertex attributes; `1073` Gallium u-inlines compare buffer
    kind.
  - `1012`–`1014`, `1016`–`1025`, `1047`–`1050`, `1059`: bufctx bin resets,
    vertex buffer bits, timestamps, blits/MSAA resolves, depth/stencil,
    texture cache, MME zeroing, tiled caching, warp watermarks, anisotropic
    samplers.
- **`1027`–`1030`, `1060`–`1063` (8 patches) — NIR / `nak` shader compiler**
  (`nv50-ir-nir`, `nv50-ir-ra`, `nak` pre-Volta L1 bypass, SM50 opcode and
  scheduler fixes). `1060` ("nak: bypass L1 for device-scope strong loads on
  pre-Volta") is memory-ordering related.
- **`1065`–`1067`, `1069`–`1071`, `1074`, `1075` (10 patches) — NVK / Vulkan WSI**:
  - `1065` only advertise FP64 atomic add on Volta; `1066` enable colour and
    depth compression on GM20B (64 KiB comptag pages, `NVK_DEBUG` flags);
    `1067` zero-bandwidth clear table on pre-Turing (`NVK_DEBUG=no_zbc`,
    `no_compression`, `gart`, `coherent`); `1069` uniform buffers in constant
    buffers on pre-Turing; `1074` share heap usage between physical devices of
    the same GPU.
  - `1070` Vulkan WSI Wayland: ask the driver whether it can present on the
    compositor's device (SoC kmsro-style split display/GPU DRM devices);
    `1071` NVK: allow presenting on the SoC's display device on Tegra.
  - `1075` "NOUPSTREAM: nvk: load on Tegra GM20B without
    `NVK_I_WANT_A_BROKEN_VULKAN_DRIVER`": splits "allowed to load" from
    "conformant"; still prints the non-conformance warning.

### 2.2 Which GL / Vulkan driver and environment variables Armada uses

Armada's README states: **Mesa NVK (Vulkan) and nouveau (OpenGL) on the Tegra
X1 GPU**, with no software-rendering fallback. Vulkan gamescope/Steam use NVK;
KDE Plasma / KWin Wayland use Mesa EGL/GL on the nouveau (and `tegra`-wrapped)
Gallium path; a compositor using zink runs GL translated onto NVK.

Environment variables documented in Armada's Switch files and patches:

| Variable | Where | Meaning |
| --- | --- | --- |
| `NVK_I_WANT_A_BROKEN_VULKAN_DRIVER=1` | `devices/nintendo-switch/system_files/usr/lib/environment.d/60-armada-switch-nvk.conf` and `.../usr/lib/systemd/system.conf.d/60-armada-switch-nvk.conf` | Required by unpatched NVK to expose GM20B (Tegra device); Armada sets it system-wide. With patch `1075` this gate is removed for GM20B. |
| `NOUVEAU_VM_BIND=0/1` | Mesa patch `1045` | Overrides the default (on for SoCs) of `VM_BIND`/`EXEC` submission vs `GEM_PUSHBUF`. Only exists with patched Mesa. |
| `NVK_DEBUG=gart`, `coherent`, `no_compression`, `no_zbc` | Mesa patches `1066`, `1067` | Debug switches for NVK memory/compression paths (only with patched Mesa); `no_compression`/`no_zbc` are useful to bisect compression-related PTE faults. |

Armada's `boot.txt` (line 544) also passes `firmware_class.path=/lib/firmware`
and `access=m2`; our `boot-gpu.cmd` does not set `firmware_class.path` (rootfs
`/lib` is a symlink to `/usr/lib`, so paths resolve, but this is a difference
worth noting).

Armada's README and `KNOWN-ISSUES.md` explicitly state the port was **tested
only on Switch OLED (T210B01 / `tegra210b01-fric`)**; V1, V2 and Lite are
untested. **UNVERIFIED**: whether Armada's Mesa/KWin stack works on V1.

## 3. Kernel patches that could affect GPU page faults

### 3.1 Armada kernel patches (`devices/nintendo-switch/kernel/PATCHES.md`)

Applied on switchroot Linux-NX `nx/v7.4` (pinned commit in that repo), 21
patches total; `source` is an upstream commit URL or `armada` (original work).
The nouveau/PMC/SMMU-relevant ones are `0008` and `0010`–`0016`:

| Patch | Upstream commit (`github.com/mojyack/linux`) | Possible effect on `fifo: fault READ ... reason PTE` / `channel killed` |
| --- | --- | --- |
| `0008-iommu-tegra-smmu-Restore-SMMU-state-after-SC7.patch` | `255378a33387fd9da6ee6f0759c8b3ab84192cc4` | After SC7 the GPU SMMU ASID (`MC_SMMU_GPUB_ASID`) is lost and IOVAs go out as physical addresses, producing memory-controller/fault floods. Relevant **only after deep sleep/resume**, not for a cold-boot KWin hang. |
| `0010-soc-tegra-pmc-Add-a-helper-to-set-the-GPU-clamp.patch` | `eee6f2ff5f4631203ce8608f342d5845bd6a9a5e` | Adds `tegra_pmc_gpu_set_clamping()` for Tegra124/210; nouveau releases the GPU clamp on power-up on V1 (no PMC power partition) and had no way to re-apply it on power-down. Bad clamp/power sequencing can leave the GPU in an invalid state on re-power-up. |
| `0011-drm-nouveau-gk20a_devfreq-take-a-pointer-in-the-gk20.patch` | `fefee627b0c518111edbd933b658ca6c4b1e1d9e` | Compile-only fix for a `!CONFIG_PM_DEVFREQ` stub; **no runtime effect** on our config. |
| `0012-drm-nouveau-device-drop-a-client-s-device-reference-.patch` | `e01d9984cd3922392e5be2d1229d4055b02d40b9` | Fixes double refcount drop after a failed `nvkm_device_init()` (e.g. failed resume): refcount reaches -1, next client's init takes it to 0 without initialising hardware, first submission times out. Relevant after a failed power/resume, not a clean first boot. |
| `0013-drm-nouveau-gr-count-the-units-before-answering-GETP.patch` | `f3d7307618648da41de8c74b5e1f8fce31d5e81d` | **Highly relevant to NVK.** `NOUVEAU_GETPARAM_GRAPH_UNITS` used to return 0 GPC/TPC/ROP counts until a 3D/compute object was created; NVK reads it first and sized shader local memory for 0 TPCs ("Error allocating TLS area: -22" on GM20B). Wrong TLS/local-memory sizing can produce invalid GPU addresses/faults once a compositor allocates shader state. Runs `gf100_gr_oneinit()` from `nvkm_gr_units()`. |
| `0014-drm-nouveau-timer-gm20b-measure-in-kernel-time-in-re.patch` | `adccd1c895185dd10b13ecfe7d1beea28523ec81` | **Highly relevant to timeouts/channel kills.** GM20B PTIMER gets 19.2 MHz `clk_m` instead of 31.25 MHz and lacks the scaling registers; nvkm timeouts run 1.6276× slow (2000 ms = 3.26 s wall time, 10 s runlist timeout = 16.3 s). Scales `nvkm_timer_read()` by `625/384` (and alarm/time by `384/625`). Affects interpretation of every FIFO/runlist/channel-kill timeout. |
| `0015-drm-nouveau-pmu-gm20b-wait-for-the-PMU-to-finish-set.patch` | `8a76ac3be7aab2730460a78cce595f5762184deb` | **Highly relevant to compositor-triggered GPU death.** Restores the wait on `pmu->wpr_ready`: without it the PMU's `INIT_WPR_REGION` races runlist commit 2 (~1 in 3 boots), leaving `RUNLIST_PENDING` stuck and later showing up as `gf100_gr_fecs_bind_pointer` and `gf100_ltc_flush` timeouts once a compositor starts using the GPU. 28 clean boots after the fix vs 12 hangs in 43 before. |
| `0016-drm-nouveau-tegra-suspend-and-resume-the-GPU-across-.patch` | `22eaccdac98243ed4d406336e8bb7449aa3a8de5` | Runs `nouveau_do_suspend()`/`nouveau_do_resume()` from the Tegra platform PM ops (nvkm device fini/init, channels off/on the runlist). Relevant to suspend/resume; large (25 KB) and not needed to test a cold-boot compositor fault. |

Other Armada patches (`0001` USB device mode, `0002` LSE emulation, `0003` fan,
`0004` right Joy-Con, `0005`–`0006` PMC wake, `0007` DFLL, `0009` PLL,
`0017` SD DDR200, `0018`–`0020` Bluetooth, `0021` ICM-42607P IMU) are not
nouveau GPU fixes; `0002` (LSE emulation) is irrelevant to GM20B MMU faults.

### 3.2 JumpLink patches (our baseline)

From `https://github.com/JumpLink/linux-nx`, branch `nx-7.4`, head
`95b2e311b03c361c064c0d557e4f60a7405d20eb` (local copies in
`build/kernel/patches-src/patches/`). Only two nouveau patches exist and
**neither currently applied**:

- `0010-drm-nouveau-pmu-gm20b-log-the-falcon-state-on-halt.patch`
  (by `phone-bench`, no upstream commit): **debug-only**. Logs Falcon
  `cpuctl`/`mbox`/`os`/`exterr` registers and a PC trace on PMU `HALT`;
  helps diagnose the ~1-in-5 cold-boot PMU HALT, but does not change GPU
  behaviour or PTE faults.
- `0011-drm-nouveau-pmu-gm20b-pass-the-pmu-clock-rate.patch` (by
  `phone-bench`, no upstream commit): passes `clk_get_rate(clk_pwr)` (204 MHz)
  in `args.freq_hz` to the GM20B PMU RTOS, where nouveau left it zero.
  Candidate for the intermittent PMU HALT at probe; **indirect** effect on
  later FIFO faults at best, and **UNVERIFIED** on V1.

Our current kernel has neither `0010`/`0011` nor Armada's `0013`/`0014`/`0015`
(nor `0010`/`0012`/`0016`). `CONFIG_DRM_NOUVEAU=y` is built in, so
`nouveau.modeset=0` in the working `boot/boot.cmd` remains the only disable
mechanism.

## 4. Test plan — GPU test entry only

### 4.1 Isolation rules (must not be violated)

- **Allowed to change:** `boot/hekate-ipl-arch.ini` (`[SwitchyOS GPU test]` block
  only), `boot/boot-gpu.cmd` → `out/boot-gpu/boot.scr`,
  `boot/mkinitcpio-gpu.conf` → `out/boot-gpu/initramfs` (via
  `sudo bash scripts/rebuild-initramfs.sh --gpu`), an optional alternate kernel
  placed **only** in SD `/switchroot/arch-gpu/uImage`, and test files under SD
  `/switchroot/arch-gpu/`.
- **Never touch:** `[SwitchyOS]` in `hekate_ipl.ini`, `boot/boot.cmd`,
  `boot/mkinitcpio.conf`, `scripts/build-rootfs.sh`, `scripts/build-kernel.sh`,
  `out/boot/*`, `out/kernel/*`, `out/switch-arch-rootfs.ext4`, SD
  `/switchroot/arch/*`, or the `SWR-ARCH` ext4 root filesystem contents.
- Both entries boot the same `id=SWR-ARCH` rootfs. Therefore **all user-space
  test variables are set per command over SSH** (no `/etc/environment.d` or
  `/etc/lightdm` edits), so the working `[SwitchyOS]` entry is unaffected.
- If a patched Mesa is ever tested, put the extra `.so` files under
  `/switchroot/arch-gpu/mesa-test/` and activate them only for the test command
  via `LD_LIBRARY_PATH`; do not replace system Mesa packages.

### 4.2 Stage 0 — baseline capture (no changes)

1. Boot `[SwitchyOS GPU test]`, log in over SSH.
2. Record:
   ```bash
   dmesg > /tmp/gpu-baseline-dmesg.txt
   vulkaninfo --summary | tee /tmp/gpu-vulkaninfo.txt
   MESA_LOADER_DRIVER_OVERRIDE=nouveau glxinfo -B | tee /tmp/gpu-glx-nouveau.txt
   MESA_LOADER_DRIVER_OVERRIDE=tegra  glxinfo -B | tee /tmp/gpu-glx-tegra.txt
   sha256sum /usr/lib/firmware/nvidia/gm20b/gr/sw_method_init.bin
   ```
   Expected hash: `6372e2f6f547d7bd086beb066ce46ac379795f95c38eeeedd9e13c7b32515b24`.
3. Reproduce the KWin fault and save the exact nouveau log lines: channel ID,
   fault address, `reason PTE`, `channel killed` timestamp relative to boot.
   After a hang, force reboot and read
   `mount -t pstore pstore /sys/fs/pstore; cat /sys/fs/pstore/console-ramoops-*`
   (pstore survival across forced reboot on V1 is **UNVERIFIED**). If pstore is
   empty, set `uart_port=1` **in `[SwitchyOS GPU test]` only** and capture the
   serial console (`console=ttyS0,115200,8n1`, right Joy-Con rail).

### 4.3 Stage 1 — user-space driver isolation (env vars only, current kernel)

Run each case in a fresh session; kill the previous compositor before starting
the next. Keep `NVK_I_WANT_A_BROKEN_VULKAN_DRIVER=1` where NVK is involved.

| Case | Command / env | What it separates |
| --- | --- | --- |
| A (known working) | `NVK_I_WANT_A_BROKEN_VULKAN_DRIVER=1 GALLIUM_DRIVER=zink weston --backend=drm-backend.so` | zink+NVK baseline |
| B | `NVK_I_WANT_A_BROKEN_VULKAN_DRIVER=1 MESA_LOADER_DRIVER_OVERRIDE=nouveau weston --backend=drm-backend.so` | native nouveau GL without zink; if this shows the PTE fault, the bug is below zink |
| C | `MESA_LOADER_DRIVER_OVERRIDE=tegra weston --backend=drm-backend.so` | reproduces the `libgallium` segfault; capture a backtrace (`coredumpctl debug` or `gdb`) |
| D | `LIBGL_ALWAYS_SOFTWARE=1` + `kwin_wayland` (minimal Wayland session) | if KWin no longer faults, the trigger is KWin's GL/nouveau submission, not Wayland/KMS |
| E (only with patched Mesa) | `NOUVEAU_VM_BIND=0` vs `1`, `NVK_DEBUG=no_compression,no_zbc` | separates `VM_BIND`/`EXEC` from `GEM_PUSHBUF` and NVK compression/ZBC paths |

On unpatched Mesa, case E variables are ignored (**UNVERIFIED** whether
`NOUVEAU_VM_BIND` exists in the Mesa currently installed on the Switch).

### 4.4 Stage 2 — kernel patch bisection (GPU-test kernel only)

Build alternate kernel image(s) with the additional patches, and copy the
resulting `uImage` **only** to SD `/switchroot/arch-gpu/uImage`. Keep the
current working `uImage` in `/switchroot/arch/uImage` untouched. Reuse the
existing `out/boot-gpu/boot.scr`; **regenerate the `--gpu` initramfs** whenever
the kernel release changes, because `mkinitcpio -k <KREL>` pulls modules from
`/usr/lib/modules/<KREL>` and `brcmfmac` is a module (without matching modules
there is no Wi-Fi/SSH after boot).

Ordered candidates, one variable at a time:

1. **K0:** current kernel — baseline reproduces the KWin PTE fault.
2. **K1 (implemented, see 4.4.1):** baseline + current 14 JumpLink patches +
   Armada `0013` + `0014` + `0015` in that order + `CONFIG_SECURITY_LANDLOCK=y`.
   - `0013` fixes NVK's 0-TPC GRAPH_UNITS/TLS sizing (directly relevant to
     NVK as first GPU client).
   - `0014` fixes the 1.6276× slow PTIMER so FIFO/runlist/channel-kill timeouts
     mean what the logs say.
   - `0015` fixes the PMU WPR race that manifests as FECS/LTC timeouts once a
     compositor starts.
3. **K2 (only if K1 still faults):** K1 + Armada `0010` (GPU clamp) +
   `0012` (device refcount) — relevant if the fault follows a power-down or
   failed resume.
4. **K3 (only if `pmu: ... halt` appears):** K1 + JumpLink `0011` (PMU clock
   204 MHz); add JumpLink `0010` for Falcon HALT diagnostics. `0010` is
   debug-only.
5. **K4 (last resort only):** full Armada 21-patch stack — **not recommended**,
   because it also changes USB gadget, LSE emulation, fan, Joy-Con, SD DDR200,
   Bluetooth and IMU behaviour and was tested on OLED only.
6. If suspend/resume is being tested at all, add Armada `0016` and `0008`
   (SMMU ASID restore after SC7) to the GPU-test kernel; otherwise skip them.

For each candidate: at least one cold boot, then `dmesg` + baseline commands +
Weston case A/B and the KWin repro; record whether `reason PTE` / `channel
killed` appears. K1 is expected to be sufficient for the `tegra`/`libgallium`
crash? **No** — that specific crash is user-space Mesa (`1001`), so Stage 1
case C should still segfault on unpatched Mesa even with K1.

#### 4.4.1 Stage K1 implementation (built, 2026-12-28)

`scripts/build-kernel-gpu.sh` builds K1 completely separately from the normal
kernel: work tree `build/kernel-gpu/`, output `out/kernel-gpu/`. It never writes
to `out/kernel/` or `out/boot/`.

- Baseline: `07e0c419b9f53fd74c82cf918dab939e45484f73` (`nx/v7.4`), plus the
  same 14 JumpLink patches as `scripts/build-kernel.sh` (BASE
  `95b2e311b03c361c064c0d557e4f60a7405d20eb`, `nx-7.4`).
- Armada `0013`/`0014`/`0015` vendored in `patches/armada-gpu/`, SHA256-checked
  by the build script against Armada release `switch-2026.12.08`:
  - `0013`: `1b6a17ea479ff1ed764476c279b0feb4962030c31c43ca33ce6e448544181a27`
    (`https://github.com/mojyack/linux/commit/f3d7307618648da41de8c74b5e1f8fce31d5e81d`)
  - `0014`: `6e128d0acc0289ba1167ba47d540952ea152e5a439c9e991b14f86a47927adc2`
    (`https://github.com/mojyack/linux/commit/adccd1c895185dd10b13ecfe7d1beea28523ec81`)
  - `0015`: `eda8c4aa3d43dd577cc66a4062913f80f02932271a08454743570273d4e8d0c6`
    (`https://github.com/mojyack/linux/commit/8a76ac3be7aab2730460a78cce595f5762184deb`)
- Config: `CONFIG_LOCALVERSION="-gpu"`, `CONFIG_LOCALVERSION_AUTO` disabled,
  `CONFIG_SECURITY_LANDLOCK=y`, `landlock` in `CONFIG_LSM`,
  `CONFIG_GPIO_SHARED_PROXY=y`, `CONFIG_DRM_NOUVEAU=y`. `make kernelrelease`
  returns `7.4.0-rc1-gpu+` (`+` from the dirty patched git tree); all -gpu
  modules therefore live in `/usr/lib/modules/7.4.0-rc1-gpu+/`.
- Built artifacts in `out/kernel-gpu/`: `Image`, `uImage`, `tegra210-odin.dtb`,
  `nx-plat.dtimg`, `config`, `modules-7.4.0-rc1-gpu+.tar`, `BUILDINFO`,
  `SHA256SUMS` (all self-computed; see `out/kernel-gpu/SHA256SUMS`).

Module matching and initramfs:

- `scripts/install-gpu-modules.sh <rootfs-mountpoint>` (run with `sudo`) installs
  only `out/kernel-gpu/modules-7.4.0-rc1-gpu+.tar` into
  `<mount>/usr/lib/modules/7.4.0-rc1-gpu+/` (drops host `build`/`source`
  symlinks, runs `depmod -b`, verifies `brcmfmac.ko` in `modules.dep`),
  and refuses non-`SWR-ARCH`/non-ext4 mounts or existing version directories.
  Existing modules (including `/usr/lib/modules/7.4.0-rc1-g07e0c419b9f5-dirty`)
  are never modified; `/lib -> usr/lib` is preserved.
- `scripts/rebuild-initramfs.sh --gpu` now reads `out/kernel-gpu/BUILDINFO`
  and temporarily bind-mounts the -gpu modules into `build/rootfs` for
  `mkinitcpio -k 7.4.0-rc1-gpu+`; `build/rootfs` is not persistently modified.
  Normal `scripts/rebuild-initramfs.sh` is unchanged.

User sudo steps (assumes the SD ext4 rootfs `SWR-ARCH` is mounted at
`/mnt/switchyos`; the shared rootfs is used by both Hekate entries):

```bash
# 1. Install -gpu modules into the shared SWR-ARCH rootfs (brcmfmac -> Wi-Fi/SSH)
sudo bash scripts/install-gpu-modules.sh /mnt/switchyos

# 2. Rebuild ONLY the GPU-test initramfs for 7.4.0-rc1-gpu+
sudo bash scripts/rebuild-initramfs.sh --gpu

# 3. Copy GPU-test boot files to SD FAT32 /switchroot/arch-gpu/ ONLY
#    (keep /switchroot/arch/* untouched: normal entry stays on the old kernel)
sudo install -m 644 out/kernel-gpu/uImage       /mnt/switchyos-sd/switchroot/arch-gpu/uImage
sudo install -m 644 out/kernel-gpu/nx-plat.dtimg /mnt/switchyos-sd/switchroot/arch-gpu/nx-plat.dtimg
sudo install -m 644 out/boot-gpu/initramfs      /mnt/switchyos-sd/switchroot/arch-gpu/initramfs
# boot.scr from out/boot-gpu/boot.scr can be reused unchanged
```

Hardware test result (2026-12-28, V1): **K1 did not fix the PTE fault** —
`kwin_wayland` with `7.4.0-rc1-gpu+` still logs `fifo: fault READ ... reason PTE`.
The working `[SwitchyOS]` entry is unchanged; next isolation step is user-space
Mesa (`/opt/mesa-switch`, see §4.6).

### 4.6 Patched Mesa cross-build (implemented, 2026-12-29)

Goal: Armada's Mesa 26.3.1 + its 64 Switch patches cross-built for aarch64 and
installed **only** under `/opt/mesa-switch` on the target rootfs. The system
Mesa (ALARM `mesa 1:26.3.3-1`) stays untouched because both Hekate entries
share the `SWR-ARCH` rootfs. Driver: `scripts/build-mesa-switch.sh` (idempotent,
no sudo). Per-session switch: `scripts/mesa-switch-env.sh`.

Source and provenance (verified):
- `https://archive.mesa3d.org/mesa-26.3.1.tar.xz`, SHA256
  `4e4e438eac7b840a9383988cbb7c08dad8041da544b9319fc26d319fa7348961`
  (matches `packages/mesa/BASE.env`).
- 64 patches from Armada `https://github.com/ETCHDEV/armada` release
  `switch-2026.12.08`, `devices/nintendo-switch/packages/mesa/patches/`
  (upstream commits pinned in `PATCHES.md`), vendored under
  `patches/armada-mesa/` with `SHA256SUMS`. All 64 apply cleanly in order to
  pristine 26.3.1 with `patch -p1 --fuzz=0 --forward --no-backup-if-mismatch`;
  any failure aborts the build (no patch dropped or rewritten).
- Build-time host dependency `LLVMSPIRVLib` for native `mesa_clc` / NVK
  shaders is built locally (no sudo) from
  `https://github.com/KhronosGroup/SPIRV-LLVM-Translator/archive/refs/tags/v23.1.4.tar.gz`
  (tag `v23.1.4`, SHA256
  `8fdf6e9f1991b883af31e7592bb535f7191a1f24438ad8b833099a0989725e86`) with
  SPIRV-Headers commit `5c6004e758e0c80185ef2cee93ae5c10fa342a5b`
  (`https://github.com/KhronosGroup/SPIRV-Headers/archive/5c6004e758e0c80185ef2cee93ae5c10fa342a5b.tar.gz`,
  SHA256 `cc1bdb9d3ecee75c00eab4e60387909d27152ec5f13ac928ee984ae952b6f70c`).
  This matches host `llvm-config 23.1.7`; installed only into
  `build/mesa-switch/host-clc-deps/`.

Cross-build strategy (x86_64 host, no QEMU, no sudo, no host `/opt` changes):
- User-installed host tools: `python-mako 1.4.3-1` (pacman), `rustup target add
  aarch64-unknown-linux-gnu`, `bindgen-cli 0.73.2` and `cbindgen 0.29.4`
  (cargo). Host `meson 1.13.1`, `ninja 1.13.2`, `aarch64-linux-gnu-gcc/g++
  16.2.0`, `rustc 1.98.1`, `cmake`, `llvm-config 23.1.7`.
- aarch64 sysroot: 25 GPG-verified ALARM `core`/`extra` packages from
  `https://ca.us.mirror.archlinuxarm.org/aarch64` (key
  `68B3537F39A313B3E574D06777193F152BDBE6A6` taken from
  `build/rootfs/usr/share/pacman/keyrings/archlinuxarm.gpg`), extracted into
  `build/mesa-switch/sysroot/` (gitignored): `expat`, `libelf`, `zlib`, `zstd`,
  `systemd-libs`, `libdrm`, `libglvnd`, `libunwind`, `libx11`, `libxau`,
  `libxcb`, `libxdamage`, `libxdmcp`, `libxext`, `libxfixes`, `libxshmfence`,
  `libxxf86vm`, `xcb-util-keysyms`, `xorgproto`, `wayland`,
  `wayland-protocols`, `vulkan-headers`, `vulkan-icd-loader`, `spirv-tools`.
  Exact versions are pinned in `scripts/build-mesa-switch.sh`.
- Meson cross file `build/mesa-switch/aarch64.ini`: `aarch64-linux-gnu-gcc/g++`,
  `rust = ['rustc', '--target=aarch64-unknown-linux-gnu']`,
  `CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU_LINKER=aarch64-linux-gnu-gcc`,
  host `bindgen`, `wayland-scanner`, plus native `mesa_clc` / `vtn_bindgen2` /
  `cbindgen` in `native.ini`. No `sys_root=` (Debian's cross `libc.so` uses
  absolute `/lib/libc.so.6`, which breaks under `--sysroot`); pkg-config
  supplies `-I$SYSROOT/usr/include` and `-L$SYSROOT/usr/lib`.
- Meson options: `--prefix=/opt/mesa-switch --libdir=lib`,
  `-Dgallium-drivers=nouveau,tegra,zink`, `-Dvulkan-drivers=nouveau`,
  `-Dplatforms=x11,wayland`, `-Dglx=dri -Degl=enabled -Dgbm=enabled`,
  `-Dglvnd=enabled -Dglvnd-vendor-name=switchyos`,
  `-Dllvm=disabled -Dmesa-clc=system -Dteflon=false -Dvideo-codecs=`,
  `-Dgallium-va=disabled -Dlmsensors=disabled -Dvalgrind=disabled`,
  `-Dlibunwind=disabled -Ddisplay-info=disabled -Dgles1=disabled
  -Dgles2=enabled -Dgallium-extra-hud=false -Dxlib-lease=disabled
  -Dvulkan-layers= -Dtools=`. NVK's Rust/nak code is built for aarch64;
  `mesa_clc` is a native x86_64 host tool (`-Dmesa-clc=system`).
- `DESTDIR="$ROOT/build/mesa-switch-stage"` →
  `build/mesa-switch-stage/opt/mesa-switch`, packaged as
  `out/mesa-switch.tar.xz` (8.3 MiB), SHA256
  `1cb4060cea33d7b349851677ac1e4d36875d022b54aadac1ebf69099fc502cdb`
  (`out/mesa-switch-SHA256SUMS`).

Verified generated artifacts (all ELF files are ARM aarch64):
- `lib/libEGL_switchyos.so.0`, `lib/libGLX_switchyos.so.0`,
  `lib/libgbm.so.1`, `lib/libgallium-26.3.1.so`, `lib/libvulkan_nouveau.so`
- `lib/gbm/dri_gbm.so`, `lib/dri/{libdril_dri.so,nouveau_dri.so,tegra_dri.so,zink_dri.so}`
  (the three `*_dri.so` names are symlinks to `libdril_dri.so`)
- `share/glvnd/egl_vendor.d/50_switchyos.json`,
  `share/vulkan/icd.d/nouveau_icd.aarch64.json`,
  `share/drirc.d/00-{mesa,nvk,zink}-defaults.conf`
- Runtime `NEEDED` libraries are supplied by ALARM packages (`mesa`,
  `libdrm`, `libglvnd`, `libx11`, `libxcb`, `libxshmfence`, `wayland`,
  `systemd-libs`, `zlib`, `zstd`, `expat`, `libelf`, `gcc-libs`), plus
  `libSPIRV-Tools.so` from `spirv-tools` and `libxcb-keysyms.so.1` from
  `xcb-util-keysyms`. On the live Switch verify those two with
  `pacman -Q spirv-tools xcb-util-keysyms` (UNVERIFIED on device).

Per-session wrapper `scripts/mesa-switch-env.sh` (source it, never execute;
changes only the current shell environment):
- `MESA_SWITCH_GL=nouveau` by default, or `MESA_SWITCH_GL=zink` (opt-in).
- `LD_LIBRARY_PATH=/opt/mesa-switch/lib`
- `__GLX_VENDOR_LIBRARY_NAME=switchyos`,
  `__EGL_VENDOR_LIBRARY_FILENAMES=/opt/mesa-switch/share/glvnd/egl_vendor.d/50_switchyos.json`
- `GBM_BACKENDS_PATH=/opt/mesa-switch/lib/gbm` and `GBM_BACKEND=dri`
  (`src/gbm/main/backend.c`: `GBM_BACKEND` is a backend **name**, not a path;
  `GBM_BACKENDS_PATH` is searched for `<name>_gbm.so`).
- `LIBGL_DRIVERS_PATH=/opt/mesa-switch/lib/dri`,
  `MESA_LOADER_DRIVER_OVERRIDE=$MESA_SWITCH_GL`, `GALLIUM_DRIVER=zink` only
  for zink.
- `VK_ICD_FILENAMES` / `VK_DRIVER_FILES=/opt/mesa-switch/share/vulkan/icd.d/nouveau_icd.aarch64.json`,
  `NVK_I_WANT_A_BROKEN_VULKAN_DRIVER=1` (harmless with patch `1075`).

Install and test on the Switch (commands run by the user; assistant never runs
sudo or copies anything to the device):
```sh
# On the build host, over SSH to the live Switch:
scp out/mesa-switch.tar.xz out/mesa-switch-SHA256SUMS scripts/mesa-switch-env.sh switch@192.168.178.154:~/
# On the Switch (as switch):
sha256sum -c ~/mesa-switch-SHA256SUMS
# As root on the Switch:
sudo pacman -S --needed spirv-tools xcb-util-keysyms
sudo tar -xJf ~switch/mesa-switch.tar.xz -C /
# Per-session test (stop LightDM first, then start the compositor from that shell):
sudo systemctl stop lightdm
source ~/mesa-switch-env.sh
startplasma-wayland     # or: MESA_SWITCH_GL=zink source ~/mesa-switch-env.sh; weston
```
Hardware result of `/opt/mesa-switch` on V1 is **UNVERIFIED**; the promotion
gate in §4.5 still applies.

### 4.8 Parked GPU work — V1 test results (2026-12-30, reported by user)

Further GPU work is **parked**. The isolated `[SwitchyOS GPU test]` boot entry
and the working `[SwitchyOS]` entry are kept unchanged; no kernel, boot file,
initramfs or image was modified for this update.

Reported results on V1 with `/opt/mesa-switch` (Armada Mesa 26.3.1 + 64
patches):
- `eglinfo` works with **zink / NVK**, reporting **OpenGL 4.5**.
- **Native `nouveau` GL fails `eglInitialize`**.
- **KDE Plasma still freezes**, the last time **before the splash screen**.
  The kernel log of that boot shows **no nouveau error, oops or panic**;
  cause **unknown**.
- `kwin_wayland` has **file capabilities**, which make the dynamic loader
  ignore `LD_LIBRARY_PATH` (and therefore prevent `scripts/mesa-switch-env.sh`
  from selecting `/opt/mesa-switch` for that process). The capability on
  `kwin_wayland` **has been restored** by the user. The exact capability value
  and the resulting `getcap` output are **UNVERIFIED** (not provided).

Raw log output: the message announcing these results referenced log output to
be pasted below, but **no log text was included**. No log is fabricated here;
paste the verbatim log and it can be appended under this section.

Concrete next steps for later (not executed, GPU work parked):
1. Capture and append the verbatim boot freeze log (dmesg / journal /
   `kwin_wayland` stderr) plus `getcap "$(command -v kwin_wayland)"`.
2. Compare GL/EGL/Vulkan capability with `/opt/mesa-switch` sourced:
   `eglinfo -B`, `glxinfo -B`, `vulkaninfo --summary` for both
   `MESA_SWITCH_GL=nouveau` and `MESA_SWITCH_GL=zink`, with `MESA_DEBUG=1`
   / `LIBGL_DEBUG=verbose` when `eglInitialize` fails.
3. Resolve the `kwin_wayland` capability/env conflict explicitly before any
   further Plasma test: either remove the file capability (`sudo setcap -r ...`,
   then re-add it after testing) or test a Plasma session started from a
   capability-free helper; do not assume `LD_LIBRARY_PATH` reaches `kwin_wayland`.
4. Prefer **XFCE on X11** over Plasma for the next GPU test: Xorg/XFCE processes
   do not carry that `kwin_wayland` capability, so `source
   ~/mesa-switch-env.sh` followed by `startxfce4` (after `sudo systemctl stop
   lightdm`) can actually reach `/opt/mesa-switch`. Test `nouveau` GLX first,
   then `MESA_SWITCH_GL=zink` (GL over NVK).
5. Test **Steam on the GPU** under the same X11 session with
   `MESA_SWITCH_GL=zink` (NVK Vulkan is the verified working zink/NVK path) and
   check whether the Steam runtime overrides `LD_LIBRARY_PATH` /
   `VK_ICD_FILENAMES`; record `glxinfo -B` and a Proton title's log.
6. Investigate main-kernel GPU enablement (XFCE + Steam on the normal
   `[SwitchyOS]` entry) separately; see the research notes for the main-kernel
   GPU question before touching `boot/boot.cmd`, `boot/mkinitcpio.conf` or
   `out/kernel/`.
7. The promotion gate in §4.5 remains in force: no GPU change is promoted to
   `[SwitchyOS]` without repeated cold-boot and compositor stress tests.

### 4.9 Main-kernel GPU option for XFCE + Steam (research only, parked)

Primary question (2026-12-30): can the GPU driver live in the **main kernel**
so that XFCE and Steam use the GPU without a separate `-gpu` kernel? Findings
from upstream/Armada/Switchroot source review (no build or boot files changed):

- **Upstream kernel:** GM20B nouveau MMU support is mainline (e.g.
  `drm/nouveau/mmu: Add gm20b mmu type`,
  `cedc4d57df26170a2f1536cec276c5cc809a2462`); our Linux-NX baseline
  `07e0c419b9f53fd74c82cf918dab939e45484f73` already carries the EXEC job
  fence bookkeeping fix (`DMA_RESV_USAGE_BOOKKEEP`). However **NVK on GM20B is
  not upstream-conformant**: Armada's Mesa patch `1075` is explicitly
  `NOUPSTREAM` and relaxes the GM20B load gate, and Mesa's Tegra TODO
  (`https://gitlab.freedesktop.org/mesa/mesa/-/work_items/14105`, referenced by
  Faith Ekstrand's 2026-07-28 Mesa discussion) notes missing kernel work for
  Vulkan on Tegra. Therefore an upstream-only kernel + upstream-only Mesa is
  **not** sufficient for a supported Switch GPU desktop.
- **Exact PTE-fault root cause remains UNVERIFIED.** No upstream commit or
  discussion naming `fifo: fault READ ... reason PTE` under KWin on Linux-NX
  7.4 / GM20B was found. GM20B/Tegra MMU/IOMMU-bit mappings, VM_BIND vs
  GEM_PUSHBUF submission (Mesa patch `1045`), and buffer/fence lifetime are
  hypotheses only, not confirmed causes.
- **Armada's working reference stack** (`https://github.com/ETCHDEV/armada`,
  release `switch-2026.12.08`, `devices/nintendo-switch/README.md`,
  `HOW-IT-WORKS.md`, `KNOWN-ISSUES.md`): Steam Game Mode (gamescope) + KDE
  Plasma, Mesa NVK (Vulkan) + nouveau (OpenGL), no software-rendering
  fallback; Linux-NX `07e0c419b` + 21 kernel patches + Mesa 26.3.1 with 64
  patches; gamescope carries a split display/GPU DRM-device selection patch.
  Armada explicitly states **V1/V2/Lite are untested** (OLED verified only).
- **One-kernel / two-boot-entry strategy (recommended, not yet implemented):**
  kernel source patches cannot be switched at boot, but nouveau *binding* can.
  Build a single main kernel with our verified JumpLink set + Armada GM20B
  fixes (`0013`, `0014`, `0015`, plus `0010`/`0012`/`0016` and dependencies if
  needed) and `CONFIG_SECURITY_LANDLOCK=y`, without `LOCALVERSION="-gpu"` once
  validated. Keep `[SwitchyOS]` in `boot/boot.cmd` with
  `nouveau.modeset=0` as the guaranteed fallback, and add a separate Hekate
  entry without `nouveau.modeset=0` that uses the same kernel image plus GPU
  firmware in its initramfs. This avoids maintaining two kernels while never
  removing the working fallback; whether the added patches regress the
  non-GPU entry is **UNVERIFIED** and must be boot-tested.
- **Userspace for XFCE + Steam (evidence-based, UNVERIFIED as a full V1 recipe):**
  native nouveau GL currently fails `eglInitialize` and the `tegra` Gallium
  path segfaults, so prioritize **zink over NVK** (patched `/opt/mesa-switch`,
  `eglinfo` GL 4.5 verified; earlier Weston on zink+NVK worked with
  `NVK_I_WANT_A_BROKEN_VULKAN_DRIVER=1`). Test `startxfce4` on X11 with
  `MESA_SWITCH_GL=zink` (Xorg has no `kwin_wayland` file capability, so
  `LD_LIBRARY_PATH` reaches it), then Steam with `VK_ICD_FILENAMES` /
  `NVK_I_WANT_A_BROKEN_VULKAN_DRIVER=1`; for gamescope/Steam Game Mode the
  Armada gamescope DRM-device patch is required on Tegra's split display/GPU.
  Steam may override `LD_LIBRARY_PATH`, so verify with `glxinfo -B` and
  `vulkaninfo --summary` inside the Steam runtime before judging results.
- **Promotion order:** capture the parked-boot logs → verify XFCE+zink →
  verify Steam/NVK → promote kernel patches into the main kernel only after the
  §4.5 10-cold-boot + stress gate passes. No `out/kernel/`, `out/boot/` or
  `[SwitchyOS]` files modified in this research step.

### 4.5 Stage 3 — decision criteria and promotion gate

- PTE fault gone only under `LIBGL_ALWAYS_SOFTWARE=1` (case D): the fault is
  in KWin's hardware GL path; next isolate Mesa patches `1001`–`1010` and
  `1034`/`1035`/`1044`/`1045` (user-space, via `/switchroot/arch-gpu/mesa-test/`).
- PTE fault under both native nouveau GL (B) and zink+NVK (A), fixed by K1:
  root cause is the missing kernel `0013`/`0014`/`0015` stack.
- `tegra`/`libgallium` segfault (C) persists with K1: confirmed user-space Mesa
  bug; requires Armada's `1001`–`1010` patch series (or using native `nouveau`
  / `zink` instead of `tegra`).
- `pmu: halt` / GR init timeout persists with K1: try K3 (JumpLink `0011`).
- **Promotion gate:** no change is copied to `[SwitchyOS]` or
  `/switchroot/arch/` unless the GPU test entry passes at least 10 consecutive
  cold boots plus a compositor stress run with zero `reason PTE` / `channel
  killed` / `libgallium` segfaults. The working entry keeps
  `nouveau.modeset=0` and its xusb+HCD-only initramfs until then.

### 4.7 Safety

- No `dd`, `mkfs`, `parted` or writes to eMMC/NAND in any step; only copy files
  to the FAT32 `/switchroot/arch-gpu/` directory on the SD card.
- `sudo` commands (initramfs rebuild, kernel build, file installs to SD) are
  run by the user, not the assistant.
- All proprietary firmware remains in gitignored `downloads/` / `build/rootfs` /
  SD card; nothing is committed to git.

## 5. Open items (UNVERIFIED)

- Exact Mesa version currently installed on the V1 test rootfs, and whether it
  contains any mojyack patches.
- Whether `NOUVEAU_VM_BIND` and `NVK_DEBUG` are available in that Mesa build.
- Whether the cross-built `/opt/mesa-switch` (Armada Mesa 26.3.1 + 64 patches)
  runs cleanly on V1 (Armada tested OLED only); the build itself is verified,
  the hardware test is **UNVERIFIED**.
- Whether `0013` + `0014` + `0015` eliminate `reason PTE` / `channel killed`
  under KWin on V1 (K1 test: they did not).
- Whether pstore/ramoops survives a forced reboot on V1 (use GPU-test UART
  logging as fallback).
- Whether JumpLink `0011` prevents PMU HALT on V1.
- Cause of the KDE Plasma freeze before the splash screen with patched Mesa
  (no nouveau kernel error/oops/panic in that boot's log); native nouveau GL
  `eglInitialize` failure; exact `kwin_wayland` file capability and whether
  XFCE/Steam work on the GPU in the main kernel — all **UNVERIFIED** (parked,
  see §4.8).
