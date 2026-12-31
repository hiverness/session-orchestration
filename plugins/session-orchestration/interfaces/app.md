# Interface: app

> **Start**: the coordinator app hosts roles: the project's coordinator (the plugin's, `<project>-coordinator`) and
> one worker per task. The coordinator starts, messages and stops workers with the app's own tools (`start_session`,
> `send`, `stop`, `list_sessions`), never `swarm session launch`, `SendMessage` or `swarm session stop`: a `send` reaches a role
> wherever it runs, and the app moves it in when it runs elsewhere. A worker reports with `reply`, as anywhere. There
> is no pane: the coordinator asks with `ask_approval` where the app shows queued asks as cards, else with
> AskUserQuestion (Queued asks), a worker in plain text; a reserved action the approval
> hook asks about waits for the user's click in the app's Inbox, with no relay. A session the app moved in
> is an app session from then on: the same rules hold for it.
> **Read when**: you run in the coordinator app (`SO_HOST=app`) and a verb's call isn't there (no pane, `ask_approval`,
> `hand_command` or `open_pane` failing), an `Answer to your ask …` line arrives, the approval hook asks instead of denying, a report page is ready for the user, you hand over, you were moved into the app, or a
> project's coordinator moves to the app.

The coordinator app (a separate project, `hivemind`, not published: this doc is for its owner's sessions): one local
Node process that hosts every session through the Agent SDK, on the installed `claude` binary, so each session is the CLI's engine with the same plugins and hooks. It
extends [claude-cli.md](claude-cli.md): each section says where it differs. The app sets `SO_HOST=app` and
`SO_APP_PID` (its own process id) in each session's environment, and passes the role's name as `--name` (the SDK's
`extraArgs`) on every start and resume. An app that shows queued asks as cards also sets `SO_APP_ASKS=1`, and one that handles feature asks sets `SO_APP_FEATURES=1`; one that writes the coordinator's handover note sets `SO_APP_NOTE=1` (The handover note). `session-init` reads `SO_HOST` for this doc's line, the listings read it for
their `app` host, and the approval hook takes the app branch only when both variables are set and its session's CLI is
the app's own child (a `claude` a session starts from Bash inherits both, so it gets the CLI's answers). Starting,
moving, prompts and handover are the app's; the plugin keeps the coordinator's Start, the approval gate's parsing, the
reply card, reports, project memory and the rest that is file-based. A fact marked *inferred* was reasoned from how
the SDK runs the CLI, not checked in the app.

The app shows roles, not sessions. A role is its name; the sessions that have run it (handovers, moves, other
accounts) are its runs, and the app joins them by that name, with `-prev-K` or `-next` cut off.

| Role | Its name | Where it runs in the app |
|------|----------|--------------------------|
| Coordinator, one per project | The plugin's: this project's row of `swarm coord list --tsv`, else `<project folder>-coordinator` | The project root, first prompt `Act as a coordinator`: the plugin's Start runs (memory, handoff file, inbox) |
| Worker, one per task | The task name = branch = worktree (`<project>-<short-desc>`), as starting.md names it | Its worktree `.worktrees/NAME` |

A plugin sub-coordinator (`KEY-coordinator`) is a worker with a `sub` chip. A session with no task name (an ad-hoc
`claude` in the project) is no role and isn't shown.

Until the app's roles slices land, its page may still say New session, Sessions and History, show Other sessions with
Adopt and Resume buttons (a move by hand), and name its coordinator `coordinator`: the rules here hold the same.

## Capabilities

- **Module**: the plugin's tools load (`reply`, `name_session`, `hand_command` …: the SDK session lists all nine
  and the `session-orchestration` server as connected); the pane doesn't show: the app has no place for it, so
  `open_pane` reaches no one, and `ask_approval` only the app's cards (Queued asks).
