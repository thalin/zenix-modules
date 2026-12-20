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
  dash = cfg.dashboard;
  dashOn = dash.enable && enabled != { };
  dashUrl = "http://127.0.0.1:${toString dash.port}/";

  dashConfig = pkgs.writeText "routine-dashboard.json" (
    builtins.toJSON {
      inherit (dash) stateDir title retentionDays repos;
      url = if dash.serve then dashUrl else "file://${dash.stateDir}/site/index.html";
      routines = lib.mapAttrs (_: r: { inherit (r) schedule watchRepo; }) enabled;
    }
  );

  reportPy = pkgs.writers.writePython3 "routine-report" {
    flakeIgnore = [
      "E501"
      "W503"
      "W504"
    ];
  } (builtins.readFile ./herdr-app/routines/routine-report.py);

  report = pkgs.writeShellApplication {
    name = "routine-report";
    runtimeInputs = [ pkgs.gh ];
    text = ''
      export ROUTINE_DASHBOARD_CONFIG=${dashConfig}
      exec ${reportPy} "$@"
    '';
  };

  # Appended to every routine's prompt when the dashboard is on, so current and
  # future routines report and file tickets the same way.
  reportingInstructions = name: ''


    ---
    Reporting (every run, including later runs in this thread):
    When you're done, record this run on the routine dashboard (${dashUrl}):

      routine-report post --routine ${name} --status <ok|attention|failing> \
        --headline "<one-line result>" \
        [--action "<task for a human>"]... [--ticket <issue url>]... <<'EOF'
      <short plain-language summary: what you checked and what you found.
      A few lines or bullets, no log dumps.>
      EOF

    - ok: nothing needs doing. attention: a human should act soon.
      failing: something is broken now, or you couldn't complete the check.
    - One --action per concrete thing a human must do, written as an
      instruction ("Approve the es2 restart", "Run `just update` ..."). Leave
      it out when there's nothing to do.

    Tickets: every real problem that needs follow-up work gets a GitHub issue
    in the repo where the fix belongs. Skip noise that cleared up on its own.
    1. `routine-report tickets` lists the open issues in all repos, tagged with
       the routine that opened them. If one already covers the problem, reuse
       it. Comment on it (`routine-report comment <url> --routine ${name} <<'EOF'`)
       only when you have materially new information.
    2. Otherwise run
         routine-report ticket --routine ${name} --repo <owner/name> \
           --title "<specific title>" <<'EOF'
         <what's wrong, evidence (short log excerpts, metric values), suggested fix>
         EOF
       It prints the issue URL.
    Pass every ticket for this run, new or reused, to `post` with --ticket.
    Repos and what belongs in each:
    ${lib.concatStringsSep "
" (lib.mapAttrsToList (r: d: "  - ${r}: ${d}") dash.repos)}
  '';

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
        inherit (r) cwd;
        inherit (cfg) space;
        prompt = r.prompt + lib.optionalString dashOn (reportingInstructions name);
        claudeArgs =
          r.claudeArgs
          ++ lib.optionals dashOn [
            "--allowedTools"
            "Bash(routine-report:*)"
          ]
          ++ lib.optionals (cfg.denyRead != [ ]) (
            [ "--disallowedTools" ] ++ map (path: "Read(${path})") cfg.denyRead
          );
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
    dashboard = {
      enable = mkOption {
        type = types.bool;
        default = true;
        description = ''
          Whether routines report to a local dashboard page with `routine-report`,
          and open GitHub issues for problems they find. Adds reporting
          instructions to every routine's prompt and pre-approves
          `routine-report` for them.
        '';
      };
      title = mkOption {
        type = types.str;
        default = "Routines";
        description = "Dashboard page title.";
      };
      stateDir = mkOption {
        type = types.str;
        default = "${config.xdg.stateHome}/routine-dashboard";
        defaultText = lib.literalExpression ''"''${config.xdg.stateHome}/routine-dashboard"'';
        description = "Where run reports, the ticket cache and the generated site live.";
      };
      retentionDays = mkOption {
        type = types.ints.positive;
        default = 60;
        description = "Days of run reports to keep.";
      };
      repos = mkOption {
        type = types.attrsOf types.str;
        default = { };
        example = {
          "owner/nixos-config" = "NixOS hosts, services and deploys";
        };
        description = ''
          GitHub repos whose open issues the dashboard lists, and where routines
          may open tickets, each with a description of what belongs there (the
          routines route issues by it). Uses the user's `gh` login.
        '';
      };
      serve = mkOption {
        type = types.bool;
        default = true;
        description = "Serve the dashboard on 127.0.0.1 (otherwise open the file directly).";
      };
      port = mkOption {
        type = types.port;
        default = 8790;
        description = "Local port the dashboard is served on.";
      };
      refreshInterval = mkOption {
        type = types.str;
        default = "*:0/15";
        description = "OnCalendar expression for re-fetching open issues and re-rendering the page.";
      };
    };

    space = mkOption {
      type = types.str;
      default = "Routines";
      description = "Name of the herdr desktop space that routine tabs open in.";
    };

    denyRead = mkOption {
      type = types.listOf types.str;
      default = [
        "~/.ssh/**"
        "~/.config/sops/**"
        "~/.config/gh/**"
        "~/.gnupg/**"
      ];
      description = ''
        Paths every routine is denied reading (`--disallowedTools "Read(<path>)"`).
        Routines read untrusted text (logs, web pages), so keep keys and tokens
        out of reach. Claude applies these to its file tools and to recognised
        shell reads (`cat`, redirects); programs that open files themselves,
        like `ssh` or `gh`, still work.
      '';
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
            watchRepo = mkOption {
              type = types.nullOr types.str;
              default = null;
              example = "owner/name";
              description = ''
                Repo whose open issues labelled `watch:<name>` this routine
                may list, view, comment on and close with `routine-report watch`,
                instead of a general `gh issue` permission. Requires the dashboard.
              '';
            };
          };
        }
      );
    };
  };

  config = mkIf (herdr.enable && herdr.desktop.enable && enabled != { }) {
    home.packages = [ runner ] ++ lib.optional dashOn report;

    systemd.user.services =
      lib.optionalAttrs dashOn {
        routine-dashboard-refresh = {
          Unit.Description = "Refresh the routine dashboard's open-ticket list";
          Service = {
            Type = "oneshot";
            ExecStart = "${lib.getExe report} render --refresh";
          };
        };
      }
      // lib.optionalAttrs (dashOn && dash.serve) {
        routine-dashboard = {
          Unit.Description = "Routine dashboard on ${dashUrl}";
          Service = {
            ExecStartPre = "${pkgs.coreutils}/bin/mkdir -p ${dash.stateDir}/site";
            ExecStart = "${lib.getExe pkgs.python3} -m http.server --bind 127.0.0.1 --directory ${dash.stateDir}/site ${toString dash.port}";
            Restart = "on-failure";
          };
          Install.WantedBy = [ "default.target" ];
        };
      }
      // mapAttrs' (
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

    systemd.user.timers =
      lib.optionalAttrs dashOn {
        routine-dashboard-refresh = {
          Unit.Description = "Refresh the routine dashboard's open-ticket list";
          Timer = {
            OnCalendar = dash.refreshInterval;
            OnStartupSec = "1min";
          };
          Install.WantedBy = [ "timers.target" ];
        };
      }
      // mapAttrs' (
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
