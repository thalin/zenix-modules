{ config, lib, ... }:
let
  cfg = config.zen.network.openssh;
  inherit (lib) mkEnableOption mkIf;
in
{
  options.zen.network.openssh.enable = mkEnableOption "zen config: enable openssh server";

  config = mkIf cfg.enable {
    # Enable OpenSSH daemon
    services.openssh = {
      enable = true;
      # Key-only logins. Keyboard-interactive would still accept passwords via PAM.
      settings = {
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
      };
    };

    # Open ssh port in firewall.
    networking.firewall = {
      allowedTCPPorts = [ 22 ];
      allowedUDPPorts = [ 22 ];
    };
  };
}
