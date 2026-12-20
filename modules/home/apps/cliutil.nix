{ config, lib, pkgs, ... }:
let
  cfg = config.zen.apps.cliutil;
  inherit (lib) mkEnableOption mkIf;
in
{
  options.zen.apps.cliutil = {
    enable = mkEnableOption "zen home: cli utility apps";
    yazi = mkEnableOption "zen home: Enable yazi (warning: heavy >1gb deps)";
  };

  config = mkIf cfg.enable {
    home.packages = with pkgs; [
      pciutils
      #usbutils
      # silver-searcher was removed in 26.11; sparrow is still on 26.05.
      (pkgs.silver-searcher-ng or pkgs.silver-searcher)
      #psmisc
      fzf
      p7zip
      age
      ssh-to-age
      sops
      xh
      dust
      dua
      tokei
      mask
      just
      comma
      nix-index
    ] ++ lib.optionals (pkgs.stdenv.hostPlatform.isLinux) [ 
      usbutils
      psmisc
      herdr
    ];

    programs = {
      bat = {
        enable = true;
        # 8/27/2024 - removed batdiff from extraPackages because it failed a test
        # after switching to nixpkgs-unstable
        extraPackages = with pkgs.bat-extras; [ batman batgrep batwatch ];
      }; # programs.bat

      zellij = {
        enable = true;
        # I don't like it running all the time.
        # enableZshIntegration = true;
      };

      yazi = mkIf cfg.yazi {
        enable = true;
        enableZshIntegration = true;
      };

      ncspot = {
        enable = true;
        settings = {
          use_nerdfont = true;
        };
      };
      ripgrep.enable = true;
      fd.enable = true;
      btop.enable = true;
      aria2.enable = true;

      zsh.shellAliases = {
        cat = "bat";
      }; # programs.zsh.shellAliases
    };
  };

}
