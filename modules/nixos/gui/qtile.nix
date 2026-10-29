{
  config, lib, pkgs, ...
}:
let
  inherit (lib) mkEnableOption mkIf mkForce;
  inherit (lib.snowzen) mkIfElse;

  guicfg = config.zen.gui;
  cfg = guicfg.qtile;
in
{
  options.zen.gui.qtile = {
    enable = mkEnableOption "zen config: enable Qtile window manager";
  };

  # services.xserver.windowManager.qtile registers the whole qtile package as
  # a session package, and it carries both an x11 and a wayland qtile.desktop
  # with the same name, so the display manager lists Qtile twice. Unless
  # wayland is enabled, register only the x11 session.
  config = mkIf cfg.enable {
    services.xserver = {
      windowManager.qtile = {
        enable = true;
        extraPackages = py3Pkg: with py3Pkg; [
          qtile-extras
          screeninfo
        ];
      };

      # Only sourced for X11 sessions - wayland has no equivalent hook here.
      displayManager.sessionCommands = ''
        $HOME/.config/qtile/autostart.sh >> $HOME/qtile-config.log
      '';
    };

    services.displayManager.defaultSession = mkIfElse guicfg.wayland "qtile-wayland" "qtile";

    services.displayManager.sessionPackages = mkIf (!guicfg.wayland) (mkForce [
      (pkgs.runCommand "qtile-xsession" {
        passthru.providedSessions = [ "qtile" ];
      } ''
        mkdir -p $out/share/xsessions
        cp ${config.services.xserver.windowManager.qtile.finalPackage}/share/xsessions/qtile.desktop $out/share/xsessions/
      '')
    ]);
  };
}
