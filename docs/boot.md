# Bootkette / Boot-Artefakte (Phase 2)

Zielgerät: Nintendo Switch V1 (Erista, T210, `tegra210-odin`), Hekate/L4T von SD-Karte.
Boot auf echter V1-Hardware (Erista): **bestätigt** (2026-12-26, nach Ergänzung von `bootloader/sys/libsys_minerva.bso` + `bootloader/sys/l4t/*` aus Hekate v6.5.6). Login-Prompt/Display-Rendering und Peripherie: **UNGEPRÜFT** (manueller Test ausstehend).

## Zielkette
hekate (`l4t=1`, `bootloader/sys/libsys_minerva.bso` + `bootloader/sys/l4t/*`)
-> `bl31.bin` (ATF) -> `bl33.bin` (U-Boot) -> `boot.scr` -> `uImage` + `initramfs` + `nx-plat.dtimg`
-> Rootfs ext4 (`LABEL=SWR-ARCH`).

Quellen:
- https://wiki.switchroot.org/wiki/linux
- https://wiki.switchroot.org/wiki/linux/linux-boot-configuration
- https://github.com/CTCaer/hekate (v6.5.6, `bootloader/l4t/l4t.c`, `README.md`)
- https://gitlab.com/switchroot/bootstack/bootstack-build-scripts

## Hekate-Voraussetzung: Minerva / L4T-Sysmodule (belegt)

Hekate `v6.5.6` prüft beim Start eines `l4t=1`-Eintrags auf Erista (T210) zwingend:
- `bootloader/sys/libsys_minerva.bso` — Minerva Training Cell (DRAM-Frequenztraining). Fehlt die Datei, bricht Hekate mit `L4T Error: Minerva missing! Update bootloader folder!` ab (`bootloader/l4t/l4t.c`, `minerva_get_mtc_table()`).
- `bootloader/sys/l4t/sc7entry.bin`, `bpmpfw.bin`, `sc7exit.bin` — L4T-Firmware mit Hekate-REV `0x37524556` (Trailer prüft Hekate `_l4t_sd_load`).
- `${boot_prefixes}/bl31.bin` und `${boot_prefixes}/bl33.bin` — hier `/switchroot/arch/bl31.bin`, `/switchroot/arch/bl33.bin`.

Quelle: https://github.com/CTCaer/hekate/releases/tag/v6.5.6
Asset: `hekate_ctcaer_6.5.6_Nyx_1.9.5.zip`
Provider-SHA256 (GitHub Release API `digest`): `879d539350d830c6afb4d8f6baf5a7c604dc63c162899074e38441a663a47cf7`
Selbst berechnete SHA256: identisch.

Extrahierte Dateien (unter `out/hekate/bootloader/sys/`, kopieren nach `SD:/bootloader/sys/`):

| Datei | SHA256 |
|---|---|
| `libsys_minerva.bso` | `73d6c05475e530a3e098065024a5a3bbde5a2371123081904c8ac0cb7bae395b` |
| `libsys_lp0.bso` | `38b73773d47014841823c72cade509e1986cf1c0809e39c64a20cc2186c4d4f2` |
| `l4t/sc7entry.bin` | `676aedce279d0912bb30c1e06c28b6cbfbaee24f7b21cb8e1f7da422b34b28cf` |
| `l4t/bpmpfw.bin` | `943463950880ae7892a1eb8d3a280b3f86083bca0164c663bf4126210be73ecb` |
| `l4t/sc7exit.bin` | `5e9ce4dd187145c096043509aa8e5a576668bdf8c6781d7bc70bece2aaca79a3` |

Hekate ist GPLv2 (Open Source); keine proprietäre Firmware im Repo, `downloads/` und `out/` sind gitignored.

## Bootchain-Quelle: Armada (belegt)

Release: https://github.com/ETCHDEV/armada/releases/tag/switch-2026.12.08
Asset: `armada-switch-sd-files.zip` (lokal `downloads/armada/armada-sd-files.zip`)
Provider-SHA256SUMS und selbst berechnete SHA256: `9e1f9fbc070b73a9d7a2e492ddd4bdaa2771c0dad836049b1d736dd2d9354b6e` (match).
NOTICE (nicht im ZIP): https://raw.githubusercontent.com/ETCHDEV/armada/nintendo-switch/devices/nintendo-switch/NOTICE.md
(`bl31.bin` = switchroot L4S ATF, BSD-3-Clause).

Verwendete Fremddateien aus `downloads/armada/extracted/switchroot/armada/`:

