# Interface: app

> **Start**: the coordinator app owns the sessions here: the coordinator starts, messages and stops tasks with the
> app's own tools (`start_session`, `send`, `stop`, `list_sessions`, `ask_user`), never `--launch`, `SendMessage` or
> `--stop`; there is no pane, so ask the user with the app's `ask_user` (the coordinator) or in plain text; a reserved
> action the approval hook asks about waits for the user's click in the app's Decisions column, with no relay. A
> `claude --bg` session the app adopted is an app session from then on: the same rules hold for it.
> **Read when**: you run in the coordinator app (`SO_HOST=app`) and a verb's call isn't there (no pane, `ask_approval`
> or `open_pane` failing, no `SendMessage` target), the approval hook asks instead of denying, you hand over, or a
> project switches from the CLI coordinator to the app.

The coordinator app (a separate project): one local Node process that hosts every session through the
Agent SDK, on the installed `claude` binary, so each session is the CLI's engine with the same plugins and hooks. It
extends [claude-cli.md](claude-cli.md): each section says where it differs. The app sets `SO_HOST=app` and
`SO_APP_PID` (its own process id) in each session's environment: `session-init` reads `SO_HOST` for this doc's line,
and the approval hook takes the app branch only when both are set and its session's CLI is the app's own child (a
`claude` a session starts from Bash inherits both, so it gets the CLI's answers). Sessions, messages, prompts and
handover are the app's; the plugin keeps
the approval gate's parsing, the reply card, reports, project memory and the rest that is file-based. A fact marked
*inferred* was reasoned from how the SDK runs the CLI, not checked in the app.

## Capabilities

- **Module**: the plugin's tools load (`reply`, `name_session`, `hand_command` …: the SDK session lists all nine
  and the `session-orchestration` server as connected); the pane doesn't show: the app has no place for it, so
  `ask_approval` and `open_pane` reach no one. The coordinator asks with the app's `ask_user`; a worker in plain text.
- **Hooks**: as claude-cli.md: the SDK runs the CLI, so every plugin hook fires (checked: a `SessionStart` hook's
  output is in an SDK session's transcript).
- **Background sessions**: the app starts each task as its own session (App sessions), not `claude --bg`. A `--bg`
  session of this project shows on its board under Other sessions, and the app adopts one that is idle or asleep, of
  one of its accounts, under 200k tokens and not waiting on a prompt (App sessions, Adopting). Adopting is the only
  way to work with a `--bg` session from the app: no messages or relays to one it hasn't adopted.
- **Messages**: the app's: the coordinator's `send` puts text into a session's next turn (or at once, after an
  interrupt), and a worker's finished turn reaches the coordinator as a `[digest]` message. No `SendMessage` between
  the app's sessions.
- **Tabs**: None here: each session's chat is in the app's page.
- **App sessions**: every session is one (App sessions).
- **Approvals**: the approval hook runs before each Bash command; a reserved action it can't pass asks (it denies
  in a `--bg` session), and the app shows the ask in its Decisions column until the user clicks (Permission prompts
  and trust). `approvals.delegate` (on by default) holds here too: it lets the coordinator decide what isn't
  reserved, and a reserved action still asks the user in the app, so turning it off only adds asks.

## Verbs

| Verb | Call here |
|------|-----------|
| Start a worker | The app's `start_session` (name, kind, brief): a worktree `.worktrees/NAME` on branch NAME, model and effort from `session-status --kind`. In the page: Start |
| Message a session | The coordinator: the app's `send`. A worker: `reply` with `report` (the replies-folder report the app's board reads) |
| Wake a session | The app's `send`; a stopped one: Resume in the page (the same session id); an asleep `--bg` one: Adopt |
| Stop a session | The app's `stop` |
| List sessions | The app's `list_sessions`, or its board; its Other sessions lists this project's sessions the app didn't start (live ones from `session-status --activity`, asleep `--bg` ones from each account's `claude agents`), read-only; History lists closed ones |
| Watch a session | Its chat in the app's page |
| Rename yourself | None here: the app names each session when it starts it |
| Ask the user | The coordinator: the app's `ask_user` (a card in the Decisions column). A worker: plain text in its report |
| Hand the user a command | A `! <command>` line in chat; `hand_command` writes it where no pane reads it |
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
| Each prompt, and each tool call | As claude-cli.md. The hook's context mark isn't app-aware yet: when it asks for `session-status --handover --self` before the app's own mark, don't run it; write the handoff into your report and wait for the app's (Handover) |
| Before a Bash command | As claude-cli.md, with the app branch: in an app session, what the hook would deny for want of the user's approval asks instead, its reason naming the action for the user's Approve (`hooks/approved-action.sh`, `app()`) |
| Before a session start, an edit or a message | As claude-cli.md: the guard's edit rules hold; the app's tools start sessions, so its `--launch` rule meets no call |
| A permission prompt, a notice, a denial | Fired as in the CLI; `blocked.sh` records the call but never waits for a pane grant (it waits only where `CLAUDE_CODE_ENTRYPOINT` is `cli`; SDK sessions are `sdk-cli`, *inferred* from their transcripts' `entrypoint`). The prompt itself is the app's |
| After an edit or a Bash command | As claude-cli.md |
| Turn end | As claude-cli.md: `history-git commit` |
| A resumed or compacted session's start | As claude-cli.md |

## What the status reads here

- `SO_HOST`, read by session-init's `interface app` line and the approval hook.
- `claude agents` lists a live app session as `interactive`, under a name the CLI made up, not the app's; a closed
  one not at all. They aren't `--bg` tasks, so the status has no task row for them (*inferred*): the app's board is
  the listing here. An adopted session is one of them: no longer a `--bg` job, it lists as `interactive` too, under
  its old name (a session resumed by id keeps the name it had).
- Transcripts: as claude-cli.md, under `~/.claude/projects/<cwd>/`, with `entrypoint` `sdk-cli`.
- The app's own state: `sessions.json` (each name's session id, earlier ids, live or not) and `decisions.jsonl` (every
  answered prompt, with the input's sha256), in its state folder.
- Everything else: as claude-cli.md.

## Resuming

The app resumes its sessions (Resume in the page, and every live one when the app starts again), by their session
id. `claude --resume <id>` in a terminal resumes one outside the app, into the same transcript.

## Background service

The app's own process (`npm start` in its checkout) runs every session; stopping it ends their turns, and starting it
again resumes the ones that were live.

## Permission prompts and trust

- Every prompt goes to the app's `canUseTool`, shown in the Decisions column with Approve and Deny: the auto-mode
  classifier's asks and the approval hook's asks (its reason says which reserved action). `AskUserQuestion` shows
  there as a question card that returns the user's answers (project-memory's no-question-box hook lets it through
  in an app session only). It waits with no deadline. The pane's Allow this call has nothing here.
