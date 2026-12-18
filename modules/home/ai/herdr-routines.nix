{
  config,
  pkgs,
  lib,
  ...
}:
let
  herdr = config.zen.ai.herdr;
  cfg = herdr.desktop.routines;
  inherit (lib)
    mkOption
    mkIf
    types
    filterAttrs
    mapAttrs'
    nameValuePair
    ;

  enabled = filterAttrs (_: r: r.enable) cfg.tasks;

  runner = pkgs.writeShellApplication {
    name = "herdr-routine";
    runtimeInputs = with pkgs; [
      jq
      coreutils
      git
      libnotify
      herdr-core # hc
      herdr-desktop # herdr-app
    ];
    # claude comes from the user's profile (see PATH below)
    text = builtins.readFile ./herdr-app/routines/herdr-routine.sh;
  };

  routineFile =
    name: r:
    pkgs.writeText "herdr-routine-${name}.json" (
      builtins.toJSON {
        inherit name;
        inherit (r) prompt cwd claudeArgs;
        inherit (cfg) space;
      }
    );

  profilePath = lib.concatStringsSep ":" [
    "${config.home.profileDirectory}/bin"
    "/etc/profiles/per-user/${config.home.username}/bin"
    "/run/current-system/sw/bin"
  ];
in
{
  options.zen.ai.herdr.desktop.routines = {
    space = mkOption {
      type = types.str;
      default = "Routines";
      description = "Name of the herdr desktop space that routine tabs open in.";
    };

    tasks = mkOption {
      default = { };
      description = ''
        Scheduled Claude routines shown in the herdr desktop app. Each one gets a
        tab per day (named "<name> · <Mon D>") in the routines space: the first
        run of the day starts interactive Claude on the prompt, and later runs
        that day are sent into the same conversation. Earlier days' tabs are
        settled.
      '';
      type = types.attrsOf (
        types.submodule {
          options = {
            enable = mkOption {
              type = types.bool;
              default = true;
              description = "Whether to schedule this routine.";
            };
            schedule = mkOption {
              type = types.str;
              example = "*-*-* 08:00:00";
              description = "When to run, as a systemd OnCalendar expression (`hourly`, `daily`, …).";
            };
            prompt = mkOption {
              type = types.lines;
              description = "What Claude should do on each run.";
            };
            cwd = mkOption {
              type = types.str;
              default = config.home.homeDirectory;
              defaultText = lib.literalExpression "config.home.homeDirectory";
              description = "Folder Claude starts in.";
            };
            claudeArgs = mkOption {
              type = types.listOf types.str;
              default = [ ];
              example = [
                "--allowedTools"
                "Bash(journalctl:*)"
              ];
              description = "Extra arguments for `claude`, e.g. tool permissions.";
            };
          };
        }
      );
    };
  };

  config = mkIf (herdr.enable && herdr.desktop.enable && enabled != { }) {
    home.packages = [ runner ];

    systemd.user.services = mapAttrs' (
      name: r:
      nameValuePair "herdr-routine-${name}" {
        Unit.Description = "herdr routine ${name}";
        Service = {
          Type = "oneshot";
          Environment = [ "PATH=${profilePath}" ];
          ExecStart = "${lib.getExe runner} ${routineFile name r}";
        };
      }
    ) enabled;

    systemd.user.timers = mapAttrs' (
      name: r:
      nameValuePair "herdr-routine-${name}" {
        Unit.Description = "herdr routine ${name}";
        Timer = {
          OnCalendar = r.schedule;
          Persistent = true;
          RandomizedDelaySec = "1min";
        };
        Install.WantedBy = [ "timers.target" ];
      }
    ) enabled;
  };
}
