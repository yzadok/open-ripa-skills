---
name: hiveforge-spawn
description: "Launch a HiveForge hive — a tmux session with one Claude Code worker per pane, each sandboxed and watching its mailbox — or add a single worker to a running hive. Use when you want to start a pool of parallel Claude Code workers, keep them alive across disconnects with tmux, or bring one more worker online. Provides hive-start.sh (bring up the whole session) and the sandbox/tool-restriction flags that keep workers deploy-safe. Do NOT use to spawn one-shot Task subagents inside a single Claude run — this launches independent, persistent OS-level workers."
license: MIT
---

# spawn — launch workers into tmux

Spawn brings the hive **online**: it creates the mailbox files if missing and starts one worker per
pane inside a single tmux session, so you can watch them all at once and the fleet survives a dropped
connection.

## Why tmux

Claude Code workers are long-running. If they run in your foreground shell, closing the terminal (or
a browser tab, in a web IDE) kills them. Running them **inside tmux** detaches their lifetime from
your session: you can `attach`, `detach`, disconnect, and reconnect hours later with the hive still
grinding. This is the single most important reason the coordination layer is worth it.

## The tool: `hive-start.sh`

```
hive-start.sh
```

Idempotent: if the session already exists it tells you how to attach and exits. Otherwise it ensures
`w-<id>.in.md` / `.out.md` exist for each worker and starts a pane per worker running
`worker-loop <id>`.

Env:

| var | default | meaning |
|-----|---------|---------|
| `HIVE_SESSION` | `hive` | tmux session name |
| `HIVE_WORKERS` | `a b c d e f` | worker ids to launch |
| `HIVE_MAILBOX` | `./mailbox` | mailbox directory (also read by dispatch/watch) |
| `HIVE_LAYOUT` | `panes` | `panes` = all workers tiled in one window; `windows` = one tab each |
| `HIVE_ALLOWED_TOOLS` | `Read Edit Write Grep Glob` | tools each worker may use — **no Bash by default** |
| `HIVE_WORKSPACE` | `$PWD` | sandbox root handed to `claude --add-dir` |

### Deploy-safe by construction

Two flags do the safety work, and they are the defaults:

- `--add-dir "$HIVE_WORKSPACE"` fences every worker to one directory tree.
- `--allowedTools "Read Edit Write Grep Glob"` — **Bash is intentionally absent**, so a worker
  physically cannot run a deploy, a `git push`, or any shell side-effect. Widen the toolset only when
  a specific hive needs it, and never add one-way actions to it.

## Example — a 3-worker hive, all visible at once

```bash
cd hiveforge/scripts
export PATH="$PWD:$PATH"

HIVE_WORKERS="a b c" \
HIVE_MAILBOX="$PWD/mailbox" \
HIVE_WORKSPACE="$HOME/code/myrepo" \
bash hive-start.sh

# -> 🐝 hive 'hive' up | layout=panes | workers: a b c
tmux attach -t hive        # Ctrl-b arrows move, Ctrl-b z zoom a pane, Ctrl-b d detach
```

Add one more worker to a live hive:

```bash
tmux split-window -t hive "exec bash worker-loop.sh d"
tmux select-layout -t hive tiled
```

Stop the whole fleet:

```bash
tmux kill-session -t hive
```

## Notes from the field

- **tmux + claude must be on PATH** of the non-interactive shell tmux launches. If you installed
  either in a non-standard prefix, export `PATH`/`LD_LIBRARY_PATH` before `hive-start.sh` (a common
  gotcha in containerized IDEs).
- **Remote-control / login mode:** if you rely on a claude.ai (Pro/Max) login rather than an API key,
  an `ANTHROPIC_API_KEY` in the environment can shadow it. Strip it for the worker if your setup
  needs the login mode (`env -u ANTHROPIC_API_KEY ...`).
- **Persistent by name.** Panes are cheap; spin up more workers than you think you need — the real
  limit is API throughput, not panes.
