{
  config,
  pkgs,
  lib,
  inputs,
  ...
}:
let
  cfg = config.zen.ai.claude-code;
  inherit (lib)
    mkEnableOption
    mkIf
    mkOption
    mkDefault
    types
    ;
  jsonFormat = pkgs.formats.json { };
  settingsFile = "${config.home.homeDirectory}/.claude/settings.json";
  # herdr writes this script itself (`herdr integration install claude`); only the hook entry is ours.
  herdrHook = "${config.home.homeDirectory}/.claude/hooks/herdr-agent-state.sh";
  delegationNudge = lib.getExe (
    pkgs.writeShellApplication {
      name = "claude-delegation-nudge";
      runtimeInputs = with pkgs; [
        jq
        gnugrep
        coreutils
      ];
      text = builtins.readFile ./claude-code/delegation-nudge.sh;
    }
  );
  proxyHelper = lib.optionalString (
    cfg.authTokenFile != null
  ) "cat ${lib.escapeShellArg cfg.authTokenFile}";
  nudgeHook = arg: {
    type = "command";
    command = "${delegationNudge}${arg}";
    timeout = 5;
  };
in
{
  options.zen.ai.claude-code = {
    enable = mkEnableOption "zen home: enable claude-code tools";

    nixosSearch.package = mkOption {
      type = types.package;
      default =
        if inputs ? mcp-nixos then
          inputs.mcp-nixos.packages.${pkgs.stdenv.hostPlatform.system}.default
        else
          pkgs.mcp-nixos;
      defaultText = lib.literalExpression "inputs.mcp-nixos.packages.\${system}.default, or pkgs.mcp-nixos if the flake has no mcp-nixos input";
      description = ''
        mcp-nixos build behind the nixos-search MCP server, also put on PATH
        as `mcp-nixos` for project `.mcp.json` files. Comes from the consuming
        flake's locked `mcp-nixos` input when it has one, otherwise nixpkgs.
      '';
    };

    settings = mkOption {
      inherit (jsonFormat) type;
      default = { };
      description = ''
        Settings merged into ~/.claude/settings.json on activation. The file stays
        writable so /config, /model and permission prompts keep working; declared
        keys win, arrays are replaced, and undeclared keys are left alone.
      '';
    };

    proxy = {
      enable = mkEnableOption ''
        routing Claude Code through the cli-proxy-api gateway. When off, the
        gateway URL and token helper this module set earlier are removed from
        settings.json, so a normal Claude login (e.g. a team account) works
      '';

      baseUrl = mkOption {
        type = types.str;
        default = "https://cli-proxy-api.zen-finity.com";
        description = "Gateway URL, set as env.ANTHROPIC_BASE_URL.";
      };
    };

    authTokenFile = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "/run/user/1000/secrets/claude_proxy_token";
      description = ''
        Runtime path to the gateway auth token (sops-nix or similar), read via
        apiKeyHelper when proxy.enable is set. When set, any plaintext
        env.ANTHROPIC_AUTH_TOKEN is removed from settings.json. Keep this a string
        so the secret never hits the store.
      '';
    };
  };

  config = mkIf cfg.enable {
    home.packages = [
      pkgs.jq
      cfg.nixosSearch.package
    ];

    programs.claude-code = {
      enable = true;
      context = ./claude-code/CLAUDE.md;
      # Sonnet agents the main thread delegates to; Explore overrides the built-in,
      # which otherwise runs on the main model.
      agentsDir = ./claude-code/agents;
      # Pinned build, not `nix run github:...`, which ran the upstream head.
      mcpServers.nixos-search.command = lib.getExe cfg.nixosSearch.package;
    };
    # Saved workflows, run as /review-loop and /fleet-check.
    home.file."${config.programs.claude-code.configDir}/workflows".source = ./claude-code/workflows;
    # Replaces the hand-written copy this module was seeded from.
    home.file."${config.programs.claude-code.configDir}/CLAUDE.md".force = true;

    zen.ai.claude-code.settings = lib.mapAttrsRecursive (_: mkDefault) (
      {
        env = {
          API_TIMEOUT_MS = "600000";
          BASH_DEFAULT_TIMEOUT_MS = "600000";
          BASH_MAX_TIMEOUT_MS = "600000";
          CLAUDE_API_TIMEOUT = "600000";
          CLAUDE_CODE_MAX_CONTEXT_TOKENS = "200000";
          CLAUDE_AUTOCOMPACT_PCT_OVERRIDE = "95";
          DISABLE_TELEMETRY = "1";
          MCP_TIMEOUT = "30000";
          MCP_TOOL_TIMEOUT = "600000";
          _ZO_DOCTOR = "0";
          # Agents without their own model (general-purpose, workflow stages) use Sonnet.
          CLAUDE_CODE_SUBAGENT_MODEL = "sonnet";
        }
        // lib.optionalAttrs cfg.proxy.enable {
          ANTHROPIC_BASE_URL = cfg.proxy.baseUrl;
          CLAUDE_CODE_ENABLE_GATEWAY_MODEL_DISCOVERY = "1";
        };
        # allow/deny are left out so "always allow" answers survive activation.
        permissions.defaultMode = "auto";
        # Approve these project .mcp.json servers (the workspace's) by name, so
        # sessions, including unattended herdr routines, don't stop to ask.
        enabledMcpjsonServers = [
          "context7"
          "exa"
          "nixos-search"
        ];
        model = "opus";
        effortLevel = "medium";
        worktree.baseRef = "fresh";
        enabledPlugins = {
          "mattpocock-skills@claude-plugins-official" = true;
          # Declared false rather than dropped: the merge never removes keys.
          "frontend-design@claude-plugins-official" = false;
          "worktrunk@worktrunk" = true;
        };
        # Never used; keeps their descriptions out of the skill listing.
        skillOverrides = lib.genAttrs [
          "mattpocock-skills:diagnosing-bugs"
          "mattpocock-skills:codebase-design"
          "mattpocock-skills:wizard"
          "mattpocock-skills:writing-for-agents"
        ] (_: "off");
        # Pinned to the commit of the worktrunk release matching the `wt` from
        # nixpkgs (v0.83.0), so the plugin doesn't follow upstream's default
        # branch. A full SHA in `ref` needs Claude Code 2.1.324 or later.
        extraKnownMarketplaces.worktrunk.source = {
          source = "github";
          repo = "max-sixty/worktrunk";
          ref = "da19a7ac8fc58b33e49ae840e5bb24f4de0661cc";
        };
        tui = "fullscreen";
        skipDangerousModePermissionPrompt = true;
        skipWorkflowUsageWarning = true;
        theme = "dark";
        editorMode = "vim";
        verbose = true;
        autoCompactEnabled = true;
      }
      // {
        hooks = {
          PreToolUse = [
            {
              matcher = "*";
              hooks = [ (nudgeHook "") ];
            }
          ];
          UserPromptSubmit = [ { hooks = [ (nudgeHook " reset") ]; } ];
        }
        // lib.optionalAttrs config.zen.ai.herdr.enable {
          SessionStart = [
            {
              matcher = "^(startup|resume|clear|compact|fork)$";
              hooks = [
                {
                  type = "command";
                  command = "bash '${herdrHook}' session";
                  timeout = 10;
                }
              ];
            }
          ];
        };
      }
      // lib.optionalAttrs (cfg.proxy.enable && cfg.authTokenFile != null) {
        apiKeyHelper = proxyHelper;
      }
    );

    # TODO: replace with programs.claude-code.mutableSettings after the 26.11 upgrade
    # (thalin/nix#12).
    home.activation.claudeCodeSettings =
      let
        jq = lib.getExe pkgs.jq;
        declared = jsonFormat.generate "claude-code-settings.json" (
          { "$schema" = "https://json.schemastore.org/claude-code-settings.json"; } // cfg.settings
        );
        dropToken = lib.optionalString (cfg.authTokenFile != null) " | del(.env.ANTHROPIC_AUTH_TOKEN)";
        # The merge never removes keys, so turning the proxy off has to undo what
        # it set; only values this module wrote are touched.
        dropProxy = lib.optionalString (!cfg.proxy.enable) (
          " | if .env.ANTHROPIC_BASE_URL == $proxyUrl"
          + " then del(.env.ANTHROPIC_BASE_URL, .env.CLAUDE_CODE_ENABLE_GATEWAY_MODEL_DISCOVERY) else . end"
          + lib.optionalString (
            cfg.authTokenFile != null
          ) " | if .apiKeyHelper == $proxyHelper then del(.apiKeyHelper) else . end"
        );
      in
      lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        settings=${lib.escapeShellArg settingsFile}
        if [[ -v DRY_RUN ]]; then
          echo "Would merge ${declared} into $settings"
        else
          mkdir -p "$(dirname "$settings")"
          current='{}'
          if [[ -s "$settings" ]]; then
            if ${jq} -e 'type == "object"' "$settings" >/dev/null 2>&1; then
              current="$(cat "$settings")"
            else
              warnEcho "$settings is not a JSON object; moving it to $settings.hm-bak"
              mv "$settings" "$settings.hm-bak"
            fi
          fi
          # mktemp gives 0600, which suits a file that may still hold a token.
          tmp="$(mktemp "$settings.XXXXXX")"
          ${jq} -s \
            --arg proxyUrl ${lib.escapeShellArg cfg.proxy.baseUrl} \
            --arg proxyHelper ${lib.escapeShellArg proxyHelper} \
            '.[0] * .[1]${dropToken}${dropProxy}' <(printf '%s' "$current") ${declared} > "$tmp"
          # Drops a leftover store symlink too, instead of writing through it.
          mv -f "$tmp" "$settings"
        fi
      '';
  };
}
