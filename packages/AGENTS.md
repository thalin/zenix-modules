# packages/

Custom packages for software that is missing from nixpkgs, or too old there. Snowfall
exposes each `packages/<name>/default.nix` as a flake output
(`packages.<system>.<name>`). Every package takes `{ pkgs }` and reads `pkgs.lib` from it.

## How packages reach their consumers

Not through an overlay or `pkgs.zen.*`. Each consumer pulls the package in directly:

- zenix modules import the package by relative path, e.g.
  `instawow-main` in `modules/home/apps/wow.nix`. `ariel-sddm-theme` is referenced only
  in a commented-out line in `modules/nixos/gui/default.nix`.
- nixos-snowzen uses the flake output: `inputs.zenix.packages.${system}.cli-proxy-api`
  in its `modules/nixos/services/cli-proxy-api.nix`.
- `make_zenix_module` backs `just new-nixos-module` / `just new-home-module`
  (`nix run .#make_zenix_module <nixos|home> <name>`).

If you rename a package directory, update the relative imports in modules/ and the
nixos-snowzen reference.

## Packages

- `cli-proxy-api`: `buildGoModule` of CLIProxyAPI. Upstream's `server` binary is
  renamed to `cli-proxy-api`. CGO stays on because plugins load through it.
- `instawow-main`: a newer instawow than nixpkgs has. It pins click 8.4.1 from PyPI and
  replaces upstream's versioningit version with a static one in `postPatch`.
- `ariel-sddm-theme`: a Qt6 port of the aerial SDDM theme. The header comment says
  why the original theme doesn't work.
- `make_zenix_module`: a shell script that writes `modules/<type>/<name>/default.nix`
  as the standard auto-import stub. See its `README.md`.

## Updating a package

- **Go / Python / GitHub sources**: bump `version` (or `rev`), then update `hash`, and
  `vendorHash` for Go.
- Build one package with `nix build .#<name>` from the repo root.
