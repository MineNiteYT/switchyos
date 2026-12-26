# Phase 1 Recherche (verifiziert)

Stand: 2026-12-23 (Datum laut Agent-Umgebung). Alle Angaben unten sind nur so gut wie die verlinkte Quelle zum Abrufzeitpunkt.

## 1) l4t-community linux-nx (Kernel)

### Repos / Organisation
- GitLab-Gruppe `L4T-Community / Kernel / linux-nx`: https://gitlab.com/l4t-community/kernel/linux-nx
  - API-verifiziert (`/api/v4/projects/l4t-community%2Fkernel%2Flinux-nx`): `default_branch = nx/v7.4`, `last_activity_at = 2026-11-07T12:09:56.346Z`, `forks_count = 1`, `description = None`.
- Mirror/Fork `manu-romero-411/linux-nx`: https://gitlab.com/manu-romero-411/linux-nx (API: default `nx/v7.4`, letzter Commit 2026-12-10 `9999f040` auf Branch `nxd/v7.4-rc6`; Fork-Aktivität, nicht Upstream).

### Branches / aktueller Commit (API-verifiziert)
Quelle: GitLab API `.../repository/branches?per_page=50` für `l4t-community/kernel/linux-nx` (abgerufen 2026-12-23).

| Branch | Commit | Commit-Datum | Default |
|---|---|---:|---|
| `nx/v7.4` | `07e0c419` (`07e0c419b9f53fd74c82cf918dab939e45484f73`) | 2026-11-07T18:34:17.000+07:00 | ja |
| `nx/v7.2` | `303cff5f` | 2026-08-25T00:02:34.000+07:00 | nein |
| `nx/v6.18-oled` | `80f1e68e` | 2026-08-25T00:01:38.000+07:00 | nein |
| `nx/v6.17` | `22eb1eff` | 2025-12-20T12:53:15.000+07:00 | nein |
| `nx/v6.16` | `35c00c85` | 2026-05-22T23:36:25.000+07:00 | nein |
| `6.12-non-gki` | `1529c657` | 2025-11-11T15:25:56.000+00:00 | nein |

Neuester Commit auf `nx/v7.4` (API `/repository/commits?ref_name=nx/v7.4&per_page=1`): `07e0c419` "drm/nouveau: add exec job fences with bookkeep usage" (2026-11-07).

### Device Tree für Switch V1 (Erista)
Quelle: Repo-Tree `arch/arm64/boot/dts/nvidia/` auf `nx/v7.4` (GitLab API / raw):
- `tegra210-odin.dts` (Erista / V1, `compatible = "nintendo,icosa", "nvidia,tegra210"`, Modell "Nintendo Switch (2017)")
- `tegra210b01-odin.dts` (Mariko V2)
- `tegra210b01-vali.dts` (Lite)
- `tegra210b01-fric.dts` (OLED)
- Gemeinsame Basis: `tegra210-nx.dtsi` (enthält u.a. `chosen.bootargs` mit `root=/dev/mmcblk0p2 ... console=fb0 console=ttyGS0` und simple-framebuffer-Node; für unser SD-Layout muss das angepasst werden).

Makefile-Eintrag (raw `arch/arm64/boot/dts/nvidia/Makefile`): baut `tegra210-odin.dtb` unter `CONFIG_ARCH_TEGRA_210_SOC`.

### Defconfig
Quelle: `arch/arm64/configs/nintendo_switch_defconfig` (raw, `nx/v7.4`).
- Vorhanden; ARM64 Tegra, `CONFIG_ARCH_TEGRA=y`, `CONFIG_PREEMPT=y`, `CONFIG_CMA=y`, `CONFIG_KEXEC=y`, `CONFIG_ZSWAP=y` mit ZSTD-Default, BPF/CGROUPS aktiv.
- Enthält keine offensichtliche ARMv8.1/LSE-Forcierung (kein LSE-spezifisches Flag gesehen; vollständige Bewertung folgt beim Build). **UNGEPRÜFT**: ob alle für Desktop nötigen Treiber (DRM/NVK-Userspace-Abhängigkeiten, WiFi/BT/Audio HID/Joy-Con) im Defconfig aktiviert sind.

### Observations / Risiko
- `nx/v7.4` ist ein Mainline-basierter Branch (Kernel-Makefile/README ist Mainline-Stil "Linux kernel"). Das passt zum Ziel "linux-nx 7.x (l4t-community), nicht L4T 4.9".
- Der Branch enthält Switch-spezifische DTS/Defconfig; die genaue Patch-/Treiber-Abdeckung (Display/Audio/WiFi/Joy-Con/Dock/USB) muss gegen reale Hardware getestet werden.

## 2) Bekannte funktionierende Ports / Referenzen

### ETCHDEV/armada (Switch-Port von Armada Linux)
Quelle: https://github.com/ETCHDEV/armada (README/Struktur abgerufen 2026-12-23).

