# Wi-Fi / Bluetooth firmware for `nintendo,icosa` (BCM4356A3)

Target: Nintendo Switch V1 (Erista, T210, `tegra210-odin`), `l4t-community/kernel/linux-nx`
commit `07e0c419b9f53fd74c82cf918dab939e45484f73` (`nx/v7.4`), release
`7.4.0-rc1-g07e0c419b9f5-dirty`. All SHA-256 values below were computed locally on
2026-12-26 from the downloaded/extracted artifacts; no firmware is committed to this
repository (`downloads/`, `out/` and `build/` are gitignored).

## Boot log symptoms and how filenames are resolved

- `brcmfmac ... Timeout on response for query command, firmware is dead` comes from
  `drivers/net/wireless/broadcom/brcm80211/brcmfmac/msgbuf.c:517`. It is a timeout on a
  query command during PCIe msgbuf initialization, i.e. the loaded firmware/NVRAM did not
  come up on this chip.
- `brcm/BCM4356A3.nintendo,icosa.hcd` is requested by `drivers/bluetooth/btbcm.c:655-679`.
  The UART subver `0x2409` maps to `hw_name = "BCM4356A3"`, and `/compatible[0]` in
  `tegra210-odin.dtb` is `nintendo,icosa`, giving `brcm/BCM4356A3.nintendo,icosa.hcd`
  first and `brcm/BCM4356A3.hcd` as fallback. `btbcm` uses `firmware_request_nowarn`,
  so a missing HCD is non-fatal for boot, but Bluetooth/Joy-Con pairing is degraded.
- `arch/arm64/boot/dts/nvidia/tegra210-odin.dts:55-58` declares the Wi-Fi device as
  `compatible = "brcm,bcm4356-fmac"; brcm,board-type = "nintendo,icosa"; brcm,reset_on_wake;`
  on PCIe port 1 (`pcie@1003000`).
- `brcmfmac` (`pcie.c:85-100,2239-2260`, `firmware.c:626-660,808-870`) constructs
  `brcm/brcmfmac4356-pcie.{bin,txt,clm_blob}` and tries the board-specific form
  `brcm/brcmfmac4356-pcie.nintendo,icosa.{bin,txt,clm_blob}` first. `.txt` (NVRAM) and
  `.clm_blob` are optional (`BRCMF_FW_REQF_OPTIONAL`), `.bin` is mandatory.
- Our kernel config already enables `CONFIG_BRCMFMAC=m`, `CONFIG_BRCMFMAC_PCIE=y`,
  `CONFIG_BT_BCM=y`, `CONFIG_BT_HCIUART_BCM=y`, `CONFIG_PCI_TEGRA=y` and
  `CONFIG_FW_LOADER_COMPRESS_XZ=y`.
- Our current rootfs (`linux-firmware`) only has the generic Cypress files
  `brcm/brcmfmac4356-pcie.bin` -> `../cypress/cyfmac4356-pcie.bin` (7.35.180.197,
  `4356a2-roml`, 616174 bytes) and `brcm/brcmfmac4356-pcie.clm_blob` (5750 bytes),
  plus x86/other-board `.txt` files. There is no `nintendo,icosa` NVRAM and no
  `BCM4356A3.hcd`. The generic `.bin` is built for the 4356a2 ROM, not the Switch's
  4356A3; together with the missing Switch NVRAM this is the most likely cause of the
  "firmware is dead" message. **Wi-Fi on real V1 hardware is now user-verified as working** after installing the verified Armada firmware set; Bluetooth patchram loading (build `0112`) is also verified, while Bluetooth runtime pairing/function remains **UNVERIFIED**.

## File matrix

