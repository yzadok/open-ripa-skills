#!/usr/bin/env bash
# refresh-window.sh — handoff-first refresh of a live interactive window.
# Asks the old window to write a fresh handoff, waits for it, spawns a successor
# from that handoff, verifies /rc, and only THEN kills the old session (detached).
#
# Usage:
#   refresh-window.sh <label> <old-session> <workdir> <handoff-file>
#
#   <label>         RC label for the successor (usually the same as the old one).
#   <old-session>   exact name of the currently-live session to replace.
#   <workdir>       cwd + sandbox root for the successor.
#   <handoff-file>  path the old window should write, and the successor boots from.
#
# Why the order is sacred: kill-then-hope loses everything since the last disk
# write. Fresh-handoff-first + verify-successor-first means the new window boots
# from CURRENT state, and there is never a moment with zero live window.
set -euo pipefail
die() { echo "REFRESH-ERR: $*" >&2; exit 1; }

LABEL="${1:?}"; OLD="${2:?}"; WORKDIR="${3:?}"; HANDOFF="${4:?}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmux has-session -t "=$OLD" 2>/dev/null || die "old session '$OLD' is not live"

# 1. trigger a fresh handoff in the old window (literal text, separate Enter)
echo "[1/4] asking '$OLD' to write a fresh handoff -> $HANDOFF"
tmux send-keys -t "=$OLD" -l "Write a fresh handoff to $HANDOFF now: your current state, open threads, and next step."
sleep 1; tmux send-keys -t "=$OLD" Enter

# 2. poll for a recent, non-trivial handoff (>800 bytes so we don't boot from a stub)
echo "[2/4] waiting for a fresh handoff (>800B)…"
ok=""
for _ in $(seq 1 30); do
  if [ -f "$HANDOFF" ] && [ "$(stat -c%s "$HANDOFF" 2>/dev/null || echo 0)" -gt 800 ]; then ok=1; break; fi
  sleep 3
done
[ -n "$ok" ] || die "no fresh handoff (>800B) appeared — window busy/stuck; NOT refreshing (would lose state)"
echo "      handoff ready: $HANDOFF ($(stat -c%s "$HANDOFF") bytes)"

# 3. spawn the successor from the fresh handoff, verify /rc
echo "[3/4] spawning successor and verifying /rc…"
bash "$HERE/spawn-window.sh" "$LABEL" "$WORKDIR" "$HANDOFF"   # exits non-zero if /rc fails

# 4. kill the old session — detached, so we never kill the pane we're operating from
echo "[4/4] successor verified — retiring old session '$OLD' in the background"
setsid bash -c "sleep 2; tmux kill-session -t '=$OLD' 2>/dev/null" >/dev/null 2>&1 &
echo "DONE — old window will disappear from your app; open the new '$LABEL' card."
