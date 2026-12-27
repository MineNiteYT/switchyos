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
Packages `fastfetch`, `chafa` (needed for `logo.type = "chafa"` via `libchafa`)
and `imagemagick` are installed. System-wide config is
`/etc/xdg/fastfetch/config.jsonc` (source: `config/fastfetch/config.jsonc`),
verified against fastfetch upstream `src/common/impl/FFPlatform_unix.c`
(`getConfigDirs` adds `FASTFETCH_TARGET_DIR_ETC "/xdg/"`, i.e. `/etc/xdg/`,
before `FASTFETCH_TARGET_DIR_ETC "/"`), `src/fastfetch.c`
(`--list-config-paths`) and `doc/json_schema.json` (`logo.type: "chafa"`,
`logo.source`, `logo.width`, `logo.padding`). A user config in
`~/.config/fastfetch/config.jsonc` takes precedence over the system-wide one.
The config sets:

```jsonc
"logo": {
  "type": "chafa",
  "source": "/usr/share/pixmaps/SwitchyOS-Tux.png",
  "width": 36,
  "padding": { "right": 2 }
}
```

Actual terminal rendering of the logo on V1 is **UNVERIFIED**.

## Rendering note
"Software rendering" is expected while nouveau is disabled via
`nouveau.modeset=0` (`docs/boot.md`); the kernel has `CONFIG_DRM_TEGRA=y` for
the display pipeline, without nouveau GPU acceleration. Exact Xorg driver/glamor
path on the V1 hardware setup was not captured in a log (**UNVERIFIED**).