| Project | Wi-Fi `.bin` | NVRAM `.txt` | `.clm_blob` | Bluetooth `.hcd` |
|---|---|---|---|---|
| Armada | generic `brcmfmac4356-pcie.bin` (Fedora) | `brcmfmac4356A3-pcie.txt` (L4S BSP), installed as `brcmfmac4356-pcie.txt` + board symlinks | generic `brcmfmac4356-pcie.clm_blob` (Fedora) | `BCM4356A3.hcd` from `BCM4356A3.hcd.ihex` (HOS 15.0.0) |
| Switchroot L4T / LineageOS | generic `brcmfmac4356-pcie.bin` (L4S/Armada path) or Switch-specific `brcmfmac4356A3-pcie.bin` (L4T kernel ihex, HOS 14.0.0) | `brcmfmac4356A3-pcie.txt` (HOS stock dump, `ccode=XZ`) or L4S BSP variant (`ccode=0`) | `brcmfmac4356-pcie.clm_blob` (mdarcy Android stock dump) | `CYW4356A3_001.004.009.0092.0095.bin` (HOS stock dump) or newer `BCM4356A3.hcd` (HOS 15.0.0) |
| JumpLink / VibeOS | generic `brcmfmac4356-pcie.bin` (`linux-firmware`) | not shipped; **UNVERIFIED** which board NVRAM users install | generic `brcmfmac4356-pcie.clm_blob` (`linux-firmware`) | `BCM4356A3.hcd` taken by the user from their Switchroot Android image |

### Armada (`ETCHDEV/armada`, branch `nintendo-switch`, release `switch-2026.12.08`)

Source: `devices/nintendo-switch/build.sh`, `devices/nintendo-switch/boot.txt`,
`devices/nintendo-switch/NOTICE.md`, and the locally extracted
`armada-switch-sd-files.zip` initramfs.

| File (installed name) | Upstream source | License | Size / SHA-256 |
|---|---|---|---|
| `usr/lib/firmware/brcm/brcmfmac4356-pcie.bin` (uncompressed) | Fedora `brcmfmac-firmware` / `linux-firmware` (`brcm/brcmfmac4356-pcie.bin`, symlink to `cypress/cyfmac4356-pcie.bin`); version unpinned in `build.sh`, hash verified against Arch `linux-firmware-broadcom 20261224-1` and our rootfs | Cypress Wireless Connectivity Devices EULA (`LICENSES/LICENCE.cypress` in `linux-firmware`: object-code redistribution only, no modification); Fedora `LicenseRef-Fedora-Firmware` | 616174 B / `ce4ed5a7389634c37c1920b0d70e12c4be17e43cc6f191800240c3aa02e20ca2` |
| `usr/lib/firmware/brcm/brcmfmac4356-pcie.txt` (+ symlinks `brcmfmac4356-pcie.{nintendo,switch,nvidia,fric,nvidia,odin,nvidia,vali}.txt`) | switchroot L4S BSP `nvidia-l4t-bsp-32.7.6` COPR; originally `l4t-community/gnu-linux/l4s-pipeline` commit `d4b5857969f044f421d52cce3143aa31adbd7c0d`, `switch-l4t-configs/network/switch-wireless-nvram/usr/lib/firmware/brcm/brcmfmac4356A3-pcie.txt` | No separate license file; proprietary NVIDIA/switchroot BSP NVRAM (`LicenseRef-NVIDIA-Tegra` on the BSP package) | 2758 B / `b9904e46adf3fed5c45f4d490c907ad5729f253a165d2690546d8882cdca6e11` |
| `usr/lib/firmware/brcm/brcmfmac4356-pcie.clm_blob` (uncompressed) | Fedora `brcmfmac-firmware` (`brcm/brcmfmac4356-pcie.clm_blob`, `Cypress.CYW4356 1.27.1`) | Cypress EULA (`LICENCE.cypress`) | 5750 B / `8107aa3926c7a4ec35d8a0c508d5b563fa8b0b4a146aa912d6f3b2b4c06c1e4f` |
| `usr/lib/firmware/brcm/BCM4356A3.hcd` (also in initramfs) | Converted from Intel HEX `firmware/brcm/BCM4356A3.hcd.ihex` at `l4t-community/kernel/l4t-kernel-4.9` commit `6500d468184d6e5b9e32609cf20716867af75a75`; "BCM4356A3 UART 37.4 MHz wlbga_bu", found in Switch HOS 15.0.0; ihex SHA-256 `3a364c3bd0893acd864e315a581fee27b36f2d5f07d4671f18e96a3bf01e2f66` | Broadcom firmware license, marked redistributable in Armada `NOTICE.md`; proprietary binary, no modification | 39008 B / `761a2c26f2bce5b0c4ed6efa8a3dc07e0ccea1dcd284e82cbfdb421907d27cab` (identical to the file in `armada-switch-sd-files.zip`'s initramfs) |

Notes: `build.sh` explicitly rejects the BSP's `bcm4354.hcd` (different part, `hci_bcm`
fails with `-22`) and decompresses `.xz` firmware because "nouveau and the BCM4356 drivers
failed to load the .xz copies". `boot.txt` sets `firmware_class.path=/lib/firmware/`
and optionally `brcmfmac.vht_mask=12` (disables VHT80 bonding). The L4S NVRAM contains
the fixed MAC `98:b6:e9:42:0d:32` and `ccode=0`; a per-console MAC should be used on
real hardware. Exact Fedora package version used for the 2026.12.08 release build is
not pinned (`UNVERIFIED`), so the two Fedora hashes document the current upstream bytes.

