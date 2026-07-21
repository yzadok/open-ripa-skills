#!/usr/bin/env bash
# drive-window.sh — type an instruction into a live Claude window and (optionally)
# wait for it to finish, then print the last screen-ful.
#
# Usage:
#   drive-window.sh <session-or-prefix> 'your instruction' [--wait]
#
#   --wait   block until the window goes busy then idle again, then dump the pane.
#
# Enforces the literal-then-Enter rule: text is sent with -l (literal), the Enter
# is a separate send-keys call, with a short sleep so the TUI finishes rendering.
set -uo pipefail
command -v tmux >/dev/null 2>&1 || { echo "DRIVE-ERR: tmux not on PATH" >&2; exit 3; }

ARG="${1:?usage: drive-window.sh <session-or-prefix> 'instruction' [--wait]}"
MSG="${2:?need an instruction string}"
WAIT_FLAG="${3:-}"

# resolve prefix → newest matching session
if tmux has-session -t "=$ARG" 2>/dev/null; then
  S="$ARG"
else
  S="$(tmux ls -F '#{session_name}' 2>/dev/null | grep -E "^${ARG}(-[0-9].*)?$" | sort | tail -1 || true)"
  [ -n "$S" ] || { echo "DRIVE-ERR: no session matching '$ARG'"; exit 3; }
fi

echo "-> $S : $MSG"
tmux send-keys -t "=$S" -l "$MSG"     # literal text — never parsed as key names
sleep 1                                # let the TUI render the typed line
tmux send-keys -t "=$S" Enter          # separate, clean submit

if [ "$WAIT_FLAG" = "--wait" ]; then
  echo "waiting for the window to pick it up…"
  # go busy (with a bound so we don't hang forever on a no-op)
  for _ in $(seq 1 20); do
    tmux capture-pane -t "=$S" -p | grep -q 'esc to interrupt' && break; sleep 1
  done
  echo "working…"
  until ! tmux capture-pane -t "=$S" -p | grep -q 'esc to interrupt'; do sleep 2; done
  echo "---- last screen ----"
  tmux capture-pane -t "=$S" -p | tail -40
fi