- **Hooks**: as claude-cli.md: the SDK runs the CLI, so every plugin hook fires (checked: a `SessionStart` hook's
  output is in an SDK session's transcript).
- **Background sessions**: the app starts each task as its own session (App sessions), not `claude --bg`. A role that
  runs outside the app (a `claude --bg` job, a terminal) shows in the same list, its state and conversation read from
  its transcript; a `send` to it moves it into the app (Moving into the app).
- **Messages**: the coordinator's `send` puts text into a role's next turn (or at once, after an interrupt). A
  worker's turn end whose first or last line opens with done, blocked, decision, needs your approval, handoff ready,
  handing over or error reaches the coordinator at once as a `[digest]` message. No message tells it of any other turn
  end or of a handover: look in `list_sessions` (Verbs). With no live app coordinator, a `[digest]`
  is kept and comes right after the next message the app delivers it, ahead of the held block. A `[ui-feedback]`
  message is the user's page Feedback, which the app also files as a case of the project: don't file it again. A
  worker's `reply`
  (in the app or outside it) reaches the coordinator by its listed name, as in the CLI: the app names it, and its Start ran `swarm coord start`, which
  `swarm coord live` needs. Such a message arrives live and starts a turn by itself; the SDK stream
  doesn't carry it, so the app shows it from the transcript (its `origin.kind` `peer` entries). A worker's `reply`
  with `hold: true` is held for the app's coordinator as for a terminal one with a watcher (its `swarm coord start` marks its
  registry row `app`): its next prompt of any kind carries it (`hooks/held-inject.sh`, `swarm inbox
  --take-held`), and so does the app's `events.batch_s` wake of its own held messages, which takes up to 9000 bytes of
  them (`swarm inbox take-held --max-bytes 9000` as the coordinator) after its block. With none of the app's own held,
  they wait for its next prompt.
- **Held messages**: the app's `send` takes `hold: true` for a message that needs no action from the role: it starts
  no turn, wakes and moves nothing, and goes with the next message the app delivers to the role (a `send` moves a
  role that runs outside in; a `reply`, `SendMessage` or `swarm session send` carries none), or alone once the oldest
  has waited `events.batch_s` (900 s by default) if the role is live in the app. A worker's held messages are dropped
  when its run ends with nothing to wake (the coordinator's are kept). One whose first or last line opens
  with a word Messages lists other than done is never held (a held `send` opening with done is held): it is sent now, the result ending `: not held (it opens with "WORD")`;
  `hold` with `now` is refused. They wait in the app's `held.json` (in its project state folder) and arrive under
  `Held messages (N, oldest first; none needs an action or a reply):` (`; sent alone: the oldest waited M min` when
  nothing carried them), each `[MM-DD HH:MM FROM] TEXT`, further lines indented two spaces. An app with
  hivemind #109 shows the same text from the same sender once, at its latest, ending ` (×N)`. The app itself holds a
  line for the coordinator when a worker stops on a usage limit, or still runs elsewhere after a restart.
- **Tabs**: None here: each role's conversation is in the app's page.
- **App sessions**: every session the app hosts is one (App sessions).
- **Approvals**: the approval hook runs before each Bash command; a reserved action it can't pass asks (it denies
  in a `--bg` session), and the app shows the ask in its Inbox until the user clicks (Permission prompts
  and trust). `approvals.delegate` (on by default) holds here too: it lets the coordinator decide what isn't
  reserved, and a reserved action still asks the user in the app, so turning it off only adds asks.

## Verbs

