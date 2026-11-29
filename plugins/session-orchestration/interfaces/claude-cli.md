# Interface: claude-cli

> **Start**: here a worker starts with `claude --bg` (what `--launch` runs; `--kind`'s flags go on it), a session is
> messaged with `SendMessage` (its name, or a `uds:` address), listed with `claude agents`, watched with
> `claude attach` or `claude logs`, a deferred tool loads with `ToolSearch`, and a wait runs with Bash's
> `run_in_background` (TaskStop ends it).
> **Read when**: a verb's call fails or isn't there (no `claude` on PATH, a plugin tool missing, the background
> service off, a `claude stop` that can't confirm, "Workspace not trusted"), you resume a session by hand, or you need
> the call or hook behind a verb or event of [interfaces/README.md](README.md).

The Claude Code CLI, and the engine under the hosts built on it ([claude-desktop.md](claude-desktop.md) extends this
doc). Every session gets its `interface claude-cli:` line.

## Capabilities

All of [README.md](README.md#capabilities)'s but app sessions:

- **Module**: loads where Claude Code runs a plugin's hooks module (`hooks/register.tsx`, early access): after
  `/reload-plugins`, `/mcp` lists the `session-orchestration` tools.
- **Hooks**: every event below.
- **Background sessions**: `claude --bg`, listed by `claude agents` as `background`; an interactive session shows
  there too, as `interactive`.
- **Messages**: `SendMessage`, by a session's name or its `uds:` address.
- **Tabs**: through the configured terminal module (`terminals/`); `plain` copies the command instead.
- **Approvals**: the approval hook runs before each Bash command, so `approvals.delegate` holds as configured.

## Verbs

| Verb | Call here |
|------|-----------|
| Start a worker | `claude --bg -n NAME --model M --effort E 'PROMPT'` (`--launch` runs it, with `--kind`'s flags) |
| Message a session | `SendMessage` to its name, or to `uds:…` (`session-status --address`) for one under another account |
| Wake a session | `SendMessage`; a closed one: `claude --bg --resume ID 'TEXT'` (`--send-when-idle` runs it) |
| Stop a session | `claude stop ID` under its account (`--stop` runs it) |
| List sessions | `claude agents --json`, `--all` for retired ones too, once per account |
| Watch a session | `claude attach ID` (answers its prompts too), `claude logs ID` |
| Rename yourself | `name_session`, which runs `/rename` when the turn ends |
| Ask the user | `ask_approval`; never `AskUserQuestion` or plan mode in a background session |
| Hand the user a command | `hand_command`, and the `! <command>` line, which runs it in the session |
| Reload | `reload_plugins`, which runs `/reload-plugins` when the turn ends |
| Run in the background | Bash with `run_in_background`; TaskStop ends it |
| Load a tool | `ToolSearch` (`select:NAME` loads one by name) |
| Hand over | `claude --model M --effort E -n NAME-next 'Act as a coordinator. You succeed …'`, interactive, which `--successor` opens |

## Events

| Event of the contract | Hook event (`hooks/hooks.json`) |
|-----------------------|---------------------------------|
| A session's first prompt; each prompt | `UserPromptSubmit` (`start-inject.sh` in three parts, `context-watch.sh`) |
| Each tool call | `PostToolUse` on every tool (`context-watch.sh`) |
| Before a Bash command | `PreToolUse` on Bash (`approved-action.sh`) |
| Before a session start, an edit or a message | `PreToolUse` on Bash, the edit tools, `SendMessage`, `reply` and the app's session starts (`coordinator-guard.sh`) |
| A permission prompt, a notice, a denial | `PermissionRequest`, `Notification` (permission_prompt, agent_needs_input, elicitation_dialog), `PermissionDenied` (`blocked.sh`) |
| After an edit or a Bash command | `PostToolUse` on the edit tools and Bash (`pending hook`) |
| Turn end | `Stop` (`history-git commit`) |
| A resumed or compacted session's start | `SessionStart` on compact and resume (`context-watch.sh`) |

project-memory adds its background guards: `PreToolUse` on `AskUserQuestion`, `EnterPlanMode` and `EnterWorktree`
(`no-question-box.sh`), and `PermissionRequest` on Bash (`bg-compound.sh`).

## What the status reads here

- Each account is a config dir, picked by `CLAUDE_CONFIG_DIR` (`~/.claude` when unset); a session's command
  prefix (`CLAUDE_CONFIG_DIR=DIR claude`) reaches it under its own account.
- A transcript is `<config dir>/projects/<the folder, as a dashed path>/<session id>.jsonl`.
- `--compact ID` stops an idle background session and resumes it with `/compact` as its prompt.
- The caller's own id is `CLAUDE_CODE_SESSION_ID` (`--self`, `--prev-name`, `--approvals`, `--relay`); each live
  session's state is `<config dir>/sessions/*.json` (the watcher's tick, the history commits' names).
- The plugin's installed copy is under `<config dir>/plugins/cache/session-orchestration/session-orchestration/<version>/`.
- A session's compact window: `CLAUDE_CODE_AUTO_COMPACT_WINDOW`, else `autoCompactWindow` in the project's
  `.claude/settings.local.json`, its `.claude/settings.json`, then the user's `settings.json`.
- The start lines `--kind`, `--launch` and `--plan --next` print or run are `claude --bg -n NAME --model M
  --effort E …`; every kind but `coordinator` adds `--disallowedTools=…` (lib.sh `denied_tools`): `AskUserQuestion`,
  `ScheduleWakeup`, `Agent` except for `research` and `review`, and `EnterWorktree` where the project root has
  `.worktrees/`. The `=` form keeps the list from taking the brief that follows as one more tool. `--handover`'s
  successor line adds none.
- `--successor`'s command is `claude --model M --effort E [--remote-control] -n NAME-next 'Act as a coordinator. You
  succeed …'`; `standup-summary` runs `claude -p --model haiku` with no tools.
- The pane's Attach runs `claude attach ID`, Logs `claude logs ID`, each under the session's account.

## Resuming

The calls behind [resuming.md](../skills/orchestrating-sessions/resuming.md)'s table, from the project root:

- A stopped session: `claude attach <id>` (its conversation is kept).
- A closed one by hand: `claude --bg --resume <session-id> '<task>'` (single quotes). **Check `claude agents --json`
  first**: resuming a session that still runs starts a duplicate under a new id. `--send-when-idle` checks for you.
- Only when the old context is really needed: `claude --bg --resume <id> --autocompact 200000 '<note>'`.
- If the user's default mode is plan, add `--permission-mode default` on `--resume` too.
- A leftover the watcher didn't stop: `claude stop <id>` on the user's go (`session-status --stop` runs it).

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
3. `SendMessage` it the message you meant to send.

**`claude stop` fails on an asleep background session** with "couldn't confirm <id> was stopped — the background
service may be restarting", and retrying doesn't help: wake it with the closing note, as resuming.md says.

## Permission prompts and trust

- The pane's Allow this call works only in a session run from the CLI's terminal UI, in its main thread. No button
  for a session run by `claude -p`, the SDK or an app session ([claude-desktop.md](claude-desktop.md)), nor for
  `AskUserQuestion` or a plan approval: open its attach tab with `session-status --open view [--account DIR] "<name>
  attach" <root> -- claude attach <id8>` (`--account DIR` when its attach command starts `CLAUDE_CONFIG_DIR=DIR`, as
  the pane's Attach in tab builds it), or hand the user the `claude attach` command.
- Resuming one after a stop, with a workaround: `claude --bg --resume <id> '<note>'` (`--send-when-idle` runs it).
- **Trust**: if `claude --bg` fails with "Workspace not trusted", that directory isn't trusted yet: ask the user to run
  `claude` there once and accept the trust prompt, then retry.
