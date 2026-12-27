# Resuming, waking and stopping sessions

The coordinator's rules for sessions that aren't simply live. Read this before you resume a session, queue a message
for later, or stop one; when a send says "not reachable" or gets no reply, a session is too big to resume (over 200K, exit 4), sits
on a permission prompt, a stop can't confirm, or a start is refused for an untrusted folder. Run these from
the project root, after confirming the session owns the task (`swarm status owner KEY`). The host's calls behind
each (the resume, the stop, the attach, the background service): your `interface` line's doc.

| Need | Command |
|------|---------|
| Session is live | Message it by name |
| Session was stopped | Attach to it, as the pane's Attach does (its conversation is kept) |
| Session is closed, or retired (still listed, but a send fails "not reachable") | `swarm session send <id> '<text>'` ([below](#follow-ups-for-later)): it resumes the session under its own id, never a copy, or by hand ([Reviving](#reviving-a-retired-session)). Resuming one that still runs by hand starts a duplicate under a new id |
| Sessions ended while the background service was off (a reboot) or crashed | `swarm session resume-ended ID…`, after the one ask ([below](#after-a-restart)) |
| The user must answer a prompt or approve a plan | Open its attach tab and queue one ask ([below](#permission-prompts-and-trust)) |
| Finished session (under Leftovers) | The watcher stops it, no ask: a `swarm status watch` poll stops each background one at rest and lists it under `Stopped`, also one whose last turn only reads as asking the user (no prompt: the task is finished, its report is in). One it leaves (interactive, on a prompt, or the stop failed) stays a leftover: `swarm session stop <id>` on the user's go, the same ask covering the task's other Leftovers lines (its worktree's `swarm session remove-worktree`, run after the stop), so one cleanup is one ask. Once none holds the task, the watcher removes its worktree and branch too when nothing can be lost: clean, and every commit landed or on its own remote branch (else a Leftovers line: the user's go). A session replaced through `swarm session handover` is stopped without asking, below |
| Session under **Stale prompts** | `swarm session stop <id>` ([below](#stale-prompts)) |
| Task session too big to resume (over 200K, exit 4) | `swarm session handover <id> -- '<what next>'` (below) |

## Follow-ups for later

**`swarm session send <id> '<text>'`**, run as a background Bash command, for anything
queued for later. The watcher's `Idle:` line (or `notify_when_idle`, for a session it doesn't cover) covers only the
waiting, and only for a live session. It doesn't cover a
retired one, or *how* to deliver: a resume of a session that is still running starts a copy under a new id. The
helper waits until the session isn't busy, then:
- **live:** it prints a `send:` line naming the session and the call, and exits 0. You send the text yourself; a
  script can't.
- **retired** (listed under `--all`, no process): it resumes the session with the text, under its own id.
- **not listed:** it resumes the session from its transcript.
- **under another account** ([accounts](../../features/accounts.md)): with `--here` it ends up under yours,
  name kept, so a message reaches it after (a relay goes that way).

Every resume path refuses a session holding over 200K tokens (exit 4) and prints the `swarm session handover` command for it.
A session a later handover superseded (`Supersedes: <id>` in a successor's first prompt, or renamed `NAME-prev-K`
while a session of the same project, live or retired but not failed, is named `NAME`: a coordinator's handover) gets nothing (exit 5): the helper names the newest
successor, which owns the task now; send it there.
A relayed approval in the text is refused (exit 6): a relay is a message ([relaying.md](relaying.md#relaying)).

**A note that needs no action yet** (`swarm session send --hold <id> '<text>'`): nothing is sent and the session
isn't woken; the note waits and goes with your next `swarm session send` to it, under `Held messages`. When that send
prints the held block above its `send:` line, send the block after your text. Never hold a relay, a task or a
question: they go now.

## A send with no reply

A successful send isn't proof of delivery. A session in a different permission mode may hold your message for its
user's approval and let it expire; a `[Cross-session delivery notice]` tells you when that happened. The watcher's
`Idle:` line (or a `notify_when_idle` notice) but no reply: ask the user to check that session. Don't read silence
as progress.

## Resuming: only small sessions

A resume re-reads the session's whole context on every turn. Before a resume, or `swarm session send` on a retired
session, read its context size (`ctx` in `swarm status activity`, the pane's `ctx N%` on each session row). Over 200K tokens,
for a small follow-up (a PR description, a reply), hand the task over to a fresh session: `swarm
--handover <old-id> -- '<what next>'` (the successor runs on the model and effort the old one last ran on; pass
`--model M --effort E` only to change them; `--escalate`: [sessions.md](sessions.md), Repeats and reloads; the mode it
carries: [agent-settings.md](../../features/agent-settings.md#who-may-change-what)). The helper refuses those resumes (exit 4) for you and prints that command. It
finds the old session's task key, refuses while it is mid-turn or waiting on a prompt, or when the replies folder
has no `<KEY>.md` (ask the old session for a status report first, or write one), stops it (checked), and starts
a background session under its name from the project root, whose brief is `replies/<KEY>.md`, the what-next and a
`Supersedes: <old-id>` line with the old transcript's path. It prints the new id. From then on status and the pane
show the old one as `superseded by <new>`, never as the owner or a leftover. In the coordinator app it refuses: the
app's `send` starts a fresh run for a role that size outside it ([app.md](../../interfaces/app.md), Moving into the app).

**Standing rule from the user (2026-10-16):** a session replaced through `swarm session handover` is stopped without asking: its
state is in `replies/<KEY>.md`, and a stopped session can be resumed. Every other stop still needs the user's go,
except a stale prompt's under `approvals.delegate` ([below](#stale-prompts)).

Only when the old context is really needed: resume it by hand with auto-compaction at 200K (your host doc's resume
call). A message to a live session idle under an hour is fine: nothing is re-read from cold. Past an hour its prompt
cache has expired and its next turn pays for the whole context again.

**Standing rule from the user (2026-12-27):** past an hour idle, new work goes to a fresh session when the old one holds
over about 100K tokens: `swarm session handover ID -- '<what next>'`, or your host doc's fresh start with the task's
replies file as the brief. A relayed approval and a one-line note still go to the old session (an
approval is tied to it). `swarm session send` refuses new work to such a session (exit 4, naming that command;
`SESSION_STATUS_FRESH_IDLE_S`, `SESSION_STATUS_COLD_FRESH`); `--note` marks a one-line note, a relay block goes through as
it is, and so do the watcher's own nudges and the resumes after a limit or a restart: they continue the session's own work.
Where the handover refuses (a live interactive session, an unlisted one, no `<KEY>.md`), do what it says (close it in its
terminal), or start the fresh one with `swarm session launch` under a new name, its brief opening `You replace session ID`:
that marks the old one replaced, so two never hold one task. A host whose own message call the plugin doesn't run checks nothing for you: look at the session's idle time
and size (`swarm status activity`) before sending it new work.

## After a restart

A reboot or a crash of the background service ends every background session; the host's listing shows them as
`failed` ("ended while the background service was off"). `swarm coord start` lists the ones that still have an open task (they
own a status row, or the handoff file names their key or short id) under `## Ended while the background service was
off (or failed), task still open`, with a `swarm session resume-ended ID…` line. Don't resume them one by one:
1. If the background service isn't running, start it first (your host doc says how).
2. Put one `ask_approval` to the user for the whole list: key `resume-after-restart`, the question naming each
   session, options "Yes, resume all N" (recommended) and "No, leave them" ([asking.md](asking.md)).
   Drop from the list any session the user said earlier to leave, or whose task you know moved on.
3. On a yes, run that `swarm session resume-ended` line as a background Bash command (it pauses 60s between resumes;
   `--pause SECS` changes that). Before each resume it re-reads the list and skips a session that isn't `failed`
   any more or whose name a live session has: a resume there would start a duplicate. One over 200K is refused
   with its `swarm session handover` command: hand those over instead. Its note approves nothing; a relay still goes as a
   message after.
4. On a no, leave them: they stay listed at each Start while their task is open. Ask again only when the user brings
   it up or the list changes.

## Reviving a retired session

The background service retires a session idle for an hour and exits once none are left; the session stays listed
as `blocked`, with no socket, and sends to it fail ("not reachable"). Its listing entry can be stale.
1. If the background service isn't running, start it (your host doc).
2. Resume it by its full id with the note `<task key>: a message follows; act only on what it says`
   (`swarm session send --note` does it): it wakes the same id and is reachable at once. An attach also works.
3. Message it what you meant to send: a relay or a one-line note. New work goes through `swarm session send` without
   `--note` instead of steps 2-3, so the 100K rule above is checked.

A session waiting on its own background watcher loses it when retired: resume it with "check now".

**A stop can fail on an asleep background session** (it can't confirm the stop), and retrying doesn't help. Such a
session shows `blocked` (idle in swarm) with no question in its last turn. Wake it as above, with the note
"Closing you: reply `ok`, do nothing else", and stop it once that turn ends. If the user attaches instead, they exit
it themselves.

## Permission prompts and trust

A background session can't answer its own permission prompts or approve its own plan. It shows `state: blocked`
until the user answers. Waiting on you says what it waits on (`— blocked: Bash \`…\``), so you can name the exact
action to the user. On a new `— blocked:` line under **Waiting on you**, at once:
1. If its pane card offers **Allow this call** (`h`, above the call it runs, shown in full), queue one `ask_approval`
   naming the session and that exact call, options "Allow it on its card (Allow this call)" and "Stop it and resume
   with a workaround" ([asking.md](asking.md)). The user's press is the answer; nothing is relayed. The
   prompt's hook (`hooks/blocked.sh request`) waits up to 30 minutes for it, then the tab is the only way.
2. No button (a question box or plan approval, a call over 4000 characters, a subagent's call, a session not run
   from the host's interactive terminal UI (your host doc lists them), or the wait over): open its attach tab,
   `swarm session open view [--account DIR] "<name> attach" <root> -- <its attach command>` (the command the
   pane's Open runs; `--account DIR` when it runs under another account). Exit 2: nothing opened; give the
   user the attach command instead. Queue one `ask_approval`
   naming the session and the exact action, options "Approve it in the tab" and "Stop it and resume with a
   workaround".
3. On "Stop it and resume", stop it (`swarm session stop <id>`) and resume it with a note to avoid the command that
   prompted (`swarm session send --note <id> '<note>'`; exit 4, over 200K tokens: hand it over with the `swarm session handover` line it prints); that answer is the user's go for the stop. Fix a recurring
   refusal with an allow rule or setting (through a session).

If a task will need the user's approval, say so up front. Auto-mode denials go to
`~/.cache/session-status/denied.jsonl` (time, session, tool, input, reason) for later review.

**How Allow this call works.** The press writes a grant, `~/.cache/session-status/grants/<session_id>.<sha256>`,
JSON `{"kind":"permission","session":…,"sha256":…,"at":<epoch s>,"tool":…,"call":…}`, where the sha256 is that of
the tool's name, a newline and its whole input as JSON. The pane copies it from the hook's record, and the grant
carries the tool and call as the card showed them; the hook takes it only when they are the call it waits on, so a
record rewritten to show another call gets nothing. The hook waits only in a terminal session's main thread, where the
dialog shows alongside it. It takes the grant within a second when it names that session and that call and was
written during this wait and in the last 2 minutes, deletes it and allows the call: one grant, one call. The hook
stops waiting once the transcript gets a new user entry (the prompt answered in the tab). Only the pane's press
writes a grant: no tool, flag or prompt does, and `coordinator-guard.sh` refuses, in every session and subagent, a
Bash command naming both `swarm` and `grants` unless it only reads them or passes them as text (no command
substitution outside single quotes; with quoted strings taken out, no redirection into a path naming `grants` or a
variable, and every command one of `ls`, `cat`, `head`, `tail`, `grep`, `rg`, `jq`, `wc`, `stat`, `echo`, `printf`,
`test`, `git commit|log|status|diff|grep` without `--output` or `-O`, `gh pr|issue|search`, the host's session launcher, `swarm` or `feedback`), and a file tool's path
into `session-status/grants`. Its limits: that check matches text, so code that builds the path evades
it (a model that can run such code can already do what the call does), and any process running as the user could
write a grant, as with the approval files.

The guard refuses three more paths the same way, in every session and subagent, a call that only reads them too: a Bash
command naming `session-status/settings`, or a file tool's path into `session-status/settings`, because the settings
override there (`~/.cache/session-status/settings/<session_id>.json`) is applied to every request of that session, so
a session that wrote it could pick its own model and effort; only `swarm session set` writes it. A Bash command
naming `session-status/handoff-` or a `handoff-<session_id>.kind` file in any folder (a `cd` into the cache first),
or a file tool's path to either: the session kind cache (`~/.cache/session-status/handoff-<session_id>.kind` and its
stamps) is what `swarm session set`, `swarm session handover` and the guard take a session for, so a task session that wrote `coordinator`
there could pass as one; only the plugin's hooks write it. And a Bash command
naming `plugins/store` and `session-orchestration`, or a file tool's path into `plugins/store/session-orchestration`:
the plugin's store (`plugins/store/session-orchestration_*.json` in the account's config dir) holds the paired
phones and the phone page's pin, and only the plugin's own module writes it. These limits are the same: the check
matches text, so a command that names the settings path in parts (`cd ~/.cache/session-status && cat settings/x`)
gets past it.

### Stale prompts

A prompt unanswered 6 hours, or one whose work landed by another route (`· its work landed`), moves from Waiting on
you to **Stale prompts** ([status-reference.md](status-reference.md#footers-in-detail)): nobody will answer it.
With `approvals.delegate` on, stop it without asking (`swarm session stop <id>`) and say so in one line. Otherwise
the pane's Stop on its row is the user's one click: it stops the session and refreshes the pane.

A background start the host refuses because the folder isn't trusted yet: your host doc says how the user trusts it,
then retry.
