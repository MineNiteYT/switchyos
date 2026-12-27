# Phase 1 Research (SwitchyOS, verified)

Date: 2026-12-23 (per agent environment). All statements below are only as good as the linked source at retrieval time.

## 1) l4t-community linux-nx (kernel)

### Repos / organization
- GitLab group `L4T-Community / Kernel / linux-nx`: https://gitlab.com/l4t-community/kernel/linux-nx
  - API-verified (`/api/v4/projects/l4t-community%2Fkernel%2Flinux-nx`): `default_branch = nx/v7.4`, `last_activity_at = 2026-11-07T12:09:56.346Z`, `forks_count = 1`, `description = None`.
- Mirror/fork `manu-romero-411/linux-nx`: https://gitlab.com/manu-romero-411/linux-nx (API: default `nx/v7.4`, last commit 2026-12-10 `9999f040` on branch `nxd/v7.4-rc6`; fork activity, not upstream).

### Branches / current commits (API-verified)
Source: GitLab API `.../repository/branches?per_page=50` for `l4t-community/kernel/linux-nx` (retrieved 2026-12-23).

| Branch | Commit | Commit date | Default |
|---|---|---|---|
| `nx/v7.4` | `07e0c419` (`07e0c419b9f53fd74c82cf918dab939e45484f73`) | 2026-11-07T18:34:17.000+07:00 | yes |
| `nx/v7.2` | `303cff5f` | 2026-08-25T00:02:34.000+07:00 | no |
| `nx/v6.18-oled` | `80f1e68e` | 2026-08-25T00:01:38.000+07:00 | no |
| `nx/v6.17` | `22eb1eff` | 2025-12-20T12:53:15.000+07:00 | no |
| `nx/v6.16` | `35c00c85` | 2026-05-22T23:36:25.000+07:00 | no |
| `6.12-non-gki` | `1529c657` | 2025-11-11T15:25:56.000+00:00 | no |

Latest commit on `nx/v7.4` (API `/repository/commits?ref_name=nx/v7.4&per_page=1`): `07e0c419` "drm/nouveau: add exec job fences with bookkeep usage" (2026-11-07).

### Device tree for Switch V1 (Erista)
Source: repo tree `arch/arm64/boot/dts/nvidia/` on `nx/v7.4` (GitLab API / raw):
- `tegra210-odin.dts` (Erista / V1, `compatible = "nintendo,icosa", "nvidia,tegra210"`, model "Nintendo Switch (2017)")
- `tegra210b01-odin.dts` (Mariko V2)
- `tegra210b01-vali.dts` (Lite)
- `tegra210b01-fric.dts` (OLED)
- Shared base: `tegra210-nx.dtsi` (contains `chosen.bootargs` with `root=/dev/mmcblk0p2 ... console=fb0 console=ttyGS0` and a simple-framebuffer node; must be adapted for our SD layout).

Makefile entry (raw `arch/arm64/boot/dts/nvidia/Makefile`): builds `tegra210-odin.dtb` under `CONFIG_ARCH_TEGRA_210_SOC`.

### Defconfig
Source: `arch/arm64/configs/nintendo_switch_defconfig` (raw, `nx/v7.4`).
- Present; ARM64 Tegra, `CONFIG_ARCH_TEGRA=y`, `CONFIG_PREEMPT=y`, `CONFIG_CMA=y`, `CONFIG_KEXEC=y`, `CONFIG_ZSWAP=y` with ZSTD default, BPF/CGROUPS enabled.
- No obvious ARMv8.1/LSE forcing (no LSE-specific flag seen; full assessment during build). **UNVERIFIED**: whether all drivers needed for desktop (DRM/NVK userspace dependencies, WiFi/BT/audio HID/Joy-Con) are enabled in the defconfig.

### Observations / risks
- `nx/v7.4` is a mainline-based branch (kernel Makefile/README is mainline style "Linux kernel"). This fits the goal "linux-nx 7.x (l4t-community), not L4T 4.9".
- The branch contains Switch-specific DTS/defconfig; exact patch/driver coverage (display/audio/WiFi/Joy-Con/dock/USB) must be tested on real hardware.

## 2) Known working ports / references

### ETCHDEV/armada (Armada Linux port for Switch)
Source: https://github.com/ETCHDEV/armada (README/structure retrieved 2026-12-23).

