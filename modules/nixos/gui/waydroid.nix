{ lib, config, pkgs, ... }:
let
  cfg = config.zen.waydroid;
  inherit (lib) mkDefault mkEnableOption mkIf;
in {

  options.zen.waydroid = {
    enable = mkEnableOption "zen config: Enable Waydroid to run Android apps.";
  };

  config = mkIf cfg.enable {
    virtualisation.waydroid = {
      enable = true;
      # The default package's network script prefers iptables-legacy, which
      # fails on kernels built without CONFIG_NETFILTER_XTABLES_LEGACY
      # (e.g. xanmod). The nftables build works on any nf_tables kernel.
      package = mkDefault pkgs.waydroid-nftables;
    };
  };
}
