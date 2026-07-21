#!/usr/bin/env bash
# worker-loop.sh — one generic ControlStack worker.
# Watches an inbox file; when status flips to `pending`, runs claude on the task
# (print mode, one-shot) and appends the result to an outbox; then flips status.
#
# Usage:  worker-loop.sh <id> [--once]
#   <id>     lane id, e.g. a b c
#   --once   run a single iteration and exit (for testing)
#
# Env overrides:
#   STACK_DIR       dir holding window-<id>-in.md / -out.md   (default: script dir)
#   WORKSPACE       sandbox root for claude --add-dir          (default: /workspaces)
#   POLL            seconds between idle checks                 (default: 60)
#   MAX_IDLE        idle iterations before the worker exits     (default: 0 = never)
#   ALLOWED_TOOLS   claude --allowedTools (space separated)     (default: Read Edit Write Grep Glob)
#   WORKER_TIMEOUT  seconds; wrap claude in `timeout` (empty=off)
#   CLAUDE_BIN      claude binary                               (default: claude)
#
# Lifecycle:  pending -> busy -> done          (success)
#                          \--> needs-review    (error/timeout: output may be partial)
set -uo pipefail

WIN="${1:?usage: worker-loop.sh <id> [--once]}"
ONCE="${2:-}"
DIR="${STACK_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"
WORKSPACE="${WORKSPACE:-/workspaces}"
POLL="${POLL:-60}"
MAX_IDLE="${MAX_IDLE:-0}"
ALLOWED_TOOLS="${ALLOWED_TOOLS:-Read Edit Write Grep Glob}"
WORKER_TIMEOUT="${WORKER_TIMEOUT:-}"
CLAUDE_BIN="${CLAUDE_BIN:-claude}"

IN="$DIR/window-${WIN}-in.md"
OUT="$DIR/window-${WIN}-out.md"
[ -f "$IN" ]  || { echo "missing inbox: $IN"; exit 1; }
[ -f "$OUT" ] || : > "$OUT"

ts() { date '+%H:%M:%S'; }
log() { printf '%s\n' "$1" >> "$OUT"; }

# strip a leading UTF-8 BOM + CR line endings (files may be Windows-authored)
clean_in() { sed -e '1s/^\xEF\xBB\xBF//' -e 's/\r$//' "$IN"; }

# read first `status:` inside the leading YAML frontmatter
read_status() {
  clean_in | awk 'NR==1&&$0=="---"{f=1;next} f&&/^---/{exit} f&&/^status:/{sub(/^status:[ \t]*/,"");print;exit}'
}
# replace first `status:` inside frontmatter (normalizes BOM/CRLF as a side effect)
set_status() {
  clean_in | awk -v s="$1" '
    NR==1&&$0=="---"{print;fm=1;next}
    fm&&/^---/{fm=0;print;next}
    fm&&/^status:/&&!d{print "status: " s;d=1;next}
    {print}' > "$IN.tmp" && mv "$IN.tmp" "$IN"
}

echo "worker[$WIN] up | in=$IN | poll=${POLL}s | idle-limit=${MAX_IDLE:-off}"
idle=0
while :; do
  st="$(read_status)"
  if [ "$st" = "pending" ]; then
    idle=0
    set_status busy
    title="$(clean_in | grep -E '^### ' | tail -1 | sed -E 's/^###[[:space:]]*//')"
    log "- [$(ts)] worker[$WIN] picked up: ${title:-（untitled）} -> busy"

    # the task = the inbox body. print mode, restricted tools (no Bash by default).
    PROMPT="$(clean_in)
--
You are worker '$WIN' in a ControlStack. Do the task above in full.
Stay inside $WORKSPACE. Do NOT deploy or take one-way actions; if the task
requires that, stop and report instead. Append your result below."

    if [ -n "$WORKER_TIMEOUT" ]; then
      timeout --signal=TERM --kill-after=60 "$WORKER_TIMEOUT" \
        "$CLAUDE_BIN" -p "$PROMPT" --allowedTools "$ALLOWED_TOOLS" \
          --permission-mode acceptEdits --add-dir "$WORKSPACE" >> "$OUT" 2>&1
      rc=$?
    else
      "$CLAUDE_BIN" -p "$PROMPT" --allowedTools "$ALLOWED_TOOLS" \
          --permission-mode acceptEdits --add-dir "$WORKSPACE" >> "$OUT" 2>&1
      rc=$?
    fi

    # advance status only if the worker didn't set it itself. On error/timeout the
    # output may be PARTIAL -> park as needs-review, never silently mark done.
    if [ "$(read_status)" = "busy" ]; then
      if [ "$rc" -ne 0 ]; then
        set_status needs-review
        log "- [$(ts)] worker[$WIN] rc=$rc -> needs-review (possible partial output)"
      else
        set_status done
        log "- [$(ts)] worker[$WIN] done"
      fi
    fi
  else
    idle=$((idle+1))
    log "- [$(ts)] worker[$WIN] idle ($idle)"
  fi

  [ "$ONCE" = "--once" ] && { echo "[--once] done (status was: $st)"; exit 0; }
  if [ "$MAX_IDLE" -gt 0 ] && [ "$idle" -ge "$MAX_IDLE" ]; then
    log "- [$(ts)] worker[$WIN] idle limit ($MAX_IDLE) reached -> exit"; exit 0
  fi
  sleep "$POLL"
done
