# Module: Control-Stack Patterns

A single window is useful. A **stack** — several Claude windows working in
parallel, coordinated through files — is a force multiplier. This module covers
the four patterns that compose ControlStack's primitives into working systems:
the **worker loop**, the **tiled stack**, the **file task-bus**, and the
**handoff-first refresh**.

---

## Design principle: files are the bus, not each other

Workers never talk to each other directly. Each worker owns two files:

- an **inbox** (`window-<id>-in.md`) it reads,
- an **outbox** (`window-<id>-out.md`) it appends to.

A **dispatcher** (you, or a lead window) writes tasks into inboxes and reads
results from outboxes. This gives you:

- **No collisions** — no shared mutable state between workers.
- **Full inspectability** — every task and every result is a file you can read,
  diff, and archive.
- **Crash-resilience** — the files persist across restarts; a restarted stack
  resumes from wherever the files left off.

```
   dispatcher ──writes──► window-a-in.md ──► [worker A] ──► window-a-out.md ──┐
                          window-b-in.md ──► [worker B] ──► window-b-out.md ──┤
                          window-c-in.md ──► [worker C] ──► window-c-out.md ──┤
                                                                              ▼
                                                              dispatcher reads results
```

---

## Pattern 1: the worker loop

Each worker is a shell loop watching its inbox's `status:` field. The lifecycle:

```
pending ──► busy ──► done            (happy path)
             └────► needs-review     (on error/timeout — partial output, human looks)
```

Skeleton (see `examples/worker-loop.sh` for the complete, hardened version):

```bash
IN="window-${WIN}-in.md"; OUT="window-${WIN}-out.md"
while :; do
  st="$(read_status "$IN")"                 # parse status: from YAML frontmatter
  if [ "$st" = "pending" ]; then
    set_status "$IN" busy
    task="$(clean_in "$IN")"                 # strip BOM/CRLF; read the task body
    claude -p "$task" \
      --allowedTools "Read Edit Write Grep Glob" \
      --permission-mode acceptEdits --add-dir "$WORKSPACE" >> "$OUT" 2>&1
    rc=$?
    if [ "$rc" -eq 0 ]; then set_status "$IN" done
    else set_status "$IN" needs-review; fi   # never mark partial work as done
  else
    sleep "${POLL:-60}"                       # idle; back off
  fi
done
```

Design choices that matter:

- **`claude -p` (print mode) per task.** A worker is a *task runner*, not an
  interactive RC window — one-shot print mode per item is exactly right here (the
  opposite of the RC windows, which must stay interactive).
- **Restrict `--allowedTools`.** Omitting `Bash` makes the worker unable to run
  arbitrary commands — a cheap, strong safety rail. Grant only what the lane
  needs.
- **`needs-review`, not `done`, on failure.** If the run errors or is killed
  (e.g. by a `timeout` watchdog), the output may be *partial*. Marking it `done`
  silently loses work. Park it for a human instead, without an auto-retry storm.
- **Idle exit (optional).** Count idle iterations and exit after N, so an empty
  stack winds itself down instead of polling forever.
- **BOM/CRLF hygiene.** Inbox files authored on Windows carry a UTF-8 BOM and
  CRLF line endings; strip both before parsing `status:`, or `pending` is never
  detected.

---

## Pattern 2: the tiled stack

Launch N workers as tiled panes in one session so the whole crew is visible at a
glance:

```bash
SESSION="stack"
tmux new-session -d -s "$SESSION" -c "$WORKSPACE" "bash worker-loop.sh a"
for id in b c d; do
  tmux split-window -t "$SESSION" -c "$WORKSPACE" "bash worker-loop.sh $id"
  tmux select-layout -t "$SESSION" tiled          # re-tile after each add
done
tmux select-layout -t "$SESSION" tiled
```

- `tmux attach -t stack` → all workers on one screen. `Ctrl-b z` zooms one pane
  fullscreen; `Ctrl-b ←→` moves between them; `Ctrl-b d` detaches.
- For **tabs instead of tiles**, use `new-window` per worker instead of
  `split-window`.
- `examples/stack-launch.sh N` does exactly this, parameterized.

**Cost model:** worker windows (print-mode `claude -p`) are cheap and plentiful —
scale them freely. Interactive **RC** windows are the constrained resource
(each holds a relay slot); keep those few and deliberate. When you feel window
pressure, it's almost always the RC windows, not the workers.

---

## Pattern 3: the file task-bus (dispatching)

To hand a worker a task, write its inbox with `status: pending`:

```bash
dispatch() {                      # dispatch <id> <task-title> <task-body-file>
  local id="$1" title="$2" body="$3"
  cat > "window-${id}-in.md" <<EOF
---
status: pending
---
### ${title}

$(cat "$body")
EOF
}
```

The worker flips `pending → busy → done` and appends its result to
`window-${id}-out.md`. You watch results with:

```bash
tail -f window-*-out.md            # live results across the stack
grep -l '^status: needs-review' window-*-in.md   # which lanes need a human
```

A **live dashboard** is a nice-to-have: a tiny read-only HTTP page that renders
each inbox's current task + tail of its outbox, auto-refreshing. It turns the
stack into something you can watch from a phone without any tmux keybindings.
(Optional; the files alone are enough to operate the stack.)

---

## Pattern 4: handoff-first refresh (`--self`)

Long-lived interactive windows hold state in-context that isn't on disk. To
refresh one **without amnesia**:

1. **Trigger a fresh handoff.** `send-keys` the window an instruction to write
   its current state to a handoff file:

   ```bash
   tmux send-keys -t "$OLD" -l 'write a fresh handoff file now with your current state'
   sleep 1; tmux send-keys -t "$OLD" Enter
   ```

2. **Poll for it.** Wait until the handoff file exists, is recent (mtime after
   your send), and is non-trivial (> ~800 bytes so you don't boot from a stub):

   ```bash
   for _ in $(seq 1 30); do
     [ -f "$HANDOFF" ] && [ "$(stat -c%s "$HANDOFF")" -gt 800 ] && break
     sleep 3
   done
   ```

3. **Spawn the successor** from that fresh handoff, and **verify `/rc`** (see the
   RC module). Same golden-path launch, new timestamped session.

4. **Kill the old session only after the successor verifies** — and do it
   detached, so you never kill the pane you're operating from:

   ```bash
   setsid bash -c "sleep 2; tmux kill-session -t '=$OLD' 2>/dev/null" &
   ```

**Why the order is sacred:** kill-then-hope loses everything since the last
disk write. Fresh-handoff-first + verify-successor-first guarantees the new
window boots from *current* state and that you never have a gap with zero live
window. If the fresh handoff never materializes (busy/stuck window), **don't
refresh** — you'd downgrade to stale state.

---

## Putting it together: an operator's day

```bash
# morning: bring up the stack
bash examples/stack-launch.sh 4

# hand out work
dispatch a "crawl-changelog"  tasks/changelog.md
dispatch b "write-tests"      tasks/tests.md

# watch
tail -f window-*-out.md
grep -l 'needs-review' window-*-in.md   # anything stuck?

# spin up one interactive RC window for a job that needs a human in the loop
bash examples/spawn-window.sh reviewer "$HOME/repo" boot/reviewer.txt
bash examples/verify-rc.sh reviewer-*                # confirm it's on the relay

# end of day: refresh the reviewer so tomorrow's window boots fresh
#   (handoff-first, per Pattern 4)
```

That's the whole model: **cheap workers on a file bus for throughput, a few
verified RC windows for interactive judgment, and a disciplined refresh so
nothing loses its memory.**