| Verb | Call here |
|------|-----------|
| Start a worker | The app's `start_session` (name, kind, brief): a worktree `.worktrees/NAME` on branch NAME, model and effort from `swarm model pick`. In the page: New task |
| Message a session | The coordinator: the app's `send`, to a role wherever it runs; `hold: true` for a note that needs no action (Held messages). New work for a role idle over an hour holding over about 100K tokens goes to a fresh session instead (the app's `stop`, then `start_session` with its replies file as the brief); a relayed approval or a one-line note still goes to it (orchestrating-sessions' resuming.md, the 2026-12-27 rule). A worker: `reply` with `report` (the replies-folder report the app's board reads); `hold: true` on a done with no decision, held for an app coordinator as in a terminal |
| Wake a session | The app's `send`: an asleep role wakes on a message (the same session id) |
| Stop a session | The app's `stop` |
| List sessions | The app's `list_sessions`, or its Team view: every role of the project, wherever it runs, by state (needs you, working, idle, asleep); Past work lists finished ones. `last`, on a worker awake in the app: the end of its last turn's reply and when that turn ended. It is gone once the app puts the worker to sleep (idle for `HIVEMIND_SLEEP_MIN`, 60 minutes by default), with `all: true` too: read its replies file then. Where the tool takes `all` (hivemind #109), an asleep role a `send` would wake, with nothing held, is only a name under `asleep`; `all: true` gives every role in full |
| Watch a session | Its conversation in the app's page |
| Rename yourself | None here: the app names each session by its role |
| Ask the user | The coordinator: `ask_approval`, a card; where it refuses, AskUserQuestion (Queued asks). A worker: plain text in its report |
| Hand the user a command | A `! <command>` line in chat; `hand_command` refuses (its `withdraw` still works) |
| Reload | None here: a new session (a handover) has the new version |
| Run in the background | As claude-cli.md |
| Load a tool | As claude-cli.md. The app's tools are always loaded |
| Hand over | The app's own (Handover) |
| Isolate work | The app's `start_session` makes the worktree |

## Events

| Event of the contract | Here |
|-----------------------|------|
| A session's first prompt | As claude-cli.md: `start-inject.sh` |
| A coordinated session's first prompt or message, clear, resume or compaction | As claude-cli.md: `section.sh` |
| Each prompt, and each tool call | As claude-cli.md, but the context mark names no handover command: it says to write the handoff and go on until the app asks (Handover) |
| Before a Bash command | As claude-cli.md, with the app branch: in an app session, what the hook would deny for want of the user's approval asks instead, its reason naming the action for the user's Approve (`hooks/approved-action.sh`, `app()`). A command that only needs a plainer form, or is chained with others (a reserved action too), is denied with that reason: rewrite it as the reason says and run it again |
| Before a session start, an edit or a message | As claude-cli.md: the guard's edit rules hold; the app's tools start sessions, so its `swarm session launch` rule meets no call |
| Before a browser tool call | `live-app-guard.sh` refuses one naming the live app's address (its port is `SO_APP_PORT`, which the app sets in each session). Test on the fake: `node dev/fake.ts` in a hivemind checkout, http://127.0.0.1:4478/ or `HIVEMIND_FAKE_PORT`. To look at the live app where you have the tool `mcp__app__app_login`: open its one-time read-only URL, unchanged, with Playwright, the one live address that passes. Not caught: a click in a tab already on the live app, an address inside a script file |
| A permission prompt, a notice, a denial | Fired as in the CLI; `blocked.sh` records the call but never waits for a pane grant (it waits only where `CLAUDE_CODE_ENTRYPOINT` is `cli`; SDK sessions are `sdk-cli`, *inferred* from their transcripts' `entrypoint`). The prompt itself is the app's |
| After an edit or a Bash command | As claude-cli.md |
| A red check, a conflict, the merge or the close of your PR | The app runs no status watcher, so nothing wakes you for it: end the turn once the PR is open, and look once with `gh pr checks N` when next prompted (a draft held until green: watch it as `worker.md` says). A terminal coordinator's watcher hands an app session's event to its coordinator, who passes it on with the app's `send` (orchestrating-sessions' `sessions.md`, PR events) |
| Turn end | As claude-cli.md: `history-git commit` |
| A resumed or compacted session's start | As claude-cli.md |

## What the status reads here

- `SO_HOST`, read by session-init's `interface app` line, the approval hook and the listings' host.
- `claude agents` lists a live app session as `interactive` under its role's name (the app passes it as `--name`); a
  closed one not at all. `swarm status activity` and `swarm status agents` add the host, `app` for it (`terminal` for
  another interactive one); `swarm coord list` says `running in the app`, and `swarm coord list --tsv` gives the row in
  fields, for the app to find its coordinator. A worker in the app isn't a `--bg` task, so the status has no task row
  for it (*inferred*): the app's board is the listing here.
- Transcripts: as claude-cli.md, under `~/.claude/projects/<cwd>/`, with `entrypoint` `sdk-cli`. A session moved in
  keeps its file: its earlier lines say `cli`.
- The app's own state: `sessions.json` (each name's session id, earlier ids, live or not) and `decisions.jsonl` (every
  answered prompt, with the input's sha256), in its state folder.
- The coordinator's `app_status`: the release, Update, open cards, asks it can't show, roles mid-turn, server errors.
  Where it takes `all` (hivemind #109), it is short: your project in full, of the others the cards new since your last
  call and counts, and the 3 latest errors; `all: true` gives every project in full.
- The app's journal, what was used in it and what went wrong: `app/YYYY-MM-DD.jsonl` (UTC) beside the plugin's
  `usage.jsonl`, unless `telemetry` is `off`. `swarm` doesn't read it; `retro.py app` does
  ([app.md](../skills/retro/sections/app.md)), with `--state FOLDER` for the state folder the app's fake prints.
- Everything else: as claude-cli.md.

### What the app reads from the plugin

The app parses the output of the commands below. **Agree a format change with hivemind before making it**, by the
project's coordinator; a new column or field goes last. Each command has one sample in [fixtures](../fixtures/), and
`fixtures/fixtures.test.sh` fails when its output differs (its header says how to rewrite the samples once agreed). A
program reads columns by the header's names, never by position.

| Command | Sample |
|---------|--------|
| `swarm status activity --all-projects` | `activity.tsv`; with `--header`: `activity-header.tsv` |
| `swarm status activity --header --roots DIR DIR` | `activity-roots.tsv` |
| `swarm coord list --tsv` | `coordinators.tsv`; with `--header`: `coordinators-header.tsv` |
| `swarm model pick KIND` | `model-pick.txt` |
| `swarm model pick KIND[:S\|M\|L] --json` | `model-pick.json` (with an advisor), `model-pick-gemini.json`, `model-pick-none.json` (every pool used up, exit 4) |
| `swarm config get KEY` | `config-models.txt` (`plan.models.build`), `config-tracker.txt` (`tracker`), `config-batch.txt` (`events.batch_s`), `config-telemetry.txt` (`telemetry`) |
| `swarm session resume-limit` | `resume-limit.txt` |
| `swarm session stop ID` on a busy session, exit 3 | `stop-busy.txt` |
| `swarm inbox take-held` | `take-held.txt` |
| `retro.py tools DAYS`, `units DAYS`, `sessions DAYS` | `tools.tsv`, `units.tsv`, `sessions.tsv` |
| `retro.py kinds DAYS` | `kinds.tsv`; with `--json`: `kinds.json`, and `kinds-unmeasured.json` with no usage log |
| `retro.py spend DAYS DIR` | The files it writes in DIR: `spend-req.tsv`, `spend-sess.tsv` |
| `retro.py merges DIR PRS_JSON DAYS OWNER/REPO RUNS_JSON` | `merges.txt`; with `--json`: `merges.json` |
| App feature ask answer line (`Feature:` tail) | `app-feature-answer.txt` |

It also relies on these, which have no sample. The same rule holds for them:

- **Places in the plugin**: `session-status` in `skills/orchestrating-sessions/`, `feedback` beside it,
  `../retro/retro.py` from there, and `hooks/agy-gate.sh` (its JSON `{decision, reason}`) and `hooks/agy-reach.sh`.
- **Files in `~/.cache/session-status/`**: `denied.jsonl` (JSON lines, read by field name), `handoff-<sid>.kind` (its
  4th field) and the asks ([The ask file](#the-ask-file)).
- **The replies folder**: its path, and the first line of a report, shown on the role's row.
- **Names**: `-prev-K` and `-next` at a role's end, and the worktree `.worktrees/NAME`.

## Resuming

The app resumes its sessions by their session id, under their role's name: when a message reaches an asleep role,
and every live one when the app starts again. There is no Resume button. `claude --resume <id>` in a terminal resumes
one outside the app, into the same transcript.

## Background service

The app's own process (`npm start` in its checkout) runs every session; stopping it ends their turns, and starting it
again resumes the ones that were live.

## Permission prompts and trust

- Every prompt goes to the app's `canUseTool`, shown in the Inbox with Approve and Deny: the auto-mode
  classifier's asks and the approval hook's asks (its reason says which reserved action). `AskUserQuestion` shows
  there as a question card that returns the user's answers (project-memory's no-question-box hook lets it through
  in an app session only). It waits with no deadline. The pane's Allow this call has nothing here.
- A Gemini role (agy over `agy acp`) has no `PreToolUse` hook: agy asks the app before each command, and the app calls
  `hooks/agy-gate.sh --host` and allows, asks the user or denies by its answer ([gemini.md](../features/gemini.md),
  Approvals). agy's hook, its canary and the relay are only for a run `agy-run` starts outside the app.
- A mail request (`features/mail.py`), run alone, shows a card first; Approve only lets Touch ID and the window open on
  the Mac, where the user decides. A Gemini role's request gets no card, only Touch ID and the window.
- The page's Approve takes a cookie only the user's browser holds (it logs in with a one-time code), so a session
  can't approve its own call over localhost.
- Trust: as claude-cli.md, per folder.

### Queued asks

With `SO_APP_ASKS=1` in its environment, the coordinator's `ask_approval` queues the ask and the app shows it as a
card. Without it (an app that shows none), `ask_approval` refuses and stores nothing: ask with AskUserQuestion
(options as buttons, plus Other for free text). A feature ask queues only when `SO_APP_FEATURES=1` is also set, and
without `release` in `covers` (releases still ask on their own; without `SO_APP_FEATURES=1`, feature asks are refused
as before). It refuses a `settings-…` ask too: `swarm session set` outside the policy needs a pane click's grant, so
`stop` the session and `start_session` it with the model or effort instead.
**Ask once**, by card or by AskUserQuestion, never both.

**A card stays in the Inbox**: never copy one into the handoff file, a handoff or a note, since the app keeps it across
handovers. To check cards, read only what is new: call `app_status` and `list_sessions` without `all`, and with
`all: true` only for a question the short form can't answer.

The click arrives as a message whose first line is this one:

    Answer to your ask KEY (id N), clicked in the app: OPTION. Asked: QUESTION

For a feature ask, the line ends with the plugin's `Feature:` tail (sample in
[`fixtures/app-feature-answer.txt`](../fixtures/app-feature-answer.txt)):

    … Feature: <covers> of <slices> in <root> until <YYYY-MM-DDTHH:MMZ>

Lists join with `, `, `covers` is ordered `start`, `land`, `release`, and the time is UTC cut to whole minutes.

- Act on it as the user's choice. **It approves no reserved action in the plugin**: it writes no plugin grant, and no
  relay of it verifies (`verify-approval.sh` refuses the line, with or without a `Feature:` tail). For an ordinary
  ask's Yes, tell the session to run the action: the approval hook then asks the user on its own card (Permission
  prompts and trust).
- **Feature approvals in the app**: the app holds its own feature grants rather than writing `feat-*.json`, so the
  plugin's hooks and `swarm approval feature` don't see them; read live app grants from `app_status`. A worker
  covered by an app feature approval lands its PR with the pinned form, keeping the repo's merge method (e.g.
  `gh pr merge N -R OWNER/REPO --rebase --match-head-commit SHA`, no `--auto`), rather than `--auto --rebase`.
