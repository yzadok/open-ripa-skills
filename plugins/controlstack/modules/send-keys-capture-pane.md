# Module: send-keys & capture-pane

The control surface. `send-keys` is how you *type into* a window without a human
at the keyboard; `capture-pane` is how you *read the screen back* to verify,
gate, or hand off. Together they turn a live Claude window into something you can
script.

---

## send-keys: the literal-then-Enter rule

**Always send the text and the Enter as two separate calls, and always use `-l`
(literal) for the text.**

```bash
S="myagent-20260721-101500"
tmux send-keys -t "$S" -l 'run the test suite and report failures'
sleep 1
tmux send-keys -t "$S" Enter
```

Why it's split:

- **`-l` = literal.** Without it, tmux interprets your text as *key names*. A
  stray `Enter`, `C-c`, `;`, or `Space` token inside the string fires as a
  keystroke — you get a half-typed prompt or an accidental submit.
- **Separate `Enter`.** Sending the newline as its own `send-keys … Enter` (a
  named key, *not* `-l`) guarantees a clean submit after the full text is in the
  input line. The `sleep 1` gives the TUI a beat to finish rendering the typed
  text before you submit — on a busy window, submitting too fast can race the
  input box.

**Never** do `tmux send-keys -t S -l 'text\n'` or `tmux send-keys -t S 'text' Enter`
in one shot — both are how prompts get eaten.

---

## Multi-line input

For a prompt with several lines, send each line literally, then submit once:

```bash
tmux send-keys -t "$S" -l 'Please do three things:'
tmux send-keys -t "$S" Enter          # a newline WITHIN the prompt (TUI multi-line)
tmux send-keys -t "$S" -l '1. read TASKS.md  2. pick the top item  3. start it'
sleep 1
tmux send-keys -t "$S" Enter          # final submit
```

If your target TUI submits on the first Enter, compose the whole prompt as one
literal string with real newlines inside the quotes instead, then a single Enter.
Test once against your version — the safe default is one literal block + one
Enter.

---

## Sending control keys

Named keys are sent *without* `-l`:

```bash
tmux send-keys -t "$S" Escape         # interrupt / stop the current turn
tmux send-keys -t "$S" C-c            # Ctrl-C
tmux send-keys -t "$S" C-l            # Ctrl-L (clear)
```

`Escape` is the polite "stop what you're doing" — the Claude footer shows
`esc to interrupt` while a turn is running.

---

## capture-pane: read the screen back

```bash
tmux capture-pane -t "$S" -p                 # visible pane → stdout
tmux capture-pane -t "$S" -p -S -200         # include 200 lines of scrollback
tmux capture-pane -t "$S" -p | tail -40      # just the last screen-ful
```

- `-p` — print to stdout (instead of a paste buffer).
- `-S -N` — start N lines back into history (grab scrollback).
- `-J` — join wrapped lines (useful when grepping for a marker that may wrap).

This is your only reliable window into an unattended session. Everything you
"know" about a window's state should come from a `capture-pane`, not an
assumption.

---

## State markers to grep for

The Claude Code TUI shows stable text you can key off of. Grep the pane for:

| You want to know… | Grep for | Meaning |
|-------------------|----------|---------|
| RC registered | `/rc` **and** (`accept edits`\|`auto mode`\|`esc to interrupt`) | live + on the relay |
| Currently working | `esc to interrupt` | a turn is in progress |
| Idle / ready | *absence* of `esc to interrupt`, prompt `❯` visible | waiting for input |
| Died to a shell | `command not found`, `[session ended` | fast-fail, don't wait |

Require **two** markers for "healthy", not one — a lone `/rc` can appear before
the session is truly live. (See the RC module.)

---

## Idioms

### Wait until a window goes busy, then idle again

```bash
wait_busy_then_idle() {
  local S="$1"
  until tmux capture-pane -t "$S" -p | grep -q 'esc to interrupt'; do sleep 2; done   # picked it up
  until ! tmux capture-pane -t "$S" -p | grep -q 'esc to interrupt'; do sleep 2; done # finished
}
```

### Poll for a marker with a timeout (don't loop forever)

```bash
wait_for() {                    # wait_for SESSION 'marker' MAX_TRIES SLEEP
  local S="$1" pat="$2" tries="${3:-40}" wait="${4:-3}"
  for _ in $(seq 1 "$tries"); do
    tmux capture-pane -t "$S" -p | grep -q "$pat" && return 0
    sleep "$wait"
  done
  return 1
}
```

### Fast-fail on a dead pane

Inside any poll, bail early if the window fell to a shell — no point waiting out
the full timeout:

```bash
pane="$(tmux capture-pane -t "$S" -p)"
case "$pane" in *"command not found"*|*"[session ended"*) return 1 ;; esac
```

---

## Pitfalls (each one is a real bug)

1. **Forgetting `-l`** → your text is parsed as key names; `;`/`Enter`/`Space`
   inside it misfire. Always `-l` for content.
2. **Combining text + Enter** in one `send-keys` → premature submit / eaten
   prompt. Two calls, always.
3. **Trusting `pgrep -f` for liveness** → it matches your own command line
   (self-match). Verify via `capture-pane` markers or the pane's process tree.
4. **Grepping a single wrapped line** → a marker split across a wrap won't
   match. Add `-J` to join wrapped lines when in doubt.
5. **No timeout on a poll** → an unattended script hangs forever on a stuck
   window. Every wait loop gets a max-tries bound and a fast-fail.
