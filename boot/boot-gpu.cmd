# SwitchyOS GPU test entry (Erista/tegra210-odin) - nouveau enabled, verbose logs
# Generated to out/boot-gpu/boot.scr; copy to SD:/switchroot/arch-gpu/boot.scr.
# The normal boot.scr keeps nouveau disabled via nouveau.modeset=0.
# loglevel=8 + ramoops/pstore (DT node in tegra210-nx.dtsi) preserve the kernel
# log across a hang/reboot: read /sys/fs/pstore/console-ramoops-* after reboot.
# Build: mkimage -A arm64 -T script -C gzip -O linux -d boot/boot-gpu.cmd out/boot-gpu/boot.scr
#
# Template: Armada boot.scr (armada-switch-sd-files.zip, release switch-2026.12.08)
#   kernload=0xA0000000 initaddr=0x92000000 fdtrload=0xA8000000 fdtraddr=0x8d000000
#   dtimg load ${fdtrload} ${sku} ${fdtraddr} fdtrsize ; bootm ${kernload} ${initaddr} ${fdtraddr}

# boot_dir from hekate ${prefix} (boot_prefixes in hekate_ipl.ini), otherwise default
if test -n ${prefix}; then
  setenv boot_dir ${prefix}
else
  setenv boot_dir /switchroot/arch-gpu/
fi

# Defaults (hekate/bootloader can override)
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

# Addresses (as in Armada)
setenv kernload 0xA0000000
setenv initaddr 0x92000000
setenv fdtrload 0xA8000000
setenv fdtraddr 0x8d000000

echo "== SwitchyOS GPU test boot =="
echo "devnum=${devnum} part=${distro_bootpart} boot_dir=${boot_dir} sku=${sku} id=${id}"

# Load kernel/initramfs/DTIMG (FAT32 boot partition)
if load mmc ${devnum}:${distro_bootpart} ${kernload} ${boot_dir}/uImage; then
  echo "uImage loaded"
else
  echo "ERROR: uImage not found (${boot_dir}/uImage)"; sleep 10; reset
fi

if load mmc ${devnum}:${distro_bootpart} ${initaddr} ${boot_dir}/initramfs; then
  echo "initramfs loaded"
else
  echo "ERROR: initramfs not found (${boot_dir}/initramfs)"; sleep 10; reset
fi

if load mmc ${devnum}:${distro_bootpart} ${fdtrload} ${boot_dir}/nx-plat.dtimg; then
  echo "nx-plat.dtimg loaded"
else
  echo "ERROR: nx-plat.dtimg not found (${boot_dir}/nx-plat.dtimg)"; sleep 10; reset
fi

# Select DTB for SKU from dtimg (do not pass the container directly to bootm)
if dtimg load ${fdtrload} ${sku} ${fdtraddr} fdtrsize; then
  echo "DTB loaded for sku=${sku} (addr=${fdtraddr} size=${fdtrsize})"
else
  echo "ERROR: dtimg load failed (sku=${sku})"; sleep 10; reset
fi
fdt addr ${fdtraddr} ${fdtrsize}

# Cmdline (GPU test: nouveau enabled; verbose console for ramoops/pstore)
setenv bootargs "root=LABEL=SWR-ARCH rw rootfstype=${rootfstype} rootwait \
  display_id=${display_id} display_model=${display_model} \
  fbcon=map:${fbconsole} consoleblank=0 \
  loglevel=8 \
  pmc_r2p.enabled=1 pmc_r2p.action=${r2p_action} \
  pmc_r2p.param1=${autoboot} pmc_r2p.param2=${autoboot_list}"

# Console: fbcon=map:0 shows console on framebuffer (map:9 hides it / splash mode).
# No rotation found in Armada boot.scr.
if test ${fbconsole} = 9; then
  setenv bootargs "${bootargs} splash"
else
  setenv bootargs "${bootargs} console=tty0"
fi

# UART optional (right Joy-Con rail, 115200 8N1)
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

echo "ERROR: bootm failed"
sleep 10
reset
