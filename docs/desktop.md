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
`src/logo/logo.c` (`FF_LOGO_TYPE_FILE_RAW` calls `logoPrintFileIfExists(false, false)`,
i.e. prints the file verbatim without color-code replacement) and
`doc/json_schema.json` (`logo.type`, `logo.source`, `logo.padding`). A user config
in `~/.config/fastfetch/config.jsonc` takes precedence over the system-wide one.

The active config uses the pre-rendered monochrome ASCII art version of the
SwitchyOS logo instead of live chafa rendering:

```jsonc
"logo": {
  "type": "file-raw",
  "source": "/usr/share/switchyos/SwitchyOS-logo.txt",
  "padding": { "right": 2 }
}
```

Source file: `config/fastfetch/SwitchyOS-logo.txt` (80x40 monochrome ASCII,
2668 bytes, SHA-256
`580eb9d59eec743c320b6c339acc84ac5635e007dbb1fb4dbc9259f949118d93`),
installed with a SHA-256 check in `scripts/build-rootfs.sh`. Generated from
`SwitchyOS Tux.png` (SHA-256
`0ebac020b2d315357fc2dc9b7c4c1534be1a9b0e8255b58c34fdb0fbacbbc30d`):
alpha-composited on white, cropped to the non-white bounding box, resized to
80x40 (LANCZOS), mapped to the 10-level ramp ` .:-=+*#%@` with contrast 1.35
and gamma 0.85, spaces for background instead of dot padding. This keeps Tux
recognizable while fitting a 1280x720 Linux VT (approx. 160x45 chars) beside
the info column.
Actual terminal rendering of this 80x40 art on V1 is **UNVERIFIED**.

## Rendering note
"Software rendering" is expected while nouveau is disabled via
`nouveau.modeset=0` (`docs/boot.md`); the kernel has `CONFIG_DRM_TEGRA=y` for
the display pipeline, without nouveau GPU acceleration. Exact Xorg driver/glamor
path on the V1 hardware setup was not captured in a log (**UNVERIFIED**).
