---
name: hiveforge-worker-loop
description: "The per-worker loop of a HiveForge hive: watch my inbox, claim a pending task, run it (by default via claude -p, or any command you plug in), append the result to my out file, and advance the status. Use to understand or customize what each Claude Code worker actually does each iteration, to change the worker command, to add a watchdog/timeout, or to make crashes fail loud as needs-review. Provides worker-loop.sh. Do NOT edit this to add cross-worker coordination — coordination lives in dispatch and the mailbox, not inside a worker."
license: MIT
---

# worker-loop — one worker's heartbeat

`worker-loop.sh <id>` is the program every pane runs. It is deliberately dumb: a worker knows only
its own mailbox, does one task at a time, and never talks to another worker. All coordination lives
in the mailbox and in dispatch — a worker just executes.

## The loop

```
every HIVE_SLEEP seconds:
  read status from w-<id>.in.md
  if pending:
      status := busy                       # claim it (dispatch won't touch a busy worker)
      run the worker command on this task  # default: claude -p, sandboxed
      append stdout/stderr to w-<id>.out.md
      if ok:            status := done
      if crash/timeout: status := needs-review   # partial output kept, NOT marked done
  else:
      idle += 1; heartbeat to out file
  if idle >= HIVE_MAX_IDLE: print end banner, exit
```

Two correctness details that matter:

1. **Claim before run.** Setting `busy` *before* running is what makes dispatch's "don't write a busy
   worker" rule safe against races.
2. **Crash → `needs-review`, never `done`.** If the run is killed or times out, the output may be
   partial. Marking it `done` would lose work while claiming success. `needs-review` parks it for a
   human/next wave to re-pick — fail loud, not silent.

## Input hygiene

Inbox files often arrive from editors on other OSes. The loop strips a leading UTF-8 **BOM** and
**CRLF** line endings before parsing frontmatter — without this, `status: pending` written on Windows
is never detected and the worker sleeps forever. (Learned the hard way; baked in.)

## The tool: `worker-loop.sh`

```
worker-loop.sh <id> [--once]     # --once = run a single iteration and exit (for tests)
```

Env:

| var | default | meaning |
|-----|---------|---------|
| `HIVE_MAILBOX` | `./mailbox` | mailbox directory |
| `HIVE_SLEEP` | `60` | seconds between iterations |
| `HIVE_MAX_IDLE` | `12` | idle iterations before the worker ends (set huge for always-on) |
| `HIVE_WORKSPACE` | `$PWD` | sandbox root for `claude --add-dir` |
| `HIVE_ALLOWED_TOOLS` | `Read Edit Write Grep Glob` | claude tool set (no Bash by default) |
| `HIVE_WORKER_TIMEOUT` | *(off)* | seconds; wraps the run in `timeout`. On kill → `needs-review` |
| `HIVE_WORKER_CMD` | *(unset)* | **override the command**. If set, it's run with `$IN`, `$OUT`, `$WORKER_ID` exported instead of the default claude call. This is how the demo runs without claude, and how you plug a different agent. |
| `CLAUDE_BIN` | `claude` | the claude binary |

### The default worker command

When `HIVE_WORKER_CMD` is unset, the worker runs, roughly:

```bash
claude -p "<prompt telling it to read $IN, do the task, append the result to $OUT>" \
  --allowedTools "$HIVE_ALLOWED_TOOLS" \
  --permission-mode acceptEdits \
  --add-dir "$HIVE_WORKSPACE"
```

## Example — run one worker by hand

```bash
cd hiveforge/scripts
export HIVE_MAILBOX="$PWD/mailbox"
mkdir -p mailbox
printf -- '---\nworker: a\nstatus: pending\ntitle: hello\n---\nWrite a haiku about bees to your out file.\n' \
  > mailbox/w-a.in.md
: > mailbox/w-a.out.md

# one iteration, then exit — great for testing the mechanic
HIVE_MAX_IDLE=1 bash worker-loop.sh a --once
cat mailbox/w-a.out.md        # the result; and w-a.in.md now shows status: done
```

### Example — plug a different worker command (no claude)

```bash
export HIVE_WORKER_CMD='sed -n "/^---$/,/^---$/!p" "$IN" | tr a-z A-Z >> "$OUT"'
bash worker-loop.sh a --once  # uppercases the task body into the out file
```

Same loop, same status handshake — only the command in the middle changed. That is the seam you
customize; everything around it (claim, report, advance, fail-loud) stays put.

## Watchdog

For always-on hives, set a timeout so one stuck run can't wedge a worker forever:

```bash
HIVE_MAX_IDLE=100000 HIVE_WORKER_TIMEOUT=2700 bash worker-loop.sh a   # 45-min ceiling per task
```

On timeout the task becomes `needs-review` (not `done`) and the worker keeps serving.
