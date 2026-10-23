{
  config,
  pkgs,
  lib,
  ...
}:
let
  cfg = config.zen.ai.openrig;
  inherit (lib) mkEnableOption mkIf;
  # Not in nixpkgs; see packages/openrig.
  openrig = import ../../../packages/openrig { inherit pkgs; };
in
{
  options.zen.ai.openrig.enable = mkEnableOption "zen home: enable OpenRig, a tmux control plane for teams of coding agents";

  config = mkIf cfg.enable {
    home.packages = [ openrig ];
  };
}
