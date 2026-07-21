---
name: controlstack
description: >-
  Drive Claude Code across tmux via Remote Control — spawn long-lived agent
  windows, script them with send-keys, observe them with capture-pane, and
  compose them into "control stacks" of parallel workers coordinated through
  files. Use when you want to launch a persistent Claude Code session that
  survives a closed browser/SSH tab, inject a bootstrap prompt at launch (no
  copy-paste), verify the session registered on Remote Control (/rc), refresh a
  window without losing its state, or run several Claude workers side by side
  and feed them tasks. Triggers: "spawn a claude window", "keep claude running
  after I disconnect", "remote control window", "/rc", "send-keys to claude",
  "capture-pane", "run N claude workers", "worker loop", "refresh the session",
  "control stack", "tmux + claude".
---

# ControlStack

**Drive Claude Code like a fleet, not a chat box.**

ControlStack is a battle-tested recipe for running Claude Code *inside tmux* and
steering it programmatically: launch windows that outlive your terminal, inject
their bootstrap prompt at spawn, verify they connected to Remote Control,
observe and script them without a human at the keyboard, and stack many of them
into a coordinated crew.

Everything here is composed from primitives you already have — `tmux`, the
`claude` CLI, and a handful of shell — so it works on any Linux/macOS box with
no daemon, no server, and no extra dependency.

---

## When to reach for this skill

Load ControlStack when the task involves any of:

- **Persistence** — "keep this Claude running after I close the tab / drop SSH."
- **Turnkey launch** — open a window that *already knows what to do*, with its
  bootstrap prompt injected at spawn (never "open it, then paste this").
- **Remote Control** — you want the session to show up in the Claude mobile /
  desktop **Remote Control** list so you can reattach from anywhere, and you
  need to *verify* it actually registered (`/rc`).
- **Scripting a window** — feed input and read output programmatically with
  `send-keys` / `capture-pane`, e.g. to refresh, health-check, or hand off.
- **A control stack** — several Claude workers running in parallel, each in its
  own pane, picking up tasks from files and writing results back.

If the task is a single one-shot prompt, you don't need this — just run
`claude -p "…"`. ControlStack is for **long-lived, observable, stackable**
sessions.

---

## The five primitives

Everything in this skill is built from five moves. Learn these and the patterns
write themselves.

| # | Move | One-liner |
|---|------|-----------|
| 1 | **Spawn** | `tmux new-session -d -s NAME "bash -c '<launcher>'"` — a detached, persistent pane. |
| 2 | **Inject** | Pass the bootstrap prompt as `claude "…"` (FLAG mode) so the window self-boots. |
| 3 | **Register** | `--remote-control LABEL` + subscription auth ⇒ the window joins the `/rc` relay. |
| 4 | **Drive** | `tmux send-keys -t NAME -l 'text'` then a separate `Enter` — type into the pane. |
| 5 | **Observe** | `tmux capture-pane -t NAME -p` — read the pane back as text, to verify or gate. |

Detailed, copy-pasteable references live in `modules/`:

- **`modules/session-management.md`** — spawn, name, list, attach, detach, kill;
  why tmux and not `nohup`; persistence guarantees.
- **`modules/send-keys-capture-pane.md`** — the exact `send-keys` / `capture-pane`
  idioms, the literal-then-Enter rule, polling loops, and the pitfalls.
- **`modules/remote-control-rc-registration.md`** — FLAG vs SERVER mode, why
  Remote Control needs subscription OAuth (not an API key), and how to *verify*
  `/rc` registered instead of assuming it.
- **`modules/control-stack-patterns.md`** — the worker-loop, the tiled stack,
  the file-based task bus, and the handoff-first refresh.

Runnable, dependency-free scripts are in `examples/`.

---

## The golden path (spawn one persistent, remote-controllable window)

This is the canonical launch. Copy it, change the three ALL-CAPS values, run it.

