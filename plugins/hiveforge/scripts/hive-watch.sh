#!/usr/bin/env bash
# hive-watch.sh — read-only status board across every worker in a HiveForge hive.
# Usage: hive-watch.sh [--once]
#   --once   print the board once and exit (for scripts/CI); otherwise refresh on interval.
#
# Env:
#   HIVE_MAILBOX          mailbox dir             (default: ./mailbox)
#   HIVE_WORKERS          worker ids to include   (default: "a b c d e f")
#   HIVE_WATCH_INTERVAL   refresh seconds         (default: 3)
#
# Read-only: never changes a worker's status. Always safe to run.
set -uo pipefail

ONCE="${1:-}"
MAILBOX="${HIVE_MAILBOX:-./mailbox}"
WORKERS="${HIVE_WORKERS:-a b c d e f}"
INTERVAL="${HIVE_WATCH_INTERVAL:-3}"

field_of() {  # $1=inbox file  $2=field name -> value (BOM/CRLF tolerant)
  sed -e '1s/^\xEF\xBB\xBF//' -e 's/\r$//' "$1" \
    | awk -v k="^${2}:" 'NR==1&&$0=="---"{f=1;next} f&&/^---/{exit} f&&$0~k{sub(/^[^:]*:[ \t]*/,"");print;exit}'
}

last_out() {  # last non-empty line of an out file, trimmed
  [ -f "$1" ] || { echo ""; return; }
  tail -n 40 "$1" | grep -v '^[[:space:]]*$' | tail -n 1 | sed -e 's/^- //' -e 's/[[:space:]]\+$//' | cut -c1-46
}

board() {
  local d s t o
  d=0; s=0; p=0; n=0; c=0
  printf 'HiveForge board  mailbox=%s  %s\n' "$MAILBOX" "$(date '+%H:%M:%S')"
  printf '%-4s %-14s %-26s %s\n' "ID" "STATUS" "TITLE" "LAST OUTPUT"
  for w in $WORKERS; do
    local IN="$MAILBOX/w-${w}.in.md" OUT="$MAILBOX/w-${w}.out.md"
    [ -f "$IN" ] || continue
    st="$(field_of "$IN" status)"; [ -n "$st" ] || st="closed"
    t="$(field_of "$IN" title | cut -c1-24)"
    o="$(last_out "$OUT")"
    printf '%-4s %-14s %-26s %s\n' "$w" "$st" "$t" "$o"
    case "$st" in
      done) d=$((d+1));; busy) s=$((s+1));; pending) p=$((p+1));;
      needs-review) n=$((n+1));; *) c=$((c+1));;
    esac
  done
  printf -- '----------------------------------------------------------------------\n'
  printf 'done %d | busy %d | pending %d | needs-review %d | closed %d\n' "$d" "$s" "$p" "$n" "$c"
}

if [ "$ONCE" = "--once" ]; then
  board
  exit 0
fi

trap 'echo; echo "(stopped watching — workers keep running)"; exit 0' INT
while :; do
  clear 2>/dev/null || printf '\n\n'
  board
  echo
  echo "refreshing every ${INTERVAL}s — Ctrl-c to stop watching"
  sleep "$INTERVAL"
done
