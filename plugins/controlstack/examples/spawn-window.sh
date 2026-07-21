#!/usr/bin/env bash
# spawn-window.sh — the ControlStack golden path: spawn ONE persistent,
# Remote-Control-registered Claude Code window inside tmux, boot prompt injected.
#
# Usage:
#   spawn-window.sh <label> <workdir> <boot-file> [--dry-run]
#
#   <label>      Remote-Control label (what shows in your /rc list). Keep short/stable.
#   <workdir>    cwd + sandbox root for the session (--add-dir).
#   <boot-file>  path to a file whose contents become the initial prompt.
#   --dry-run    print the plan, don't launch.
#
# Guarantees (the five iron rules, enforced):
#   - no pipe on claude's stdout        (stays interactive; won't die after one turn)
#   - boot prompt read from a FILE       (quote-safe, handles newlines/quotes/non-ASCII)
#   - env -u ANTHROPIC_API_KEY           (RC registers via subscription OAuth, not API key)
#   - verify /rc after launch, retry 1x  (first-launch registration can silently miss)
#   - timestamped unique session name    (safe to run alongside an old window)
set -euo pipefail

die() { echo "SPAWN-ERR: $*" >&2; exit 1; }

LABEL="${1:-}"; WORKDIR="${2:-}"; BOOT_FILE="${3:-}"; DRY="${4:-}"
[ -n "$LABEL" ] && [ -n "$WORKDIR" ] && [ -n "$BOOT_FILE" ] \
  || die "usage: spawn-window.sh <label> <workdir> <boot-file> [--dry-run]"
[ -d "$WORKDIR" ]   || die "workdir not found: $WORKDIR"
[ -f "$BOOT_FILE" ] || die "boot file not found: $BOOT_FILE"
command -v tmux   >/dev/null 2>&1 || die "tmux not on PATH"
command -v claude >/dev/null 2>&1 || die "claude not on PATH"

SESSION="${LABEL}-$(date +%Y%m%d-%H%M%S)"

# The launcher that runs inside the pane. NOTE: no pipe/redirect on claude's stdout.
# On exit, drop to a shell so the pane (and any error) can be inspected.
build_inner() {
  local boot="$1"
  printf '%s' "env -u ANTHROPIC_API_KEY \
claude --permission-mode acceptEdits --add-dir '$WORKDIR' \
       --remote-control '$LABEL' \"\$(cat '$boot')\"; \
echo; echo '[session ended — press enter for a shell]'; read; exec bash"
}

# ---- verify /rc: 40 tries x 3s = 120s. two markers required; fast-fail on death.
verify_rc() {
  local S="$1" pane
  for _ in $(seq 1 40); do
    sleep 3
    pane="$(tmux capture-pane -t "=$S" -p 2>/dev/null || true)"
    case "$pane" in *"command not found"*|*"[session ended"*) return 1 ;; esac
    if printf '%s' "$pane" | grep -q '/rc' \
       && printf '%s' "$pane" | grep -Eq 'accept edits|auto mode|esc to interrupt'; then
      return 0
    fi
  done
  return 2
}

launch() {
  local S="$1"
  tmux setenv -gu ANTHROPIC_API_KEY 2>/dev/null || true
  tmux new-session -d -s "$S" -c "$WORKDIR" bash -c "$(build_inner "$BOOT_FILE")"
}

echo "=== spawn-window ==="
echo "label    : $LABEL"
echo "workdir  : $WORKDIR"
echo "boot     : $BOOT_FILE ($(wc -c < "$BOOT_FILE") bytes)"
echo "session  : $SESSION"
echo "boot-head: $(head -c 120 "$BOOT_FILE" | tr '\n' ' ')"

if [ "$DRY" = "--dry-run" ]; then echo "DRY-RUN — not launching."; exit 0; fi

launch "$SESSION"
echo "launched $SESSION — verifying /rc…"
rc=0; verify_rc "$SESSION" || rc=$?
if [ "$rc" -eq 2 ]; then
  echo "WARN: /rc not confirmed on attempt 1 — killing and relaunching once."
  tmux kill-session -t "=$SESSION" 2>/dev/null || true
  SESSION="${LABEL}-$(date +%Y%m%d-%H%M%S)"
  launch "$SESSION"
  rc=0; verify_rc "$SESSION" || rc=$?
fi

case "$rc" in
  0) echo "OK: $SESSION is live and /rc-registered. Open '$LABEL' in your app." ;;
  1) die "window died (command-not-found / session-ended). Inspect: tmux attach -t $SESSION" ;;
  2) die "up but /rc not registered after 2 tries. Inspect: tmux attach -t $SESSION" ;;
esac
