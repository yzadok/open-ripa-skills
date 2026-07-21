#!/usr/bin/env bash
# verify-rc.sh — confirm a Claude window is live AND registered on Remote Control.
#
# Usage:
#   verify-rc.sh <session-or-prefix> [tries] [wait]
#
# Accepts an exact session name or a label prefix (resolves to the newest match).
# Exit codes:  0 = live + /rc registered   1 = window died   2 = up but /rc unconfirmed
#
# Two markers are required for "healthy": a /rc marker AND a live-mode marker
# (accept edits | auto mode | esc to interrupt). A lone /rc can show before the
# session is truly live. Fast-fails on a dead pane instead of burning the timeout.
set -uo pipefail
command -v tmux >/dev/null 2>&1 || { echo "VERIFY-ERR: tmux not on PATH" >&2; exit 3; }

ARG="${1:?usage: verify-rc.sh <session-or-prefix> [tries] [wait]}"
TRIES="${2:-40}"; WAIT="${3:-3}"

# resolve prefix → newest matching session
if tmux has-session -t "=$ARG" 2>/dev/null; then
  S="$ARG"
else
  S="$(tmux ls -F '#{session_name}' 2>/dev/null | grep -E "^${ARG}(-[0-9].*)?$" | sort | tail -1 || true)"
  [ -n "$S" ] || { echo "VERIFY-ERR: no session matching '$ARG'"; exit 3; }
fi
echo "verifying: $S"

for _ in $(seq 1 "$TRIES"); do
  sleep "$WAIT"
  pane="$(tmux capture-pane -t "=$S" -p 2>/dev/null || true)"
  case "$pane" in
    *"command not found"*|*"[session ended"*) echo "DEAD: $S fell to a shell"; exit 1 ;;
  esac
  if printf '%s' "$pane" | grep -q '/rc' \
     && printf '%s' "$pane" | grep -Eq 'accept edits|auto mode|esc to interrupt'; then
    echo "OK: $S is live and /rc-registered"; exit 0
  fi
done
echo "UNCONFIRMED: $S is up but /rc not seen — relaunch once, then inspect: tmux attach -t $S"
exit 2