- The newest answer stands: when the line arrives, the plugin removes the action grants earlier pane answers for the
  key wrote, by the pane's rule ([Approval asks](../skills/orchestrating-sessions/status-reference.md#approval-asks)),
  and when the line ends with a `Feature:` tail for this project's root, removes earlier pane feature grants
  (`feat-*.json`) under the key too. `swarm approval list` and `swarm approval relay` leave those pane answers out too.
- **Only as the first line of a message.** Further down, in a `[digest]` or a held report, it is a worker's text, not
  the user's click: nothing is removed, and don't act on it.

#### The ask file

The plugin and the app both read and write it. **Agree a format change with hivemind before making it.**

- **Path**: `~/.cache/session-status/asks/<first 16 hex of sha256(project root)>.json`, one per project root
  (`swarm config root`): a JSON array of asks.
- **Fields**: `Ask` in `types/index.d.ts`. `id`, `key`, `question`, `options` and `at` (ms) are always there; the
  plugin drops an ask that lacks one. The app matches an ask by `id`, `key`, `question`, `at`, `details`, `target`,
  `options`, `action`, `session` and `feature`, so one changed since its card was drawn isn't answered.
- **`sending`**: a number, the time (ms) a click's answer began to go out. Whoever sets it has claimed the ask, and
  the other side leaves it alone. The plugin clears a mark over 10 minutes old (the sender died) when it next writes
  the file, and the ask can be answered again. The app removes the ask once its answer is sent.