### Switchroot L4T (`gitlab.com/switchroot/android/nx-firmware`, L4S BSP, `l4t-kernel-4.9`, LineageOS)

| Role | File / source | License | SHA-256 |
|---|---|---|---|
| Generic Wi-Fi `.bin` (L4S/Armada path) | `brcmfmac4356-pcie.bin` from `linux-firmware` (Fedora/Arch), `7.35.180.197`, `4356a2-roml` | Cypress EULA (`LICENCE.cypress`) | `ce4ed5a7389634c37c1920b0d70e12c4be17e43cc6f191800240c3aa02e20ca2` |
| Switch-specific Wi-Fi `.bin` | Converted from `firmware/brcm/brcmfmac4356A3-pcie.bin.ihex` at `l4t-community/kernel/l4t-kernel-4.9` commit `6500d468184d6e5b9e32609cf20716867af75a75`; `7.35.252.108 (c216b7c)`, Ucode 1020.228, from HOS 14.0.0 (commit `b784a232`); ihex SHA-256 `dabc8a9be752b6f8fb0ea6ca08d5f36cafd6b1a30b89cda7d721644d5ed74e3c` | Proprietary Broadcom/Infineon firmware; kernel tree `COPYING` (GPL-2.0) covers sources, not binary blobs; no separate license file in `firmware/brcm/` | 65536 B / `35c412a1bc2a698524ab7b0aabea7577b43e8af087bf5810b6908e83c278d216` |
| NVRAM (HOS dump) | `brcmfmac4356A3-pcie.txt` from `gitlab.com/switchroot/android/nx-firmware` (`main`, "nx HOS stock dump", `ccode=XZ`, `macaddr=00:90:4c:1a:a0:01`); LineageOS `android_device_nintendo_nx` installs it as `brcmfmac4356-pcie.nvidia,{odin,modin,vali,fric}.txt` | No license file in `nx-firmware`; proprietary HOS dump | 2758 B / `68d581a062816efe508d22cae7221c5f46528de8b57439d0b220fb4c8584f23b` |
| NVRAM (L4S BSP) | `brcmfmac4356A3-pcie.txt` from `l4s-pipeline` commit `d4b58579...` (`ccode=0`, `macaddr=98:b6:e9:42:0d:32`) | Proprietary BSP NVRAM (`LicenseRef-NVIDIA-Tegra`) | 2758 B / `b9904e46adf3fed5c45f4d490c907ad5729f253a165d2690546d8882cdca6e11` |
| CLM blob | `brcmfmac4356-pcie.clm_blob` from `gitlab.com/switchroot/android/nx-firmware` (`main`, "mdarcy Android stock dump"); LineageOS installs as `vendor/firmware/brcmfmac4356-pcie.clm_blob` | No license file in `nx-firmware`; proprietary Broadcom CLM data | 2084 B / `b7d9d2f269d5e4fa8db26da493e6ac0b6549fe07c3d3cf4a6e52a11b7ff8c604` |
| BT patch (older HOS dump) | `CYW4356A3_001.004.009.0092.0095.bin` from `nx-firmware` (`main`, "nx HOS stock dump"); LineageOS `vendor/nx-vendor.mk` installs it as `BCM4356A3.hcd` | No license file in `nx-firmware`; proprietary HOS dump | 38950 B / `891c36e8bbfa99c50e9653adfd2ce289639d6ebc08af60cdc5401d8eba5085ea` |
| BT patch (newer HOS dump) | `BCM4356A3.hcd` converted from `BCM4356A3.hcd.ihex` at `l4t-kernel-4.9` commit `6500d468...` (HOS 15.0.0) | Broadcom firmware license (Armada `NOTICE.md`) | 39008 B / `761a2c26f2bce5b0c4ed6efa8a3dc07e0ccea1dcd284e82cbfdb421907d27cab` |

