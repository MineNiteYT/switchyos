# Switch Arch Linux (Erista/tegra210-odin) - minimal boot script
# Build: mkimage -A arm64 -T script -C gzip -O linux -d boot/boot.cmd out/boot/boot.scr
#
# Vorlage: Armada boot.scr (armada-switch-sd-files.zip, Release switch-2026.12.08)
#   kernload=0xA0000000 initaddr=0x92000000 fdtrload=0xA8000000 fdtraddr=0x8d000000
#   dtimg load ${fdtrload} ${sku} ${fdtraddr} fdtrsize ; bootm ${kernload} ${initaddr} ${fdtraddr}

# boot_dir aus hekate ${prefix} (boot_prefixes in hekate_ipl.ini), sonst Default
if test -n ${prefix}; then
  setenv boot_dir ${prefix}
else
  setenv boot_dir /switchroot/arch/
fi

# Defaults (hekate/bootloader kann überschreiben)
test -n ${devnum}          || setenv devnum 1
test -n ${distro_bootpart} || setenv distro_bootpart 1
test -n ${id}              || setenv id SWR-ARCH
test -n ${rootfstype}      || setenv rootfstype ext4
test -n ${fbconsole}       || setenv fbconsole 0
test -n ${display_model}   || setenv display_model 0
test -n ${uart_port}       || setenv uart_port 0
test -n ${r2p_action}      || setenv r2p_action bootloader
test -n ${autoboot}        || setenv autoboot 0
test -n ${autoboot_list}   || setenv autoboot_list 0
test -n ${sku}             || setenv sku 0

# Adressen (wie Armada)
setenv kernload 0xA0000000
setenv initaddr 0x92000000
setenv fdtrload 0xA8000000
setenv fdtraddr 0x8d000000

echo "== Switch Arch boot =="
echo "devnum=${devnum} part=${distro_bootpart} boot_dir=${boot_dir} sku=${sku} id=${id}"

# Kernel/Initramfs/DTIMG laden (FAT32-Bootpartition)
if load mmc ${devnum}:${distro_bootpart} ${kernload} ${boot_dir}/uImage; then
  echo "uImage geladen"
else
  echo "FEHLER: uImage nicht gefunden (${boot_dir}/uImage)"; sleep 10; reset
fi

if load mmc ${devnum}:${distro_bootpart} ${initaddr} ${boot_dir}/initramfs; then
  echo "initramfs geladen"
else
  echo "FEHLER: initramfs nicht gefunden (${boot_dir}/initramfs)"; sleep 10; reset
fi

if load mmc ${devnum}:${distro_bootpart} ${fdtrload} ${boot_dir}/nx-plat.dtimg; then
  echo "nx-plat.dtimg geladen"
else
  echo "FEHLER: nx-plat.dtimg nicht gefunden (${boot_dir}/nx-plat.dtimg)"; sleep 10; reset
fi

# DTB für SKU aus dtimg auswählen (nicht den Container direkt an bootm übergeben)
if dtimg load ${fdtrload} ${sku} ${fdtraddr} fdtrsize; then
  echo "DTB für sku=${sku} geladen (addr=${fdtraddr} size=${fdtrsize})"
else
  echo "FEHLER: dtimg load fehlgeschlagen (sku=${sku})"; sleep 10; reset
fi
fdt addr ${fdtraddr} ${fdtrsize}

# Cmdline (minimal, Arch; pmc_r2p/display_* wie Armada boot.scr)
setenv bootargs "root=LABEL=SWR-ARCH rw rootfstype=${rootfstype} rootwait \
  display_id=${display_id} display_model=${display_model} \
  fbcon=map:${fbconsole} consoleblank=0 \
  loglevel=4 \
  pmc_r2p.enabled=1 pmc_r2p.action=${r2p_action} \
  pmc_r2p.param1=${autoboot} pmc_r2p.param2=${autoboot_list}"

# Konsole: fbcon=map:0 zeigt Konsole auf Framebuffer (map:9 blendet aus / Splash-Modus).
# Keine Rotation in Armada-boot.scr gefunden.
if test ${fbconsole} = 9; then
  setenv bootargs "${bootargs} splash"
else
  setenv bootargs "${bootargs} console=tty0"
fi

# UART optional (rechte Joy-Con-Leiste, 115200 8N1)
if test ${uart_port} = 1; then
  setenv bootargs "${bootargs} no_console_suspend console=ttyS0,115200,8n1"
  fdt set /serial@70006000 compatible nvidia,tegra20-uart
  fdt set /serial@70006000 status okay
elif test ${uart_port} = 2; then
  setenv bootargs "${bootargs} no_console_suspend console=ttyS1,115200,8n1"
  fdt set /serial@70006040 compatible nvidia,tegra20-uart
  fdt set /serial@70006040/joyconr status disabled
fi

echo "bootargs=${bootargs}"
bootm ${kernload} ${initaddr} ${fdtraddr}

echo "FEHLER: bootm fehlgeschlagen"
sleep 10
reset