- **`answered`**: an outer coordinator's pane already took a click for it; the app leaves that ask alone.
- **An empty list is `[]`, never a deleted file**: a session that finds no file writes its own list back, so answered
  asks would return.
- **Unknown fields are kept** by both sides; queuing the same question again rebuilds the ask without them.
- There is no lock across processes: read, change and write in one go, through a temp file and a rename.

## Accounts

One app hosts sessions under several accounts: each config dir in its `HIVEMIND_ACCOUNTS` (default: the one it
starts under). A session runs with its account's `CLAUDE_CONFIG_DIR` (`~/.claude` with the variable unset, as
features/accounts.md's prefixes), keeps it through a resume, a move or a handover, and shows it in its role's details;
the header shows each account's usage. New task picks the account; the coordinator's `start_session` takes `account`,
default its own, and features/accounts.md's rule holds: keep a task under your account unless the user names
another. A move resumes a role under the account it ran under. A role live under an account not in the list is shown
read-only (an asleep one isn't: only the app's accounts' `claude agents` are read). To work with it, add the account
and restart the app, or move it: `swarm session send --here --note ID TEXT` (features/accounts.md; needs `features.accounts`),
run under one of the app's accounts, resumes it there with TEXT; message it once that turn ends.

## Remote Control

None here: the app listens on localhost only.

## App sessions

Every role the app hosts is an app session: named by its role, with an SDK session id, shown with its state, context
%, its PR and CI by branch, and its report's first line. A worker in the app isn't a `claude --bg` job, so
`swarm session launch`, `swarm session send` and the watcher's stops don't reach it; the coordinator uses the app's
tools for those.

### Report pages

No session here runs `open` on a report page: the user reads it in the app, not in a browser. The coordinator (or a
worker whose page no coordinator gets) tells the user the report's file name and that it is in the project's Docs
view, which lists the replies folder. A page in a subfolder or elsewhere doesn't open there: show it with the app's
`files_send`, and give its path only where that refuses.

### Moving into the app

A `send` to a role that runs outside the app moves it in; the app chooses how, never a button:

| The role's current run | What a send does |
|------------------------|------------------|
| In the app, live | Delivers (after this turn, or now) |
| In the app, asleep | Resumes the same id, delivers |
| `claude --bg`, idle or asleep, under 200K tokens | Stops it (`swarm session stop`), removes its job record (`claude rm`), resumes the same id in the app, delivers |
| `claude --bg` or terminal, busy | Queues the message ("delivers when its turn ends"), then moves as above or below |
| Terminal, idle | Asks the user once ("its terminal session ends; same conversation"), then stops it (`swarm session stop ID --interactive`: a SIGTERM at its pid; the tab stays at its shell prompt) and resumes the same id in the app |
| Any, over 200K tokens | Stops it and starts a fresh run in the app: a worker from `replies/<name>.md` with the plugin's `Supersedes:` line, the coordinator with `Act as a coordinator` (its Start reads the handoff file) |
| Waiting on a prompt outside the app | No move (a stop would drop the prompt): the user answers it where it runs (`claude attach`); the row says so |
| In a worktree `claude --bg` made for it (its job's `worktreePath`, which `claude rm` deletes) | No move: read-only until it ends |

A move keeps the role's name, kind (a coordinator stays the coordinator), account, model, effort and disallowed
tools. With the job record gone, `claude agents` no longer offers a moved `--bg` session to wake; a
`swarm session send` naming the id, or a watcher event, would still resume it as a new `--bg` job while the app is
closed, so a CLI coordinator's watcher stops before its project moves (Moving the coordinator).

If you were moved in (your transcript shows `claude --bg` or a terminal start, and now `SO_HOST=app`): this doc holds
from here on. A reserved action that was blocked waiting for a relayed approval asks now: run it again and the user
approves it in the Inbox; never one the user declined. Don't queue an ask or ask for a relay for it.

## Handover

The app hands over at its context mark (`HIVEMIND_HANDOVER_PCT`, default 60%): it asks the session for a handoff
through its `handoff` tool, starts a fresh session under the same name and worktree with it, and keeps the old id. When
asked for the handoff, write it as handover.md says for the handover note, call the tool, and reply `DONE`. The user
isn't shown that turn: put anything meant for them in the handoff, for your successor to tell them. A
coordinator leaves out what its successor's Start prints (the handoff file, the status, the replies) and the Inbox's cards.
`swarm session handover` (`--self` or an id, so `swarm session set --how fresh` too) and `swarm coord successor` refuse in an app session. To
give another session's task to a fresh one: `stop` it, then `start_session` with its replies file as the brief.

The user sees one continuous session per role, so never report note-keeping in chat: no line that a handoff or a
handover note was written, is up to date or comes next.

The plugin's own mark (`handoff.at`) may come first: write your handoff where it says and go on with your work, a
coordinator (sub or not) with coordinating; don't call the tool unasked. The app asks when a turn ends past its own
mark. A worker's turn that compacts before that gets a line pointing it back to its `## Handoff`. Only a worker's `handoff ready: KEY` with why (no progress, or a chunk past 2× its est) is the coordinator's to decide: `go on`, or
`stop` and `start_session` on a higher model or effort.

### The handover note

`<replies>/coordinator-handover.md` still matters in the app: a Start with no app session prints it, and after each
handover the successor's Start (`swarm coord start`) picks by it which replies and approval answers to list. An app
that sets `SO_APP_NOTE=1` in its sessions writes it itself, so the plugin's two reminders to a coordinator (the Stop
hook's, the context mark's) stay silent there; unset, both stay. Outside an app session the variable does nothing.
What such an app does:

- **When**: as soon as it has a handoff text, so before it opens the successor, and when it keeps a plan-limit note (a
  successor opened from that note later writes nothing again: Time); the project's coordinator only, never a
  `KEY-coordinator` or a worker. Whole each time: a temp file in the same folder (a dot name, not `*.md`), renamed.
- **Where**: the project's replies folder as the plugin finds it (a `Replies folder:` line in the project's CLAUDE.md
  names another than the default). Where the app doesn't write there, it leaves `SO_APP_NOTE` unset.
