# Make a new zenix module

This script does two things:

1. Creates a new directory for a module
2. Writes a `default.nix` there that auto-imports its sibling `.nix` files.

It takes two arguments:

1. `type`: either `nixos` or `home`
2. `module_name`: defines the module name. Should have no spaces.

The directory is created at `modules/<type>/<module_name>/` relative to where you run it (`just new-nixos-module` / `just new-home-module` run it from the repo root). The script writes the `default.nix` stub inline; it imports every other `.nix` file in the directory.
