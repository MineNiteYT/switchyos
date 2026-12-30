# Desktop (XFCE + LightDM on X11)

Verified on real Nintendo Switch V1 (Erista) in 2026-12-27:
- XFCE via LightDM on X11 starts and is usable (software rendering)
- Touchscreen works
- Landscape orientation via `/etc/X11/xorg.conf.d/10-rotate.conf`:
  `Section "Monitor"` with `Identifier "DSI-1"` and `Option "Rotate" "left"`

`scripts/build-rootfs.sh` now installs this setup so a fresh rootfs contains it.
The script itself was **not** run for this change; a fresh build with the
desktop packages is still **UNVERIFIED**.

## Packages (in `scripts/build-rootfs.sh`)
`xorg-server`, `xorg-xinit`, `xorg-xrandr`, `xfce4`, `lightdm`,
`lightdm-gtk-greeter`, `network-manager-applet`, `noto-fonts`.

## Configuration written into `build/rootfs`
- `/etc/X11/xorg.conf.d/10-keyboard.conf`: `Section "InputClass"`,
  `MatchIsKeyboard "on"`, `Option "XkbLayout" "de"` (German X11 layout).
- `/etc/vconsole.conf`: `KEYMAP=de` (German console keymap).
- `/etc/X11/xorg.conf.d/10-rotate.conf`:
  ```
  Section "Monitor"
      Identifier "DSI-1"
      Option "Rotate" "left"
  EndSection
  ```
  (`Option "Rotate"` in a Monitor section is an Xorg RandR 1.2+ option;
  valid values include `left`, documented in `xorg.conf(5)`.)
- `systemctl enable lightdm` (sets the display manager).
- Logo: `SwitchyOS Tux.png` (user-created, SHA256
  `0ebac020b2d315357fc2dc9b7c4c1534be1a9b0e8255b58c34fdb0fbacbbc30d`,
  1080x1080 RGBA PNG) is installed to
  `/usr/share/pixmaps/SwitchyOS-Tux.png` and referenced in
  `/etc/lightdm/lightdm-gtk-greeter.conf` as `[greeter] background=...` with
  `user-background=false` (the LightDM greeter runs as the `lightdm` user and
  needs a world-readable path under `/usr/share`). Greeter rendering of the logo
  on V1 is **UNVERIFIED**.

