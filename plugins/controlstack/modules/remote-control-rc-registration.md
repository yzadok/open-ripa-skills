# Module: Remote Control & /rc Registration

Remote Control (RC) is what lets a Claude Code window running on a server show up
in your Claude mobile/desktop app so you can reattach to it from anywhere. This
module covers how to launch into RC correctly, the auth gotcha that silently
breaks it, and how to *verify* a window actually registered.

---

## FLAG mode vs SERVER mode

There are two ways to bring up Remote Control. **Use FLAG mode.**

### FLAG mode (correct for turnkey windows)

```bash
claude --permission-mode acceptEdits --add-dir "$WORKDIR" \
       --remote-control "$LABEL" "$(cat boot.txt)"
```

- Launches **one interactive RC session**, already labeled, with the bootstrap
  prompt pre-injected. The window "already knows what to do" the moment it opens
  — no human paste step.
- `--remote-control "$LABEL"` names the session in the RC list.
- `"$(cat boot.txt)"` is the initial prompt (see rule below — always from a file).

### SERVER mode (avoid for this use case)

```bash
claude remote-control        # DON'T use for turnkey windows
```

- Runs a relay that spawns **blank** on-demand sessions. Each new session opens
  empty and requires the human to paste a prompt. That defeats the "inject at
  launch" goal.

**Rule of thumb:** if you want a window that self-boots and is reattachable, use
FLAG mode with an initial prompt.

---

## The auth gotcha: RC needs subscription OAuth, not an API key

This is the #1 silent failure. Internalize it.

> **If `ANTHROPIC_API_KEY` is set in the window's environment, Remote Control
> will not register.** claude authenticates by API key, which is *not* tied to
> the subscription's RC relay. The window runs fine locally — it even shows the
> `/rc` conventions in the footer — but it **never appears in your phone/desktop
> Remote-Control list.**

Remote Control is bound to your **claude.ai subscription OAuth** (the credentials
stored from `claude` login), not to `ANTHROPIC_API_KEY`. When both exist, the
env key *shadows* the OAuth and RC breaks.

### The fix — strip the key at launch

```bash
env -u ANTHROPIC_API_KEY \
  claude --permission-mode acceptEdits --add-dir "$WORKDIR" \
         --remote-control "$LABEL" "$(cat boot.txt)"
```

And stop tmux from re-injecting it into new panes:

```bash
tmux setenv -gu ANTHROPIC_API_KEY
```

### Diagnosing "alive but Disconnected on my phone"

If a window runs locally but won't show as Connected in the app, **don't** chase
the prompt, the label, or the token. Check the env first:

```bash
tr '\0' '\n' < /proc/<claude_pid>/environ | grep ANTHROPIC_API_KEY
```

If it's set → that's the cause. Respawn with `env -u ANTHROPIC_API_KEY`. A
passing *local* `/rc` does **not** prove RC-relay connection — only the app's
session list confirms it.

---

## Always pass the boot prompt from a file

```bash
# boot.txt may contain " ' newlines and non-ASCII — inlining it breaks quoting
claude … --remote-control "$LABEL" "$(cat boot.txt)"
```

Never inline a multi-line, quote-containing prompt directly into the tmux/bash
command. `"$(cat boot.txt)"` expands to a single, quote-safe argv. This is the
same rule as the SKILL's iron rule #2, restated because it bites hardest here.

---

## Never pipe claude's stdout at launch

```bash
# WRONG — non-TTY stdout → print mode → one turn → exit → dead session
claude … --remote-control "$LABEL" "$(cat boot.txt)" | tee launch.log

# RIGHT — let the pane's pty own stdout; if you need a transcript, pipe the PANE:
tmux pipe-pane -t "$SESSION" -o 'cat >> ~/logs/'"$SESSION"'.log'
```

`tmux pipe-pane` taps the pane's output stream *without* stealing claude's TTY,
so the window stays interactive and RC stays alive.

---

## Verify /rc — the check that must not be skipped

First-launch RC registration can fail silently. **After every launch, verify
before you tell anyone the window is ready.**

```bash
verify_rc() {                    # verify_rc SESSION  → 0 ok / 1 dead / 2 unconfirmed
  local S="$1" tries="${2:-40}" wait="${3:-3}" pane
  for _ in $(seq 1 "$tries"); do
    sleep "$wait"
    pane="$(tmux capture-pane -t "$S" -p)"
    case "$pane" in *"command not found"*|*"[session ended"*) return 1 ;; esac
    if printf '%s' "$pane" | grep -q '/rc' \
       && printf '%s' "$pane" | grep -Eq 'accept edits|auto mode|esc to interrupt'; then
      return 0
    fi
  done
  return 2
}
```

Notes on the parameters:

- **40 tries × 3s = 120s.** A heavy boot (reading a large context, loading files)
  can take 30s+ to reach an idle, registered state. Too short a timeout gives a
  false negative → you relaunch a window that was actually fine → duplicates.
- **Two markers required.** `/rc` alone can show before the session is truly
  live; pair it with a live-mode marker.
- **Fast-fail** on `command not found` / `[session ended` so a dead pane doesn't
  burn the whole 120s.

### On unconfirmed: relaunch once

```bash
verify_rc "$SESSION"
case $? in
  0) echo "OK: $SESSION registered" ;;
  1) echo "FAIL: window died — inspect: tmux attach -t $SESSION" ;;
  2) echo "retry: killing and relaunching once"
     tmux kill-session -t "=$SESSION"
     # …respawn with a fresh timestamped name, verify again once…
     ;;
esac
```

One clean retry reconnects the vast majority of transient registration misses.
If it fails twice, stop and inspect manually — don't loop into a spawn storm.

---

## Refresh = new session = new label in the app

When you refresh a window (kill + respawn), the app card for the **old** label
dies and a **new** card appears (new timestamped session). Tell the human the new
label to open. Don't expect the old card to "update in place" — it won't.