- The page's Approve takes a cookie only the user's browser holds (the token the app prints once), so a session
  can't approve its own call over localhost.
- Trust: as claude-cli.md, per folder.

## Accounts

One app hosts sessions under several accounts: each config dir in its `HIVEMIND_ACCOUNTS` (default: the one it
starts under). A session runs with its account's `CLAUDE_CONFIG_DIR` (`~/.claude` with the variable unset, as
features/accounts.md's prefixes), keeps it through a resume or handover, and shows it on its board row; the header
shows each account's usage. The page's Start picks the account; the coordinator's `start_session` takes `account`,
default its own, and features/accounts.md's rule holds: keep a task under your account unless the user names
another. Adopt resumes a `--bg` session under the account it ran under. A live session of an account not in the list
is a read-only row under Other sessions (an asleep one isn't listed: only the app's accounts' `claude agents` are
read). To work with it, add the account and restart the app, or move it: `--send-when-idle --here ID TEXT`
(features/accounts.md; needs `features.accounts`), run under one of the app's accounts, resumes it there with TEXT;
adopt it once that turn ends.

## Remote Control

None here: the app listens on localhost only.

## App sessions

Every task and the coordinator are app sessions: named by the app (the coordinator is the session named
`coordinator`, in the project root; a task runs in its worktree), with an SDK session id, shown on the app's board
with state, context %, its PR and CI by branch, and its report's first line. None is a `claude --bg` session, so
`session-status --launch`, `--stop`, `--peek`, `--send-when-idle` and the watcher don't reach them.

### Adopting

Adopt (a button on an Other sessions row, the user's click: the coordinator has no tool for it and asks with
`ask_user`) lists the project's sessions again and checks the row afresh, then stops the session (`session-status
--stop`, which waits until its process ends; one gone busy since is refused, so try again once it's idle), removes its
job record with `claude rm` (a worktree the session made with `git worktree add` and its transcript stay; if rm
refuses, the session stays stopped and isn't adopted), and resumes the same session id in the app under its own name
(or `adopted-<id8>` when that is taken), account, model, effort and disallowed tools (the job's start flags), with its
transcript's last messages in the chat. With the job gone, `claude agents` no longer offers it to wake; a
`--send-when-idle` naming the id, or a watcher event, still resumes it as a new `--bg` job while the app is closed, so
stop those first (Switching).

Refused, each with its way on:
- Waiting on a prompt (a stop would drop it): the user answers it where it runs (`claude attach`), then adopt.
- Over 200k tokens of context (an asleep one's is read from its transcript): start a fresh task with its replies
  file as the brief (`start_session`), and stop the old one.
- Running in a worktree `claude --bg` made for it (its job's `worktreePath`), which `claude rm` deletes: let it finish
  where it runs.
- A terminal session: it is the user's. History lists every transcript of the project, so once it is closed, History
  resumes it (under the app's first account).

If you are the adopted session (your transcript shows `claude --bg`, and now `SO_HOST=app`): this doc holds from
here on. A reserved action that was blocked waiting for a relayed approval asks now: run it again and the user
approves it in Decisions; never one the user declined. Don't call `ask_approval` or ask for a relay.

## Handover

The app hands over at its context mark (`HIVEMIND_HANDOVER_PCT`, default 60%): it asks the session for a handoff
through its `handoff` tool, starts a fresh session under the same name and worktree with it, and keeps the old id. When
asked for the handoff, write it as handover.md says for the handoff text, call the tool, and end your turn. Don't run
`session-status --handover` or `--successor`.

### Switching a project to the app

A project has one coordinator. To move from the CLI coordinator to the app:

1. The CLI coordinator writes its handoff (`pending.md`, as handover.md says) and stops its watcher (handover.md's
   step), so none wakes a session the app is about to adopt. Then the user stops it (the pane's Stop, or `session-status
   --stop` on its id): an idle one still counts as the live coordinator, and `reply`s would keep going to it.
2. Start `coordinator` in the app with that handoff as its brief.
3. The coordinator asks the user (`ask_user`) to Adopt each idle or asleep task session, and each busy one once it
   goes idle; one Adopt refuses takes the way on Adopting gives.

## Succeeding

Your first prompt is the handoff: go on from it. No `--successor --started` step: the app keeps the name.

## Install and update

Install the plugin as claude-cli.md says: the app's sessions run the installed `claude` and its plugins. A plugin
update reaches a session the app starts after it. The app itself: its README (`npm install`, then `npm start`, and
open the URL it prints once).