- Status per README: "unofficial port", tested only on Switch OLED; V1/V2/Lite "built in ... but never run on those consoles". For our V1 target this is a **risk/reference**, not proof of a finished port.
- Boot: hekate -> U-Boot (bl33) -> boot.scr -> kernel+initramfs+DTB (`nx-plat.dtimg`), SD partitioning via hekate (L4T partition), boot files in `switchroot/` on FAT32. Matches the L4T bootchain.
- Kernel: "switchroot's mainline Linux-NX kernel" (README). The `Justfile`/build details were not directly retrievable via raw URL (404 on assumed paths); kernel patch set therefore **UNVERIFIED** in detail. License note in repo: port files GPL-2.0-or-later, imported patches keep upstream license.
- Erista-specific: README names V1 device tree `tegra210-odin`; no Erista tests. Known limitations: no real sleep (Tegra210 SC7 resume missing), dock/TV output not set up.
- Relevance: good reference for boot artifacts (nx-plat.dtimg, boot.scr layout, hekate INI), package/userspace integration, known Switch limitations.

### switchroot / L4T-Community (classic 4.9 L4T path)
Sources: GitLab API `switchroot/kernel/*` (retrieved 2026-12-23).
- `switchroot/kernel/l4t-kernel-4.9` (default `lineage-19.1`, last commit 2023-08-29) and `l4t-kernel-nvidia` (default `lineage-19.1`, 2023-10-20) are the old 4.9 BSP path. **Not the target of this project**, but useful as a reference for DTS/hardware details.
- `switchroot/kernel/l4t-kernel-build-scripts` (default `master`, last commit 2024-05-14) contains `l4t-linux-build.sh`: builds a 4.9 kernel from `CTCaer/switch-l4t-kernel-4.9` + nvidia/nvgpu/soc/platform repos, produces `uImage` + `nx-plat.dtimg` (mkdtimg with `tegra210-odin/tegra210b01-odin/vali/fric`). **Important reference for the dtimg format/IDs**, but it explicitly builds 4.9 (not 7.x) and pins Linaro GCC 7.
- `switchroot/kernel/l4t-platform-t210-switch` (default `linux-5.0.0-dev`, last commit 2023-10-21) contains DTS for nx (`tegra210-odin.dts` etc. + `nx/` subdirectory) — reference for hardware nodes.
- Fail0verflow Linux (https://wiki.postmarketos.org/wiki/Nintendo_Switch_(nintendo-nx)): historical mainline 4.16 port, obsolete, but the origin of Switch mainline work. Historical context only.

### JumpLink/L4S
- https://github.com/JumpLink/L4S was not reachable via Webfetch at retrieval time ("Unable to fetch") and not found via direct raw README either (404 on assumed paths). **UNVERIFIED**: current content/status and whether Erista patches are relevant. Must be followed up in Phase 2 research (check via GitHub API or clone).

### Known Erista risks from references
- V1 is only bootable on unpatched/RCM-capable units (hekate/RCM prerequisite; source: Armada README, Switchroot Wiki).
- Erista-specific device tree (`tegra210-odin.dts`, Icosa) exists in linux-nx; Mariko/OLED/Lite have their own DTBs. No V1 hardware test documented in Armada.
- Real suspend/resume on Tegra210 mainline is unclear (Armada: "Mainline Tegra210 suspend does not resume yet").
- Display/panel (DSI) on Erista differs from OLED; must be checked separately.

## 3) Bootchain (Hekate / L4T)

Sources: Switchroot Wiki (https://wiki.switchroot.org/wiki/linux, https://wiki.switchroot.org/wiki/linux/linux-boot-configuration), hekate README (https://github.com/CTCaer/hekate), alarm-tegra-x1 BRINGUP (https://notdouble.com/p/alarm-tegra-x1/raw/BRINGUP.md), l4t-kernel-build-scripts.

### Chain
1. Hekate (RCM payload, on SD/FAT32) shows the boot entry.
2. Hekate loads the L4T stack: `bl31.bin` (ATF/TrustZone firmware) + `bl33.bin` (U-Boot) from the configured `boot_prefixes` folder, plus `bootloader/sys/libsys_minerva.bso` and `bootloader/sys/l4t/*` on Erista.
3. U-Boot executes `boot.scr` (U-Boot script built with `mkimage`).
4. `boot.scr` loads the kernel (`uImage`), initramfs (`initramfs` or similar), and device tree (`nx-plat.dtimg` or DTB depending on setup) and sets bootargs.
5. Linux boots, initramfs mounts the rootfs (by label/UUID/partition) and switches into the system.

### Hekate INI (Switchroot Wiki / alarm-tegra-x1 examples)
Minimal example (adapted from switchroot wiki / alarm-tegra-x1 BOOTSTACK_PLAN):
```ini
[SwitchyOS]
l4t=1
boot_prefixes=/switchroot/arch/
id=SWR-ARCH
# or: rootdev=mmcblk0p2 (if no FS label)
# uart_port=0
# r2p_action=bootloader
```
Important keys (wiki): `l4t=1`, `boot_prefixes` (folder with boot artifacts), `id` (FS label for rootfs lookup, mandatory if no `rootdev`), `rootdev`, `uart_port`, `r2p_action`. SwitchyOS uses the entry name `[SwitchyOS]`; `id=SWR-ARCH`, `boot_prefixes=/switchroot/arch/`, label `SWR-ARCH`, paths, and user `switch` are unchanged.

### SD / partition layout (typical Switchroot layout)
- FAT32 (SD root, hekate/bootloader/switchroot/install). Contains `bootloader/hekate_ipl.ini`, `bootloader/ini/*.ini`, `switchroot/<name>/...`, `switchroot/install/l4t.XX`, and `bootloader/sys/`.
- L4T/ext4 partition (rootfs) — written by hekate "Flash Linux" from `l4t.XX` parts, or manually via dd to a partition.
- ARMv8.0 constraint: userspace must be built for Cortex-A57/AArch64 without LSE (ALARM aarch64 is generic; verify package compatibility).

### Boot artifacts per distro folder (typical)
`bl31.bin`, `bl33.bin`, `boot.scr`, `uImage`/`Image.gz`, `initramfs`, `nx-plat.dtimg` (or DTB). Exact names depend on the boot.scr/U-Boot build. **UNVERIFIED**: which boot.scr/U-Boot package is most robust for linux-nx 7.x + our userspace combination (Switchroot U-Boot vs. alarm-tegra-x1 vs. Armada).

### boot.scr / dtimg
- `boot.scr` is built from U-Boot commands using `mkimage` (alarm-tegra-x1, switchroot practice).
- `nx-plat.dtimg` is built from DTBs with `mkdtimg` (Android libufdt utils). The L4T build script uses IDs: `tegra210-odin.dtb --id=0x4F44494E`, `tegra210b01-odin --id=0x4F44494E --rev=0xb01`, `tegra210b01-vali --id=0x56414C49`, `tegra210b01-fric --id=0x46524947`. Compatibility of these IDs with hekate/U-Boot and our kernel DTB names must be verified.

## 4) Firmware (GPU / WLAN / Bluetooth)

### GPU
- Nouveau/NVK (Mesa userspace) requires NVIDIA Tegra X1 (GM20B) firmware. On standard Linux this usually comes via `linux-firmware` (`nvidia/tegra210/gm20b/*`). **UNVERIFIED**: exact file list/version for linux-nx 7.x + the Mesa version we choose later.
- Real V1 hardware (2026-12-27): adding `nvidia/gm20b/*` to the initramfs hung boot (screen stayed on the Hekate image). GM20B files were removed from the initramfs and nouveau disabled via `nouveau.modeset=0` (`CONFIG_DRM_NOUVEAU=y`, built in); GPU work is deferred to Phase 4 (see `docs/boot.md`).
- Comparison with Armada's initramfs showed our 14 GM20B files are byte-identical, but `gr/sw_method_init.bin` (Armada SHA256 `6372e2f6...`) is missing from our rootfs/initramfs; the kernel's `gm20b.c`/`gk20a.c` request it. JumpLink `0010`/`0011` and Armada's GPU patch stack (`0010`..`0016`) are analysed in `docs/boot.md`.
- No proprietary firmware in the repo. Package source: `linux-firmware` (Arch Linux ARM extra) or provided manually by the user.

### WLAN / Bluetooth (Erista V1)
- V1 (tegra210-odin / Icosa) DTS references `brcm,bcm4356-fmac` (PCIe). Requires brcmfmac firmware/CLM/TXT (Broadcom/Cypress). Typical files: `brcm/brcmfmac4356-pcie.*` (bin/clm_blob/txt) with board-specific NVRAM/XTAL/boardtype. **UNVERIFIED**: exact filename/board string for Icosa under mainline linux-nx 7.x.
- Practical source: Switchroot/L4T packages or linux-firmware; board-specific NVRAM possibly from a Switch Android dump. Must not be committed if license is unclear/proprietary.
- Bluetooth: also Broadcom (BCM4356) over UART/HCI; requires an HCD patch/firmware (`BCM4356*.hcd` or similar). **UNVERIFIED**: exact name/source.

### What the user must supply locally (likely)
- Board-specific Broadcom NVRAM/calibration files if not redistributable/freely available.
- Any extracted Nintendo/Switch-specific dumps (calibration etc.) stay local.

## 5) Arch Linux ARM: maintenance status / ARMv8.0 strategy

Sources: https://archlinuxarm.org/packages/aarch64/linux-aarch64 (retrieved 2026-12-23), http://mirror.archlinuxarm.org/aarch64/core/ (directory listing), https://archlinuxarm.org/forum/viewtopic.php?f=3&t=16967.

- `linux-aarch64` package: build date `Tue Dec 22 12:03:15 2026 UTC` (archlinuxarm.org package page). Mirror core shows current package versions (e.g. `patch-2.8.1-1` from 2026-10-24). **Finding: the aarch64 repo appears actively maintained.**
- ARMv8.0 compatibility: ALARM describes aarch64 as a generic ARMv8 architecture, but there is no separate "armv8.0-only" port. Community report (forum 2026): an `Illegal instruction` on Cortex-A57 was traced to LSE-optimized packages; workaround: `-march=armv8-a+crc+crypto -mtune=cortex-a57` (source: https://archlinuxarm.org/forum/viewtopic.php?f=3&t=16967). This is a **critical risk** for Tegra X1 (A57 = ARMv8.0, no LSE atomics).
- Consequences:
  - Do not blindly assume ALARM binary packages are completely safe.
  - For Phase 2, boot minimally and check early for SIGILL/illegal instruction.
  - For critical packages/kernel, build with `-march=armv8-a+crc+crypto -mtune=cortex-a57`.
  - Possible alternatives/strategies (UNVERIFIED/to evaluate): own repo with rebuilt packages; ArchPOWER only if it offers aarch64/ARMv8.0-compatible builds (ArchPOWER is primarily PPC, so likely unsuitable); Chimera/Void are different ABIs/ecosystems. **Preferred plan:** ALARM as base + targeted rebuilds/blacklist for LSE-problematic packages.
  - pacman on V1 additionally fails with "Landlock is not supported by the kernel": `nintendo_switch_defconfig` leaves `CONFIG_SECURITY_LANDLOCK` unset even though `CONFIG_LSM` lists `landlock`. `scripts/build-kernel.sh` now enables `CONFIG_SECURITY_LANDLOCK=y` and verifies `landlock` in `CONFIG_LSM` for the next build (not built yet).

## 6) Build host / tooling (for later)

- Build host: x86_64 CachyOS (given). Cross-compile for kernel: `aarch64-linux-gnu-gcc` (or Linaro/Bootlin). Kernel 7.x needs a newer GCC than the old L4T 4.9 script (which pinned GCC 7).
- Image build without block devices: loopback image files, `losetup`, `mkfs.ext4`, `sgdisk/parted` on an image file. Only under `dist/`.
- Rootfs extraction: `bsdtar` from the generic ALARM tarball; aarch64 binaries via `qemu-aarch64-static` + binfmt for chroot/customization.

## Sources (retrieved 2026-12-23)
- https://gitlab.com/l4t-community/kernel/linux-nx
- https://gitlab.com/api/v4/projects/l4t-community%2Fkernel%2Flinux-nx (+ branches/commits/tree/raw)
- https://gitlab.com/manu-romero-411/linux-nx (API)
- https://gitlab.com/switchroot/kernel/l4t-kernel-4.9 (API branches)
- https://gitlab.com/switchroot/kernel/l4t-kernel-nvidia (API branches)
- https://gitlab.com/switchroot/kernel/l4t-platform-t210-switch (API tree)
- https://gitlab.com/switchroot/kernel/l4t-kernel-build-scripts (raw script/README)
- https://github.com/ETCHDEV/armada (README)
- https://github.com/CTCaer/hekate (release overview)
- https://wiki.switchroot.org/wiki/linux
- https://wiki.switchroot.org/wiki/linux/linux-boot-configuration
- https://notdouble.com/p/alarm-tegra-x1/raw/BRINGUP.md
- https://notdouble.com/p/alarm-tegra-x1/file/device-tree/tegra210-nintendo-switch.dts
- https://archlinuxarm.org/packages/aarch64/linux-aarch64
- http://mirror.archlinuxarm.org/aarch64/core/
- https://archlinuxarm.org/forum/viewtopic.php?f=3&t=16967
- https://wiki.postmarketos.org/wiki/Nintendo_Switch_(nintendo-nx)
