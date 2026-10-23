{
  config,
  pkgs,
  lib,
  ...
}:
let
  cfg = config.zen.ai.paperclip;
  inherit (lib) mkEnableOption mkOption mkIf types;
  # Not in nixpkgs; see packages/paperclipai.
  paperclipai = import ../../../packages/paperclipai { inherit pkgs; };

  instance = "default";

  # Paperclip owns its config.json (it holds generated paths and is edited by
  # `paperclipai configure`), so it isn't written from Nix. On first start
  # `onboard --yes` writes the quickstart defaults (loopback, embedded
  # Postgres) and then runs the server itself.
  start = pkgs.writeShellScript "paperclipai-start" ''
    if [ -e "$PAPERCLIP_HOME/instances/${instance}/config.json" ]; then
      exec ${lib.getExe paperclipai} run --instance ${instance}
    fi
    exec ${lib.getExe paperclipai} onboard --yes --no-install-service
  '';

  env = {
    PAPERCLIP_HOME = cfg.dataDir;
    PAPERCLIP_INSTANCE_ID = instance;
    # Updates come from Nix, not `paperclipai update`.
    PAPERCLIP_UPDATE_CHECK = "0";
    PAPERCLIP_TELEMETRY_DISABLED = "1";
  };
in
{
  options.zen.ai.paperclip = {
    enable = mkEnableOption "zen home: enable Paperclip, a control plane for companies of AI agents, as a user service on 127.0.0.1:3100";

    dataDir = mkOption {
      type = types.str;
      default = "${config.xdg.dataHome}/paperclip";
      description = "PAPERCLIP_HOME: config, embedded database, secrets, logs and agent workspaces.";
    };
  };

  config = mkIf cfg.enable {
    home.packages = [ paperclipai ];
    # So the CLI talks to the same instance as the service.
    home.sessionVariables = env;

    # Mirrors the unit `paperclipai service install` writes.
    systemd.user.services.paperclipai = {
      Unit = {
        Description = "Paperclip AI (${instance})";
        After = [ "network.target" ];
        StartLimitIntervalSec = 60;
        StartLimitBurst = 5;
      };
      Install.WantedBy = [ "default.target" ];
      Service = {
        # The server reports readiness with systemd-notify.
        Type = "notify";
        NotifyAccess = "all";
        ExecStart = "${start}";
        WorkingDirectory = "%h";
        Restart = "always";
        RestartSec = 5;
        TimeoutStopSec = 300;
        Environment = lib.mapAttrsToList (n: v: "${n}=${v}") (
          env
          // {
            PAPERCLIP_SERVICE_MANAGED = "1";
            PAPERCLIP_NO_BROWSER = "1";
            # Tools the server and its agents spawn. The profile comes first so
            # agents get the user's claude and codex.
            PATH = "${config.home.profileDirectory}/bin:${
              lib.makeBinPath (
                with pkgs;
                [
                  bash
                  coreutils
                  findutils
                  gnugrep
                  gnused
                  gnutar
                  gzip
                  git
                  openssh
                  procps
                  nodejs_24
                  systemd
                ]
              )
            }";
          }
        );
      };
    };
  };
}
