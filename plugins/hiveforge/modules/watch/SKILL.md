---
name: hiveforge-watch
description: "Watch a running HiveForge hive from one place — a live status board showing every worker's state (pending/busy/done/needs-review) and its latest output line. Use when you want to monitor a fleet of Claude Code workers, spot stuck or needs-review tasks, or know when a wave is finished so you can dispatch the next one. Provides hive-watch.sh. Read-only: it never changes a worker's state, so it is always safe to run."
license: MIT
---

# watch — one board for the whole fleet

Once a hive is running, you need a single glance to answer: *who's working, who's done, who's stuck,
is the wave finished?* `hive-watch.sh` prints exactly that and refreshes on an interval. It only
**reads** the mailbox — it never mutates a status — so running it can't perturb the hive.

## The tool: `hive-watch.sh`

```
hive-watch.sh [--once]      # --once = print the board a single time and exit (for scripts/CI)
```

Env:

| var | default | meaning |
|-----|---------|---------|
| `HIVE_MAILBOX` | `./mailbox` | mailbox directory to read |
| `HIVE_WORKERS` | `a b c d e f` | worker ids to include |
| `HIVE_WATCH_INTERVAL` | `3` | seconds between refreshes (ignored with `--once`) |

Output is ASCII-only and left-to-right on purpose, so it stays readable in any terminal:

```
HiveForge board  mailbox=./mailbox  21:04:07
ID   STATUS         TITLE                      LAST OUTPUT
a    done           audit auth                 3 findings written
b    busy           audit db                   claude working...
c    needs-review   audit routes               timeout after 2700s (partial)
----------------------------------------------------------------------
done 1 | busy 1 | pending 0 | needs-review 1 | closed 0
```

The summary line is the one you act on:

- **`needs-review > 0`** → a task crashed or timed out; go read that out file, the output is partial.
- **`busy 0` and `pending 0`** → the wave is finished; safe to dispatch the next wave.
- **all `done`** → collect results and stop the hive.

## Example — block a script until a wave finishes

```bash
export HIVE_MAILBOX="$PWD/mailbox" HIVE_WORKERS="a b c"

# poll once every few seconds until nothing is busy or pending
until hive-watch.sh --once | grep -q 'busy 0 | pending 0'; do sleep 3; done
echo "wave complete — dispatching next wave"
```

## Example — live, over your shoulder

```bash
hive-watch.sh            # refreshes every 3s; Ctrl-c to stop watching (workers keep running)
```

## Other ways to look

- **Attach to tmux** to see the raw panes: `tmux attach -t hive` (Ctrl-b z zooms one worker).
- **Tail one worker:** `tail -f mailbox/w-a.out.md`.
- **Grep all statuses fast:** `grep -H '^status:' mailbox/w-*.in.md`.

`hive-watch.sh` is just the friendly front for those — pick whichever fits the moment.
