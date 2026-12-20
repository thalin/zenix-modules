{
  lib,
  config,
  inputs,
  pkgs,
  ...
}:
let 
  inherit (lib) mkEnableOption mkIf;
  cfg = config.zen.nixvim;
in
{
  options.zen.nixvim.enable = mkEnableOption "zen config: enable nixvim";

  imports = [
    inputs.nixvim.homeModules.nixvim
    ./keymaps.nix
    ./options.nix
    ./plugins
  ];

  config = mkIf cfg.enable {

    programs.nixvim = {
      enable = true;

      # Build neovim and plugins from the host's nixpkgs, not nixvim's own
      # pin, so security fixes arrive with `just update`.
      nixpkgs.useGlobalPackages = true;

      defaultEditor = true;

      viAlias = true;
      vimAlias = true;

      globals = {
        mapleader = " ";
        maplocalleader = " ";
      };
    }; # programs.nixvim

    home.sessionVariables = lib.mkDefault {
      VISUAL="$EDITOR";
    };

    # Additional packages that nixvim configuration needs
    home.packages = with pkgs; [
      ripgrep
      fzf
    ];
  };
}
