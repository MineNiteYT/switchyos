# Bootchain / Boot Artifacts (SwitchyOS, Phase 2)

Target device: Nintendo Switch V1 (Erista, T210, `tegra210-odin`), Hekate/L4T from SD card.

Verified on real V1 hardware (2026-12-26, after adding `bootloader/sys/libsys_minerva.bso` and `bootloader/sys/l4t/*` from Hekate v6.5.6):
- Boot to login prompt
- USB keyboard input (requires `/usr/lib/firmware/nvidia/tegra210/xusb.bin` in initramfs; `FILES` in `boot/mkinitcpio.conf`)
- Wi-Fi
- SSH
- Automatic fan control under load
- Battery gauge
- Charging

Other peripherals/items not listed above: **UNVERIFIED**.

Current initramfs status (2026-12-27): `boot/mkinitcpio.conf` includes only
`nvidia/tegra210/xusb.bin` and `brcm/BCM4356A3.nintendo,icosa.hcd`. Including
`nvidia/gm20b/{acr,gr,pmu}/*` in the initramfs caused a boot hang on real V1
(screen stayed on the Hekate image); restoring the previous initramfs was the
workaround. To test Bluetooth alone, the GM20B files were removed from the
initramfs and nouveau was disabled with `nouveau.modeset=0` in `boot/boot.cmd`
(see "GPU / nouveau" below).

## Target chain
hekate (`l4t=1`, `bootloader/sys/libsys_minerva.bso` + `bootloader/sys/l4t/*`)
-> `bl31.bin` (ATF) -> `bl33.bin` (U-Boot) -> `boot.scr` -> `uImage` + `initramfs` + `nx-plat.dtimg`
-> ext4 rootfs (`LABEL=SWR-ARCH`).

Sources:
- https://wiki.switchroot.org/wiki/linux
- https://wiki.switchroot.org/wiki/linux/linux-boot-configuration
- https://github.com/CTCaer/hekate (v6.5.6, `bootloader/l4t/l4t.c`, `README.md`)
- https://gitlab.com/switchroot/bootstack/bootstack-build-scripts

## Hekate prerequisite: Minerva / L4T sys modules (documented)

Hekate `v6.5.6` checks the following on Erista (T210) when launching an `l4t=1` entry:
- `bootloader/sys/libsys_minerva.bso` — Minerva Training Cell (DRAM frequency training). If missing, Hekate aborts with `L4T Error: Minerva missing! Update bootloader folder!` (`bootloader/l4t/l4t.c`, `minerva_get_mtc_table()`).
- `bootloader/sys/l4t/sc7entry.bin`, `bpmpfw.bin`, `sc7exit.bin` — L4T firmware with Hekate REV `0x37524556` (checked by `_l4t_sd_load`).
- `${boot_prefixes}/bl31.bin` and `${boot_prefixes}/bl33.bin` — here `/switchroot/arch/bl31.bin`, `/switchroot/arch/bl33.bin`.

Source: https://github.com/CTCaer/hekate/releases/tag/v6.5.6
Asset: `hekate_ctcaer_6.5.6_Nyx_1.9.5.zip`
Provider SHA256 (GitHub Release API `digest`): `879d539350d830c6afb4d8f6baf5a7c604dc63c162899074e38441a663a47cf7`
Self-computed SHA256: identical.

Extracted files (under `out/hekate/bootloader/sys/`, copy to `SD:/bootloader/sys/`):

| File | SHA256 |
|---|---|
| `libsys_minerva.bso` | `73d6c05475e530a3e098065024a5a3bbde5a2371123081904c8ac0cb7bae395b` |
| `libsys_lp0.bso` | `38b73773d47014841823c72cade509e1986cf1c0809e39c64a20cc2186c4d4f2` |
| `l4t/sc7entry.bin` | `676aedce279d0912bb30c1e06c28b6cbfbaee24f7b21cb8e1f7da422b34b28cf` |
| `l4t/bpmpfw.bin` | `943463950880ae7892a1eb8d3a280b3f86083bca0164c663bf4126210be73ecb` |
| `l4t/sc7exit.bin` | `5e9ce4dd187145c096043509aa8e5a576668bdf8c6781d7bc70bece2aaca79a3` |

