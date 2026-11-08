# modules/home/ai/

Home-manager modules for AI coding tools (`zen.ai.*`): claude-code, codex, cursor, gemini, herdr, openrig, paperclip, pi-coding-agent, t3code, voxtype, worktrunk. `default.nix` auto-imports every sibling `*.nix`, so a new tool is just a new file (and `git add` it).

## claude-code/ (no doc file there, by design)

`claude-code/` is plain data consumed by `claude-code.nix`:

- `claude-code/CLAUDE.md` is NOT a context doc. It is the source of the user's deployed global Claude instructions (wired as `context =` in `claude-code.nix`). Never move, edit or symlink it, and do not add an `AGENTS.md`/`CLAUDE.md` in that directory.
- `claude-code/agents/*.md` are the subagent definitions (`agentsDir`); `claude-code/workflows/` is linked into the Claude config dir's `workflows`; `claude-code/delegation-nudge.sh` is read with `builtins.readFile` into a script.
- Because these are `builtins.readFile`/path references, editing them changes the deployed config after the next home-manager switch, so treat them as user-facing instructions, not repo notes.

## Related

`worktrunk.nix` generates `~/.config/worktrunk/config.toml`, which defines the worktree layout the workspace relies on (change worktree settings there, not with `wt config`). herdr setup is described in the workspace `docs/herdr.md`.
