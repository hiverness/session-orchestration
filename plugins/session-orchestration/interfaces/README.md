# Interfaces: the hosts a session runs in

The core docs (the skills, `features/`, `messages/`, `terminals/` and the plugin README) say what to do in verbs:
start a worker, message a session, hand over. A host's doc here says how each is done where the session runs, which
events its hooks fire on, and what it lacks. `hooks/` is the wiring of the Claude Code hosts' events, so its text (the
reply card among it) names their calls, as the docs here do.

## Which doc is yours

`swarm coord start` (and `swarm init --check`) prints an `interface <host>:` line for each host doc
that applies, built from the doc's header the way the terminal line is: its Start step always on, its Read when
naming the events that send you into it.

| Host | Doc | Line printed when |
|------|-----|-------------------|
| Claude Code CLI | [claude-cli.md](claude-cli.md) | always |
| Claude Code Desktop | [claude-desktop.md](claude-desktop.md): extends claude-cli.md, which holds except where it says | `CLAUDE_CODE_ENTRYPOINT` starts `claude-desktop` (`claude-desktop`, `claude-desktop-3p`) |
| The coordinator app | [app.md](app.md): extends claude-cli.md, which holds except where it says | `SO_HOST` is `app` (the app sets it in each session's environment) |

## Verbs

What the core docs ask for, the plugin call that does it, what the host must give for it, and what happens without.
The plugin's own tools (`reply`, `hand_command`, `ask_approval`, `open_pane`, `name_session`, `reload_plugins`) are
verbs of this contract: the core docs name them, and each host doc says whether its host loads them.

| Verb | Plugin call | What the host must give | Without it, or when it fails |
|------|-------------|-------------------------|-------------------------------|
| Start a worker | `swarm session launch NAME --kind KIND …` (`swarm model pick` alone prints the flags) | a background session started with a name, model, effort and first prompt, in the status's listing until it ends | `didn't start: …` (exit 1), or exit 2 or 3 with nothing started ([starting.md](../skills/orchestrating-sessions/starting.md)) |
| Message a session | a worker: `reply`; the coordinator: the host's message call, by name or `uds:` address (`swarm session address`) | delivery into the session's next turn, marked as from another session | the call errs: look the session up in the status; asleep or closed: wake it |
| Wake a session | message it; a closed one: `swarm session send ID TEXT` (resumes it) | a resume of a closed session by its id | a resume refused over 200K tokens: `swarm session handover` |
| Stop a session | `swarm session stop ID` | a stop by id that ends its process | it says why (not listed, mid-turn, the stop failed) |
| List sessions | `swarm` | a listing of each session's id, name, state and folder, per account | a failed listing is said so, never read as "not listed" |
| Watch a session | `swarm session open view\|split`, `swarm session peek ID`, the pane's Attach and Open | an attach and a log command for a session id | no terminal module: the command is copied, for the user to run |
| Rename yourself | `name_session` | a title the listing shows, set from inside the session | no plugin tools: the host doc says how |
| Ask the user | `ask_approval` (the pane) | the plugin's pane | ask in plain text; a background session never opens a blocking question box |
| Hand the user a command | `hand_command`, plus a `! <command>` line in chat | a way for the user to run a command in the session | the `! <command>` line alone (not in Desktop: it goes to the model, so paste the command in a terminal) |
| Reload | `reload_plugins` | a plugin reload between turns | only a new session has the new version: hand over |
| Run in the background | the host's background run of a Bash command (a watcher, an `swarm coord await`); stop it before you end | a command that runs on and wakes the session when it exits | no wait: check by hand on each turn |
| Load a tool | the host's tool search | deferred tools loaded by name | the tool is missing: its fallback in the doc that names it |
| Hand over | `swarm session handover`, `swarm coord successor` (both refuse in the coordinator app, which does its own) | an interactive successor started in a terminal, or as an app session | nothing opened: hand the user the command it prints |
| Isolate work | `git worktree add`, as the project's CLAUDE.md says | nothing: git does it | — |

## Events

What the hooks run on each event the host fires, and what is lost on a host that doesn't fire it.

| Event | What runs | Without it |
|-------|-----------|------------|
| A session's first prompt | `start-inject.sh`: a coordinator's Start context (`swarm coord start`'s output and the project memory) | the coordinator runs `swarm coord start` and reads the memory itself |
| A coordinated session's first prompt or message, clear, resume or compaction | `section.sh`: a configured project's coordination lines (coordinator, approvals in effect, task names, branches, worktrees, the replies, memory and handoff paths), from config and the state folder, to a coordinated session only (its first prompt classifies as context-watch's do, or it got a message); once per context; on a resume only when none follows its last compaction | the session reads none of them: it runs `swarm config section` itself |
| Each prompt, and each tool call | `context-watch.sh`: the reply card in a coordinated session, and the context mark (the handover ask); `doc-inject.sh`: the doc a relayed approval, a pane prompt or a pane answer calls for, once per context | no card and no mark: the session reads worker.md itself and watches its own context; it reads each doc where a pointer names it |
| Before a Bash command | `approved-action.sh`: the approval gate (a denied post, merge or create carries worker.md's Posting and merging, once per context) | nothing enforces the reserved actions ([Approvals](#approvals)) |
| Before a session start, an edit or a message | `coordinator-guard.sh`: a coordinator edits no project file and starts tasks only by `swarm session launch`; a task starts no session | its refusals are rules the session keeps itself |
| Before a browser tool call | `live-app-guard.sh`: a call naming the live coordinator app's address (`SO_APP_PORT`) is refused, naming its fake | the session keeps its browser off the live app itself |
| A permission prompt, a notice, a denial | `blocked.sh`: what a session waits on, and who stopped its turn, for the status and the pane's Allow this call | a waiting session shows only as idle; a turn the system stopped is caught only when it ended on an API error |
| After an edit or a Bash command | `pending hook`: the handoff file's per-entry history and archive, when it changed, and a note on a new entry that is another project's matter | the handoff file keeps no history of its entries, and nothing notes such an entry |
| Turn end | `history-git commit`: the local history of the state and replies folders; `reply-due.sh`: a background task session that hasn't called `reply` is held to send its report | no local history; a task that ends without a report is found only by the status |
| A resumed or compacted session's start | `context-watch.sh`: the marks reset (a resume may bring another window), the card again after a compaction, a coordinator's pointer back to its skill, Start context and docs, and a chunk compacted mid-chunk writes its handoff and stops | the marks keep the old window's thresholds; a compacted coordinator re-reads only what its summary names |

## Capabilities

What a host has, and what is lost without each. A host doc lists its own.

- **Module**: the plugin's tools and the pane beside the chat (`hooks/register.tsx`). Without it: no pane and no
  plugin tools; the coordinator asks in plain text, and workers reply with the host's message call.
- **Hooks**: the events above.
- **Background sessions**: workers that run without a terminal and show in the host's listing. Without them the
  coordinator can't start a task: the user starts each one.
- **Messages**: one session's text delivered into another's turn. Without them a worker's report waits in the
  coordinator inbox, where `reply` queues it when no coordinator is live.
- **Tabs**: a terminal the plugin can open a view or a successor in (a module in `terminals/`). Without them each
  command is copied for the user to run.
- **App sessions**: sessions the host app itself starts, titles, pins and archives with its own tools, with ids of its
  own; the status lists a worker only as a background session. Where the host has them, `swarm coord successor` prints the
  host's call to start the successor as one, its first prompt saying to run `swarm coord successor started NAME`
  first, and config `start.sidebar` lets a task start as one, outside the status's view.
- **Approvals**: the approval event before each Bash command ([Approvals](#approvals)).

## Approvals

The reserved actions (a merge, a post under the user's name, a release) run only once the approval hook passes them,
before each Bash command. A host without that event enforces nothing, and `approvals.delegate` is on unless the
person file sets it false: its doc says, in its Start line, to set `{"approvals":{"delegate":false}}` there, so a
coordinator's message never stands in for the user's approval.

## Terms

The core docs use these words as any host means them:

- **CLAUDE.md**: the project's instructions file every session reads at its start (`CLAUDE.local.md`: the person's
  own, kept out of git).
- **`.claude/`**: the project's config folder (the coordination config, the adapter, settings).
- **Bash**: the tool a session runs shell commands with.
- **account**: a config dir with its own sign-in and transcripts ([features/accounts.md](../features/accounts.md)).
- **transcript**: a session's record of its turns, one JSON line each, which the status reads.
- **question box**: the host's blocking multiple-choice question to the user.
- **plan mode**: the host's mode in which a session proposes a plan and edits nothing until the user says yes.
- **permission prompt**: the host's ask before a tool call it doesn't allow on its own.

## What the core docs don't name

A host's own words belong in its doc: its commands (`claude …`), its tool and hook event names, its slash commands,
its app's name and tools, its environment variables and config dirs. `docs-lint.py`'s `host` check refuses them in
the plugin's docs outside `interfaces/` and `hooks/` (its `HOST` pattern is the list; `docs-lint-allow.txt` holds the
few kept, each with why). A core doc that needs one branches on a
capability above ("where the host has app sessions") and points here, or to "your host doc's" section by its name in
the Host doc skeleton below, never to one host's doc by file: the `interface` line names that.

## Host doc skeleton

Every host doc has the same header and these sections, in this order. Its header: `# Interface: <host>`, then a
`> **Start**:` and a `> **Read when**:` line (the `interface` line is built from them), then one paragraph: what the
host is, how `session-init` detects it, and which doc it extends, if any. `docs-lint.py`'s `interface` check enforces
this table.

| Section | The question it answers | Core docs that point at it |
|---------|-------------------------|----------------------------|
| Capabilities | For each capability above, in that order: does the host have it, and how? If not, what replaces it? | this README |
| Verbs | For each verb above, under its name: the host's call | this README |
| Events | For each event above, under its name: the host event that runs it, or `not fired:` and what replaces it. Then any other plugin's hooks | this README |
| What the status reads here | The host internals the scripts read: the account dir and its variable, the transcript path, the session's own id, the installed copy's path, the job state, the compact window and where it is read from, the start, successor and by-hand coordinator commands, the Attach and Logs commands | status-reference.md, agent-settings.md, worker.md, plugin-coordinator.md, setup's SKILL.md |
| Resuming | The resume, stop and attach calls behind resuming.md's table | resuming.md |
| Background service | What runs the background sessions, how to start it again, how it fails | resuming.md |
| Permission prompts and trust | Where the pane's Allow this call works and where not, and how the user trusts a folder | resuming.md, accounts.md |
| Accounts | Which dirs are accounts, the prefix that reaches another account's session, its socket, the review inbox line | accounts.md, retro's SKILL.md |
| Remote Control | The remote listing, how to turn it on, the settings that keep other computers out | remote.md |
| App sessions | What app sessions are here, their ids, how the status sees them, what a task started as one lacks | starting.md, status-reference.md |
| Handover | The old coordinator's host steps, and how its session ends | handover.md |
| Succeeding | The successor's host steps | successor.md |
| Install and update | How to install and update, how to check the module loaded, how to reload by hand | this README, sessions.md |

- Every section appears, in this order; any other heading goes under one as `###`. The Verbs and Events tables have
  one row per row above, under its name; Capabilities has one `- **Name**:` bullet per capability.
- A doc that extends another writes `As claude-cli.md.` (or `As claude-cli.md, plus …`) for a section or row that
  holds unchanged; it never leaves one out.
- A capability the host lacks gets `None here:` and what replaces it.
- A core doc points into a host doc only by a section name from this table ("your host doc's Accounts").

## Adding a host

Copy claude-cli.md's headings into `interfaces/<host>.md` and answer each section; `./docs-lint.py` names what's still
missing. Then print its line: in `session-init`'s `--check`, add `docs+=("interface <host>" …)` under the test that
detects the host, beside the others.
