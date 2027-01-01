# session-orchestration

Run several coding-agent sessions in parallel, one per task, with one **coordinator** session that keeps track of
them: it starts task sessions, passes on your answers, and shows what each one is doing and waiting on. Task
sessions reply to it in short, structured status reports, so its context stays small.

What you get:
- a reply protocol for sessions that receive cross-session messages, put in their context by a hook as a short card
  and enforced by hooks, with a `reply` tool that finds the project's live coordinator;
- a playbook for the coordinator, with a status command (`swarm`) and a pane beside the chat: tasks,
  their sessions, PRs and pending decisions, and approvals as buttons;
- a hook that lets a PR merge or a comment post through only with your approval (see [Hooks](#hooks));
- through [project-memory](../project-memory/README.md), installed with it: project memory read by every session,
  a `/graduate` pass into the docs, project friction cases, deferred tasks, reviewed skill drafts, and guards that
  keep background sessions from stalling on a prompt nobody can answer;
- optional: a review inbox for proposed PR comments, a `retro` skill that measures how efficiently the sessions work, and a `research` skill that answers a question from outside sources and scans similar tools for ideas (`/research other-tools`; web searches with no personal details).

**GitHub works out of the box** (tracker `github`, `gh`). Jira, Bitbucket and Forgejo need your own adapter and CLI
(`skills/orchestrating-sessions/status-reference.md`, the adapter contract): with tracker `jira`, the adapter setup
writes knows task keys but not ticket status (the GitHub adapter when the code is on GitHub: PRs and CI; else a stub). CLI names in the docs, such as `jiradc-cli`,
`bitbucketdc-cli` and `forgejo-cli`, are examples of what such a CLI is called, not packages this plugin ships or
installs; the review inbox posts only through the command you set in `BITBUCKETDC` or `FORGEJO`, or on GitHub through
`REVIEW_INBOX_GH` (default your installed `gh`).

## Requirements

- bash, `jq`, `git`, `python3`; macOS or Linux (Windows through WSL);
- `gh`, signed in, if your tasks are GitHub issues and PRs;
- for the coordinator pane and the `reply`, `ask_approval` and `hand_command` tools: a host that loads the plugin's
  module (the Module capability in [interfaces/](interfaces/README.md); your host's doc says how to check it).
  Without it you lose the pane (the board, approvals as buttons, the Run box for handed commands) and those tools;
  the status command, the skills and the shell hooks still work: the coordinator asks in plain text, workers reply
  with the host's message call.

### Hosts

The coordinator runs in each host [interfaces/](interfaces/README.md) has a doc for, which says what that host needs
and changes: what to install beside it, how tasks start and show, how a handover goes. `swarm coord start` names
the docs of the host it runs in.

## Install and update

Your host's doc in [interfaces/](interfaces/README.md) gives the commands. Installing this plugin installs
[project-memory](../project-memory/README.md) too (a dependency); for memory, `/graduate` and the background guards
without a coordinator, install only `project-memory@session-orchestration`.

Third-party marketplaces do not auto-update by default: enable auto-update in your host's marketplace settings or
update by hand (your host doc's Install and update gives the commands).

Each change lands on `main` as a commit titled `session-orchestration <version>: <what changed>` with a
`session-orchestration--v<version>` tag. Weekly user-facing summaries live in [CHANGELOG.md](../../CHANGELOG.md).

A running session keeps the hooks and tools it started with until its plugins reload: ask the coordinator to reload
(it calls `reload_plugins`, and messages a worker to do the same). Where the reload fails or can't run in that
session, only a new session has the new version: ask the coordinator to hand over to a successor.

## Start

In a project folder, start a session and say *coordinate this project*. Setup reads the folder, its repos and
remotes (no tracker call) and asks, in one round, with what it detected preselected:

1. **Tracker**: `none` (a task is a short name), `github` (issues and PRs through `gh`) or `jira` (keys only, see
   above).
2. **Approvals**: may a coordinator's message stand in for yours in task sessions? Default yes.
3. **Purpose**: one line on what this project's coordinator is for, so other coordinators can route to it. Default
   none.
4. **Transcripts**: keep them 400 days instead of the host's 30, for the retro and project memory? Default yes.

The terminal isn't asked: setup detects one the plugin can open tabs in (otherwise commands are printed for you to
copy). On your yes it writes a small adapter for your tracker, `.claude/coordination.local.json` and a short section
(its heading and the Reserved list) in `CLAUDE.local.md` (or `CLAUDE.md`, or the `AGENTS.md` it imports, when that isn't tracked), all kept out of
git; the rest of the coordination lines are added at session start (`hooks/section.sh`). The replies, project memory, handoff file
and briefs go in the project's state folder, `~/.local/state/session-orchestration/projects/<project path, encoded>/`,
outside the checkout; a project set up before that moves them there with `swarm init --write --move`.
Then the session is your coordinator:
ask it to start a task (`work on #12: …`), what's going on, or to pass on an answer.

## Solo or shared

**Solo** (the default): nothing setup writes is visible to anyone else. Each person who uses the plugin on a
project runs their own coordinator.

**Shared**: a repo's owner can commit `.claude/coordination/` (`swarm init --write --shared` commits the
repo's tracker settings and a `merge=union` line for team memory in a worktree of its own, for one team PR the user
approves; personal files stay out of git): the repo's tracker settings, team memory (lines a session tags `[team]`,
carried by the coordinator's prune in one team PR per prune), and optionally a shared adapter or terminal modules. Each collaborator's setup reads
it; committed code runs on a person's machine only after they've reviewed it and recorded its hash, and again after
every change. Delegation, accounts, terminal and personal memory always stay per person.

## Hooks

Installing the plugin adds these to every session, in every project:

- **Approval gate** (`hooks/approved-action.sh`, its header lists each command): a PR merge, review or comment post,
  a PR or issue opened (`gh stack submit` or `link` too, for every branch of the stack; unless `approvals.pr_create` lets a PR through), and an issue or Jira comment (gh and the
  Bitbucket, Forgejo and Jira CLIs named above), a Teams or mail send, and a
  `swarm link send` to another person's coordinator need your approval, relayed by the coordinator or granted to that
  session by your Yes on its pane (a link send: your Yes on the pane); without it an interactive session asks you and a background one is denied. A PR edited or reverted (unless
  `approvals.pr_create`, which never covers an apply session's) or closed with a comment asks or is denied too, but no relay or grant covers it: a background session hands you the command. So is a call it can't
  name as one action (a writing `gh api` call, but an inline PR comment, which is a post; msgraph calendar, mail rule and file grant writes; a `gh stack` verb but view, push, sync, rebase, submit, link and branch moves: `merge` lands a whole stack; a `gh release` or `gh workflow` verb that isn't a read, and `gh run rerun`), and a read-only gh call
  that could run code: `--web` or `gh browse`, `gh config set`, a variable set in its command (`PATH=…`, `export`),
  git config set beside it (`git -c`, `--config-env`, `git config`, a `GIT_*` variable: an alias or pager can run gh),
  or its output piped into anything but a plain filter (`jq`, `grep`, `head`, …; a command where gh is only a word,
  such as a grep pattern, may pipe into xargs and one of those). It acts only on
  coordinated work: a project setup has written files for (an adapter, `.claude/coordination.local.json` or
  `.claude/coordination/`, in the folder or one above), or a session a coordinator started or messaged. Elsewhere,
  one-shot and background runs included, those commands run as without the plugin.
- **Context watch** (`hooks/context-watch.sh`): asks a task or coordinator session to hand off before it compacts;
  a session that isn't coordinated gets nothing. After each compaction a coordinator is told to invoke its skill again
  and re-read its Start context and the plugin docs it had read.
- **Docs at their event** (`hooks/doc-inject.sh`): sends the rules a prompt calls for with it, once per context:
  worker.md's Approvals with a relayed approval, pane.md with a pane prompt, relaying.md's Answers with an approval
  pane answer. The approval gate does the same on a denied post, merge or create: worker.md's Posting and merging.
- **Start context** (`hooks/start-inject.sh`): at a coordinator's first prompt (first line with text, past leading `<system-reminder>` blocks, starting `Act as a coordinator` case-insensitively with optional `Please`, Ukrainian openings under `ui.language` `uk`, or config `start.phrases`; or a successor's `You succeed "NAME" (ID8).`), runs
  `swarm coord start` and puts its output and the project memory in the session's context, so its Start doesn't
  run and wait for them itself; a successor's carries its coordinator role, the successor step and successor.md too. It is injected in four parts. The first prompt waits for it (up to about 90 seconds; a slower run goes on, and
  the coordinator waits for it). A sub-coordinator's first prompt (`Coordinate KEY: …`) gets a one-line pointer.
- **Coordinator guard** (`hooks/coordinator-guard.sh`): in a coordinator session only, refuses a Bash command that
  starts with `cd`, and an edit of a project file outside `.claude/`, the replies folder, the handoff file and the
  project memory: those belong to a task session. On a host with app sessions ([interfaces/](interfaces/README.md))
  it also refuses an app-session start by the coordinator or any of its subagents for anything but its successor,
  unless config `start.sidebar` is `true`, and in a task session every session start or hand-off but one you start
  from a card yourself: a task that needs another session says so in its report. In every session it guards the person config files (`.claude/coordination.local.json`,
  `~/.config/session-orchestration/config.json`), which hold your approvals: an edit of either, or a Bash command that
  writes one, asks you in a session you attend and is refused in a background one, so no session grants itself an
  approval.
- **Live app guard** (`hooks/live-app-guard.sh`): in a session the coordinator app started (`SO_APP_PORT`, the app's
  port), refuses a browser tool call that names the live app's address and names the app's fake instead. Only the app's
  one-time read-only login URL passes, in Playwright. It guards against mistakes: a click in a tab already open on the
  live app gets past it.
- **Local history** (`skills/orchestrating-sessions/history-git`, Stop): when a turn ends, commits what changed in the
  project's state folder, replies folder, handoff files and the folders in config `history.dirs`, one commit per repo named after
  the session. A folder's git dir sits outside it, unless the folder (or its parent) is the top of a repo with no
  remote, which is adopted with its history (so it replaces a hand-made auto-commit hook); a folder inside another
  is committed only to the outer repo, unless a repo of its own lies between them; a folder git tracks (the team
  folder; one tracked file is enough) is skipped. Never pushed, files over 1 MB left out. `swarm pending git replies|handoff` reads it.
  A project with none of them configured gets nothing.
- **Reply due** (`hooks/reply-due.sh`, Stop): holds each turn end of a background keyed task or chunk session that
  hasn't reported yet (no `reply` call), asking it to send its report (done, blocked, or the decision it waits on) or,
  when it waits on a background task, to end the turn again. Once it has reported, and in any other session, nothing.
- **Coordination section** (`hooks/section.sh`): puts the project's coordination lines (what `swarm
  --section` prints) in a coordinated session's context once per context: at its first prompt or first message, and
  again after a clear, resume or compaction. A plain session gets none.
- **Blocked prompts** (`hooks/blocked.sh`): records what a session's permission prompt or notice waits on, its
  auto-mode denials and who interrupted a turn, so the coordinator sees them without attaching. In a CLI session's
  main thread it holds a permission prompt for up to 30 minutes, waiting for your Allow on the pane, which answers it.
- **Handoff history** (`skills/orchestrating-sessions/pending hook`, after each edit or command): when the coordinator
  handoff file changed, appends each new entry's line to its history and archives each entry gone from it. A new entry
  that waits on you but starts with another project's name gets the session a note to send it to that project.

Which host event runs each one: your host doc's Events table ([interfaces/](interfaces/README.md)).

The background-session guards (no question box, plan mode or stray host worktree in a background session; a compound
Bash command split instead of raising a prompt) come with [project-memory](../project-memory/README.md), which this
plugin depends on.

## More

- `skills/setting-up-coordination/SKILL.md`: setup, the config keys, shared mode.
- `skills/orchestrating-sessions/SKILL.md`: the coordinator's playbook, with `asking.md`, `relaying.md`, `resuming.md`,
  `starting.md`, `sessions.md`, `handover.md`, `successor.md`, `plans.md`, `pane.md`, `memory-rules.md`, `feedback.md`, `subcoordinator.md` and `review-inbox.md` beside it, each read when its event comes up; `worker.md`: the rules
  for a session that receives messages (`hooks/reply-card.txt` is its short form); `status-reference.md`: the status
  command, the adapter contract, writing your own terminal module.
- `features/`, `terminals/` and `messages/`: one doc per optional feature, terminal module and messages module, each
  named by `swarm coord start` when it's on; `interfaces/`: one doc per host (the contract in its README), the
  one your session runs on always named.
- `skills/retro/SKILL.md` and `skills/research/SKILL.md`: the retro run and the research run.
- `skills/choosing-model-effort/SKILL.md`: sizing work into a `plan.models` kind, for a session start, a subagent or
  a retro. Typed only (`disable-model-invocation`): sessions read it through the links that name it.
- Tests: every `*.test.sh` prints `ok`.
