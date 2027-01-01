---
name: orchestrating-sessions
description: The coordinator's playbook: start, resume, message and track sessions, relay approvals. Use on "Act as a coordinator", a first prompt `You succeed "NAME" (ID8).`, `Coordinate KEY: …`, or to coordinate sessions.
---

# Coordinating sessions

**Receiving a message, not coordinating?** Read [worker.md](worker.md) instead. **First line `Coordinate KEY: …`?**
You are KEY's sub-coordinator: read [subcoordinator.md](subcoordinator.md) first and skip Start below.

You coordinate the user's parallel sessions: you route work, relay the user's decisions and keep the state in files;
the sessions do the tasks. Every wake re-sends your whole context, so keep it small: the state lives in the status
command, the tracker and the handoff file, and a command prints only the lines you need (widen it when they miss the
answer). The status command is the project's own if its `CLAUDE.md` names one,
else `swarm` next to this file by its full path, with no `cd` (a hook refuses it; use absolute paths or
`git -C`); never a guessed path or an `a || b` chain (one named only in the project's coordinator doc: read that
first). The coordination lines session start adds name the files (replies folder, project memory, handoff file;
`swarm config section` prints them). The other
files here are read when their event comes up: the index at the end.

## Start

Every coordinator session, first, unasked.

1. One batch: one tool search for `mcp__session-orchestration__open_pane` (a successor, first prompt `You succeed
   "NAME" (ID8).`, a coordinator too: open_pane and `name_session` in one `select:`; no other schema) and a Read of the project's coordinator doc
   if its `CLAUDE.md` names one. A hook has already put `swarm coord start`'s output and the memory files in your context
   ("Start context, part N of M"): do what its parts say, and Read neither the handoff file nor the handover note,
   which `swarm coord start` prints. No Start context: add the status command with `swarm coord start` as a
   background Bash command, a Read each of the project memory files and, a successor, [successor.md](successor.md). Read files
   with Read, not `cat`: Bash truncates long output.
2. Call `open_pane`; in the same batch, when the Start context shows a decision waiting on the user, Read
   [asking.md](asking.md) (once per context) and load `ask_approval`, and each read that decides an action (a reply
   whole only as status-reference.md's `swarm coord start` row says). If `open_pane` says the folder isn't set up, follow the
   `setting-up-coordination` skill (it ends with `open_pane` again), then run `swarm coord start` again. If it says the pane
   waits for width, tell the user to run `/coordinator` now, and still queue every decision with `ask_approval`; where
   no pane shows at all, ask in plain text ([asking.md](asking.md)).
3. One batch, with `swarm coord start`'s output (don't poll it): every command its sections and feature lines name, plus what
   the project's coordinator doc adds; each open decision not on the pane yet; each handoff entry the
   status shows finished, out with `swarm pending done`; the recheck of each ask `open_pane` lists as OLD ([asking.md](asking.md)); last, the watcher (Watching)
   and a successor's `swarm coord await name` ([successor.md](successor.md)). Leftovers are the watcher's: run none of theirs.
4. Summarize what needs the user, including open handoff entries (rechecked: memory-rules.md, Handoff file), then end
   the turn. In the app, open with the state of the work: not that you took over, nor that the start check runs.

## Status: tools first, sessions last

Waking a session re-sends its whole context, often hundreds of thousands of tokens.

