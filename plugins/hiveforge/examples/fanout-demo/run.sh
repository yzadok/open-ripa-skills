#!/usr/bin/env bash
# run.sh — HiveForge fan-out demo, end-to-end, with NO claude and NO tmux required.
#
# It stands up 3 workers as background processes (instead of tmux panes), plugs a mock worker
# command (mock-worker.sh) in place of `claude -p`, fans a 3-part goal out via dispatch.sh, watches
# the board until the wave finishes, then prints each result. This proves the mailbox mechanic; for
# the real thing, drop the HIVE_WORKER_CMD override and run under tmux via hive-start.sh.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS="$(cd "$HERE/../../scripts" && pwd)"
RUN="$HERE/_run"
MAILBOX="$RUN/mailbox"
INPUTS="$RUN/inputs"
WORKERS="a b c"

echo "== HiveForge fan-out demo =="
rm -rf "$RUN"; mkdir -p "$MAILBOX" "$INPUTS"

# --- 1. make three independent inputs (the natural seam for our fan-out) ---
printf 'Bees\nBees coordinate through the hive, not through a central brain.\n'          > "$INPUTS/doc1.txt"
printf 'Files\nA file mailbox is inspectable, diffable, and crash-safe by design.\n'     > "$INPUTS/doc2.txt"
printf 'Workers\nEach worker knows only its own inbox and does one task at a time.\n'    > "$INPUTS/doc3.txt"

# --- 2. create idle inboxes so dispatch has a worker to write to ---
for w in $WORKERS; do
  cat > "$MAILBOX/w-${w}.in.md" <<EOF
---
worker: ${w}
status: closed
title:
---
EOF
  : > "$MAILBOX/w-${w}.out.md"
done

# --- 3. fan the goal out: one narrow task per document ---
export HIVE_MAILBOX="$MAILBOX" HIVE_WORKERS="$WORKERS"
n=1
for f in "$INPUTS"/doc*.txt; do
  bash "$SCRIPTS/dispatch.sh" "analyze doc$n" <<EOF
Analyze exactly one document and report its stats to your out file.
input: $f
EOF
  n=$((n+1))
done
echo

# --- 4. bring the workers online (background procs; mock command instead of claude) ---
export HIVE_SLEEP=1 HIVE_MAX_IDLE=4 HIVE_WORKER_CMD="bash '$HERE/mock-worker.sh'"
pids=()
for w in $WORKERS; do
  bash "$SCRIPTS/worker-loop.sh" "$w" >/dev/null 2>&1 &
  pids+=($!)
done
echo "workers running: ${pids[*]}"

# --- 5. watch the board until the wave is done (busy 0 & pending 0) ---
for _ in $(seq 1 30); do
  line="$(bash "$SCRIPTS/hive-watch.sh" --once | tail -n 1)"
  echo "  $line"
  echo "$line" | grep -q 'busy 0 | pending 0' && break
  sleep 1
done
echo

# --- 6. final board + results ---
bash "$SCRIPTS/hive-watch.sh" --once
echo
echo "== results =="
for w in $WORKERS; do
  echo "--- worker $w (mailbox/w-${w}.out.md) ---"
  grep -A4 '=== worker-' "$MAILBOX/w-${w}.out.md" || echo "(no result)"
done

# --- 7. clean up background workers ---
for p in "${pids[@]}"; do kill "$p" 2>/dev/null || true; done
wait 2>/dev/null || true
echo
echo "== demo complete. Mailbox left at: $MAILBOX =="
echo "Swap mock-worker.sh for real claude: unset HIVE_WORKER_CMD and launch via scripts/hive-start.sh."
