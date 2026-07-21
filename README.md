# open-ripa-skills

A Claude Code **plugin marketplace** with two small, auditable skills for
running Claude Code like a fleet instead of a chat box. No broker, no daemon,
no cloud — just `tmux`, `bash`, and the `claude` CLI.

A gift from **RIPA** to the Claude Code community. MIT-licensed.

## Install

Add the marketplace once, then install whichever skill you want:

```text
/plugin marketplace add yzadok/open-ripa-skills
```

```text
/plugin install hiveforge@open-ripa-skills
/plugin install controlstack@open-ripa-skills
```

Run `/reload-plugins` (or restart Claude Code) and the skills are live. To update
later, run `/plugin marketplace update open-ripa-skills`.

**Manual fallback** (clone and use the files directly, no install step):

```bash
git clone https://github.com/yzadok/open-ripa-skills.git
# skills live under plugins/hiveforge and plugins/controlstack
```

## The skills

### hiveforge
Build and run a Claude Code **hive** — a pool of parallel Claude Code workers,
each in its own tmux pane, coordinated through a file-based mailbox. Fan a big
goal out across many agents with four composable modules: dispatch, spawn,
worker-loop, and watch.

### controlstack
Drive Claude Code across tmux via **Remote Control** — spawn long-lived agent
windows, script them with send-keys, observe them with capture-pane, and compose
them into control stacks of parallel workers coordinated through files.

## Requirements

- `claude` (Claude Code CLI) on your PATH, logged in to a claude.ai subscription
- `tmux`
- `bash` (Linux or macOS)

No network, no database, no package install.

## License

MIT © 2026 RIPA. See [LICENSE](LICENSE).

---

## תקציר עברי

`open-ripa-skills` הוא **מרקטפלייס של תוספים ל-Claude Code** עם שני סקילים קטנים
וקריאים להרצת Claude Code כצי סוכנים במקום צ'אט בודד. הכל מבוסס `tmux` + `bash`
בלבד — בלי שרת, בלי DB, בלי ענן. מוסיפים את המרקטפלייס פעם אחת עם
`/plugin marketplace add yzadok/open-ripa-skills`, ואז מתקינים כל סקיל בנפרד:
`hiveforge` (כוורת עובדים מקבילים בפאנלים של tmux, מתואמים דרך תיבות-דואר בקבצים)
או `controlstack` (הפעלה ושליטה בחלונות Claude Code דרך Remote Control, send-keys
ו-capture-pane). מתנה מבית **RIPA**, ברישיון MIT.