Hekate is GPLv2 (open source); no proprietary firmware in the repo, `downloads/` and `out/` are gitignored.

## Bootchain source: Armada (documented)

Release: https://github.com/ETCHDEV/armada/releases/tag/switch-2026.12.08
Asset: `armada-switch-sd-files.zip` (locally `downloads/armada/armada-sd-files.zip`)
Provider SHA256SUMS and self-computed SHA256: `9e1f9fbc070b73a9d7a2e492ddd4bdaa2771c0dad836049b1d736dd2d9354b6e` (match).
NOTICE (not in ZIP): https://raw.githubusercontent.com/ETCHDEV/armada/nintendo-switch/devices/nintendo-switch/NOTICE.md
(`bl31.bin` = switchroot L4S ATF, BSD-3-Clause).

Third-party files used from `downloads/armada/extracted/switchroot/armada/`:

| File | SHA256 | Use |
|---|---|---|
| `bl31.bin` | `27685b5bfc5f465b561c3bef63a919eb3168823ea417f9ecdabe46174fc8e797` | copied directly to `out/boot/` |
| `bl33.bin` | `8873ba3b3c0a4bde2a3e9bb2c3fe6fa31dff99f14d52458587734d392b2b7a0c` | copied directly to `out/boot/` |
| `uImage` | `649c83d1b109081f556744956a17d284e28b5d5776933d6d43d47bc30f96d0c2` | header reference (`mkimage -l`) |
| `initramfs` | `576b9d63c4082b13bd1acfaf380e07a33429997b8b56181d4aea78f41225b482` | header reference (`mkimage -l`) |
| `boot.scr` | `4f1d23a125b6a4c0426e5a6759bca0b3a1dcb2fc99e76b6fdf765e4292abfb76` | template for addresses/DTB selection/cmdline |
| `nx-plat.dtimg` | `e0412ccde5ee1170722ce1aea3f4cd03160d6ea3039987a3d19b8dcc17c61590` | format reference (32-byte entries, header field 6 = 1000) |
| `L4T-armada.ini` | `5740afb70437e6868fba832cbe214b2ef55255ebe19ba99ed7ea4d5d6c0860b0` | INI comparison |
| `.armada-boot.id` | `ce29302539e29c82d42b4ea737c78c22028e6320a113252194ae70d6f1a81e4a` | reference |

Own boot artifacts: `boot/boot.cmd` -> `out/boot/boot.scr`, `boot/mkinitcpio.conf` -> `out/boot/initramfs`, `out/kernel/Image` -> `out/boot/uImage`, `scripts/mk_nx_dtimg.py` -> `out/boot/nx-plat.dtimg`, `boot/hekate-ipl-arch.ini` -> `out/boot/hekate-ipl-arch.ini`.

Initramfs-only rebuild (no rootfs image rebuild): `sudo bash scripts/rebuild-initramfs.sh` regenerates `out/boot/initramfs` (and updates its checksum in `out/SHA256SUMS` when present). It uses `build/rootfs` + `boot/mkinitcpio.conf`, bind-mounts `qemu-aarch64-static` temporarily when needed, and if `build/rootfs/usr/lib/firmware/brcm/BCM4356A3.nintendo,icosa.hcd` is missing it temporarily bind-mounts `downloads/wifi/BCM4356A3.hcd` from the verified fetch output (no persistent write to `build/rootfs`, no firmware committed to git). The script verifies `xusb.bin`, the HCD SHA256 (`761a2c26...`), and `usr/bin/busybox` architecture.

After editing `boot/boot.cmd`, regenerate the boot script (and its checksum) with:
`sudo mkimage -A arm64 -T script -C gzip -O linux -d boot/boot.cmd out/boot/boot.scr`.