```bash
#!/usr/bin/env bash
set -euo pipefail

LABEL="myagent"                       # Remote-Control label (shows in the /rc list)
WORKDIR="$HOME/project"               # cwd + sandbox root for the session
BOOT_FILE="$(mktemp)"                 # bootstrap prompt lives in a FILE, never inline

# 1. Write the bootstrap prompt to a file (quote-safe: it may contain " ' etc.)
cat > "$BOOT_FILE" <<'BOOT'
You are the build agent for this repo. Read ./README.md and ./TASKS.md,
then wait for instructions. Stay inside this directory. Do not deploy.
BOOT

SESSION="${LABEL}-$(date +%Y%m%d-%H%M%S)"   # unique, timestamped session name

# 2. The launcher runs INSIDE the pane. Note: no pipe on claude's stdout.
#    env -u ANTHROPIC_API_KEY forces subscription OAuth so Remote Control works.
INNER="env -u ANTHROPIC_API_KEY \
  claude --permission-mode acceptEdits --add-dir '$WORKDIR' \
         --remote-control '$LABEL' \"\$(cat '$BOOT_FILE')\"; \
  echo; echo '[session ended — press enter for a shell]'; read; exec bash"

# 3. Spawn detached & persistent. The pane gets a real pty → claude stays interactive.
tmux new-session -d -s "$SESSION" -c "$WORKDIR" bash -c "$INNER"

# 4. Verify /rc registered before declaring success (see the rule below).
echo "spawned $SESSION — verifying /rc…"
```

Then **verify** (never skip this — first launch can silently fail to register):

```bash
for i in $(seq 1 40); do
  sleep 3
  pane="$(tmux capture-pane -t "$SESSION" -p)"
  case "$pane" in
    *"command not found"*|*"[session ended"*) echo "FAIL: window died"; exit 1 ;;
  esac
  if printf '%s' "$pane" | grep -q '/rc' \
     && printf '%s' "$pane" | grep -Eq 'accept edits|auto mode|esc to interrupt'; then
    echo "OK: $SESSION is live and /rc-registered"; exit 0
  fi
done
echo "WARN: /rc not confirmed — kill and relaunch once, then attach to inspect"; exit 2
```

`examples/spawn-window.sh` is this, hardened and parameterized.

---

## The five iron rules (learned the hard way)

These are non-negotiable. Every one of them is a bug someone already paid for.

1. **Never pipe or redirect `claude`'s stdout at launch.**
   `claude … | tee log` or `… > out.log` makes stdout a non-TTY, so claude runs
   in **non-interactive/print mode**: it processes the boot as a single prompt,
   answers once, and **exits — taking the tmux session with it.** If you need a
   transcript, use `tmux pipe-pane` on the *pane*, not a pipe on the process.

2. **Pass the bootstrap prompt from a file: `"$(cat boot.txt)"`.**
   Boot text contains quotes, apostrophes, newlines, non-ASCII. Inlining it into
   the tmux/bash command line will break quoting in a way that silently mangles
   or truncates the prompt. Write it to a file; pass `"$(cat file)"` as one
   quote-safe argv.

3. **Remote Control needs subscription OAuth, not an API key.**
   If `ANTHROPIC_API_KEY` is in the window's environment, claude authenticates
   by API key and **never registers with the Remote-Control relay** — it runs
   fine locally and even shows `/rc` conventions, but it will **never appear in
   your phone/desktop RC list.** Strip the key at launch: `env -u
   ANTHROPIC_API_KEY …` (and `tmux setenv -gu ANTHROPIC_API_KEY` so tmux won't
   re-inject it into new panes).

4. **Verify `/rc` — don't assume it.**
   First-launch RC registration can fail silently: the pane is alive and working
   but never joined the relay. After launch, `capture-pane` and require both a
   `/rc` marker **and** a live-mode marker (`accept edits` / `esc to interrupt`).
   If missing: kill the session and relaunch **once** — a fresh attempt almost
   always reconnects. Only then hand off the label.

