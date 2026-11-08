# modules/

All module code for the library. Only `nixos/` and `home/` exist (no `darwin/`, although the justfile has darwin scaffolding recipes that would fail). Repo-wide conventions are in the workspace `.claude/rules/zenix-modules.md` and `.claude/rules/snowfall.md` (workspace root, not this repo); this file covers only what is local to `modules/`.

## Layout and wiring

- `modules/<type>/<category>/default.nix` is a Snowfall module, exported as `nixosModules.<category>` / `homeModules.<category>`.
- Most category `default.nix` files are an identical stub that imports every sibling `*.nix` except `default.nix`. Adding a `.nix` file to such a category needs no wiring.
- Some categories differ and have hand-written `default.nix` (home: `git`, `gui`, `nixvim`, `qtile`, `tmux`, `zsh`, `roles`, `suites`; nixos: `gui`). Read the `default.nix` before assuming auto-import.
- `<type>/zenix/default.nix` is the aggregator: it imports every sibling directory except itself. Consumers import that (`inputs.zenix.nixosModules.zenix` / `homeModules.zenix`). A new category directory is picked up automatically.
- New files must be `git add`ed before flake eval sees them.
- All options live under `zen.*`, normally `zen.<category>.<name>`. Follow `nixos/MODULE_TEMPLATE.nix.tmpl` for option style (`inherit (lib)` rather than `with lib;`, `cfg = config.zen.<name>`, `mkEnableOption`).

## Roles and suites

`roles/` modules group feature modules under `zen.roles.*`; `suites/` modules group roles under `zen.suites.*`. See `nixos/roles/README.md` and `nixos/suites/README.md`. Scaffold with `just new-role|new-suite|new-hm-role|new-hm-suite`, or `just new-nixos-module|new-home-module <name>` for a plain category.

## Testing a change

nixos-snowzen's `zenix` input points at the main checkout, not a worktree. From `nixos-snowzen/`, use `--override-input zenix path:../zenix-modules/.worktrees/<branch>` on `nix build .#nixosConfigurations.<host>.config.system.build.toplevel`.

## Subdirectories

- [home/ai/](home/ai/AGENTS.md) — AI tooling modules, including how `claude-code/` feeds the deployed global Claude instructions
- [home/qtile/](home/qtile/AGENTS.md) — Qtile Python config deployed file-by-file; per-host settings via `host_vars.json`
- [home/zsh/](home/zsh/AGENTS.md) — prezto + p10k zsh setup and the local prezto modules

Not given their own docs: `nixos/` and `home/` categories with existing READMEs (`home/apps`, `home/git`, `home/nixvim`, `nixos/roles`, `nixos/suites`) and the small categories that are just auto-imported option files.
