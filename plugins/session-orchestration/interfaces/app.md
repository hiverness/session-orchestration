# Interface: app

> **Start**: the coordinator app owns the sessions here: the coordinator starts, messages and stops tasks with the
> app's own tools (`start_session`, `send`, `stop`, `list_sessions`, `ask_user`), never `--launch`, `SendMessage` or
> `--stop`; there is no pane, so ask the user with the app's `ask_user` (the coordinator) or in plain text; a reserved
> action the approval hook asks about waits for the user's click in the app's Decisions column, with no relay.
> **Read when**: you run in the coordinator app (`SO_HOST=app`) and a verb's call isn't there (no pane, `ask_approval`
> or `open_pane` failing, no `SendMessage` target), the approval hook asks instead of denying, or you hand over.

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
- **Background sessions**: None here: the app starts each task as its own session (App sessions), not `claude --bg`.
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
| Wake a session | The app's `send`; a stopped one: Resume in the page (the same session id) |
| Stop a session | The app's `stop` |
| List sessions | The app's `list_sessions`, or its board; History lists closed ones |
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
  the listing here.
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
  classifier's asks, `AskUserQuestion`, and the approval hook's asks (its reason says which reserved action). It
  waits with no deadline. The pane's Allow this call has nothing here.
- The page's Approve takes a cookie only the user's browser holds (the token the app prints once), so a session
  can't approve its own call over localhost.
- Trust: as claude-cli.md, per folder.

## Accounts

The app runs every session under the account it starts under (the default, `~/.claude`). Other accounts: not in this
version.

## Remote Control

None here: the app listens on localhost only.

## App sessions

Every task and the coordinator are app sessions: named by the app (the coordinator is the session named
`coordinator`, in the project root; a task runs in its worktree), with an SDK session id, shown on the app's board
with state, context %, its PR and CI by branch, and its report's first line. None is a `claude --bg` session, so
`session-status --launch`, `--stop`, `--peek`, `--send-when-idle` and the watcher don't reach them.

## Handover

The app hands over at its context mark (`HIVEMIND_HANDOVER_PCT`, default 60%): it asks the session for a handoff
through its `handoff` tool, starts a fresh session under the same name and worktree with it, and keeps the old id. When
asked for the handoff, write it as handover.md says for the handoff text, call the tool, and end your turn. Don't run
`session-status --handover` or `--successor`.

## Succeeding

Your first prompt is the handoff: go on from it. No `--successor --started` step: the app keeps the name.

## Install and update

Install the plugin as claude-cli.md says: the app's sessions run the installed `claude` and its plugins. A plugin
update reaches a session the app starts after it. The app itself: its README (`npm install`, then `npm start`, and
open the URL it prints once).