| Datei | SHA256 | Verwendung |
|---|---|---|
| `bl31.bin` | `27685b5bfc5f465b561c3bef63a919eb3168823ea417f9ecdabe46174fc8e797` | direkt nach `out/boot/` |
| `bl33.bin` | `8873ba3b3c0a4bde2a3e9bb2c3fe6fa31dff99f14d52458587734d392b2b7a0c` | direkt nach `out/boot/` |
| `uImage` | `649c83d1b109081f556744956a17d284e28b5d5776933d6d43d47bc30f96d0c2` | Header-Referenz (`mkimage -l`) |
| `initramfs` | `576b9d63c4082b13bd1acfaf380e07a33429997b8b56181d4aea78f41225b482` | Header-Referenz (`mkimage -l`) |
| `boot.scr` | `4f1d23a125b6a4c0426e5a6759bca0b3a1dcb2fc99e76b6fdf765e4292abfb76` | Vorlage für Adressen/DTB-Auswahl/Cmdline |
| `nx-plat.dtimg` | `e0412ccde5ee1170722ce1aea3f4cd03160d6ea3039987a3d19b8dcc17c61590` | Format-Referenz (32-Byte-Entries, Header-Feld6=1000) |
| `L4T-armada.ini` | `5740afb70437e6868fba832cbe214b2ef55255ebe19ba99ed7ea4d5d6c0860b0` | INI-Vergleich |
| `.armada-boot.id` | `ce29302539e29c82d42b4ea737c78c22028e6320a113252194ae70d6f1a81e4a` | Referenz |

Eigene Boot-Artefakte: `boot/boot.cmd` -> `out/boot/boot.scr`, `boot/mkinitcpio.conf` -> `out/boot/initramfs`, `out/kernel/Image` -> `out/boot/uImage`, `scripts/mk_nx_dtimg.py` -> `out/boot/nx-plat.dtimg`, `boot/hekate-ipl-arch.ini` -> `out/boot/hekate-ipl-arch.ini`.

`mkimage -l` Armada-Referenz vs. eigene Parameter:
- `uImage`: `AArch64 Linux Kernel Image (uncompressed)`, `80200000`/`80200000` -> `-A arm64 -T kernel -C none -a 0x80200000 -e 0x80200000`.
- `initramfs`: `AArch64 Linux RAMDisk Image (uncompressed)`, `00000000`/`00000000`, Payload zstd-cpio -> `-A arm64 -T ramdisk -C none` (Header wie Referenz, Payload zstd).
- `boot.scr`: `AArch64 Linux Script (gzip compressed)` -> `-A arm64 -T script -C gzip -O linux`.

## Rootfs: Arch Linux ARM (belegt)
https://ca.us.mirror.archlinuxarm.org/os/ArchLinuxARM-aarch64-latest.tar.gz + `.sig`
SHA256: `42a4eeaa038994ffd31fa173256ef2f0ef511358eeb41b9ea1f8626391b9b319`
GPG-Key-Fingerprint (temp `GNUPGHOME`, exakt geprüft): `68B3537F39A313B3E574D06777193F152BDBE6A6`; `gpg --batch --verify` Exit 0. MD5-only abgelehnt.

## Kernel-Baseline / Patch-Auswahl
Upstream: https://gitlab.com/l4t-community/kernel/linux-nx.git @ `07e0c419b9f53fd74c82cf918dab939e45484f73` (`nx/v7.4`), Release `7.4.0-rc1-g07e0c419b9f5-dirty`, `GPIO_SHARED_PROXY=y`.

Referenz: https://github.com/JumpLink/linux-nx, Branch `nx-7.4`, Head `95b2e311b03c361c064c0d557e4f60a7405d20eb` (BASE identisch zu unserer Baseline).

Übernommen: `0001,0002,0003,0004,0005,0006+0007,0008,0009,0012,0013,0014,0015,0016`.
Ausgeschlossen: `0010,0011` (GPU-Debug / Phase 4). `0006` ist debug-only, aber nötiger Kontext für das funktionale `0007` (DSI host-trigger clear).

## Offene Hardware-Punkte (UNGEPRÜFT)
V1/Erista Display/Panel/DSI (Login sichtbar?), Ext4-Caps/ACLs im fertigen Image, BCM4356 WLAN/BT-Firmware (`brcmfmac4356-pcie`, `BCM4356A3.hcd`), LSE in final installierten Paketen, Suspend/Resume, JumpLink `0011` (GPU) deferred.
Bestätigt: Zusammenspiel Hekate v6.5.6 (Minerva/L4T-Sysmodule) + Armada `bl31.bin`/`bl33.bin` mit unserem `boot.scr`/`uImage`/`initramfs`/`nx-plat.dtimg` und ext4-Rootfs `LABEL=SWR-ARCH` bootet auf echter V1-Hardware.
