# herdr-routine <routine.json>
#
# Runs one scheduled Claude routine in the herdr desktop app. Each routine gets
# one tab per day (its "daily thread") in a shared space: the first run of the
# day opens the tab with Claude started on the prompt, and later runs that day
# send the prompt into the same conversation. Older days' tabs are settled.
#
# routine.json: {"name", "prompt", "cwd", "space", "claudeArgs": [...]}
#
# With the window open, tabs are made with `herdr-app do`. With it closed, the
# terminal is started with `hc run` labelled into the space (it shows up when
# the window opens, in an unnamed tab), which needs the space to have been seen
# once before.

cfg=$1
name=$(jq -r .name "$cfg")
prompt=$(jq -r .prompt "$cfg")
cwd=$(jq -r .cwd "$cfg")
space=$(jq -r .space "$cfg")

state=${XDG_STATE_HOME:-$HOME/.local/state}/herdr-routines
mkdir -p "$state"
thread_file=$state/$name.thread.json
space_file=$state/space-id

today=$(date +%F)
tab_name="$name · $(date '+%b %-d')"

log() {
  printf '%s %s: %s\n' "$(date -Iseconds)" "$name" "$*" >>"$state/runs.log"
  printf '%s\n' "$*"
}

notify() {
  notify-send --app-name=herdr-routines "routine $name" "$1" 2>/dev/null || true
}

# --- Later run today: send into today's thread ------------------------------

terminal=
if [[ -f $thread_file && $(jq -r .day "$thread_file") == "$today" ]]; then
  terminal=$(jq -r .terminal "$thread_file")
  if ! info=$(hc get "$terminal" --json 2>/dev/null) ||
    [[ $(jq -r .state <<<"$info") != live ]]; then
    log "today's thread $terminal is gone, starting a new one"
    terminal=
  fi
fi

if [[ -n $terminal ]]; then
  status=$(jq -r '.status | if type == "object" then .state else . end // "idle"' <<<"$info")
  case $status in
  idle | done)
    hc send "$terminal" "Scheduled run at $(date +%H:%M): $prompt" >/dev/null
    log "sent to $terminal"
    ;;
  *)
    # working, blocked (waiting on a permission prompt), error: leave it be
    log "skipped: $terminal is $status"
    notify "Skipped the $(date +%H:%M) run: today's thread is $status."
    ;;
  esac
  exit 0
fi

# --- First run today: open a new thread -------------------------------------

# Claude Code asks whether to trust a folder the first time it runs there, and
# has no setting to pre-accept it: acceptance lives in ~/.claude.json, keyed on
# the git root. The routine's folder is declared in Nix, so accept it here,
# only when it isn't already (running sessions also write this file). Claude
# never saves trust for the home folder, so a routine there still asks.
trust_root=$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null || printf '%s' "$cwd")
claude_json=$HOME/.claude.json
if [[ -s $claude_json ]] &&
  ! jq -e --arg p "$trust_root" '.projects[$p].hasTrustDialogAccepted == true' "$claude_json" >/dev/null; then
  tmp=$(mktemp "$claude_json.XXXXXX")
  if jq --arg p "$trust_root" '.projects[$p].hasTrustDialogAccepted = true' "$claude_json" >"$tmp"; then
    chmod --reference="$claude_json" "$tmp"
    mv -f "$tmp" "$claude_json"
    log "trusted $trust_root for Claude"
  else
    rm -f "$tmp"
  fi
fi

claude=$(command -v claude)
# End with -- so a variadic flag like --allowedTools can't swallow the prompt.
argv=$(jq -c --arg c "$claude" '[$c] + .claudeArgs + ["--"]' "$cfg")
task="Scheduled routine \"$name\", first run of $today. This tab is today's thread \
for it: later runs today will be sent into this conversation, so compare \
against earlier results here.

$prompt"

if layout=$(herdr-app ls 2>/dev/null); then
  space_id=$(jq -r --arg s "$space" \
    'first(.spaces[] | select(.name == $s and .machine == null) | .id) // empty' <<<"$layout")
  if [[ -n $space_id ]]; then
    result=$(herdr-app "do" tab.new "$(jq -nc --arg n "$tab_name" --arg s "$space_id" \
      --arg f "$cwd" --argjson a "$argv" --arg t "$task" \
      '{name: $n, space: $s, folder: $f, argv: $a, task: $t}')")
  else
    result=$(herdr-app "do" space.new "$(jq -nc --arg n "$space" --arg tab "$tab_name" \
      --arg f "$cwd" --argjson a "$argv" --arg t "$task" \
      '{name: $n, tab: $tab, folder: $f, argv: $a, task: $t}')")
  fi
  terminal=$(jq -r '.terminal // empty' <<<"$result")
  if [[ -z $terminal ]]; then
    log "failed to open a tab: $result"
    notify "Failed to open today's tab: $result"
    exit 1
  fi

  # Remember the space for runs while the window is closed, and settle this
  # routine's tabs from earlier days.
  layout=$(herdr-app ls)
  space_id=$(jq -r --arg s "$space" \
    'first(.spaces[] | select(.name == $s and .machine == null) | .id) // empty' <<<"$layout")
  [[ -n $space_id ]] && printf '%s\n' "$space_id" >|"$space_file"
  jq -r --arg s "$space_id" --arg p "$name · " --arg today "$tab_name" \
    '.spaces[] | select(.id == $s) | .tabs[]
     | select((.name // "") | startswith($p)) | select(.name != $today and (.settled | not))
     | .id' <<<"$layout" |
    while read -r tab; do
      herdr-app "do" tab.settle --id "$tab" >/dev/null && log "settled tab $tab"
    done
else
  if [[ ! -s $space_file ]]; then
    log "window closed and no known \"$space\" space yet, skipping"
    notify "Herdr window is closed and the \"$space\" space hasn't been made yet; skipped."
    exit 1
  fi
  mapfile -t args < <(jq -r '.[]' <<<"$argv")
  result=$(hc run --bg --json --no-parent --outlive-parent --cwd "$cwd" \
    --label "herdr.space=$(<"$space_file")" -- "${args[@]}" "$task")
  terminal=$(jq -r '.address // empty' <<<"$result")
  if [[ -z $terminal ]]; then
    log "hc run failed: $result"
    notify "Failed to start today's run: $result"
    exit 1
  fi
fi

hc label "$terminal" "herdr-routine=$name" >/dev/null || true
jq -nc --arg d "$today" --arg t "$terminal" '{day: $d, terminal: $t}' >|"$thread_file"
log "opened today's thread $terminal"
