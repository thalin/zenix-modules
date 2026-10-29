# YubiKey (FIDO U2F/FIDO2) login via pam_u2f.
#
# Applied to the `login` PAM service only. SDDM substacks `login`, and
# nixpkgs builds xsecurelock with --with-pam-service-name=login, so this
# covers the display manager, the screen locker and TTY logins without
# touching sudo/su/polkit. The password still works as a fallback.
#
# Register a key (append further keys' output, minus the "user:" prefix,
# to the same user's list):
#   pamu2fcfg -n -o pam://zenix -i pam://zenix      # touch mode
#   pamu2fcfg -N -o pam://zenix -i pam://zenix      # pin mode (FIDO2 key with a PIN set)
{ pkgs, lib, config, ... }:
let
  inherit (lib) mkEnableOption mkOption mkIf types;
  cfg = config.zen.system.u2f-login;

  mappings = lib.concatStringsSep "\n" (
    lib.mapAttrsToList (user: creds: lib.concatStringsSep ":" ([ user ] ++ creds))
      (lib.filterAttrs (_: creds: creds != [ ]) cfg.users)
  );
in
{
  options.zen.system.u2f-login = {
    enable = mkEnableOption "zen config: log in with a YubiKey via pam_u2f";
    mode = mkOption {
      type = types.enum [ "touch" "pin" ];
      default = "pin";
      description = ''
        touch: a key touch alone logs in.
        pin: the key's FIDO2 PIN plus a touch logs in (FIDO2 keys only).
      '';
    };
    origin = mkOption {
      # pam_u2f defaults to pam://<hostname>, which ties credentials to one
      # host. A shared origin lets one registered key work on every host.
      type = types.str;
      default = "pam://zenix";
    };
    users = mkOption {
      type = types.attrsOf (types.listOf types.str);
      default = { };
      description = "Per user, credential strings from pamu2fcfg (the part after `user:`).";
    };
  };

  config = mkIf cfg.enable {
    environment.etc."u2f-mappings".text = mappings + "\n";
    environment.systemPackages = [ pkgs.pam_u2f ];

    security.pam.u2f = {
      control = "sufficient";
      settings = {
        authfile = "/etc/u2f-mappings";
        origin = cfg.origin;
        appid = cfg.origin;
        cue = true;
        pinverification = if cfg.mode == "pin" then 1 else 0;
      };
    };
    security.pam.services.login.u2f.enable = true;
  };
}