- Status laut README: "unofficial port", getestet nur auf Switch OLED; V1/V2/Lite "built in ... but never run on those consoles". Für unser V1-Ziel ist das ein **Risiko/Referenz**, kein Fertigbeweis.
- Boot: hekate -> U-Boot (bl33) -> boot.scr -> kernel+initramfs+DTB (`nx-plat.dtimg`), SD-Partitionierung über hekate (L4T-Partition), Boot-Dateien in `switchroot/` auf FAT32. Passt zur L4T-Bootkette.
- Kernel: "switchroot's mainline Linux-NX kernel" (README). Das `Justfile`/Build-Details waren per raw-URL nicht direkt abrufbar (404 auf vermuteten Pfaden); Kernel-Patchsatz daher **UNGEPRÜFT** im Detail. Lizenz-Hinweis im Repo: Port-Dateien GPL-2.0-or-later, importierte Patches behalten Upstream-Lizenz.
- Erista-spezifisch: README nennt V1-Device-Tree `tegra210-odin`; keine Erista-Tests. Bekannte Einschränkungen: kein echter Sleep (Tegra210 SC7 Resume fehlt), Dock/TV-Output nicht eingerichtet.
- Relevanz: gute Referenz für Boot-Artefakte (nx-plat.dtimg, boot.scr-Layout, hekate-Ini), Paket-/Userspace-Integration, bekannte Switch-Limitierungen.

