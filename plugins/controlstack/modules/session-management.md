# Module: Session Management

The persistence layer. This module covers spawning, naming, listing, attaching,
detaching, and killing the tmux sessions that host your Claude Code windows —
and *why* tmux is the right substrate.

---

## Why tmux (and not `nohup` / `screen` / a systemd unit)

Claude Code is **interactive**. It wants a pseudo-terminal (pty): a real TTY so
it stays in interactive mode, renders its footer, and keeps its Remote-Control
link alive. The moment stdout is not a TTY (a pipe, a file, `nohup … &`), claude
flips to **print mode** — it answers once and exits.

`tmux` gives each pane a genuine pty that lives independently of your terminal:

- Close the browser tab / drop SSH → the tmux server keeps the pane (and the
  claude process, and its RC link) running.
- Reattach later from anywhere → `tmux attach`.
- Script it from outside → `send-keys` / `capture-pane` reach in without a human.

`screen` works too but has a weaker scripting surface. `nohup`/`systemd` don't
give an interactive pty, so they can't host an interactive claude window.

---

## Spawn a detached session

```bash
tmux new-session -d -s "$SESSION" -c "$WORKDIR" bash -c "$INNER"
```

- `-d` — **detached**: the session runs in the background; your shell returns
  immediately. Essential when spawning from a script.
- `-s "$SESSION"` — the session **name**. Make it unique and meaningful.
- `-c "$WORKDIR"` — the pane's working directory.
- `bash -c "$INNER"` — the command the pane runs. `$INNER` is your launcher
  (see the RC module) — typically `env -u ANTHROPIC_API_KEY claude … ; read; exec bash`.

The trailing `; echo '[session ended]'; read; exec bash` in `$INNER` matters:
when claude exits, the pane drops to a shell instead of the whole session
vanishing, so you can inspect what happened.

---

## Naming convention: `<label>-<timestamp>`

Name every session `LABEL-YYYYMMDD-HHMMSS`:

```bash
SESSION="${LABEL}-$(date +%Y%m%d-%H%M%S)"
```

Why the timestamp:

- **Uniqueness** — you can spawn a fresh window without colliding with the old
  one (important during a refresh, where old and new briefly coexist).
- **Derivable label** — strip the trailing `-<digits…>` to recover the stable
  Remote-Control **label**. This lets health-check tooling group sessions by
  label and spot duplicates:

  ```bash
  rclabel_of() { local s="$1"; echo "${s%%-[0-9]*}"; }   # myagent-20260721-1015 → myagent
  ```

Keep the RC label itself short and stable — it's what the human recognizes in
their Remote-Control list.

---

## List, inspect, attach, detach

```bash
tmux ls                                   # all sessions, one per line
tmux ls -F '#{session_name}'              # just the names (scriptable)
tmux has-session -t "=$SESSION" 2>/dev/null && echo alive   # exact-match check

tmux attach -t "$SESSION"                 # attach interactively
#   Ctrl-b d   detach (leaves it running)
#   Ctrl-b z   zoom the current pane to fullscreen (toggle)
#   Ctrl-b ←→  move between panes in a tiled stack
```

**Always use the `=` prefix for exact matching** in `has-session` / `kill-session`
/ `-t`. Without it, tmux does prefix matching and `myagent` can match
`myagent-2` — a subtle way to hit the wrong window.

---

## Find the live claude process behind a pane

To confirm a pane is actually running claude (not a dead shell):

```bash
pane_pid="$(tmux list-panes -t "=$SESSION" -F '#{pane_pid}' | head -1)"
claude_pid="$(pgrep -P "$pane_pid" -x claude | head -1)"   # child of the pane
# or the pane process itself may be claude:
[ -z "$claude_pid" ] && [ "$(ps -o comm= -p "$pane_pid")" = "claude" ] && claude_pid="$pane_pid"
[ -n "$claude_pid" ] && echo "live: $claude_pid" || echo "dead pane"
```

> **The self-match trap.** `pgrep -f 'remote-control myagent'` will match *your
> own grep/command line* if it contains that string — a false "it's alive". Match
> by the pane's process tree (as above) or use `pgrep -x claude` (exact command
> name), never a loose `-f` on the argv you just typed.

---

## Kill a session safely

Three-layer safe-kill (from a helper, not from inside the target):

```bash
TARGET="$1"
# (a) refuse to kill the session you're standing in
if [ -n "${TMUX:-}" ] && [ "$(tmux display-message -p '#S')" = "$TARGET" ]; then
  echo "refuse: can't kill my own session"; exit 1
fi
# (b) require an exact name to exist
tmux ls -F '#{session_name}' | grep -Fxq "$TARGET" || { echo "no such session"; exit 1; }
# (c) kill with =exact-match, then verify it's gone
tmux kill-session -t "=$TARGET"
sleep 1
tmux ls -F '#{session_name}' | grep -Fxq "$TARGET" && { echo "kill failed"; exit 1; }
echo "killed $TARGET"
```

When killing the *old* window during a refresh, do it from a **detached
background process** so you never kill the pane mid-operation:

```bash
setsid bash -c "sleep 2; tmux kill-session -t '=$OLD' 2>/dev/null" &
```

---

## Persistence guarantees (and limits)

- **Survives:** closing the browser/SSH tab, logging out — as long as the tmux
  *server* keeps running (it's a background daemon owned by your user).
- **Does NOT survive:** a host reboot or a container restart — the tmux server
  and every claude process are gone. Re-run your spawn/stack launcher after a
  restart. (Your *files* — inboxes, outboxes, handoffs — persist on disk, so a
  restarted stack picks up where the files left off.)

Treat running sessions as **ephemeral**, and the files they read/write as the
**durable** state. That separation is what makes the control-stack pattern
robust.

---

## PATH note for non-interactive spawners

If you spawn from cron, a watcher, or any non-login shell, `tmux` and `claude`
may not be on `PATH` (they often live in a user-local prefix). Export them
explicitly in your spawner so it never dies with `command not found`:

```bash
export PATH="/path/to/tmux/bin:/path/to/claude/bin:$PATH"
```

A `command not found` inside the pane is one of the two fast-fail signals the
verify loop watches for.
