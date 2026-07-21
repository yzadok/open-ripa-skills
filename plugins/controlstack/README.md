<div align="center">

# ControlStack

**Drive Claude Code like a fleet, not a chat box.**

Spawn persistent Claude Code windows over `tmux`, inject their prompt at launch,
verify they joined Remote Control, script them without a keyboard, and stack many
into a coordinated crew — all from primitives you already have.

`tmux` · `claude` · a little shell · no daemon, no server, no extra deps

</div>

---

## Install

**Easiest — via the marketplace** (installs the skill straight into Claude Code):

```text
/plugin marketplace add yzadok/open-ripa-skills
/plugin install controlstack@open-ripa-skills
```

Then run `/reload-plugins` (or restart Claude Code). The skill loads as `controlstack`.

**Manual — clone and go** (no install step, just files on disk):

```bash
git clone https://github.com/yzadok/open-ripa-skills.git
cd open-ripa-skills/plugins/controlstack/examples
chmod +x *.sh
# spawn your first persistent, remote-controllable window:
./spawn-window.sh myagent "$HOME/project" boot.example.txt
```

That's it — open the **myagent** card in your Claude app and you're reattached.
Requirements: `tmux`, the `claude` CLI logged in to a **claude.ai subscription**,
and a POSIX shell. No database, no server, no extra dependencies.

---

## What is this?

ControlStack is a **Claude Code skill** plus a set of runnable scripts that
capture a specific, hard-won way of working: running Claude Code *inside tmux*
and steering it programmatically.

Out of the box, `claude` is an interactive session tied to your terminal — close
the tab and it's gone. ControlStack turns it into something you can **launch
detached, reattach from your phone, observe and script without a human, and run
many of side by side.**

It's the difference between *chatting with one Claude* and *operating a fleet of
them.*

### What you get

- A **`SKILL.md`** Claude can load to know this whole playbook.
- Four focused **modules** (`modules/`) — the deep reference for each layer.
- Seven runnable **examples** (`examples/`) — golden-path spawn, verify, drive,
  worker loop, stack launcher, handoff-first refresh, sample boot.

---

## Quickstart

```bash
git clone https://github.com/yzadok/open-ripa-skills.git && cd open-ripa-skills/plugins/controlstack/examples
chmod +x *.sh

# 1) Spawn a persistent, remote-controllable window (boot prompt injected at launch)
./spawn-window.sh myagent "$HOME/project" boot.example.txt
#    → open the "myagent" card in your Claude app and you're reattached

# 2) Script it — no keyboard needed
./drive-window.sh myagent 'summarize the repo in 3 bullets' --wait

# 3) Run a stack of 4 workers coordinated through files
./stack-launch.sh 4
```

Requirements: `tmux`, the `claude` CLI logged in to a **claude.ai subscription**
(Remote Control needs subscription OAuth, not an API key), and a POSIX shell.

---

## The idea in one picture

```
                         ┌───────────────────────────────────────┐
   your phone / laptop   │            tmux server (persists)      │
   ┌───────────┐         │                                        │
   │ Claude app│◄──/rc──►│  [myagent]   interactive RC window     │  ← reattach anywhere
   └───────────┘         │                                        │
                         │  ┌────────── stack (tiled) ─────────┐  │
   dispatcher ──files──► │  │ [wkr a] [wkr b] [wkr c] [wkr d]   │  │  ← cheap parallel workers
                         │  └──────────────────────────────────┘  │
                         └───────────────────────────────────────┘
                                    ▲                     │
                                    └── window-*-in.md    └── window-*-out.md
```

Two kinds of windows, one substrate:

- **Interactive RC windows** — a human reattaches and gives judgment. Few,
  verified, long-lived.
- **Stack workers** — one-shot `claude -p` task runners on a file bus. Cheap,
  many, disposable.

---

## The five primitives

| # | Move | tmux/claude |
|---|------|-------------|
| 1 | **Spawn** | `tmux new-session -d -s NAME "bash -c '<launcher>'"` |
| 2 | **Inject** | `claude --remote-control LABEL "$(cat boot.txt)"` |
| 3 | **Register** | `--remote-control` + subscription OAuth ⇒ joins `/rc` |
| 4 | **Drive** | `tmux send-keys -t NAME -l 'text'` then a separate `Enter` |
| 5 | **Observe** | `tmux capture-pane -t NAME -p` |

Full reference in [`modules/`](modules/):
[session-management](modules/session-management.md) ·
[send-keys & capture-pane](modules/send-keys-capture-pane.md) ·
[remote-control & /rc](modules/remote-control-rc-registration.md) ·
[control-stack patterns](modules/control-stack-patterns.md).

---

## The five iron rules

Each is a bug someone already paid for. Break them and windows die silently.

1. **Never pipe/redirect `claude`'s stdout at launch.** A non-TTY stdout flips
   claude to print mode → it answers once and exits, killing the session. Want a
   transcript? Use `tmux pipe-pane` on the *pane*.
2. **Pass the boot prompt from a file:** `"$(cat boot.txt)"`. Inlining
   quote/newline-heavy prompts mangles them.
3. **Remote Control needs subscription OAuth, not an API key.** If
   `ANTHROPIC_API_KEY` is in the env, the window runs but never joins the RC
   relay. Launch with `env -u ANTHROPIC_API_KEY`.
4. **Verify `/rc` — don't assume it.** First-launch registration can miss
   silently. Require two markers (`/rc` + a live-mode marker); relaunch once if
   missing.
5. **`send-keys` the text (`-l`) and the `Enter` separately.** Combining them, or
   dropping `-l`, misfires keys and eats prompts.

---

## Patterns

