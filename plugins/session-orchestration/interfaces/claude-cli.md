# Interface: claude-cli

> **Start**: here a worker starts with `claude --bg` (what `--launch` runs; `--kind`'s flags go on it), a session is
> messaged with `SendMessage` (its name, or a `uds:` address), listed with `claude agents`, watched with
> `claude attach` or `claude logs`, a deferred tool loads with `ToolSearch`, and a wait runs with Bash's
> `run_in_background` (TaskStop ends it).
> **Read when**: a verb's call fails or isn't there (no `claude` on PATH, a plugin tool missing), or you need the
> call or hook behind a verb or event of [interfaces/README.md](README.md).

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
