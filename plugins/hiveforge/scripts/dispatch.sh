#!/usr/bin/env bash
# dispatch.sh — assign one task to the next FREE worker in a HiveForge hive.
# Usage:
#   dispatch.sh "<title>" <task-file>     # task body from a file
#   dispatch.sh "<title>" < task.md       # task body from stdin
#   echo "do X" | dispatch.sh "<title>"   # task body from a pipe
#
# Env:
#   HIVE_MAILBOX   mailbox dir                 (default: ./mailbox)
#   HIVE_WORKERS   ids scanned for a free one  (default: "a b c d e f")
#
# Exit: 0 assigned (prints the worker id); 2 usage error; 3 no free worker.
set -uo pipefail

TITLE="${1:?usage: dispatch.sh \"<title>\" [task-file]}"
TASK_FILE="${2:-}"

MAILBOX="${HIVE_MAILBOX:-./mailbox}"
WORKERS="${HIVE_WORKERS:-a b c d e f}"

[ -d "$MAILBOX" ] || { echo "dispatch: mailbox dir not found: $MAILBOX" >&2; exit 2; }

# read the task body (file arg wins; else stdin)
if [ -n "$TASK_FILE" ]; then
  [ -f "$TASK_FILE" ] || { echo "dispatch: task file not found: $TASK_FILE" >&2; exit 2; }
  BODY="$(cat "$TASK_FILE")"
else
  BODY="$(cat)"
fi
[ -n "${BODY//[$' \t\n']/}" ] || { echo "dispatch: empty task body" >&2; exit 2; }

# read first status: of an inbox, tolerating BOM/CRLF.
status_of() {
  sed -e '1s/^\xEF\xBB\xBF//' -e 's/\r$//' "$1" \
    | awk 'NR==1&&$0=="---"{f=1;next} f&&/^---/{exit} f&&/^status:/{sub(/^status:[ \t]*/,"");print;exit}'
}

# a worker is FREE if idle or finished — never overwrite pending/busy work.
is_free() { case "$1" in closed|done|needs-review|"") return 0;; *) return 1;; esac; }

for w in $WORKERS; do
  IN="$MAILBOX/w-${w}.in.md"
  [ -f "$IN" ] || continue
  st="$(status_of "$IN")"
  if is_free "$st"; then
    cat > "$IN" <<EOF
---
worker: ${w}
status: pending
title: ${TITLE}
---

${BODY}
EOF
    echo "dispatched \"$TITLE\" -> worker $w"
    exit 0
  fi
done

echo "dispatch: no free worker (all pending/busy) — apply backpressure and retry" >&2
exit 3
