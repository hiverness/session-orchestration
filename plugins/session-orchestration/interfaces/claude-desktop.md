# Interface: claude-desktop

> **Start**: Desktop runs the CLI's engine, so the claude-cli line holds, with the `claude` CLI installed beside the
> app. A task starts with `claude --bg` (`swarm session launch`), never as an app session (`start_session`), unless config
> `start.sidebar` is on; your successor is the one app session you start.
> **Read when**: you hand over or succeed a coordinator, start a task with `start.sidebar` on, are given a `local_…`
> id, or the pane or the `claude` CLI is missing.

A coordinator in Claude Code Desktop's Code tab (`CLAUDE_CODE_ENTRYPOINT` `claude-desktop` or `claude-desktop-3p`).
Desktop runs the Claude Code engine, so it extends [claude-cli.md](claude-cli.md): each section says where it differs.
Desktop has app sessions ([README.md](README.md#capabilities)): the sidebar's, started, titled, pinned and archived with
the app's `mcp__ccd_*` tools (ToolSearch them), with `local_…` ids. A fact marked *inferred* was reasoned from how
Desktop runs, not checked in the app; *unverified* was not checked. *Checked* means tried by hand in the app, with the
result seen.

## Capabilities

- **Module**: as claude-cli.md, with Desktop 2.1.286 or later, not over WSL: the pane opens beside the chat. Where it
  doesn't, the coordinator asks in plain text, as for a terminal without the hooks module.
- **Hooks**: as claude-cli.md: the hooks and the approval gate work as in a terminal.
- **Background sessions**: as claude-cli.md: tasks are `claude --bg` sessions, so the CLI must be installed (Install
  and update). A Desktop coordinator shows in `claude agents` as an interactive session.
- **Messages**: as claude-cli.md, `reply` too.
- **Tabs**: None here: Desktop opens no tabs. With the terminal setting `plain` (the default; it's per person, so a
  terminal recorded by an earlier setup still opens its tabs) Attach copies its command, for the session's
  Terminal (Ctrl+`).
- **App sessions**: the sidebar's, with `local_…` ids (App sessions).
- **Approvals**: as claude-cli.md.

## Verbs

| Verb | Call here |
|------|-----------|
| Start a worker | As claude-cli.md. With `start.sidebar`, the `start_session` call that `swarm session launch` prints (App sessions) |
| Message a session | As claude-cli.md |
| Wake a session | As claude-cli.md. A sidebar session only through the user, in the app |
| Stop a session | As claude-cli.md. An app session: `archive_session` (`stop_session` only interrupts a turn) |
| List sessions | `claude agents`, plus app sessions as Other sessions lines from the app's records, or `list_sessions {"linked": true}` |
| Watch a session | Run the `claude attach <id>` the pane's Attach copies in the session's Terminal (Ctrl+`). An app session: `swarm session peek local_…` |
| Rename yourself | `name_session`: it sets the sidebar title too (Handover) |
| Ask the user | `ask_approval` where the pane loads, else plain text |
| Hand the user a command | `hand_command`; the user can also paste it into the session's Terminal. A `! <command>` line in Desktop's prompt doesn't run in the shell: it goes to the model as a prompt (checked: `! pwd` reached the model as text, no bash-input row) |
| Reload | `reload_plugins`; `/reload-plugins` works in Desktop too (checked: a local_command row printed "Reloaded: 5 plugins …") |
| Run in the background | As claude-cli.md |
| Load a tool | As claude-cli.md. The `mcp__ccd_*` tools are deferred: ToolSearch them |
| Hand over | The `start_session` call that `swarm coord successor` prints (Handover). With `--account`: a terminal successor |
| Isolate work | As claude-cli.md (the successor's `start_session` has no worktree) |

## Events

| Event of the contract | Here |
|-----------------------|------|
| A session's first prompt | As claude-cli.md |
| A coordinated session's first prompt or message, clear, resume or compaction | As claude-cli.md |
| Each prompt, and each tool call | As claude-cli.md |
| Before a Bash command | As claude-cli.md |
| Before a session start, an edit or a message | As claude-cli.md, plus `start_session`, `hand_off_to_session` and `spawn_task` (App sessions) |
| Before a browser tool call | As claude-cli.md; no `SO_APP_PORT` here, so every call passes |
| A permission prompt, a notice, a denial | As claude-cli.md's hooks; Desktop fires both `PermissionRequest` and `Notification` (checked: a Write held on a permission prompt left a blocked marker with `type: permission_prompt`, the tool and its input), so the pane shows the coordinator waiting |
| After an edit or a Bash command | As claude-cli.md |
| Turn end | As claude-cli.md |
| A resumed or compacted session's start | As claude-cli.md |

## What the status reads here

- `CLAUDE_CODE_ENTRYPOINT` starting `claude-desktop`, read by session-init's line, `swarm model pick` and `swarm session launch` under
  `start.sidebar`, `swarm coord successor`'s app call, the title and pin in `name_session` and `open_pane`, and retro's entrypoint.
- The app's session records, `~/Library/Application Support/Claude/claude-code-sessions/*/*/local_*.json` (macOS
  only), for `swarm session peek`, `swarm session dir` and `swarm session diff local_…`, the Other sessions lines, and the `local_` map in
  `verify-approval.sh`.
- `NAME.next`: the id a Desktop successor records (`swarm coord successor started`).
- Everything else: as claude-cli.md.

## Resuming

As claude-cli.md for tasks. The status resumes no app session (a sidebar task or a Desktop coordinator): the user
reopens it from the sidebar. `claude --resume <id>` in the Terminal resumes a Desktop session's conversation, into
the same transcript.

## Background service

As claude-cli.md: tasks run under the CLI's daemon, not under the app, so quitting Desktop leaves them running
(*inferred*).

## Permission prompts and trust

- The coordinator's own prompts show in the app, and the pane's Allow this call has no button for an app session. A
  task's prompts: as claude-cli.md, through an attach in the Terminal.
- Trust: a folder Desktop trusts counts for a `claude --bg` started from it (*inferred*: both use the same config
  dir, Accounts, and trust is per folder there). "Workspace not trusted": as claude-cli.md.

## Accounts

As claude-cli.md for tasks. The Desktop coordinator runs under the default account, `~/.claude`; whether a
`CLAUDE_CONFIG_DIR` set in the shell reaches the app is unverified. With `swarm coord successor --account DIR`, the successor
opens in a terminal (Handover).

## Remote Control

An app session can't be started with Remote Control ([features/remote.md](../features/remote.md)): with
features.remote on, `swarm coord successor` says to have the user turn it on in the successor with `/remote-control` once it
holds the name. Otherwise as claude-cli.md: the remote listing, `/remote-control` in a running session and the
settings.

## App sessions

### Tasks

Task sessions are background sessions, so they show in the pane and in `claude agents`, not in Desktop's sidebar.
Start tasks that way, not as sidebar sessions: a sidebar session gets no status row, idle notice or resume after a
restart, and the watcher doesn't stop it when its task is done.

The coordinator guard (`hooks/coordinator-guard.sh`) refuses `start_session`, `hand_off_to_session` and
`spawn_task` (a chip that starts a sidebar session on the user's click) from the coordinator or any of its
subagents (only the successor's `start_session` goes through), so a task starts with `claude --bg` like every task.
In a task session it refuses every `start_session` that would start one (a card the user starts goes through, and so
does a `spawn_task` chip) and every `hand_off_to_session`.

**`start.sidebar`.** To watch and answer tasks in the app instead, the user sets `"start": {"sidebar": true}` in
`.claude/coordination.local.json` (a person key, never yours to set): the guard then lets tasks start as sidebar
sessions, which get no status row (only an Other sessions line), idle notice, resume after a restart or stop, and the user answers their
questions in the app rather than through the coordinator. There:

- `swarm session launch` starts nothing and prints `Desktop with start.sidebar: call mcp__ccd_session__start_session (ToolSearch
  it) with title "NAME", model "M", effort "E", prompt: BRIEF` (exit 0): make that call, for a task the user asks to
  run as a sidebar session. `swarm model pick` prints the same model and effort as `start_session` arguments on stderr; the
  app runs an effort the model doesn't offer at one it does, so `get_session` may show another.
- Start the prompt with `Work on KEY:`, or give it one line `Task key: KEY`, nothing else on it and above any pasted or fenced text (a plain word or a bare number isn't read as a key): under a readable title that line is how the
  session's hook knows the key a relayed approval names.
- `start_session` takes only the model and effort, so the session keeps every tool `swarm model pick`'s `--disallowedTools`
  would drop, and its Playwright browser opens a window (no headless setting).
- It can't run above your own model: it takes the same family or a cheaper one, so a higher `plan.models` kind (opus
  under a sonnet coordinator) silently starts at yours. `claude --bg` (`swarm session launch`) has no such cap: start a task
  that needs the bigger model that way.
- The plain status lists a sidebar session under Other sessions, from the app's record of it (macOS): one under the
  root or a session-dir, unarchived, active in the last day, as `"TITLE" sidebar AGE — LAST (Desktop app session:
  swarm session peek local_…)`. It is no task row, so it has no state, idle notice, resume or stop: follow it
  through the user and its replies (`swarm session peek --last local_…` prints its last reply whole), and name each in your handoff file with its `local_…` id
  (`list_sessions {"linked": true}` lists them).

### `local_…` ids

`swarm session peek`, `swarm session dir` and `swarm session diff` take a sidebar session's `local_…` id (from the app's session tools)
too: the app's record of it names the session (macOS). A relay from a Desktop coordinator comes from its `local_<uuid>`
id; `verify-approval.sh` checks it only by the coordinator's transcript send of that relay (the Action line given,
sent within the last 24 h or from a stopped coordinator), never by the listing, since any session can take that name.
Its Source line may hold that same `local_<uuid>` or the CLI session id; another session's `local_…` id is refused.

## Handover

The old coordinator's side ([handover.md](../skills/orchestrating-sessions/handover.md) holds, except as here):

- The coordinator hands over to a successor at 145K tokens of context (config `handoff.at.coordinator`), on a 1M
  window too. Ask it to raise that to hand over less often; each wake then re-reads a larger context. Past 162K,
  `autoCompactWindow` (or the model's `modelSettings` entry, claude-cli.md) must grow too, whatever the model's own window: the mark is capped at that
  setting − 58000 by default (status-reference.md, Context watch).
  `/retro project` shows what the coordinator costs, by what woke it.
- `swarm coord successor` without `--account` opens nothing and prints (exit 2) a
  `mcp__ccd_session__start_session` call: title `NAME-next`, a fresh context in this checkout, no worktree, the same
  model and effort, `initiation` `user_asked` when the user asked for this handover in this turn, else
  `own_initiative` (a New task card the user starts; config `start.handover` `at_once`, a person key, makes it
  `user_asked` for a context-mark handover too, and says to retry with `own_initiative` if the app refuses that
  start), and a prompt whose first step is
  `swarm coord successor started NAME`. Make it: the successor is an app session in the sidebar. Leave your
  pin and your archiving to it: archiving yourself takes it with you.
- Auto mode's check may refuse that call even under `at_once`. Don't retry it, and arm no `swarm coord await ready`:
  ask the user in plain chat whether to start it, naming the start (`NAME-next`, an app session in this checkout), and
  make the same call on their yes. The app itself refusing is the `own_initiative` retry above.
- Once the successor has run `swarm coord successor started NAME`, the guard refuses your messages and every command
  but the handover's steps, and your watcher stays silent unless the successor never comes up: you only forward (handover.md, step 1).
- With `--account DIR` (another account) it opens a terminal successor as the CLI does; where nothing opens, the
  user runs the command you hand them in the session's Terminal (its title bar, or Ctrl+`) or any terminal app.
- When `swarm coord await ready` wakes you, detach each session you started other than your successor, as it says
  (`mcp__ccd_session_mgmt__list_sessions {"linked": true}`, then `mcp__ccd_session_mgmt__detach_session`): the app
  archives a session's idle side sessions with it, and only you can detach yours. One that refuses: name it in an
  inbox entry for the user. With config `handover.archive_idle` on, detach only the running ones: the idle ones go
  with you.
- `name_session` (and `open_pane`, when it names you) also sets your sidebar title, which keeps its own through a
  rename (`mcp__ccd_session_mgmt__set_session_title`). Its result names that call only when the app's tool was
  missing or failed: make it then.
- Taking a `-coordinator` name (`open_pane`, or a successor's `name_session`) also pins your session in the sidebar,
  once (`mcp__ccd_sidebar__set_pinned`), unless the user sets `"start": {"pin": false}` in their
  `.claude/coordination.local.json`. With it off, a successor still takes over a pin its predecessor had (Succeeding):
  the user unpins that row too. A result that says it isn't pinned names the call: try it once, then go on.
- No terminal closes when you are idle: your successor archives you, or tells the user to.
- Pass the printed `start_session` call's prompt unchanged: an answer the user gave you verifies for the successor
  only because your own call sent that prompt (Succeeding, below).

## Succeeding

The successor's side ([successor.md](../skills/orchestrating-sessions/successor.md) holds, except as here):

- Your first prompt says to run `swarm coord successor started NAME` first: it records your id, so you count
  as `NAME-next` even when the app named you otherwise.
- An answer the user gave your predecessor relays from you as from it (`swarm approval relay`, `swarm approval list`): your
  `verify-approval.sh` counts your first prompt as naming your predecessor only when that one's own
  `start_session` call sent it, before you started (a CLI successor: its `swarm coord successor` call). A rejection that says where the predecessor chain stopped names
  the check that failed.
- `swarm coord await done` closes nothing: the old coordinator keeps its sidebar row, exited or not, until archived. It prints
  the steps to finish it with the app's tools in three batches, each batch's calls made together: (1) the reads
  (yourself, the sessions it started, the sidebar tasks your handoff file names), with `name_session` when it says
  so; (2) detach from it (archiving it takes its side sessions with it, you too until detached), see whether it is
  pinned, follow the sidebar tasks; (3) take its pin and archive it (`archive_session`; `stop_session` only
  interrupts a turn). A later batch waits on the earlier one's results: an archive made before the detach answered
  could take you with it. Another side session it still holds keeps it unarchived, for the user (config
  `handover.archive_idle`, a person key: only a running one does, and the idle ones are archived with it); a
  refused detach (you share its worktree) means never archive it. Tell the user once when it stays.
- The sidebar tasks the handoff file names (`start.sidebar`) were detached from the old coordinator, and a detached
  session no longer tells anyone when its turns end: follow a live one as any session the watcher doesn't cover
  (`notify_when_idle: true`, the coordinator skill's Rules). Where that doesn't take, or the handoff gives no `local_…`
  id, name it to the user as theirs to watch. A task's own reports still reach you by the reply tool.
- The app asks the user before an archive, except in auto and bypass permissions modes.

## Install and update

Install the CLI too: the plugin's commands run `claude` in the session's shell (task sessions start with
`claude --bg`, the status lists them with `claude agents`), and Desktop's own binary usually isn't on its PATH
(`curl -fsSL https://claude.ai/install.sh | bash`; setup and `swarm init --check` say when it's missing).
Install and update the plugin with the CLI commands (claude-cli.md, Install and update); Desktop reads the same
settings. Check the module: `/mcp` in Desktop lists the `session-orchestration` tools. Reloading by hand: as
claude-cli.md (`/reload-plugins`, which works in Desktop); where it fails, start a new session.
