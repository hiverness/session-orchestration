# Interface: claude-cli

> **Start**: here a worker starts with `claude --bg` (what `swarm session launch` runs; `swarm model pick`'s flags go on it), a session is
> messaged with `SendMessage` (its name, or a `uds:` address), listed with `claude agents`, watched with
> `claude attach` or `claude logs`, a deferred tool loads with `ToolSearch`, and a wait runs with Bash's
> `run_in_background` (TaskStop ends it).
> **Read when**: a verb's call fails or isn't there (no `claude` on PATH, a plugin tool missing, the background
> service off, a `claude stop` that can't confirm, "Workspace not trusted"), you resume a session by hand, a session
> runs under another account or on another computer (Remote Control), the user asks how to install or update the
> plugin, or you need the call or hook behind a verb or event of [interfaces/README.md](README.md).

The Claude Code CLI, and the engine under the hosts built on it ([claude-desktop.md](claude-desktop.md) extends this
doc). Every session gets its `interface claude-cli:` line.

## Capabilities

Each of [README.md](README.md#capabilities)'s:

- **Module**: loads where Claude Code runs a plugin's hooks module (`hooks/register.tsx`, early access): after
  `/reload-plugins`, `/mcp` lists the `session-orchestration` tools.
- **Hooks**: every event below.
- **Background sessions**: `claude --bg`, listed by `claude agents` as `background`; an interactive session shows
  there too, as `interactive`.
- **Messages**: `SendMessage`, by a session's name or its `uds:` address.
- **Tabs**: through the configured terminal module (`terminals/`); `plain` copies the command instead.
- **App sessions**: None here: every task is a background session, and the successor opens in a terminal (Handover).
- **Approvals**: the approval hook runs before each Bash command, so `approvals.delegate` holds as configured (on unless the person file sets it false).

## Verbs

| Verb | Call here |
|------|-----------|
| Start a worker | `claude --bg -n NAME --model M --effort E 'PROMPT'` (`swarm session launch` runs it, with `swarm model pick`'s flags) |
| Message a session | `SendMessage` to its name, or to `uds:…` (`swarm session address`) for one under another account |
| Wake a session | `SendMessage`; a closed one: `claude --bg --resume ID 'TEXT'` (`swarm session send` runs it) |
| Stop a session | `claude stop ID` under its account for a background job, a SIGTERM at its pid for an interactive one (`swarm session stop` runs either; an interactive one only with `--interactive`) |
| List sessions | `claude agents --json`, `--all` for retired ones too, once per account |
| Watch a session | `claude attach ID` (answers its prompts too), `claude logs ID` |
| Rename yourself | `name_session`, which runs `/rename` when the turn ends |
| Ask the user | `ask_approval`; never `AskUserQuestion` or plan mode in a background session |
| Hand the user a command | `hand_command`, and the `! <command>` line, which runs it in the session |
| Reload | `reload_plugins`, which runs `/reload-plugins` when the turn ends |
| Run in the background | Bash with `run_in_background`; TaskStop ends it |
| Load a tool | `ToolSearch` (`select:NAME` loads one by name) |
| Hand over | `claude --model M --effort E -n NAME-next 'You succeed "NAME" (ID8).'`, interactive, which `swarm coord successor` opens |
| Isolate work | `git worktree add`; `EnterWorktree` is off in a task `swarm session launch` starts where the project root has `.worktrees/` (What the status reads here) |

## Events

| Event of the contract | Hook event (`hooks/hooks.json`) |
|-----------------------|---------------------------------|
| A session's first prompt | `UserPromptSubmit` (`start-inject.sh` in four parts) |
| A coordinated session's first prompt or message, clear, resume or compaction | `UserPromptSubmit` (the first prompt classifies), `PostToolUse` on every tool (a `.msg` stamp: a message mid-turn), and `SessionStart` on clear, compact, and resume when the transcript has no section after its last `compact_boundary` (`section.sh`); nothing at startup; a subagent gets none (it has CLAUDE.md alone) |
| Each prompt, and each tool call | `UserPromptSubmit`, and `PostToolUse` on every tool (`context-watch.sh`); `UserPromptSubmit` (`doc-inject.sh`) |
| Before a Bash command | `PreToolUse` on Bash (`approved-action.sh`) |
| Before a session start, an edit or a message | `PreToolUse` on Bash, the edit tools, `SendMessage`, `reply` and the app's session starts (`coordinator-guard.sh`) |
| Before a browser tool call | `PreToolUse` on the MCP tools of Playwright, Claude in Chrome and Claude Desktop's browser pane (`live-app-guard.sh`) |
| A permission prompt, a notice, a denial | `PermissionRequest`, `Notification` (permission_prompt, agent_needs_input, elicitation_dialog), `PermissionDenied`, and `Interrupt` (who stopped a turn) (`blocked.sh`) |
| After an edit or a Bash command | `PostToolUse` on the edit tools and Bash (`pending hook`) |
| Turn end | `Stop` (`history-git commit`, `reply-due.sh`) |
| A resumed or compacted session's start | `SessionStart` on compact and resume (`context-watch.sh`) |

project-memory adds its background guards: `PreToolUse` on `AskUserQuestion`, `EnterPlanMode` and `EnterWorktree`
(`no-question-box.sh`), and `PermissionRequest` on Bash (`bg-compound.sh`).

## What the status reads here

- Each account is a config dir, picked by `CLAUDE_CONFIG_DIR` (`~/.claude` when unset); a session's command
  prefix (`CLAUDE_CONFIG_DIR=DIR claude`) reaches it under its own account.
- A transcript is `<config dir>/projects/<the folder, as a dashed path>/<session id>.jsonl`.
- `swarm session compact ID` stops an idle background session and resumes it with `/compact` as its prompt.
- The caller's own id is `CLAUDE_CODE_SESSION_ID` (`--self`, `swarm session prev-name`, `swarm approval list`, `swarm approval relay`); each live
  session's state is `<config dir>/sessions/*.json` (the watcher's tick, the history commits' names).
- The plugin's installed copy is under `<config dir>/plugins/cache/session-orchestration/session-orchestration/<version>/`.
  Its store, which the coordinator guard keeps tool writes out of, is `<config dir>/plugins/store/`.
- `swarm session set` ([agent-settings.md](../features/agent-settings.md)): its caller check reads `CLAUDE_CODE_SESSION_ID`
  and takes `CLAUDECODE` as the mark of a caller inside a session; the resume tier reads `respawnFlags` from
  `<config dir>/jobs/<id8>/state.json`, an undocumented file it never writes; the guard's start command is
  `claude`.
- A session's compact window: `CLAUDE_CODE_AUTO_COMPACT_WINDOW`, else `autoCompactWindow` in the project's
  `.claude/settings.local.json`, its `.claude/settings.json`, then the user's `settings.json`; the env variable
  wins in the background daemon's environment too. In a file, a model's `modelSettings.<id>.autoCompactWindow` wins
  over the top-level key; the first file that sets either decides.
- The start lines `swarm model pick`, `swarm session launch` and `swarm plan next` print or run are `claude --bg -n NAME --model M
  --effort E …`; every kind but `coordinator` adds `--disallowedTools=…` (lib.sh `denied_tools`): `AskUserQuestion`,
  `ScheduleWakeup`, `Agent` except for `research`, `review`, `build` and `design`, and `EnterWorktree` where the project root has
  `.worktrees/`. The `=` form keeps the list from taking the brief that follows as one more tool. `swarm session handover`'s
  successor line adds none. Every kind but `coordinator` and `research` also adds
  `--settings='{"env":{"PLAYWRIGHT_MCP_HEADLESS":"true"}}'` (lib.sh `headless_flag`; the Playwright MCP server reads the
  variable, which the background service doesn't pass on from the caller's environment), printed backslash-escaped: paste
  it as printed, the approval hook knows only that form. `swarm session launch --visible-browser` leaves it out;
  `swarm session handover` adds it when the old session's `respawnFlags` have it.
- `swarm coord successor`'s command is `claude --model M --effort E [--remote-control] -n NAME-next 'You succeed
  "NAME" (ID8).'`; a coordinator by hand is `claude --model M --effort E [--remote-control] 'Act as a coordinator'` in
  the project folder; `standup-summary` and the msgraph triage run `claude -p --model haiku` with no tools.
- The pane's Attach copies, and its Open runs, `claude attach ID` under the session's account. A session's log: `claude logs ID`.

## Resuming

The calls behind [resuming.md](../skills/orchestrating-sessions/resuming.md)'s table, from the project root:

- A stopped session: `claude attach <id>` (its conversation is kept).
- A closed one by hand: `claude --bg --resume <session-id> '<task>'` (single quotes). **Check `claude agents --json`
  first**: resuming a session that still runs starts a duplicate under a new id. `swarm session send` checks for you.
- Only when the old context is really needed: `claude --bg --resume <id> --autocompact 200000 '<note>'`.
- If the user's default mode is plan, add `--permission-mode default` on `--resume` too.
- A plain `--bg --resume` runs on the session's saved options. Any flag beside it starts a copy on exactly the flags you
  pass: repeat the saved ones it needs (`respawnFlags`), the headless-browser `--settings` among them.
- A leftover the watcher didn't stop: `swarm session stop <id>` on the user's go (`claude stop <id>` for a background
  job; an interactive session, which `claude stop` doesn't know: `swarm session stop <id> --interactive`, a SIGTERM at its pid).

## Background service

The background service (the daemon) runs every `claude --bg` session. A reboot or a crash of it ends them all
(`claude agents`: `failed`), and it retires a session idle for an hour, exiting once none are left. Don't diagnose a
retired session from `ps`: an attached background session runs as `claude bg-spare`. Sends to one fail with ENOENT.

1. `claude daemon status`. Not running: `claude daemon run --json-path <config dir>/daemon.json --log-file <config
   dir>/daemon.log` as a Bash `run_in_background: true` command (`<config dir>`: your `CLAUDE_CONFIG_DIR`, else
   `~/.claude`).
2. Wake a retired one: `claude --bg --resume <full id> '<task key>: a message follows; act only on what it says'`; it
   wakes the same id and is reachable at once. A short id here can start a copy that never runs the prompt.
   `claude attach` also works.
3. `SendMessage` it the relay or short note. Not for a new task: that skips steps 2-3 (resuming.md, Reviving a retired
   session).

**`claude stop` fails on an asleep background session** with "couldn't confirm <id> was stopped — the background
service may be restarting", and retrying doesn't help: wake it with the closing note, as resuming.md says.

## Permission prompts and trust

- The pane's Allow this call works only in a session run from the CLI's terminal UI, in its main thread. No button
  for a session run by `claude -p`, the SDK or an app session ([claude-desktop.md](claude-desktop.md)), nor for
  `AskUserQuestion` or a plan approval: open its attach tab with `swarm session open view [--account DIR] "<name>
  attach" <root> -- claude attach <id8>` (`--account DIR` when its attach command starts `CLAUDE_CONFIG_DIR=DIR`, as
  the pane's Open builds it), or hand the user the `claude attach` command.
- Resuming one after a stop, with a workaround: `claude --bg --resume <id> '<note>'` (`swarm session send` runs it).
- **Trust**: if `claude --bg` fails with "Workspace not trusted", that directory isn't trusted yet: ask the user to run
  `claude` there once under your account (with your `CLAUDE_CONFIG_DIR=DIR` prefix when it isn't the default) and
  accept the trust prompt, then retry.

## Accounts

The CLI's side of [features/accounts.md](../features/accounts.md):

- An account is a `CLAUDE_CONFIG_DIR`, with its own background daemon and `claude agents` list; the accounts asked are
  `~/.claude` and every `~/.claude-*` whose `projects/` is the same directory as yours. A command that reaches another
  account's session starts with its prefix: `CLAUDE_CONFIG_DIR=DIR claude`, or `env -u CLAUDE_CONFIG_DIR claude` for
  `~/.claude`. A feature approval's checks ask those with a `projects/` of their own too, when yours is `~/.claude` or
  a `~/.claude-*`.
- `claude --bg` and `--resume` run from your Bash tool inherit your `CLAUDE_CONFIG_DIR`: don't set or unset it.
  "Workspace not trusted": Permission prompts and trust, above.
- `retro.py` reads `$CLAUDE_CONFIG_DIR`, `~/.claude` and every `~/.claude-*`, whether or not it shares `projects/`.
  A cron line for another account sets `CLAUDE_CONFIG_DIR=DIR` before `retro-run`.
- `claude agents`, `attach`, `logs`, `stop` and `ListAgents` see only your account's sessions, and `SendMessage` by
  name or id reaches only those; `claude logs` on one stopped under another account says `No job matching`.
- A live session's socket is `/tmp/cc-socks/<pid>.sock`; `SendMessage` to `uds:<that path>` reaches it.
- A review inbox line names its account by config dir: "Review inbox (`~/.claude`): <url>", "Review inbox
  (`~/.claude-work`): <url>"; a session with `CLAUDE_CONFIG_DIR` unset is `~/.claude`'s. The comment watch is
  `ArtifactComments` `watch` on the page's URL (load only that tool's schema).

## Remote Control

The CLI's side of [features/remote.md](../features/remote.md):

- With `features.remote` on, `swarm coord start` and `swarm coord successor`'s terminal command run `claude --remote-control -n NAME
  'Act as a coordinator'`. By hand: that command, or `/remote-control` in a running session. The session's name
  titles it on claude.ai.
- The remote listing is `ListAgents` (not `claude agents`): it lists your account's Remote Control sessions on other
  machines; `SendMessage` by name reaches them through Anthropic's servers. Rename a clashing coordinator there with `/rename`.
- Settings (Claude Code's, any settings file; `session-init --check` reads the project's, yours and the managed ones):
  - `crossSessionInbound`: `accept` or unset delivers a message from your other computers; `hold` and `refuse` (and
    an unrecognized value, which holds) keep it out.
  - `disableRemoteControl: true` turns Remote Control off, so coordinators start without it.
  - `isolatePeerMachines: true` makes each `SendMessage` to another computer ask first. A `true` in any file wins.

## App sessions

None here: the CLI has no app sessions, so every task is a `claude --bg` session with a status row, and config
`start.sidebar` changes nothing.

## Handover

As [handover.md](../skills/orchestrating-sessions/handover.md) says: `swarm coord successor` opens the interactive command under
What the status reads here through the terminal module (with `--account DIR`, under that account), and your
terminal closes once you are idle.

## Succeeding

As [successor.md](../skills/orchestrating-sessions/successor.md) says: `swarm coord await name` closes the old coordinator's tab,
or only its split when the tab has others.

## Install and update

From the public marketplace:

```
claude plugin marketplace add hiverness/session-orchestration
claude plugin install session-orchestration@session-orchestration
```

Updating an install from before project-memory split off: `claude plugin install project-memory@session-orchestration`
too if `swarm init --check` says it isn't installed (until then, background sessions have no guards).

To update (auto-update is off by default for third-party marketplaces — enable it in `/plugin` → **Marketplaces** →
`session-orchestration`, or run):

```
claude plugin marketplace update session-orchestration
claude plugin update session-orchestration@session-orchestration
claude plugin update project-memory@session-orchestration
```

The first refreshes the marketplace from its source, the others install the newest version it lists;
`claude plugin list` shows the installed one. Check the module after install: run `/reload-plugins`, then ask for
the coordinator pane, or look for the `session-orchestration` tools in `/mcp`. `reload_plugins` runs
`/reload-plugins` when its turn ends; a failed reload ends the turn with `Reloading plugins failed`.