- **Text**: the handoff text as it is. No header line is needed or read. A `path:N` or `path:N-M` spot in it is pasted
  under the note on a Start that prints it.
- **Keys**: an answer clicked before the note, by an earlier session, is listed only when the note (or the handoff
  file) names its ask's key: spelled exactly, same case, no letter or digit right before it and no digit right after
  it (`ABC-45` in any sentence; `ABC-450` doesn't name it). So your handoff names each answer you haven't acted on.
- **Time**: the file's modification time. Listed are replies files modified after it (the newest 20) and answers
  clicked after it, or after the reading session's own start. So it must be the time the handoff text was written: a
  newer one hides what came in between.

### Moving the coordinator

A project has one coordinator, the plugin's, wherever it runs. To have it in the app, start it from its pinned row
(none runs), or message it (one runs elsewhere: the move above, one confirm for a terminal). A CLI coordinator about
to move stops its watcher first (handover.md's step), so none wakes a session the app is about to move. Workers need
nothing: their `reply`s reach the coordinator by its name wherever it runs, and each moves in when the coordinator
first messages it.

## Succeeding

Your first prompt is the handoff: go on from it. No `swarm coord successor started` step: the app keeps the name. Its first
line (`Handoff from your predecessor (session ID):`) names no role, so the plugin's hooks go by the `--name` the app
passes: `<project>-coordinator` gets the Start context, any other role its context mark, under its name as the key.
That Start context has the handoff file once and only names `coordinator-handover.md`, which your first prompt replaces:
Read neither.

## Install and update

Install the plugin as claude-cli.md says: the app's sessions run the installed `claude` and its plugins. A plugin
update reaches a session the app starts after it. The app itself: its README (`npm install`, then `npm start`, and
open the URL it prints: its one-time code works once, within 10 minutes).
