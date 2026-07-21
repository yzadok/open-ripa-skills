#!/usr/bin/env bash
# mock-worker.sh — a stand-in "agent" for the HiveForge demo.
# It is plugged in via HIVE_WORKER_CMD, so the whole mailbox mechanic runs with NO claude/tmux.
# Contract: worker-loop.sh exports $IN, $OUT, $WORKER_ID. We read the task from $IN, do trivial
# real work (count words in a referenced file), and append a result to $OUT.
set -uo pipefail

# strip YAML frontmatter -> task body
body="$(sed -e '1s/^\xEF\xBB\xBF//' -e 's/\r$//' "$IN" \
        | awk 'NR==1&&$0=="---"{f=1;next} f&&/^---/{f=2;next} f==2{print}')"

# the task names its input file on an `input:` line
input="$(printf '%s\n' "$body" | awk -F': *' '/^input:/{print $2; exit}')"

printf '\n=== worker-%s result ===\n' "$WORKER_ID"
if [ -n "$input" ] && [ -f "$input" ]; then
  words=$(wc -w < "$input" | tr -d ' ')
  lines=$(wc -l < "$input" | tr -d ' ')
  printf 'input : %s\n' "$input"
  printf 'lines : %s\n' "$lines"
  printf 'words : %s\n' "$words"
  printf 'title : %s\n' "$(head -n 1 "$input" | tr '[:lower:]' '[:upper:]')"
else
  echo "ERROR: input file not found in task body (input: <path>)"
  exit 1
fi
