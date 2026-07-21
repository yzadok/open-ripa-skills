#!/usr/bin/env bash
# hive-start.sh — launch a HiveForge hive: one tmux session, one worker per pane.
# Usage: hive-start.sh
#
# Env (all optional):
#   HIVE_SESSION       tmux session name                          (default: hive)
#   HIVE_WORKERS       space-separated worker ids                 (default: "a b c d e f")
#   HIVE_MAILBOX       mailbox dir (shared with dispatch/watch)   (default: ./mailbox)
#   HIVE_LAYOUT        "panes" (all tiled) | "windows" (tabs)     (default: panes)
#   HIVE_ALLOWED_TOOLS claude tool set for workers                (default: "Read Edit Write Grep Glob")
#   HIVE_WORKSPACE     sandbox root for workers                   (default: $PWD)
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SESSION="${HIVE_SESSION:-hive}"
WORKERS="${HIVE_WORKERS:-a b c d e f}"
MAILBOX="${HIVE_MAILBOX:-./mailbox}"
LAYOUT="${HIVE_LAYOUT:-panes}"

command -v tmux   >/dev/null 2>&1 || { echo "tmux not installed — cannot start hive."; exit 1; }
command -v claude >/dev/null 2>&1 || { echo "claude CLI not on PATH — add it and retry."; exit 1; }

mkdir -p "$MAILBOX"

new_in() {  # create a fresh, idle inbox for worker $1
  local w="$1"
  cat > "$MAILBOX/w-${w}.in.md" <<EOF
---
worker: ${w}
status: closed
title:
---

# worker-${w} inbox
Dispatch writes a task here and flips status to pending. The worker reads it each iteration.
EOF
}

if tmux has-session -t "$SESSION" 2>/dev/null; then
  echo "session '$SESSION' already running. Attach with: tmux attach -t $SESSION"
  exit 0
fi

for w in $WORKERS; do
  [ -f "$MAILBOX/w-${w}.in.md" ]  || new_in "$w"
  [ -f "$MAILBOX/w-${w}.out.md" ] || : > "$MAILBOX/w-${w}.out.md"
done

# each pane runs the worker loop; env is inherited by the tmux server's children.
export HIVE_MAILBOX HIVE_ALLOWED_TOOLS="${HIVE_ALLOWED_TOOLS:-Read Edit Write Grep Glob}"
export HIVE_WORKSPACE="${HIVE_WORKSPACE:-$PWD}"
worker_cmd() { echo "exec bash '$SCRIPT_DIR/worker-loop.sh' '$1'"; }

if [ "$LAYOUT" = "windows" ]; then
  first=1
  for w in $WORKERS; do
    if [ "$first" = 1 ]; then
      tmux new-session -d -s "$SESSION" -n "w-$w" "$(worker_cmd "$w")"; first=0
    else
      tmux new-window -t "$SESSION" -n "w-$w" "$(worker_cmd "$w")"
    fi
  done
else
  first=1
  for w in $WORKERS; do
    if [ "$first" = 1 ]; then
      tmux new-session -d -s "$SESSION" -n hive "$(worker_cmd "$w")"; first=0
    else
      tmux split-window -t "$SESSION" "$(worker_cmd "$w")"
      tmux select-layout -t "$SESSION" tiled >/dev/null
    fi
  done
  tmux select-layout -t "$SESSION" tiled >/dev/null
  tmux set -t "$SESSION" pane-border-status top >/dev/null 2>&1 || true
  tmux set -t "$SESSION" pane-border-format " worker-#{pane_index} " >/dev/null 2>&1 || true
fi

echo "hive '$SESSION' up | layout=$LAYOUT | workers: $WORKERS | mailbox: $MAILBOX"
echo "watch all live:  tmux attach -t $SESSION      (Ctrl-b z zoom, Ctrl-b d detach)"
echo "status board:    HIVE_MAILBOX='$MAILBOX' HIVE_WORKERS='$WORKERS' bash '$SCRIPT_DIR/hive-watch.sh'"
echo "stop:            tmux kill-session -t $SESSION"