## GPU / nouveau (deferred, Phase 4)
`out/kernel/config` has `CONFIG_DRM_NOUVEAU=y` and `CONFIG_NOUVEAU_PLATFORM_DRIVER=y`,
so nouveau is **built into the kernel**; a `modprobe` blacklist (or `modprobe.blacklist=`)
has no effect. The correct control is the kernel cmdline parameter
`nouveau.modeset=0` in `boot/boot.cmd`: in
`drivers/gpu/drm/nouveau/nouveau_drm.c`, `nouveau_drm_init()` returns early when
`nouveau_modeset == 0`, before `platform_driver_register(&nouveau_platform_driver)`,
so no GM20B firmware is requested from either the initramfs or the rootfs.
GM20B files stay in `build/rootfs/usr/lib/firmware/nvidia/gm20b/` for later
Phase 4 work, but are excluded from `boot/mkinitcpio.conf`. JumpLink `0011`
(GPU) remains deferred.

`mkimage -l` Armada reference vs. our parameters:
- `uImage`: `AArch64 Linux Kernel Image (uncompressed)`, `80200000`/`80200000` -> `-A arm64 -T kernel -C none -a 0x80200000 -e 0x80200000`.
- `initramfs`: `AArch64 Linux RAMDisk Image (uncompressed)`, `00000000`/`00000000`, zstd-cpio payload -> `-A arm64 -T ramdisk -C none` (header like reference, payload zstd).
- `boot.scr`: `AArch64 Linux Script (gzip compressed)` -> `-A arm64 -T script -C gzip -O linux`.

## Rootfs: Arch Linux ARM (documented)
https://ca.us.mirror.archlinuxarm.org/os/ArchLinuxARM-aarch64-latest.tar.gz + `.sig`
SHA256: `42a4eeaa038994ffd31fa173256ef2f0ef511358eeb41b9ea1f8626391b9b319`
GPG key fingerprint (temporary `GNUPGHOME`, exact match): `68B3537F39A313B3E574D06777193F152BDBE6A6`; `gpg --batch --verify` exit 0. MD5-only rejected.
SwitchyOS identity is applied in `scripts/build-rootfs.sh`: `/etc/os-release` replaces the ALARM symlink with `NAME="SwitchyOS"`, `PRETTY_NAME="SwitchyOS"`, `ID=switchyos`, `ID_LIKE="arch archarm"`; hostname `switchy`.

## Kernel baseline / patch selection
Upstream: https://gitlab.com/l4t-community/kernel/linux-nx.git @ `07e0c419b9f53fd74c82cf918dab939e45484f73` (`nx/v7.4`), release `7.4.0-rc1-g07e0c419b9f5-dirty`, `GPIO_SHARED_PROXY=y`.

Reference: https://github.com/JumpLink/linux-nx, branch `nx-7.4`, head `95b2e311b03c361c064c0d557e4f60a7405d20eb` (BASE matches our baseline).

Applied: `0001,0002,0003,0004,0005,0006+0007,0008,0009,0012,0013,0014,0015,0016`.
Excluded: `0010,0011` (GPU debug / Phase 4). `0006` is debug-only but required context for functional `0007` (DSI host-trigger clear).

## Verified and open hardware items
Confirmed on real V1 hardware (2026-12-26): Hekate v6.5.6 (Minerva/L4T sys modules) + Armada `bl31.bin`/`bl33.bin` with our `boot.scr`/`uImage`/`initramfs`/`nx-plat.dtimg` and ext4 rootfs `LABEL=SWR-ARCH` boots to the login prompt; USB keyboard input works when `xusb.bin` is in the initramfs; Wi-Fi works; SSH works; automatic fan control works under load; battery gauge works; charging works.

Open (UNVERIFIED): Ext4 caps/ACLs in the final image, LSE behavior of final installed packages, suspend/resume, Bluetooth end-to-end pairing/function (HCD included in initramfs for Bluetooth-only testing; runtime verification still UNVERIFIED), GPU/graphics (nouveau disabled via `nouveau.modeset=0`; GM20B firmware excluded from initramfs due to V1 boot hang; runtime verification UNVERIFIED, Phase 4), JumpLink `0011` deferred, other peripherals not listed as verified.