LineageOS also copies `brcmfmac4356-pcie.bin` from its stock `vendor/nvidia/common/rel-shield-r/bcm/bcm4356/` path; no public SHA-256 for that exact vendor copy was verified here (**UNVERIFIED**).

### JumpLink / VibeOS (`JumpLink/linux-nx`, branch `nx-7.4`, HEAD `95b2e311b03c361c064c0d557e4f60a7405d20eb`)

`JumpLink/linux-nx` contains patches only, no firmware files. Its `README.md` states:
"GPU, xusb and Wi-Fi firmware come from `linux-firmware`. The Bluetooth patch file
(`BCM4356A3.hcd`) is Broadcom's and is not redistributed here; the user takes it from
their own Switchroot Android image."

- `.bin`: `brcm/brcmfmac4356-pcie.bin` from `linux-firmware` (Arch
  `linux-firmware-broadcom 20261224-1`: Cypress EULA,
  `ce4ed5a7389634c37c1920b0d70e12c4be17e43cc6f191800240c3aa02e20ca2`).
- `.clm_blob`: `brcm/brcmfmac4356-pcie.clm_blob` from `linux-firmware` (Cypress EULA,
  `8107aa3926c7a4ec35d8a0c508d5b563fa8b0b4a146aa912d6f3b2b4c06c1e4f`).
- NVRAM `.txt`: not specified in the repository; a Switch NVRAM
  (`brcmfmac4356A3-pcie.txt` / `brcmfmac4356-pcie.nintendo,icosa.txt`) is still needed
  for full board calibration. Which exact file VibeOS users install: **UNVERIFIED**.
- `.hcd`: `BCM4356A3.hcd` from the user's Switchroot Android image (for example
  `891c36e8bbfa99c50e9653adfd2ce289639d6ebc08af60cdc5401d8eba5085ea` or
  `761a2c26f2bce5b0c4ed6efa8a3dc07e0ccea1dcd284e82cbfdb421907d27cab`);
  proprietary Broadcom license.
- None of the 16 patches in `JumpLink/linux-nx` modify `brcmfmac` or `btbcm`
  (`0015` adds Joy-Con Bluetooth pairing slots, `0016` enables `hid-nintendo`).

## Does `linux-nx` need kernel patches for this?

- **For Wi-Fi firmware loading: no.** The `l4t-community/kernel/linux-nx` baseline
  already has the PCIe node with `brcm,board-type = "nintendo,icosa"`, the
  `CONFIG_BRCMFMAC_PCIE` driver and upstream board-specific/generic firmware lookup.
  Installing the correct, **uncompressed** firmware files under
  `/usr/lib/firmware/brcm/` is sufficient at the kernel level. Armada's `brcmfmac.vht_mask=12`
  bootarg is an optional workaround for VHT80, not a kernel patch.
