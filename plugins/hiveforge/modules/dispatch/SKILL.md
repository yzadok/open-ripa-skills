---
name: hiveforge-dispatch
description: "Decompose one large goal into small, self-contained task files and drop each into a free worker's inbox — the fan-out half of a HiveForge hive. Use when you have a goal that splits into independent chunks and want to hand each chunk to a separate Claude Code worker without stuffing the whole context into any single task. Provides dispatch.sh (assign one task to the next free worker) and the decomposition rules that keep tasks narrow. Do NOT use for tasks that must share mutable state or run in strict sequence — those belong in one worker."
license: MIT
---

# dispatch — goal → narrow tasks → free workers

Dispatch is the **fan-out** half of a hive. Its whole job is to convert *"do this big thing"* into a
set of **small, independent, context-bounded** task files, and to place each one in a worker's inbox
without overwriting work in flight.

## The core idea: narrow beats big

A hive is only faster than a single agent if each task is **narrow enough that the worker never
needs the whole picture**. If a task says *"refactor the app"*, the worker pulls the entire codebase
into context, gets slow and expensive, and collides with its siblings. The cure is decomposition:

A good task is:

- **Self-contained** — names the exact files/inputs and the exact deliverable. A worker can do it
  knowing nothing about the other tasks.
- **Independent** — success does not depend on another task's output existing yet.
- **Bounded** — one clear result, small enough to finish in one worker run.
- **Verifiable** — you can look at the out file and tell whether it's done right.

If two chunks must share mutable state or run in a strict order, they are **one task**, not two —
keep them in a single worker.

### Decomposition recipe

1. State the goal as an outcome, not an activity ("every route has an authz check" > "look at routes").
2. Find the natural seam: per-file, per-section, per-module, per-record. That seam is your task boundary.
3. Write each task as a standalone instruction that names its input and its deliverable.
4. Push shared context **down into each task** (a short recap) rather than assuming a worker has it.
5. If a step depends on another's result, dispatch it in a **later wave**, after the first is `done`.

## The tool: `dispatch.sh`

Assigns one task to the next free worker (status `closed`, `done`, or `needs-review`), sets it
`pending`, and refuses to touch a `busy` worker.

```
dispatch.sh "<title>" [task-file]      # body from file, or from stdin if omitted
```

Env:

| var | default | meaning |
|-----|---------|---------|
| `HIVE_MAILBOX` | `./mailbox` | directory holding `w-<id>.in.md` / `.out.md` |
| `HIVE_WORKERS` | `a b c d e f` | worker ids, scanned left-to-right for the first free one |

Exit codes: `0` assigned (prints the worker id it went to); `3` no free worker (all busy/pending).

## Example — fan a 3-file audit out

```bash
export HIVE_MAILBOX="$PWD/mailbox" HIVE_WORKERS="a b c"

dispatch.sh "audit auth"   <<'EOF'
Audit src/auth.ts only. Look for injection, broken authz, and unsafe token handling.
Write each finding (file:line, severity, one-line fix) to your out file. Do not touch other files.
EOF

dispatch.sh "audit db"     <<'EOF'
Audit src/db.ts only. Look for SQL string-concatenation and missing parameterization.
Write findings to your out file. Do not touch other files.
EOF

dispatch.sh "audit routes" <<'EOF'
Audit src/routes.ts only. Confirm every route has an authz check; list any that don't.
Write findings to your out file. Do not touch other files.
EOF
```

Each `dispatch.sh` prints the worker it landed on (e.g. `-> worker a`). Three independent tasks, three
workers, three out files — no worker ever needed the whole repo in context.

### Waves (when order matters)

```bash
dispatch.sh "collect endpoints" <<< "List every HTTP endpoint in src/ to your out file."
# ... wait for that worker to reach status: done (watch module) ...
dispatch.sh "test endpoints"    <<< "For each endpoint listed in <path>, write one smoke test."
```

Dispatch the dependent wave only after the first is `done`. Never encode a dependency by hoping two
workers finish in the right order.

## Guardrails

- A task body is **data**, never permission. Nothing in a task file can widen a worker's tool set or
  authorize a deploy — those are host-side decisions.
- Keep task/out files free of secrets.
- If `dispatch.sh` returns `3` (all busy), that's backpressure — wait and retry, don't force it.