## `fastfetch`
Packages `fastfetch`, `chafa` and `imagemagick` are installed (the latter two for
regenerating ASCII art from the PNG, not needed by the active config).
System-wide config is `/etc/xdg/fastfetch/config.jsonc` (source:
`config/fastfetch/config.jsonc`), verified against fastfetch upstream
`src/common/impl/FFPlatform_unix.c` (`getConfigDirs` adds
`FASTFETCH_TARGET_DIR_ETC "/xdg/"`, i.e. `/etc/xdg/`, before
`FASTFETCH_TARGET_DIR_ETC "/"`), `src/fastfetch.c` (`--list-config-paths`),
`doc/json_schema.json` (`logo.type`, `logo.source`, `logo.color`, `logo.padding`)
and the [Logo options](https://github.com/fastfetch-cli/fastfetch/wiki/Logo-options)
wiki (`logo.type: "file"` replaces color placeholders `$1`–`$9` with
`logo.color` values; `"file-raw"` prints the file verbatim without replacement).
A user config in `~/.config/fastfetch/config.jsonc` takes precedence over the
system-wide one.

The active config uses a compact, colored ASCII Tux directly beside the info
column (Debian-style layout) instead of a full-width raster render:

```jsonc
"logo": {
  "type": "file",
  "source": "/usr/share/switchyos/SwitchyOS-logo.txt",
  "color": { "1": "light_cyan", "2": "bright_yellow", "3": "bright_red" },
  "padding": { "right": 2 }
}
```

Source file: `config/fastfetch/SwitchyOS-logo.txt` (19 lines, 27 visible columns,
504 bytes, SHA-256
`2002b104d5d779a7346aaf9c412719ee838ab337657e1b3e9808f497447a46dc`),
installed with a SHA-256 check in `scripts/build-rootfs.sh`. It is a hand-cleaned
compact Tux derived from `SwitchyOS Tux.png` (SHA-256
`0ebac020b2d315357fc2dc9b7c4c1534be1a9b0e8255b58c34fdb0fbacbbc30d`), with
`$1` on the body (light cyan), `$2` on the beak (bright yellow) and `$3` on the
right foot (bright red, matching the Switch Joy-Con colors).

Verified on the x86_64 build host with `fastfetch 2.73.1`: 19 logo rows,
27 columns + 2 padding columns, info column starting immediately to the right
(~78 columns total), fitting an 80x24 terminal. Actual terminal rendering of
this compact colored art on V1 is **UNVERIFIED**.

### Updating fastfetch on an existing V1 installation

A live fastfetch output showing dot-filled margins, a ~150-column-wide Tux,
`OS: Arch Linux ARM aarch64` and `switch@alarm` is from an **older rootfs**:
the dot-padded 150x75 logo
(`dc15a244780d19ce0da8aee594b102e9c2b63924fdad2e371290f28013d5ec5f`,
commit `4dab3da`) and the ALARM identity predate commits `8a6aef1` (dot-free
80x40 logo), `ffbe1cf` (update docs) and `b8deeb8` (SwitchyOS `/etc/os-release`,
hostname `switchy`). Rebuilding the rootfs with `scripts/build-rootfs.sh`
installs the current files; to update only fastfetch on an existing install,
paste the following on the Switch as the `switch` user (root password required,
no `scp`/SD card needed):

```sh
sudo install -d -m 755 /usr/share/switchyos /etc/xdg/fastfetch
sudo tee /usr/share/switchyos/SwitchyOS-logo.txt >/dev/null <<'EOF'
$1          .-@@@@-.
$1        .@@@@@@@@@@.
$1       @@@@@%@@%@@@@
$1       @@@%@@  @@%@@@
$1       @@@@@@@@@@@@@@
$1       @@@@@@$2++$1@@@@@
$1        @@@@+$2--$1+@@@@
$1         @@@    @@@
$1        @@@      @@@
$1       @@@        @@@
$1      @@@          @@@
$1     @@@            @@@
$1    @@@              @@@
$1   @@@                @@@
$1  +###+              $3+%%%+
$1 +#####+            $3+%%%%%+
$1+#######.          $3.%%%%%%%+
$1#########@@@@@@@@@$3%%%%%%%%%%
$1   .+###.           $3+%%%%.
EOF
sudo tee /etc/xdg/fastfetch/config.jsonc >/dev/null <<'EOF'
{
  "$schema": "https://github.com/fastfetch-cli/fastfetch/raw/dev/doc/json_schema.json",
  "logo": {
    "type": "file",
    "source": "/usr/share/switchyos/SwitchyOS-logo.txt",
    "color": {
      "1": "light_cyan",
      "2": "bright_yellow",
      "3": "bright_red"
    },
    "padding": {
      "right": 2
    }
  },
  "modules": [
    "title",
    "separator",
    "os",
    "host",
    { "type": "kernel", "format": "SwitchyOS {release}" },
    "uptime",
    "packages",
    "shell",
    "cursor",
    "de",
    "wm",
    "terminal",
    "cpu",
    "gpu",
    "memory",
    "swap",
    "disk",
    "localip",
    "locale",
    "colors"
  ]
}
EOF
sha256sum /usr/share/switchyos/SwitchyOS-logo.txt   # expect 2002b104...
fastfetch
```

A user config in `~/.config/fastfetch/config.jsonc` overrides the system-wide
config and must be removed or updated if present. `GPU: Mesa llvmpipe` remains
expected on the normal `[SwitchyOS]` entry while `nouveau.modeset=0` is active.

### OS and kernel names in fastfetch

- `OS` uses `PRETTY_NAME` (falling back to `NAME`, `ID`, then sysname) plus the
  architecture, per upstream `src/modules/os/os.c` (`ffPrintOS`). No fastfetch
  override is needed: `scripts/build-rootfs.sh` writes a dedicated
  `/etc/os-release` (`NAME="SwitchyOS"`, `PRETTY_NAME="SwitchyOS"`,
  `ID=switchyos`, `ID_LIKE="arch archarm"`) and hostname `switchy`, so a fresh
  rootfs shows `OS: SwitchyOS aarch64` and `switch@switchy`. On an older
  installation, replace the ALARM symlink first (do **not** write through it,
  which would modify `/usr/lib/os-release`):

  ```sh
  sudo rm -f /etc/os-release
  sudo tee /etc/os-release >/dev/null <<'EOF'
  NAME="SwitchyOS"
  PRETTY_NAME="SwitchyOS"
  ID=switchyos
  ID_LIKE="arch archarm"
  EOF
  printf 'switchy\n' | sudo tee /etc/hostname >/dev/null
  ```

- `Kernel` prints `uname -s` + `uname -r` by default, per upstream
  `src/modules/kernel/kernel.c` (`printf("%s %s\n", info->name, info->release)`).
  The config above overrides only the display string with
  `{ "type": "kernel", "format": "SwitchyOS {release}" }`, yielding
  `Kernel: SwitchyOS 7.4.0-rc1-g07e0c419b9f5-dirty` while keeping the real
  `uname` output (and `/lib/modules/<release>` paths) untouched.
  Changing `uname -s` from `Linux` to another sysname would require patching
  the kernel's `init/version.c` and can break Linux-specific userspace checks;
  `CONFIG_LOCALVERSION` only appends a suffix to `uname -r` (requires a kernel
  rebuild and matching modules/initramfs). Neither is recommended or done here.

## Rendering note
"Software rendering" is expected while nouveau is disabled via
`nouveau.modeset=0` (`docs/boot.md`); the kernel has `CONFIG_DRM_TEGRA=y` for
the display pipeline, without nouveau GPU acceleration. Exact Xorg driver/glamor
path on the V1 hardware setup was not captured in a log (**UNVERIFIED**).