- **Compression caveat:** although our config has `CONFIG_FW_LOADER_COMPRESS_XZ=y`,
  Armada's `build.sh` decompresses `.xz` firmware because `nouveau` and the BCM4356
  driver failed to load the `.xz` copies. Whether that also affects our kernel is
  **UNVERIFIED**; install uncompressed files.
- **Bluetooth-only test on our V1 (2026-12-27, VERIFIED):** `brcm/BCM4356A3.nintendo,icosa.hcd`
  is included in the initramfs (SHA256 `761a2c26...`), while `nvidia/gm20b/*` was
  removed and nouveau disabled with `nouveau.modeset=0` because GM20B firmware in
  the initramfs hung boot on V1. On real V1 the Bluetooth patchram loads
  (build `0112`) and boot works with `nouveau.modeset=0`. Bluetooth runtime
  pairing/function remains **UNVERIFIED**.
- **Bluetooth / Joy-Con (separate from Wi-Fi):** Armada carries three optional
  Switch-specific patches on top of `linux-nx` —
  `0018-Bluetooth-btbcm-Add-the-BCM4356A3-default-address.patch`,
  `0019-Bluetooth-hci_bcm-Check-the-BD-address-when-no-patch.patch`, and
  `0020-arm64-tegra-fric-give-Bluetooth-its-LPO-clock.patch` (32 kHz LPO clock).
  These address the BD address and 32 kHz clock when the HCD patch is absent or Joy-Cons
  are used, not Wi-Fi firmware loading. Their behavior on our V1 is **UNVERIFIED**.
- **Recommended test order on V1** (all **UNVERIFIED** until run on hardware): install
  the Switch NVRAM as `brcm/brcmfmac4356-pcie.nintendo,icosa.txt` (using a unique
  per-console `macaddr=`), plus the Switch-specific
  `brcm/brcmfmac4356-pcie.nintendo,icosa.bin` (`35c412a1...`) and a matching
  `brcm/brcmfmac4356-pcie.nintendo,icosa.clm_blob` (`b7d9d2f2...`), and
  `brcm/BCM4356A3.hcd` (`761a2c26...`); reload `brcmfmac` and check `dmesg`, `ip link`,
  and `nmcli device wifi list`. If `"firmware is dead"` persists with the Switch-specific
  firmware, only then investigate PCIe reset/clock/regulator or msgbuf fixes in the
  kernel; no such patch is needed merely to load firmware.

## License and redistribution

All files listed are proprietary binary firmware (Cypress EULA, Broadcom Software
License Agreement, or Nintendo HOS / Android stock dumps). None are free software; the
GPL-2.0 kernel `COPYING` does not license the binary blobs in `firmware/`. Do not commit
firmware to this repository; obtain it from your own console dump or vendor firmware
packages and comply with the applicable license.

## Sources

- https://github.com/ETCHDEV/armada (branch `nintendo-switch`, release `switch-2026.12.08`)
- https://gitlab.com/switchroot/android/nx-firmware (`main`)
- https://gitlab.com/l4t-community/kernel/l4t-kernel-4.9 (commit `6500d468184d6e5b9e32609cf20716867af75a75`)
- https://gitlab.com/l4t-community/gnu-linux/l4s-pipeline (commit `d4b5857969f044f421d52cce3143aa31adbd7c0d`)
- https://review.lineageos.org/c/LineageOS/android_device_nintendo_nx
- https://github.com/JumpLink/linux-nx (branch `nx-7.4`, `README.md`, `build.sh`)
- https://git.kernel.org/pub/scm/linux/kernel/git/firmware/linux-firmware.git (`WHENCE`, `LICENSES/LICENCE.cypress`, `LICENSES/LICENCE.broadcom-bcm43xx`)
- https://archlinux.org/packages/core/any/linux-firmware-broadcom/
- Local kernel: `build/kernel/linux-nx` (DTS, `brcmfmac`, `btbcm`), `out/kernel/config`, `build/rootfs/usr/lib/firmware/brcm/`
