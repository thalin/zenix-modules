{ 
  lib,
  pkgs,
  config,
  ...
}:
let
  inherit (lib) mkEnableOption mkIf;
  cfg = config.zen.zsh;
in
{
  options.zen.zsh.enable = mkEnableOption "zen home config: zsh with goodies";

  config = mkIf cfg.enable {
    # install packages
    home.packages = with pkgs; [
      zsh
      zsh-prezto
      zsh-powerlevel10k
    ];

    # install config file
    home.file = {
      ".config/zsh/p10k.zsh".source = ./p10k.zsh;
      ".config/zsh/prezto_modules".source = ./prezto_modules;
    };

    # configure zsh
    programs.zsh = {
      enable = true;

      prezto = {
        enable = true;
        pmodules = [
          "environment"
          "terminal"
          "editor"
          "history"
          "directory"
          "spectrum"
          "utility"
          "completion"
          "history-substring-search"
          "autosuggestions"
          "syntax-highlighting"
          "prompt"
          "ssh"
          "module_overrides"
          "p10k"
          "kitty"
          "nixos"
        ];
        pmoduleDirs = [ "${config.home.homeDirectory}/.config/zsh/prezto_modules/" ];
        editor.keymap = "vi";
        prompt.theme = "powerlevel10k";
        prompt.showReturnVal = true;
        syntaxHighlighting.highlighters = [ "main" "brackets" "pattern" "line" "cursor" "root" ];
        extraConfig = ''
        source $HOME/.config/zsh/p10k.zsh
        '';
      };

      shellAliases = {
        nix = "noglob nix";
      };

      # Shells in a long-lived multiplexer server (herdr, tmux) keep the X
      # auth cookie path from the login that started the server. SDDM makes
      # a fresh /tmp/xauth_* per login and deletes the old one, so X clients
      # (askpass, xdg-open, ...) fail with "Can't open display". Once the
      # file is gone, re-read DISPLAY/XAUTHORITY from systemd --user, which
      # qtile's autostart imports at each login.
      initContent = lib.optionalString pkgs.stdenv.hostPlatform.isLinux ''
        _zen_refresh_xauth() {
          [[ -n $XAUTHORITY && ! -e $XAUTHORITY ]] || return 0
          local line
          for line in ''${(f)"$(systemctl --user show-environment 2>/dev/null)"}; do
            case $line in
              XAUTHORITY=*|DISPLAY=*) export "$line" ;;
            esac
          done
        }
        autoload -Uz add-zsh-hook
        add-zsh-hook precmd _zen_refresh_xauth
      '';
    };

    programs.zoxide = {
      enable = true;
      enableZshIntegration = true;
      options = [
        "--cmd cd"
      ];
    };

    programs.eza = {
      enable = true;
      enableZshIntegration = true;
      extraOptions = [
        "--group-directories-first"
      ];
    };
  };
}
