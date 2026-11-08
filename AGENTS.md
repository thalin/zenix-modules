# zenix-modules

A shared library of NixOS and home-manager modules, with every option under `zen.*`.
nixos-snowzen consumes it as the `zenix` flake input. It is built with Snowfall lib
(`snowfall.namespace = "zen"`) and has no `systems/` or `homes/` of its own. See
[README.md](README.md).

Workspace guidance applies here and is not repeated: `.claude/rules/zenix-modules.md` has
the options namespace, module style and scaffolding, and `.claude/rules/snowfall.md` has
the directory conventions. Both are in the workspace root, one level above this repo.

## Layout

- `modules/`: all module code. The `nixos/` and `home/` trees are aggregated by
  `<type>/zenix/` into `nixosModules.zenix` and `homeModules.zenix`. See
  [modules/AGENTS.md](modules/AGENTS.md).
- `packages/`: custom packages. Modules import them by relative path, and
  nixos-snowzen uses them as flake outputs.
- `lib/default.nix`: Snowfall merges it into `lib` under the `zen` namespace. Nothing
  in `modules/` uses these helpers.
- `.just_templates/`: role and suite templates, plus the `make_role.sh` and
  `make_suite.sh` scripts behind the justfile recipes. These scripts use paths relative
  to the current directory, so run them from the repo root.
- `justfile`: scaffolding recipes only (`new-role`, `new-suite`, `new-hm-*`,
  `new-*-module`). There are no build or test recipes.

## Couplings with nixos-snowzen

- nixos-snowzen pins `zenix` to `path:/home/thalin/projects/nix/zenix-modules`, the
  main checkout, and makes its `nixpkgs` and `nixvim` follow its own. `just zb` there
  never sees a worktree. To test one, run this from `nixos-snowzen/`:
  `nix build .#nixosConfigurations.<host>.config.system.build.toplevel --override-input zenix path:../zenix-modules/.worktrees/<branch>`.
- `modules/nixos/gui/default.nix` and `gui/qtile.nix` use `lib.snowzen.mkIfElse`, which
  is nixos-snowzen's own lib (namespace `snowzen`), not this repo's `lib.zen`. These
  modules only evaluate inside a consumer that provides `lib.snowzen`.
- nixos-snowzen's `cli-proxy-api` service uses `inputs.zenix.packages.<system>.cli-proxy-api`.
- `modules/home/ai/claude-code/CLAUDE.md` is the user's deployed global Claude
  instructions, not a context doc for this repo. Edit it only when you mean to change
  that deployed file.

## Gotchas

- `modules/darwin/` does not exist, so the `new-darwin-role` and `new-darwin-suite`
  recipes have nowhere to write.
- New files must be `git add`ed before flake evaluation sees them.

## Subdirectories

- [modules/](modules/AGENTS.md) — nixos/ and home/ module trees (zen.* options): Snowfall categories auto-import siblings; zenix/ aggregates; roles/suites group them
- [packages/](packages/AGENTS.md) — packages missing from or too old in nixpkgs (openrig, paperclipai, cli-proxy-api, …) and how to bump them