### switchroot / L4T-Community (klassischer 4.9 L4T-Pfad)
Quellen: GitLab API `switchroot/kernel/*` (abgerufen 2026-12-23).
- `switchroot/kernel/l4t-kernel-4.9` (default `lineage-19.1`, letzter Commit 2023-08-29) und `l4t-kernel-nvidia` (default `lineage-19.1`, 2023-10-20) sind der alte 4.9 BSP-Pfad. **Nicht Ziel dieses Projekts**, aber nützlich als Referenz für DTS/Hardware-Details.
- `switchroot/kernel/l4t-kernel-build-scripts` (default `master`, letzter Commit 2024-05-14) enthält `l4t-linux-build.sh`: baut 4.9-Kernel aus `CTCaer/switch-l4t-kernel-4.9` + nvidia/nvgpu/soc/platform Repos, erzeugt `uImage` + `nx-plat.dtimg` (mkdtimg mit `tegra210-odin/tegra210b01-odin/vali/fric`). **Wichtig als Referenz für das dtimg-Format/IDs**, aber es baut explizit 4.9 (nicht 7.x) und pinned Linaro GCC 7.
- `switchroot/kernel/l4t-platform-t210-switch` (default `linux-5.0.0-dev`, letzter Commit 2023-10-21) enthält DTS für nx (`tegra210-odin.dts` etc. + `nx/` Unterordner) - Referenz für Hardware-Nodes.
- Fail0verflow Linux (https://wiki.postmarketos.org/wiki/Nintendo_Switch_(nintendo-nx)): historischer Mainline-4.16-Port, veraltet, aber Ursprung der Switch-Mainline-Arbeit. Nur historischer Kontext.

### JumpLink/L4S
- https://github.com/JumpLink/L4S war beim Abruf nicht per Webfetch erreichbar ("Unable to fetch") und auch per direktem raw-README nicht gefunden (404 auf vermuteten Pfaden). **UNGEPRÜFT**: aktueller Inhalt/Status, ob Erista-Patches relevant sind. Muss in Phase 2/Recherche nachgezogen werden (GitHub-API oder Clone prüfen).

### Bekannte Erista-Risiken aus Referenzen
- V1 nur bootbar auf unpatched/RCM-fähigen Einheiten (hekate/RCM Voraussetzung; Quelle: Armada README, Switchroot-Wiki).
- Erista-spezifischer Device Tree (`tegra210-odin.dts`, Icosa) existiert in linux-nx; Mariko/OLED/Lite haben eigene DTBs. Kein V1-Hardwaretest in Armada belegt.
- Realer Suspend/Resume auf Tegra210 Mainline unklar (Armada: "Mainline Tegra210 suspend does not resume yet").
- Display/Panel (DSI) auf Erista unterscheidet sich von OLED; muss separat geprüft werden.

## 3) Bootkette (Hekate / L4T)

Quellen: Switchroot Wiki (https://wiki.switchroot.org/wiki/linux, https://wiki.switchroot.org/wiki/linux/linux-boot-configuration), hekate README (https://github.com/CTCaer/hekate), alarm-tegra-x1 BRINGUP (https://notdouble.com/p/alarm-tegra-x1/raw/BRINGUP.md), l4t-kernel-build-scripts.

### Kette
1. Hekate (RCM Payload, auf SD/FAT32) zeigt Boot-Eintrag.
2. Hekate lädt L4T-Stack: `bl31.bin` (ATF/Trust Firmware) + `bl33.bin` (U-Boot) aus dem konfigurierten `boot_prefixes`-Ordner.
3. U-Boot führt `boot.scr` aus (U-Boot-Script, mit `mkimage` gebaut).
4. `boot.scr` lädt Kernel (`uImage`), Initramfs (`initramfs` oder ähnlich) und Device Tree (`nx-plat.dtimg` oder DTB je nach Setup) und setzt Bootargs.
5. Linux bootet, initramfs mountet Rootfs (per Label/UUID/Partition) und wechselt ins System.

### Hekate-INI (Switchroot-Wiki / alarm-tegra-x1 Beispiele)
Minimalbeispiel (Quelle: switchroot wiki / alarm-tegra-x1 BOOTSTACK_PLAN):
```ini
[Switch Arch]
l4t=1
boot_prefixes=/switchroot/arch/
id=SWR-ARCH
# oder: rootdev=mmcblk0p2 (wenn kein FS-Label)
# uart_port=0
# r2p_action=bootloader
```
Wichtige Keys (Wiki): `l4t=1`, `boot_prefixes` (Ordner mit Boot-Artefakten), `id` (FS-Label zur Rootfs-Suche, mandatory wenn kein `rootdev`), `rootdev`, `uart_port`, `r2p_action`.

### SD/Partitionslayout (Switchroot-typisch)
- FAT32 (SD-Root, hekate/bootloader/switchroot/install). Enthält u.a. `bootloader/hekate_ipl.ini`, `bootloader/ini/*.ini`, `switchroot/<name>/...`, `switchroot/install/l4t.XX`.
- L4T/ext4-Partition (Rootfs) - von hekate "Flash Linux" aus `l4t.XX`-Teilen geschrieben oder manuell per dd auf Partition.
- ARMv8.0-Constraint: Userspace muss für Cortex-A57/AArch64 ohne LSE gebaut sein (ALARM aarch64 ist generisch; Paket-Kompatibilität prüfen).

### Boot-Artefakte pro Distro-Ordner (typisch)
`bl31.bin`, `bl33.bin`, `boot.scr`, `uImage`/`Image.gz`, `initramfs`, `nx-plat.dtimg` (oder DTB). Genaue Namen hängen von boot.scr/U-Boot-Build ab. **UNGEPRÜFT**: welches boot.scr/U-Boot-Paket für linux-nx 7.x + unsere Userspace-Kombination am robustesten ist (Switchroot U-Boot vs. alarm-tegra-x1 vs. Armada).

### boot.scr / dtimg
- `boot.scr` wird aus U-Boot-cmd mit `mkimage` gebaut (alarm-tegra-x1, switchroot Praxis).
- `nx-plat.dtimg` wird mit `mkdtimg` (Android libufdt utils) aus DTBs gebaut. L4T-build-script nutzt IDs: `tegra210-odin.dtb --id=0x4F44494E`, `tegra210b01-odin --id=0x4F44494E --rev=0xb01`, `tegra210b01-vali --id=0x56414C49`, `tegra210b01-fric --id=0x46524947`. Diese IDs/Kompatibilität mit hekate/U-Boot müssen gegen unsere Kernel-DTB-Namen verifiziert werden.

## 4) Firmware (GPU / WLAN / Bluetooth)

### GPU
- Nouveau/NVK (Mesa userspace) benötigt NVIDIA Tegra X1 (GM20B) Firmware. Auf Standard-Linux kommt diese typischerweise über `linux-firmware` (nvidia/tegra210/gm20b/*). **UNGEPRÜFT**: exakte Dateiliste/Version für linux-nx 7.x + Mesa-Version, die wir später wählen.
- Keine proprietäre Firmware ins Repo. Paketquelle: `linux-firmware` (Arch Linux ARM extra) oder manuell vom Nutzer bereitgestellt.

### WLAN / Bluetooth (Erista V1)
- V1 (tegra210-odin / Icosa) DTS referenziert `brcm,bcm4356-fmac` (PCIe). Benötigt brcmfmac-Firmware/CLM/TXT (Broadcom/Cypress). Typische Dateien: `brcm/brcmfmac4356-pcie.*` (bin/clm_blob/txt) mit board-spezifischer NVRAM/XTAL/boardtype. **UNGEPRÜFT**: exakter Dateiname/Board-String für Icosa unter Mainline linux-nx 7.x.
- Quelle in Praxis: aus Switchroot/L4T-Paketen oder linux-firmware; board-spezifische NVRAM ggf. aus Switch-Android-Dump. Darf nicht ins Repo committet werden, wenn Lizenz unklar/proprietär.
- Bluetooth: ebenfalls Broadcom (BCM4356) über UART/HCI; benötigt HCD-Patch/Firmware (`BCM4356*.hcd` o.ä.). **UNGEPRÜFT**: exakter Name/Quelle.

### Was der Nutzer selbst beisteuern muss (wahrscheinlich)
- Board-spezifische Broadcom NVRAM/Calib-Dateien, falls nicht redistributierbar/frei verfügbar.
- Alle extrahierten Nintendo/Switch-eigenen Dumps (Kalibrierung etc.) bleiben lokal.

## 5) Arch Linux ARM: Pflegezustand / ARMv8.0-Strategie

Quellen: https://archlinuxarm.org/packages/aarch64/linux-aarch64 (abgerufen 2026-12-23), http://mirror.archlinuxarm.org/aarch64/core/ (Verzeichnisliste), https://archlinuxarm.org/forum/viewtopic.php?f=3&t=16967.

- `linux-aarch64` Paket: Build Date `Tue Dec 22 12:03:15 2026 UTC` (archlinuxarm.org Paketseite). Mirror-Core zeigt aktuelle Paketstände (z.B. `patch-2.8.1-1` vom 2026-10-24). **Befund: aarch64-Repo wirkt aktiv gepflegt.**
- ARMv8.0-Kompatibilität: ALARM beschreibt aarch64 als generische ARMv8-Architektur, aber es gibt keinen separaten "armv8.0-only" Port. Community-Bericht (Forum 2026): ein `Illegal instruction` auf Cortex-A57 wurde auf LSE-optimierte Pakete zurückgeführt; Workaround: `-march=armv8-a+crc+crypto -mtune=cortex-a57` (Quelle: https://archlinuxarm.org/forum/viewtopic.php?f=3&t=16967). Das ist ein **kritisches Risiko** für Tegra X1 (A57 = ARMv8.0, kein LSE/Atomics).
- Konsequenz:
  - Nicht blind ALARM-Binarypakete als komplett sicher annehmen.
  - Für Phase 2 minimal booten und früh auf SIGILL/illegal instruction prüfen.
  - Für kritische Pakete/Kernel eigene Builds mit `-march=armv8-a+crc+crypto -mtune=cortex-a57`.
  - Mögliche Alternativen/Strategien (UNGEPRÜFT/zu evaluieren): eigenes Repo mit rebuildeten Paketen; ArchPOWER nur falls es aarch64/ARMv8.0-kompatible Builds bietet (ArchPOWER ist primär PPC, daher wahrscheinlich nicht passend); Chimera/Void sind andere ABI/Ökosysteme. **Bevorzugter Plan:** ALARM als Basis + gezielte Rebuilds/Blacklist für LSE-problematische Pakete.

## 6) Build-Host / Tooling (für später)

- Build-Host: x86_64 CachyOS (gegeben). Cross-Compile für Kernel: `aarch64-linux-gnu-gcc` (oder Linaro/Bootlin). Kernel 7.x benötigt moderneres GCC als das alte L4T-4.9-Script (das pinnte GCC 7).
- Image-Bau ohne Blockgeräte: Loopback-Image-Dateien, `losetup`, `mkfs.ext4`, `sgdisk/parted` auf Image-Datei. Nur unter `dist/`.
- Rootfs-Extraktion: `bsdtar` aus ALARM-Generic-Tarball; aarch64-Binaries via `qemu-aarch64-static` + binfmt für chroot/Anpassung.

## Quellen (abgerufen 2026-12-23)
- https://gitlab.com/l4t-community/kernel/linux-nx
- https://gitlab.com/api/v4/projects/l4t-community%2Fkernel%2Flinux-nx (+ branches/commits/tree/raw)
- https://gitlab.com/manu-romero-411/linux-nx (API)
- https://gitlab.com/switchroot/kernel/l4t-kernel-4.9 (API branches)
- https://gitlab.com/switchroot/kernel/l4t-kernel-nvidia (API branches)
- https://gitlab.com/switchroot/kernel/l4t-platform-t210-switch (API tree)
- https://gitlab.com/switchroot/kernel/l4t-kernel-build-scripts (raw script/README)
- https://github.com/ETCHDEV/armada (README)
- https://github.com/CTCaer/hekate (Release-Übersicht)
- https://wiki.switchroot.org/wiki/linux
- https://wiki.switchroot.org/wiki/linux/linux-boot-configuration
- https://notdouble.com/p/alarm-tegra-x1/raw/BRINGUP.md
- https://notdouble.com/p/alarm-tegra-x1/file/device-tree/tegra210-nintendo-switch.dts
- https://archlinuxarm.org/packages/aarch64/linux-aarch64
- http://mirror.archlinuxarm.org/aarch64/core/
- https://archlinuxarm.org/forum/viewtopic.php?f=3&t=16967
- https://wiki.postmarketos.org/wiki/Nintendo_Switch_(nintendo-nx)