- **Golden path** — one persistent, reattachable, verified window.
  → `examples/spawn-window.sh`
- **Drive unattended** — script a window with send-keys/capture-pane.
  → `examples/drive-window.sh`
- **The stack** — N workers, tiled, coordinated through inbox/outbox files.
  → `examples/stack-launch.sh` + `examples/worker-loop.sh`
- **Handoff-first refresh** — replace a live window without losing its
  in-context state. → `examples/refresh-window.sh`

Deep dive: [`modules/control-stack-patterns.md`](modules/control-stack-patterns.md).

---

## Glossary

| Term | Meaning |
|------|---------|
| **Window** | A Claude Code process running in a tmux pane. |
| **Session** | A tmux session hosting one (or a tiled group of) windows; named `label-YYYYMMDD-HHMMSS`. |
| **Label** | The stable Remote-Control name (`--remote-control LABEL`) shown in your app; the session name minus its timestamp. |
| **Remote Control (RC)** | The relay that surfaces a server-side window in your Claude mobile/desktop app so you can reattach from anywhere. |
| **`/rc`** | The in-pane marker/command indicating the window is on the RC relay. "Verify `/rc`" = confirm registration via `capture-pane`. |
| **FLAG mode** | Launching `claude --remote-control LABEL "prompt"` — one turnkey window, prompt pre-injected. Preferred. |
| **SERVER mode** | Bare `claude remote-control` — a relay that spawns blank on-demand sessions (require paste). Avoided here. |
| **Boot / bootstrap prompt** | The initial prompt a window self-boots from, passed via `"$(cat boot.txt)"`. |
| **Control stack** | Several windows running in parallel, coordinated through files rather than through each other. |
| **Worker loop** | A shell loop hosting one stack worker: watches an inbox, runs `claude -p` on `pending` tasks, writes an outbox, flips status. |
| **Inbox / outbox** | `window-<id>-in.md` (task the worker reads) / `window-<id>-out.md` (result it appends). The bus. |
| **Dispatcher** | Whoever writes tasks into inboxes and reads outboxes — you or a lead window. |
| **Handoff** | A file a window writes capturing its current in-context state, so a successor can boot from it. |
| **Handoff-first refresh** | Replace a live window by writing a fresh handoff *first*, spawning + verifying the successor, then retiring the old session. |
| **Self-match trap** | A `pgrep -f 'remote-control X'` matching your own command line — a false "it's alive". Check the pane's process tree instead. |

---

## Layout

```
controlstack/
├── SKILL.md                      # the skill Claude loads
├── README.md                     # you are here
├── modules/
│   ├── session-management.md
│   ├── send-keys-capture-pane.md
│   ├── remote-control-rc-registration.md
│   └── control-stack-patterns.md
└── examples/
    ├── spawn-window.sh           # golden-path spawn (+ verify /rc)
    ├── verify-rc.sh
    ├── drive-window.sh
    ├── worker-loop.sh
    ├── stack-launch.sh
    ├── refresh-window.sh
    ├── boot.example.txt
    └── README.md
```

---

## Safety

Everything ships **reversible**: spawn/observe/kill your own tmux sessions, write
local files. Nothing deploys, pushes, or publishes. The bundled boot and worker
prompts both instruct the model to **stop before any one-way action** — keep that
clause when you adapt them.

---

<div align="center">

## תקציר בעברית

**ControlStack — נהיגת Claude Code כמו צי, לא כמו צ'אט.**

חבילת-סקיל שמתעדת שיטת-עבודה מוכחת: הרצת Claude Code *בתוך tmux* ושליטה בו
תכנותית. פותחים חלון-Claude שמחזיק מעמד גם אחרי סגירת הדפדפן, מזריקים לו את
פרומפט-האתחול כבר בהשקה (בלי הדבקה ידנית), מאמתים שנרשם ל-Remote Control
(‏`/rc`), מנווטים אותו ב-send-keys וקוראים אותו ב-capture-pane — ומרכיבים
"ערימת-קונטרול" של כמה עובדים במקביל שמתואמים דרך קבצים.

חמישה כללי-ברזל שנלמדו בדם:

1. **בלי pipe/הפניה על stdout של claude** בהשקה — stdout שאינו TTY מפיל אותו
   למצב-הדפסה: תשובה אחת ואז יציאה, והסשן מת. לתיעוד — `tmux pipe-pane` על
   הפאנל.
2. **פרומפט-אתחול מקובץ:** `"$(cat boot.txt)"`. פרומפט עם מרכאות/שורות מתפרק
   כשמשרשרים אותו inline.
3. **Remote Control דורש OAuth-מנוי, לא מפתח-API.** אם `ANTHROPIC_API_KEY`
   בסביבה — החלון רץ אך לא נרשם ל-relay. משיקים עם `env -u ANTHROPIC_API_KEY`.
4. **לאמת `/rc`, לא להניח.** רישום ראשון עלול להיכשל בשקט — דורשים שני סימנים
   ומשיקים-מחדש פעם-אחת אם חסר.
5. **send-keys לטקסט (`-l`) ול-Enter בנפרד.** שרשור, או השמטת `-l`, שורף
   הקשות ובולע פרומפטים.

הכול הפיך: פתיחה/צפייה/הריגה של סשני-tmux שלך + כתיבת קבצים מקומית. שום deploy,
שום push. הפרומפטים המצורפים מורים לעצור לפני כל פעולה חד-כיוונית — השאירו את
הסעיף הזה כשמתאימים.

התחלה מהירה: `examples/spawn-window.sh <label> <workdir> boot.example.txt` →
פתחו את הכרטיס באפליקציה. ערימה: `examples/stack-launch.sh 4`.

</div>
