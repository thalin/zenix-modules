# modules/home/zsh/

The zsh setup (`zen.zsh.enable`): prezto with the powerlevel10k prompt, zoxide as `cd`
and eza. `default.nix` is hand-written. This category has no auto-import.

## Layout

- `p10k.zsh`: the powerlevel10k prompt config. It is deployed to
  `~/.config/zsh/p10k.zsh` and sourced from prezto `extraConfig`.
- `prezto_modules/<name>/init.zsh`: local prezto modules. The whole directory is
  deployed to `~/.config/zsh/prezto_modules/` and set as `pmoduleDirs`.
  - `module_overrides` unaliases prezto's `cd` and `ls`, so zoxide and eza can take
    those names.
  - `kitty` defines an `ssh` wrapper that uses `kitten ssh` only when the terminal
    answers kitty queries, so plain ssh is used inside a multiplexer such as herdr.
  - `nixos` defines `nixzsh <pkg>`. `p10k` sources the prompt config.

## To add a prezto module

Create `prezto_modules/<name>/init.zsh`, then add `"<name>"` to `prezto.pmodules` in
`default.nix`.

## Gotchas

- `initContent` adds a Linux-only precmd hook, `_zen_refresh_xauth`. When the
  `XAUTHORITY` file is gone, it re-reads `DISPLAY` and `XAUTHORITY` from
  `systemctl --user`. This fixes shells in long-lived herdr or tmux servers after an
  SDDM re-login.
- `nix` is aliased to `noglob nix`, so flake refs like `.#foo` need no quoting.
