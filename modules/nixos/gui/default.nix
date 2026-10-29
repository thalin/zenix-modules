# GUI config at the system level.

{
  config, pkgs, lib, ...
}: 
let
  cfg = config.zen.gui;
  inherit (lib) mkEnableOption mkOption mkIf types;
  inherit (lib.snowzen) mkIfElse;

  fileFilter = n: v: lib.strings.hasSuffix ".nix" n &&
                     n != "default.nix" &&
                     v == "regular";
  fileList = builtins.readDir ./.;
  validFiles = lib.attrsets.filterAttrs fileFilter fileList;
  importFiles = lib.attrsets.mapAttrsToList (n: v: ./${n}) validFiles;
in
{
  imports = importFiles;

  options.zen.gui = {
    enable = mkEnableOption "zen config: enable system-level gui";
    xserver = mkEnableOption "zen config: enable xserver";
    wayland = mkEnableOption "zen config: enable wayland";
    displayManager = mkOption {
      type = types.enum [ "sddm" "lightdm" ];
      default = "sddm";
    };
    # LightDM shows PAM prompts as they arrive (e.g. pam_u2f's "touch the
    # device" or PIN prompt), which SDDM does not.
    lightdm = {
      greeter = mkOption {
        type = types.enum [ "slick" "gtk" ];
        default = "slick";
      };
      theme = {
        package = mkOption {
          type = types.package;
          default = pkgs.gnome-themes-extra;
        };
        name = mkOption {
          type = types.str;
          default = "Adwaita-dark";
        };
      };
      extraConfig = mkOption {
        type = types.lines;
        default = "";
        description = "Appended to the greeter's config file.";
      };
    };
  };

  config = mkIf cfg.enable {
    # Enable the X11 windowing system.
    services.xserver = {
      enable = mkIfElse cfg.xserver true false;

      xkb = {
        layout = "us";
        # remap capslock to control
        # https://search.nixos.org/options?channel=24.05&show=services.xserver.xkb.options&query=xkb.options
        options = "ctrl:nocaps,terminate:ctrl_alt_bksp";
      };
    };

    # Enable SDDM display manager
    services.displayManager.sddm = {
      enable = cfg.displayManager == "sddm";
      theme = "${pkgs.sddm-astronaut}/share/sddm/themes/sddm-astronaut-theme";
      # Cinematic video-background theme (see packages/ariel-sddm-theme) -
      # a Qt6 port, since the original Qt5-only theme is no longer
      # loadable by current SDDM. Swap in if you want it instead:
      # theme = "${import ../../../packages/ariel-sddm-theme/default.nix { inherit pkgs; }}/share/sddm/themes/aerial-cinematic-qt6";
      extraPackages = [
        # Required for video backgrounds/audio (both sddm-astronaut's
        # embedded themes and the cinematic theme above use these).
        pkgs.kdePackages.qtmultimedia
      ];
      wayland.enable = mkIfElse cfg.wayland true false;
    };

    # Background comes from the stylix lightdm target (stylix.image).
    services.xserver.displayManager.lightdm = {
      enable = cfg.displayManager == "lightdm";
      greeters.${cfg.lightdm.greeter} = {
        enable = true;
        theme = { inherit (cfg.lightdm.theme) package name; };
        cursorTheme = { inherit (config.stylix.cursor) package name size; };
        inherit (cfg.lightdm) extraConfig;
      };
      # Greeters request "default" when a user's saved AccountsService
      # session doesn't match an installed one; resolve it to the real one.
      extraSeatDefaults = ''
        user-session=${config.services.displayManager.defaultSession}
      '';
    };

    # Keep root out of the greeter's user list. AccountsService otherwise
    # lists root once it has a record with SystemAccount=false.
    systemd.tmpfiles.rules = mkIf (cfg.displayManager == "lightdm") [
      ''f+ /var/lib/AccountsService/users/root 0600 root root - [User]\nSystemAccount=true\n''
    ];

    stylix = {
      cursor = {
        package = pkgs.bibata-cursors;
        name = "Bibata-Modern-Ice";
        size = 32;
      };
    };
  };
} 