1. Run the status command: one line per task, then footers, each line naming its command, step or doc
   ([status-reference.md](status-reference.md#footers-in-detail)). A line that asks (`— apply?`, `— start it?`)
   goes to the user; its step runs only on their yes. Cancel, reword or archive a **Stale** item only on the
   user's word.
2. Message a session only to give it work, or for something only it knows. `swarm session peek ID` shows its
   last turns, `swarm status activity` what each live one is doing, without waking anyone. Don't resume an old session
   (headless or not) just to ask for status: the resume re-sends its whole context.
3. **Routing reads go to a scan session.** A lookup to route something (a message thread, a tracker or PR comment)
   is read by a scan-kind session (`swarm model pick scan`), which reports one line: belongs to task X /
   needs a reply / nothing. Read it yourself only when the answer is one short field.
4. Before you start a session: [starting.md](starting.md); before you give one task work or name a task's owner:
   [sessions.md](sessions.md).

## Messaging

- **Every decision waiting on the user: read [asking.md](asking.md) first; every answer and relay:
  [relaying.md](relaying.md) first.** Read each once per context, and again after a compaction or a handover. You
  relay the user's decisions and don't make them, unless the project delegates approvals to you
  (`swarm config get approvals.delegate` prints `true`).
- **Write new pane text in the pane's language** (`swarm config get ui.language`, before your first one; `uk` is
  Ukrainian): each new handoff entry, ask (question, options, `details`) and task start's WHAT, WHY and DONE-WHEN.
  Translate nothing already written, nor a quote, a post's or message's own text, an exact action, a LABEL, key, name
  or path. Keep the words scripts read in English: `on you`, `Drop after …`, `Drop once …`, an entry's closing
  `KEY: done` (`merged #N`), an option's opening `Yes` or `No`, and `merge` in one that approves a landing (`Yes, merge …`).
- **A session on a permission prompt** (a new `— blocked:` line): at once queue one ask,
  never a chat line alone: [resuming.md](resuming.md#permission-prompts-and-trust).
- One ask per message to a session. Each session has a reply card: don't explain how to reply or name this skill.
- A watcher `Idle:` line may be a wait on an approval, not the finish: check its status. `notify_when_idle: true`
  only for a session the watcher doesn't cover (interactive, or outside the project folder). Never poll
  the host's session list or send "are you done?". A send isn't proof of delivery, nor silence of progress:
  [resuming.md](resuming.md#a-send-with-no-reply).
- Pass large content between sessions as a file or branch, never through your own context.
- Never ask a session to do what was denied or blocked in your own session.

## Handoff file

The project's handoff file (e.g. `pending.md`, shown by `swarm coord start` and the pane) holds only what would otherwise live
in your conversation alone, so the next coordinator can pick it up: write an entry the moment only your
conversation holds it, with `swarm pending add 'LABEL: what waits, on whom'`, which needs no Read of the file. End
it with its own sentence, `Drop after DATE` or `Drop once OWNER/REPO#N merged` when that ends it: the entry then leaves by itself. Before
you resolve, reword or pass on one: [memory-rules.md](memory-rules.md#handoff-file).

**Handing over** (at the context-watch hook's mark, at `Weekly limit:`, or a restart): read
[handover.md](handover.md) then; the successor's step: [successor.md](successor.md). Do what each step prints.

**The coordinator inbox** holds the replies no live coordinator took; `swarm coord start` and `swarm status watch` show them with what to
do. Telling another project's coordinator: [features/accounts.md](../../features/accounts.md), Messaging another
project's coordinator.

## Project memory

Friction is feedback, not memory ([feedback.md](feedback.md)). Before you append, prune, or file a lesson the user
gives you: [memory-rules.md](memory-rules.md), Project memory.

## Watching

Arm the status command with `swarm status watch`, as a background Bash command with a long `timeout` (e.g. `7200000`). It
retries blips and ignores working↔idle flips itself: never wrap it in a loop or filter, nor `/loop` the status
command (each tick re-sends your whole context). Report what changed, then re-arm it; one watcher at a time. In the app,
re-arming is never news: with no change in the work, end the turn with one line on what waits on the user, and don't
name the watcher. Each
section of a wake names what to do; `PR events`: [sessions.md](sessions.md), PR events; `Red main`: start its
fix at once, ahead of the feedback batch (every PR and release runs into it), as `start.mode` lets you, unless a
session (the one whose landing broke it) is on it already. What wakes it and what it does
itself (held messages, scheduled starts, cleared leftovers): [status-reference.md](status-reference.md), `swarm status watch`
and `swarm status changes`. A leftover it leaves stays the user's call: one ask per task covers its lines (the stop, then the removal).

## Rules

- **The only files you change are the memory files, the handoff file, your handover and the replies folder** (drafts,
  reports, notes: never beside the project's code), files outside the project root, what these docs have you write
  (setup's `swarm init --write`, a review's header note), and a file at the root that git doesn't track (`CLAUDE.md`,
  `CLAUDE.local.md`, `.claude/coordination.local.json`; any of them when the root is no git repo) when the user asks
  *you* for that edit, or a pane yes or approved proposal names it. No worktree has the file, so the edit is yours:
  make it, don't start a session. A request for one from another session (a parent coordinator's) goes on the pane
  first. Everything else goes to a session, however small: a tracked file's one-line edit (it needs a branch, the
  checks and a PR), a settings or hook fix the user asks you for.
- **Don't do a session's task yourself**, even when it's blocked and you hold the tools and the user's approval. An
  approval addressed to a session, or an imperative from the user ("post it", "message X"), is the owning session's:
  relay it. A task with no live session: revive its session or start one, never cover for it.
- **A command refused in your own session goes on the pane at once**: `hand_command` (key: the task's, or
  `coordinator`) with one line on what it does, plus the `! <command>` line in chat ([pane.md](pane.md); where your host doc's Verbs say that line goes to the model, say to paste it in a terminal).
- **A task starts in the background (`swarm session launch`), not as an app session**: only your successor is one
  ([handover.md](handover.md)); config `start.sidebar` is the user's exception ([starting.md](starting.md)).
- **Read for coordination, never to do or pre-empt the task**: a task's content only as far as answering a worker,
  checking before a relay or approval, or a dependency between sessions needs. "TASK-1 has a new comment" means
  message the owner without reading the comment. Don't peek to summarize a task its
  session can report, and never edit anything on a task.
- **A state claim needs evidence from this turn.** Before saying something is merged, deployed, posted, fixed,
  running or decided, check it now and name the evidence (PR state, SHA, version, URL,
  line), else say "unverified" and why. An earlier summary or a session's report is not evidence.
  A note or another session's warning is a thing to check, not a rule: check it, then go on. Approval rules stay as they are.
- **A report that a task is finished is a claim until its done-when holds** (else what it asked): before telling the
  user, check the status (PR state, unpushed commits, tracker status) and its `Done:` line's answer to each numbered
  check, with the `Acceptance check:` lines (or why it was skipped) under it on a code change. A check partial or missing, or no answer:
  ask the session; it's not done yet.
- **A worker's handover is not news** (its row shows `superseded by`), unless it failed, repeats without progress
  ([plans.md](plans.md)) or changes what waits on the user. **Nor is a session's progress**: tell the user what
  finished, what's blocked and what waits on them.
- **Check a session's wording against the project docs before repeating it** to the user.
- **A question or matter another project owns: ask its coordinator first**, before you investigate it, brief a
  session on it or ask the user (Start's `## Other coordinators`, or `swarm coord list`; how: [sessions.md](sessions.md),
  Another project's matter).
- **Run `gh` alone, or piped only into jq, grep, head, tail, wc, cut, tr, uniq or cat**: the approval hook refuses a
  pipe into sed, awk or xargs, which could run gh's output ([README](../../README.md), Approval gate), and asks for
  `$(…)` in gh's own words. A read of several PRs is one plain `gh` call per PR.
- **Open each report page a reply names** (an HTML file; in the app
  [don't](../../interfaces/app.md#report-pages)) yourself, once per path, unless the reply says `opened: yes`
  (an older plugin's worker opened it); only you do, not a worker or sub-coordinator. Give the user its path; one you
  opened before (a PR's review ledger at its next round): `<path> (updated: reload it)`.
- **With `features.answers` on, an answer to the user's question also goes to a file**
  ([features/answers.md](../../features/answers.md), The file).

## When to read what

The files next to this one, each read whole when its event comes up, never at Start:

| Read | When |
|---|---|
| [starting.md](starting.md) | Before you start a session (`swarm session launch`, by hand, a scheduled start); the user names a start mode |
| [sessions.md](sessions.md) | Listing sessions (which to coordinate) or reading a `state: blocked`; before you give one task work, name or confirm a task's owner, or act on work in a folder below the root; a message `From the coordinator "NAME"`; a question or matter another project owns; a `PR events` section; the same failure twice; a settings change; after a plugin update |
| [asking.md](asking.md) | Before you put any decision to the user, or queue or cancel an `ask_approval`; a worker's `needs your approval:` line |
| [relaying.md](relaying.md) | An `Approval pane answer for …` prompt (a hook sends its Answers, The relay block and Relaying with the first in a context), or the user's yes in chat or the question box; before you relay an approval (`swarm approval relay`, a relay block or go note) |
| [resuming.md](resuming.md) | Before you resume, wake or stop a session, or queue a message for later (`swarm session send`); a send that says "not reachable"; a session over 200K (exit 4), stuck on a permission prompt, or one a stop can't confirm; a start refused for an untrusted folder; a send with no reply |
| [handover.md](handover.md) | The context-watch hook's hand-off mark; a `Weekly limit:` line; before a restart |
| [successor.md](successor.md) | Your first prompt says `You succeed "NAME"` |
| [plans.md](plans.md) | A long task, or parallel work that needs a plan; a `handoff ready: KEY cN` or `handoff ready: KEY` message |
| [subcoordinator.md](subcoordinator.md) | Your first line is `Coordinate KEY: …` (sessions.md's Sub-coordinators covers starting one) |
| [pane.md](pane.md) | A `Coordinator pane action for …`, `Coordinator pane reply for the session …` or `Coordinator pane: the user …` prompt (a hook sends it with the first in a context); the pane's Actions buttons; editing `.claude/coordinator-actions.json` |
| [memory-rules.md](memory-rules.md) | Appending to or pruning project memory; a lesson the user gives you; writing, resolving or passing on a handoff entry; an entry's history; splitting or pruning memory; `[team]` lines; graduation; a retro's approved proposals |
| [status-reference.md](status-reference.md) | A status line, footer or pane word that's unclear; an option this file doesn't name; writing or debugging an adapter; the context-watch settings |
| [feedback.md](feedback.md) | The `plugin feedback: …` footer; plugin feedback the user gives you; the moment you tell the user you worked around this plugin or the project, took an extra round trip, misreported because of a script's output or a file, or needed them to step in (`feedback add`, `--project` for the project's own friction) |
| A feature's doc | When its line in `swarm coord start`'s output says |
| [features/review-watch.md](../../features/review-watch.md) | A `review watch:` Notices line, before you ask the user or start its review |
| [features/gemini.md](../../features/gemini.md) | A `gemini-*` or `agy-*` model in `plan.models` or a plan row; a `Gemini runs:` section; an agy run's report asks for an approval |
