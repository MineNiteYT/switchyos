# SwitchyOS

![SwitchyOS Tux](SwitchyOS%20Tux.png)

Tux by Larry Ewing <lewing@isc.tamu.edu> and The GIMP; modified for SwitchyOS

SwitchyOS is a minimal Arch Linux ARM (aarch64) system for the Nintendo Switch V1
(Erista / `tegra210-odin`), booted via Hekate (L4T) from an SD card.

## Verified on real V1 hardware

- Boot to login prompt (`docs/boot.md`)
- USB keyboard, Wi-Fi, SSH, automatic fan control under load, battery gauge, charging
- Bluetooth patchram loads (build `0112`); boot works with `nouveau.modeset=0`
- XFCE with LightDM on X11 (software rendering), touchscreen, landscape via
  `/etc/X11/xorg.conf.d/10-rotate.conf` (`Identifier "DSI-1"`, `Option "Rotate" "left"`),
  German keyboard layout (`docs/desktop.md`)

Other items (Bluetooth pairing/function, GPU/nouveau, audio routing, suspend/resume,
and a fresh rootfs build including all current additions) remain **UNVERIFIED**. See
`docs/boot.md`, `docs/wifi.md`, `docs/desktop.md`, `docs/audio.md` and
`docs/research.md`.

## Components

- Kernel: `linux-nx` 7.x (`nx/v7.4`, pinned commit and JumpLink patch set in
  `scripts/build-kernel.sh`), built with `CONFIG_SECURITY_LANDLOCK=y` on the next build.
- Bootchain: Hekate v6.5.6 Minerva/L4T prerequisites + Armada `bl31.bin`/`bl33.bin`
  (provenance and SHA-256 in `docs/boot.md`). Normal entry `[SwitchyOS]` uses
  `/switchroot/arch/` and `nouveau.modeset=0`; `[SwitchyOS GPU test]` uses an
  isolated `/switchroot/arch-gpu/` directory.
- Desktop: XFCE + LightDM (`lightdm-gtk-greeter`), `fastfetch` with system-wide
  config `/etc/xdg/fastfetch/config.jsonc` showing the compact colored ASCII Tux
  `config/fastfetch/SwitchyOS-logo.txt` (19x27, `logo.type = "file"` with `$1`/`$2`/`$3`
  color tags, SHA-256
  `2002b104d5d779a7346aaf9c412719ee838ab337657e1b3e9808f497447a46dc`);
  `chafa` and `imagemagick` are also installed for regenerating the ASCII art.
  The original `SwitchyOS Tux.png`
  (SHA-256 `0ebac020b2d315357fc2dc9b7c4c1534be1a9b0e8255b58c34fdb0fbacbbc30d`)
  is the LightDM greeter background at `/usr/share/pixmaps/SwitchyOS-Tux.png`.
- Wi-Fi/BT firmware: verified BCM4356A3 files are downloaded by
  `scripts/fetch-wifi-firmware.sh` into gitignored `downloads/wifi/` and installed
  by `scripts/build-rootfs.sh` under their board-specific names. **No proprietary
  firmware is committed to git.**
- Audio: Armada's pinned ALSA UCM2 for `tegra-ape` (`"Nintendo Switch"`, rt5640)
  is fetched/verified by `scripts/fetch-audio-ucm.sh` and installed with backups
  by `scripts/install-audio-ucm.sh`; PipeWire/WirePlumber/ALSA packages are added
  by `scripts/build-rootfs.sh`. The default speaker volume is capped to -1.50 dB
  (≤ 0 dB); see `docs/audio.md` §4.1. Manual Speaker/Headphones selection, no
  jack switching or headset microphone.

Only image files under `out/` are produced; no block devices, eMMC or NAND are
written.

## Build order (run these yourself with `sudo` where required)

```bash
bash scripts/fetch-wifi-firmware.sh   # verified firmware into downloads/wifi/
bash scripts/fetch-audio-ucm.sh       # verified UCM2 into downloads/audio-ucm/ (also auto-fetched by build-rootfs.sh)
sudo bash scripts/build-kernel.sh
sudo bash scripts/build-rootfs.sh     # interactive: sets password for user 'switch'
sudo bash scripts/build-image.sh
```

Copy the resulting files from `out/boot/` to the SD card FAT32 partition under
`/switchroot/arch/`, merge `boot/hekate-ipl-arch.ini` into
`bootloader/hekate_ipl.ini`, and flash/write `out/switch-arch-rootfs.ext4` to
the `SWR-ARCH` ext4 partition yourself.
