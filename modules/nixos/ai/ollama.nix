{
  config,
  pkgs,
  lib,
  ...
}:
let
  cfg = config.zen.ai.ollama;
  inherit (lib) mkOption mkEnableOption mkPackageOption mkIf types;
in
{
  options.zen.ai.ollama.enable = mkEnableOption "zen config: enable ollama";
  options.zen.ai.ollama.webui-pkg = mkPackageOption pkgs "open-webui" { };
  options.zen.ai.ollama.host = mkOption {
    default = "127.0.0.1";
    type = types.str;
    description = "zen config: override ollama host";
  };
  options.zen.ai.ollama.openFirewall = mkOption {
    default = false;
    type = types.bool;
    description = ''
      zen config: open the ollama port in the firewall. The API has no
      authentication, so only enable this together with a non-local host
      on a trusted network.
    '';
  };
  
  config = mkIf cfg.enable {
    services = {
      ollama = {
        enable = true;
        rocmOverrideGfx = "11.0.1";
        host = cfg.host;
        port = 11434;
        openFirewall = cfg.openFirewall;
        package = pkgs.ollama-rocm;
      };
      open-webui = {
        enable = true;
        package = cfg.webui-pkg;
      };
    };
  };
}

