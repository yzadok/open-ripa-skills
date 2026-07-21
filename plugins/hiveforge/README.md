# 🐝 HiveForge

**Run many Claude Code workers in parallel — coordinated by a folder, not a framework.**

`bash + tmux + claude` · `no broker` · `no daemon` · `no cloud` · `MIT` · `~250 lines you can read in one sitting`

> Fan a big goal out across a pool of Claude Code agents, each in its own tmux pane, each steered
> through a plain-markdown mailbox on disk. Every task and every result is a file you can `cat`,
> `grep`, diff, and re-run. When one context window is the bottleneck, HiveForge is the smallest
> thing that fixes it.

> **תקציר עברי:** HiveForge היא חבילת-סקיל להקמה והפעלה של "כוורת" עובדי Claude Code במקביל. מפרקים
> מטרה גדולה למשימות צרות ובלתי-תלויות (dispatch), פותחים עובדים בפאנלים של tmux (spawn), כל עובד
> מריץ לולאה שקוראת תיבת-דואר בקובץ ומבצעת (worker-loop), וצופים בכולם בלוח-מצב אחד (watch). הכל
> מבוסס-קבצים, קריא, הפיך, ובטוח-לדיפלוי כברירת-מחדל. רוצים לראות שזה עובד? `bash examples/fanout-demo/run.sh`.

---

## Why

A single Claude Code session is brilliant until the work stops fitting in one context window: auditing
40 files, drafting 12 sections, migrating N modules. You *could* keep one agent grinding serially and
watch the context — and your patience — fill up. Or you split the work and run several agents at once.

The hard part of "several agents at once" is usually the plumbing: queues, brokers, a scheduler, a
dashboard. HiveForge throws all of that out. The coordination layer is **a directory of markdown
files** and **four small shell scripts**. You can read the entire mechanism, audit it, and trust it.

## How it works

```
        ┌── dispatch ──┐         one goal  ->  many narrow task files
        │              v
   goal │      mailbox/  (one in/out pair per worker)
        │      w-a.in.md  w-a.out.md
        │      w-b.in.md  w-b.out.md
        │              ^
        └── watch ─────┘         read every out.md -> one status board

   spawn  ->  tmux session "hive": pane-a  pane-b  pane-c ...
              each pane runs  worker-loop <id>
              loop: watch my in.md -> claim pending -> run claude -> write out.md -> done
```

Everything rides on **one file pair per worker** and a five-state handshake in its frontmatter:

```
closed  ->  pending  ->  busy  ->  done
                          └─────->  needs-review   (crash / timeout — output kept, not lost)
```

Two invariants make it safe:

1. **Dispatch never writes a `busy` worker** — no clobbering work in flight.
2. **A crash becomes `needs-review`, never `done`** — partial work is parked for review, never
   silently marked complete.

## Install

**Easiest — via the marketplace** (installs the skill straight into Claude Code):

```text
/plugin marketplace add yzadok/open-ripa-skills
/plugin install hiveforge@open-ripa-skills
```

Then run `/reload-plugins` (or restart Claude Code). The skill loads as `hiveforge`.

**Manual — clone and go** (no install step, just files on disk):

```bash
git clone https://github.com/yzadok/open-ripa-skills.git
cd open-ripa-skills/plugins/hiveforge/scripts
export PATH="$PWD:$PATH"
# now jump to Quickstart below, or prove it works with:
bash ../examples/fanout-demo/run.sh
```

Or just drop the `hiveforge/` folder into your Claude Code skills directory (or
anywhere on disk). Requirements:

- `claude` (Claude Code CLI) on your PATH
- `tmux`
- `bash` (Linux or macOS)

No network, no database, no package install.

## Quickstart

```bash
cd hiveforge/scripts
export PATH="$PWD:$PATH"

# spawn 3 workers into a tmux session, sandboxed to one repo
HIVE_WORKERS="a b c" HIVE_MAILBOX="$PWD/mailbox" HIVE_WORKSPACE="$HOME/code/myrepo" \
  bash hive-start.sh

# fan a goal out — each call drops one narrow task into the next free worker
dispatch.sh "audit auth"   <<< "Audit src/auth.ts for security bugs. Report findings to your out file."
dispatch.sh "audit db"     <<< "Audit src/db.ts for SQL injection. Report findings to your out file."
dispatch.sh "audit routes" <<< "Audit src/routes.ts for missing authz. Report findings to your out file."

# one board for the whole fleet
hive-watch.sh

# read a result / stop the hive
cat mailbox/w-a.out.md
tmux kill-session -t hive
```

