# ControlStack — runnable examples

Every script here is generic, dependency-free (`tmux` + `claude` + coreutils),
and safe to read before you run it. Make them executable once:

```bash
chmod +x *.sh
```

| Script | What it does |
|--------|--------------|
| `spawn-window.sh` | The golden path: spawn one persistent, `/rc`-registered window with its boot prompt injected. Enforces all five iron rules; verifies `/rc` and retries once. |
| `verify-rc.sh` | Confirm a window is live **and** on the Remote-Control relay (two markers). Accepts an exact name or a label prefix. |
| `drive-window.sh` | Type an instruction into a live window (literal-then-Enter), optionally wait for it to finish and dump the pane. |
| `worker-loop.sh` | One generic stack worker: watches an inbox, runs `claude -p` on `pending` tasks, writes to an outbox, flips status. |
| `stack-launch.sh` | Tile N workers into one tmux session (or `--tabs` for separate windows). Seeds the inbox/outbox files. |
| `refresh-window.sh` | Handoff-first refresh: fresh handoff → verified successor → retire the old session, in that order. |
| `boot.example.txt` | A sample bootstrap prompt to feed `spawn-window.sh`. |

## 60-second tour

```bash
# 1. spawn one interactive, reattachable window
./spawn-window.sh myagent "$HOME/project" boot.example.txt
#    → open the "myagent" card in your Claude app to reattach

# 2. drive it without attaching
./drive-window.sh myagent 'list the top 3 files by size' --wait

# 3. bring up a stack of 4 workers on a file bus
./stack-launch.sh 4
#    hand lane 'a' a task:
cat > window-a-in.md <<'EOF'
---
status: pending
---
### tidy-readme
Fix any broken markdown links in ./README.md and report what you changed.
EOF
tail -f window-*-out.md         # watch results

# 4. later, refresh the interactive window without losing its context
./refresh-window.sh myagent myagent-20260721-101500 "$HOME/project" ./handoff.md
```

## Safety notes

- All scripts do **reversible** things (spawn/observe/kill your own tmux
  sessions, write local files). None deploy or push anything.
- `worker-loop.sh` restricts `claude` to `Read Edit Write Grep Glob` by default
  (no `Bash`) — grant more only per lane, deliberately.
- The boot prompt and the worker prompt both instruct the model to stop before
  any one-way action. Keep that clause when you adapt them.
