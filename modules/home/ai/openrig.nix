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
    home.packages = [
      openrig
      # The Claude Code hooks rig installs (activity relay, refocus) call a
      # bare `node`; without it on PATH every seat shows stale_runtime_hook.
      pkgs.nodejs_22
    ];
  };
}
