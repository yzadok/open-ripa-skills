#!/usr/bin/env bash
# stack-launch.sh — tile N ControlStack workers into one tmux session.
# Creates window-<id>-in.md (status: idle) + window-<id>-out.md for each lane,
# then runs worker-loop.sh <id> in its own tiled pane.
#
# Usage:  stack-launch.sh [N] [--tabs]
#   N        number of workers (default 4; ids a,b,c,… )
#   --tabs   use separate windows (tabs) instead of tiled panes
#
# Env:  STACK_DIR (default: script dir), WORKSPACE, POLL, MAX_IDLE — passed through.
set -euo pipefail
command -v tmux >/dev/null 2>&1 || { echo "STACK-ERR: tmux not on PATH" >&2; exit 1; }

N="${1:-4}"; MODE="${2:-}"
DIR="${STACK_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"
WORKSPACE="${WORKSPACE:-/workspaces}"
SESSION="stack"
LOOP="$DIR/worker-loop.sh"
[ -f "$LOOP" ] || { echo "STACK-ERR: worker-loop.sh not found next to this script"; exit 1; }

# lane ids: a,b,c,… up to N
ids=(); for i in $(seq 0 $((N-1))); do
  ids+=("$(printf "\\$(printf '%03o' $((97+i)))")")   # 97='a'
done

# seed inbox/outbox files (idle, so a fresh worker doesn't fire on stale content)
for id in "${ids[@]}"; do
  IN="$DIR/window-${id}-in.md"; OUT="$DIR/window-${id}-out.md"
  [ -f "$IN" ] || printf -- '---\nstatus: idle\n---\n### (no task yet)\n' > "$IN"
  [ -f "$OUT" ] || : > "$OUT"
done

tmux has-session -t "=$SESSION" 2>/dev/null && { echo "session '$SESSION' already exists — attach or kill it first"; exit 1; }

first="${ids[0]}"
tmux new-session -d -s "$SESSION" -c "$WORKSPACE" \
  bash -c "STACK_DIR='$DIR' WORKSPACE='$WORKSPACE' bash '$LOOP' '$first'"

for id in "${ids[@]:1}"; do
  if [ "$MODE" = "--tabs" ]; then
    tmux new-window -t "$SESSION" -c "$WORKSPACE" \
      bash -c "STACK_DIR='$DIR' WORKSPACE='$WORKSPACE' bash '$LOOP' '$id'"
  else
    tmux split-window -t "$SESSION" -c "$WORKSPACE" \
      bash -c "STACK_DIR='$DIR' WORKSPACE='$WORKSPACE' bash '$LOOP' '$id'"
    tmux select-layout -t "$SESSION" tiled
  fi
done
[ "$MODE" = "--tabs" ] || tmux select-layout -t "$SESSION" tiled

echo "stack '$SESSION' up with ${#ids[@]} workers: ${ids[*]}"
echo "  watch:    tmux attach -t $SESSION      (Ctrl-b z zoom, Ctrl-b arrows move, Ctrl-b d detach)"
echo "  dispatch: edit window-<id>-in.md  ->  set 'status: pending' + a '### task' body"
echo "  results:  tail -f $DIR/window-*-out.md"
echo "  stop:     tmux kill-session -t =$SESSION"