5. **`send-keys` the text and the Enter separately.**
   `tmux send-keys -t S -l 'do the thing'` types the literal text; a *separate*
   `tmux send-keys -t S Enter` submits it. Combining them, or forgetting `-l`
   (literal), leads to keys being interpreted (a stray `;` or `Enter` inside your
   text fires early) and half-typed prompts.

---

## Driving a live window (script it, don't sit at it)

Send an instruction and wait for it to land:

```bash
S="myagent-20260721-101500"           # the session name
tmux send-keys -t "$S" -l 'summarize what you just did in 3 bullets'
sleep 1
tmux send-keys -t "$S" Enter
# …then poll the pane until the answer appears:
until tmux capture-pane -t "$S" -p | grep -q 'esc to interrupt' ; do sleep 2; done  # busy
until ! tmux capture-pane -t "$S" -p | grep -q 'esc to interrupt' ; do sleep 2; done # idle again
tmux capture-pane -t "$S" -p | tail -40
```

See `modules/send-keys-capture-pane.md` for the full idiom set (multi-line
input, waiting on a prompt, health-checks, and the self-match `pgrep` trap).

---

## Stacking windows (the control stack)

A **control stack** is several Claude windows running at once, each owning a
lane, coordinated through the filesystem rather than through each other. The
proven shape:

- **One tmux session, N tiled panes** — all workers visible at a glance.
- **Each pane runs a `worker-loop`** — an event-ish loop that watches an *inbox*
  file, and when its `status:` flips to `pending`, runs claude on the task and
  writes the result to an *outbox* file, then flips `status: done`.
- **A dispatcher (you, or a lead window) feeds tasks** by writing the inbox file
  and setting `status: pending`. No worker talks to another worker; the files
  are the bus. This keeps the stack collision-free and inspectable.

```
        ┌── dispatcher ──┐        writes window-a-in.md (status: pending)
        │                ▼
   ┌────────┐      window-a-in.md ──► [worker A: claude] ──► window-a-out.md
   │  STACK │      window-b-in.md ──► [worker B: claude] ──► window-b-out.md
   │ (tmux) │      window-c-in.md ──► [worker C: claude] ──► window-c-out.md
   └────────┘            …                                        │
        ▲                                                         │
        └──────────────── you read *-out.md ──────────────────────┘
```

`examples/worker-loop.sh` is a complete, generic worker. `examples/stack-launch.sh`
tiles N of them into one session. Full walkthrough:
`modules/control-stack-patterns.md`.

---

## Refreshing a window without losing its mind (handoff-first)

A long-lived window holds state in its context that isn't on disk. If you kill
and respawn it naively, that state is gone. The safe sequence:

1. **Ask the window to write a fresh handoff first** (`send-keys` an instruction
   to dump its current state to a file).
2. **Poll for that handoff** — wait until the file exists, is recent, and is
   non-trivial (e.g. > 800 bytes). Busy windows take longer; poll, don't assume.
3. **Spawn the successor from the fresh handoff**, verify `/rc`.
4. **Kill the old session only after the successor is verified** — and kill it
   from a *detached* background process, so you never kill the pane you're
   standing in.

Details and a ready `--self` refresh flow in `modules/control-stack-patterns.md`.

---

## Quick reference

```bash
# spawn (golden path)         → examples/spawn-window.sh LABEL WORKDIR BOOT_FILE
# verify /rc                  → examples/verify-rc.sh SESSION
# drive a window              → examples/drive-window.sh SESSION 'your instruction'
# one worker                  → examples/worker-loop.sh a
# tile a stack of N workers   → examples/stack-launch.sh 4
# list / attach / kill
tmux ls
tmux attach -t SESSION        # Ctrl-b d to detach, Ctrl-b z to zoom a pane
tmux kill-session -t =SESSION # =prefix forces exact-match (no accidental sibling kill)
```

See `README.md` for a friendly quickstart + glossary, and `examples/README.md`
for the runnable scripts.