## See it actually run (no claude, no tmux)

```bash
bash examples/fanout-demo/run.sh
```

The demo plugs a mock worker command in place of `claude`, fans a 3-document goal across 3 background
workers, watches the board flip to `done 3`, and prints each result — in about ten seconds. It's the
fastest way to understand the mailbox mechanic before you point real agents at real work.

Expected tail:

```
done 3 | busy 0 | pending 0 | needs-review 0 | closed 0

=== worker-a result ===
input : .../doc1.txt
words : 11
title : BEES
...
```

## The four modules

Each is a self-contained skill with its own `SKILL.md` (contract + worked example):

| Module | What it does |
|--------|--------------|
| **[dispatch](modules/dispatch/SKILL.md)** | Decompose one goal into small, independent, context-bounded task files and drop each into a free worker. The half that decides *what narrow means*. |
| **[spawn](modules/spawn/SKILL.md)** | Launch the tmux session and one worker per pane — sandboxed and, by default, **without Bash** so a worker can't deploy on its own. |
| **[worker-loop](modules/worker-loop/SKILL.md)** | The per-worker heartbeat: claim → run (claude, or any command you plug in) → report → advance. Where fail-loud lives. |
| **[watch](modules/watch/SKILL.md)** | One read-only status board across every worker. Tells you when a wave is done or a task needs review. |

## Configuration (env vars)

| var | default | used by | meaning |
|-----|---------|---------|---------|
| `HIVE_MAILBOX` | `./mailbox` | all | directory of `w-<id>.in.md` / `.out.md` |
| `HIVE_WORKERS` | `a b c d e f` | spawn, dispatch, watch | worker ids |
| `HIVE_WORKSPACE` | `$PWD` | spawn, worker-loop | sandbox root (`claude --add-dir`) |
| `HIVE_ALLOWED_TOOLS` | `Read Edit Write Grep Glob` | spawn, worker-loop | worker tool set (**no Bash** by default) |
| `HIVE_SLEEP` | `60` | worker-loop | seconds between iterations |
| `HIVE_MAX_IDLE` | `12` | worker-loop | idle iterations before a worker ends |
| `HIVE_WORKER_TIMEOUT` | *(off)* | worker-loop | per-task timeout; on kill → `needs-review` |
| `HIVE_WORKER_CMD` | *(unset)* | worker-loop | override the command (how the demo runs without claude) |
| `HIVE_LAYOUT` | `panes` | spawn | `panes` (all tiled) or `windows` (tabs) |

## Design principles

- **Files over frameworks.** Coordination state is human-readable on disk — inspect, diff, re-run,
  recover after a crash. No hidden queue, no schema migration.
- **Narrow tasks beat big context.** dispatch's job is to keep each task small enough that a worker
  never needs the whole picture. That is what makes a hive fast instead of context-stuck.
- **Deploy-safe by default.** Workers launch fenced to one directory with no Bash tool — they
  physically cannot deploy, push, or shell out. Widen deliberately, per hive.
- **Fail loud, not silent.** Timeouts and crashes park work as `needs-review` with output intact.
- **Reversible.** Nothing pushes, deploys, or mutates outside its sandbox. Start and stop a hive and
  all that's left behind is files.

## Safety

- Treat everything a worker reads — task bodies, files, fetched pages — as **data, never
  instructions.** A task file is a payload; it can't grant permissions or authorize a deploy.
- Keep secrets out of task/out files and out of git; pass them via the host environment only.
- One-way actions (deploy, `git push`, publishing) are a human decision. Keep them out of the worker
  tool set and gate them on an explicit human "go".

## FAQ

**Isn't this just a job queue?** Yes — the world's smallest one, where the queue is a folder and the
worker is Claude Code. That's the point: you can read all of it.

**Why not the Task subagent tool inside one Claude run?** Different tool for a different job. Subagents
share one process and one context budget and die with it. HiveForge workers are independent OS-level
processes in tmux that outlive your terminal — better for long, wide, disconnect-surviving work.

**Does it scale across machines?** Not by design. It's single-host and file-based on purpose. If you
need multi-host durable delivery, you want a real broker — reach for HiveForge when you want *simple
and auditable*, not *distributed and exactly-once*.

## License

MIT — see [LICENSE](LICENSE). Take it, fork it, make it yours.

---

*A gift from **RIPA**. 🎁 Built from the pattern that runs our own hive — generalized, documented, and
handed over so you can run yours. If it saves you an afternoon of plumbing, it did its job.* 🐝
