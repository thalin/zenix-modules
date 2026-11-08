# modules/home/qtile/

The home-manager half of the Qtile setup (`zen.gui.qtile`). It deploys a Python config
package into `~/.config/qtile/` and installs the tools the bar and keybindings call:
rofi, kitty, picom, flameshot, xsecurelock and others. The NixOS half, which provides the
qtile session itself, is `modules/nixos/gui/qtile.nix`.

## Wiring

- `zen.gui.qtile.enable` defaults to `false`. `home/roles/gui-desktop.nix` turns it on
  for Linux.
- `default.nix` lists **every file by hand** in `home.file`. This category has no
  auto-import. A new `.py` under `config/` (or `config/themes/`) does nothing until you
  add a `home.file` line for it.
- `config.py` is a thin stub that does `from .config import *` and sets global qtile
  options. The real config is the `config/` package; `config/__init__.py` decides the
  import order and picks fake screens or real screens.

## Per-host settings

`zen.gui.qtile.settings` (an attrset) is written as
`~/.config/qtile/config/host_vars.json`, and `config/vars.py` loads it. The docstring at
the top of `vars.py` documents each key: `term`, `bar_height`, `fake_screens`,
`wayland_outputs`, `timers`, `notifications` and more. Hosts set them in
nixos-snowzen `homes/<arch>/<user>@<host>/default.nix`. When you add a key, document it
in that docstring. Two keys also change what Nix installs: `notifications` adds
libnotify, and `timers` adds the `qtile-timer` rofi script built from `qtile-timer.sh`.

## Gotchas

- Most packages and programs here are gated on `pkgs.stdenv.isLinux`.
- X11 sessions run `autostart.sh` through the NixOS module's `sessionCommands`. Wayland
  has no hook there. `config/hooks.py` imports the systemd user environment and applies
  `wayland_outputs` with wlr-randr on `startup_complete`.
- Changes take effect after a home-manager switch and a qtile restart.
