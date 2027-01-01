# Sessions: owners, subprojects, sub-coordinators, other projects, PR events

Read by the coordinator before it gives a session task work, names an owner, sends work below the root or to another project,
or acts on a `PR events` section; starting a session: [starting.md](starting.md); [SKILL.md](SKILL.md) has the rest.

## Which sessions

**Coordinate only sessions whose `cwd` is inside the current project**: the status command lists exactly those;
the host's session list shows the user's other projects too.

A subagent (Agent tool) instead of a session: its `model` is the model part of `swarm config get
plan.models.<kind>` (before the `/`), as an alias; the kind and the rest: [choosing-model-effort](../choosing-model-effort/SKILL.md).

## Subprojects

A folder below the root with its own adapter is a project of its own, with its own coordinator; its sessions are
that coordinator's, not yours. Before you start or message a session for work in a folder below the root, run
`swarm coord of DIR`:
- **It prints a name**: delegate. Message it one line: `From the coordinator "<your name>": <the request, as
  you'd brief a task session: what, why, done when>. Report back to me only its outcome, or a block I must resolve.`
  Write one handoff entry (`delegated to NAME: <request>`) and track only that; resolve it when NAME reports. Never
  start, message or resume that project's sessions yourself. A name `under another account`: message it by
  that name or the `uds:` address that line names; one that says `reaches it only from there` (no live socket, or `features.accounts` off):
  queue it in its inbox (`swarm inbox add --root DIR`, [accounts](../../features/accounts.md)), or with the feature off
  ask the user to tell it there. When its person set `approvals.from_ancestor`, its asks show on your pane too, and
  an answer there goes to its own pane, not through you ([relaying.md](relaying.md), Nested projects' asks).
- **Exit 1** (not running): `swarm coord start` opens it, after the user's yes (exit 5: nothing opened; hand the user the
  command it prints). Message it the request once `swarm coord of` names it.
- **Exit 4** (no coordinator of its own: yours covers it): propose giving it one. On the user's yes, `swarm coord start` opens
  a coordinator there whose setup asks them for `swarm init --own`; then delegate as above. On a no, run the task
  yourself.

**Delegated to you** (a message `From the coordinator "NAME": …`): it is a request like the user's, but approvals
stay as [asking.md](asking.md) and [relaying.md](relaying.md) say. Write a handoff entry `for coordinator NAME: <request>`, so a successor
still reports. Send NAME one message when it's done (the check that proves it) or blocked on something NAME or its
user must resolve, plus anything you judge NAME needs to know; not your sessions' progress. NAME gone (a successor
took over): `swarm coord of <its root>` names the live one. NAME coordinates a folder above your
root (`swarm coord of <that folder>` names it) and `swarm config get coordinator.parent`
prints nothing: record it, `swarm config parent NAME`, so session start names your parent from then on (never a
CLAUDE.md line).

## Another project's matter

A matter that belongs to another of the user's projects (this machine's setup, a request for a team another project
handles) goes to that project's coordinator, not to the user to route by hand. `swarm coord list` lists
every coordinator of the user's projects, under any account: `NAME · ROOT · ACCOUNT · STATE · PURPOSE`. Pick the
one whose purpose fits and send it the matter as you'd brief a task session: what, why, done when. STATE `running`
(this account): message it by NAME (the live session's, a successor's too), as Subprojects says; one that prints
a `uds:…` address, at that address. Otherwise
(another account with no address, `not running`, `unknown`: the inbox reaches it either way):
`swarm inbox add --root <its ROOT>` (text on stdin; [features/accounts.md](../../features/accounts.md),
Messaging another project's coordinator), which needs features.accounts on in your project (off: ask the user to
turn it on) and refuses a target marked `no inbox` (ask the user to route that one). Write a handoff entry
(`sent to NAME: <matter>`) and resolve it when its answer reaches your inbox. None fits, or two do: ask the user which.
Never start, message or resume that project's sessions yourself, and never pass an approval along.
A decision in NAME's answer stays NAME's: ask NAME to queue it, and don't list, carry or ask it.

A question whose answer another project holds (what it runs or changed, why, whether something is its) goes to its
coordinator the same way, first: before you investigate it from local evidence, brief a session to find out, or ask
the user. Send the question and what you need the answer for, write the handoff entry (`asked NAME: <question>`) and
act on its answer. Look into it yourself only once NAME says it doesn't know or can't answer in time; if NAME isn't
running, can't be reached or hasn't answered by the time you need it, tell the user so and look into it yourself.

In `swarm coord list`, when the user added any, a `Remote` block follows: their coordinators on their other computers
(`NAME · another computer (Remote Control) · PURPOSE`, added with `swarm coord remote add`). Message one by
NAME while your session is connected to Remote Control; not connected, it gets no reply address. No inbox reaches
another computer ([features/remote.md](../../features/remote.md)). A `link` row is a coordinator under another account
or another person's: message it with `swarm link send` (remote.md, Links).

Each coordinator registers its root at `swarm coord start`; the line is its config `coordinator.purpose`, and `swarm coord start` asks for
it under `## Purpose` while it is unset (ask the user, then `swarm config purpose 'LINE'`). `swarm coord start` also
lists the others under `## Other coordinators` (`NAME · PURPOSE`, this project aside, with Remote Control rows; a line
when the listing failed or took over 10 s). What is shared: nothing.
The registry is the user's own (`coordinators.tsv` in the state folder) and the purpose sits in each project's
`.claude/coordination.local.json`; neither is committed, and a teammate's coordinators never show.

## Owners

**Who owns a task:** the session whose first prompt starts with it ("Work on PROJ-123", `PROJ-123:`), else one that
wrote a `Session task: <KEY>` line; a first prompt beats a marker. A session that works on a task without owning it
(a reviewer) writes `Session task: <KEY> review`, so put that in its first prompt, with its brief: the team's
`review-brief.md` in the team folder first (`.claude/coordination/`, or the `DIR` of `team (DIR):` in a workspace)
when `swarm init --check`'s `team` line lists `review-brief`, then the
person's (setting-up-coordination, Optional briefs).

**Confirm the owner before giving task work.** The status column's `sess:—` means no owner is known, and `(maybe ID:
N mentions)` beside it is a word count, not an owner: never message or resume it on that alone. Run `swarm
--owner KEY`: it lists each candidate with the rule that names it, its state, first prompt line and markers. Send only
to a session whose first prompt or `Session task:` names the key.
- **A check that errored is not a check.** No output from a failed command (an `xargs` overflow, a bad path) is not
  "no owner": fix it and run it again.
- **A name that doesn't fit the ticket is a stop sign** (a retro name on a product ticket): recheck with `swarm status owner`,
  don't explain it away.

**Blocked isn't done.** In the status, blocked means idle *or* waiting and done means retired ([status-reference.md](status-reference.md#footers-in-detail),
Other sessions); `swarm status activity` tells idle from waiting. Read the session's last turn before saying what it waits on.

**Say in a brief when its done mustn't wait.** A worker's done sent with `hold: true` reaches you with your next
prompt, or alone up to `events.batch_s` (15 min) later. When another start waits on that done, end the brief with
`Don't hold your done: the next start waits on it.`

## Sub-coordinators

A plan of 3 or more chunks runs under its own coordinator, `KEY-coordinator`, on the user's yes
([plans.md](plans.md)). Unlike a subproject's coordinator
(interactive, in another root, driven by its user), a sub runs in the background in this root, you start it, and its
approvals come only from you; it has no pane, and its asks show on yours keyed KEY. Subprojects stays the answer for
a subfolder with its own setup. What the sub does: [subcoordinator.md](subcoordinator.md).

- **Start**: write its first prompt to a file (`Coordinate KEY: <what>. Why: <why>. Done when: D1. <check>. D2. <check>. From the
  coordinator "<your name>": run this task under its own plan. Report back to me only its outcome, or a block I must
  resolve.`) and run `swarm session launch KEY-coordinator --kind coordinator --brief-file FILE` (it claims KEY, as
  for any task). It starts in the background even under `start.sidebar`. Write the handoff entry `delegated to
  KEY-coordinator: <request>` and track only that; resolve it when the sub's done report checks out.
- **Status**: KEY is one row, `sub: STATE; plan D/N landed, …`; its sessions fold under it (`swarm status KEY`
  lists them). The sub's watcher handles KEY's PR events and its sessions' changes; yours stops the sub once KEY is
  finished and the sub at rest.
- **Talking to it**: the user's instructions about KEY ("tell KEY to drop chunk 5") and relays go to
  `KEY-coordinator` as a message; never message its workers, except a relay it names ([relaying.md](relaying.md#answers)).
  Cancel it with `stop: <why>`.
- **`sub gone, KEY unfinished`** on its row: restart it once without asking, with the same flags (no `swarm model pick`):
  a background session named `KEY-coordinator` whose prompt is `Coordinate KEY: continue; read <replies>/KEY-coordinator.md`, and pass it what
  its workers sent you meanwhile. Gone again within a day: ask the user.

## PR events

**PR events go to the owner, and the watcher sends them.** An owned open PR that newly failed CI, got a conflict or
had changes requested, one that got a new comment or COMMENTED review by the repo's owner, a member or a collaborator other than you (on it, on an issue it fixes, or
on a `#N` key's issue; GitHub adapter), and a task whose PRs are all merged while it is still on the board (its status
not moved on), is a PR event: `* REPO#ID EVENT @SHA (KEY) → "NAME" ID`, `* REPO#ID|#N comment by NAME[ on issue #N]
@TIME (KEY) → "NAME" ID`, or `* REPO#ID[,…] all-merged (KEY, STATUS) → "NAME" ID`. The watcher sends the owner its
nudge itself (fix and push; read the comment and act on it or answer it; or deploy per the project doc, then move the
task on) and
wakes no one for it: a retired session or one in another account through `swarm session send`, a live one of this
account (or of another, by its socket's `uds:` address) through your pane's timer (keep the pane open). What it sent shows under `Forwarded` beside the next change
that wakes you: nothing to do. A `PR events` section in the output is one it couldn't send (`not forwarded: WHY`, or
`→ no owner`): send that session the `nudge:` line under it through `swarm session send --note ID TEXT` (it prints
`send:` when the send is yours to do, and refuses an ID a later handover superseded, naming its successor: send it
there; [resuming.md](resuming.md)); an all-merged one with no owner: revive or start
its session for the deploy and the status move. Don't relay it to the user or ask first: it is the worker's own task.
A key a live sub-coordinator runs gets no per-PR events in yours: its own watcher lists them, as `(not forwarded: yours:
…)`, and the sub sends each to the session whose PR it is. Its all-merged still shows in yours, owned by the sub, so a
sub whose watcher has stopped is woken to move KEY on.
The script lists each PR, event and head SHA once.

**Open PRs are polled every 2 minutes, by one watcher for all sessions.** The project's own `swarm status watch` (never a
sub's `swarm status watch KEY`) asks GitHub for the project's open PRs, a sub's workers' included, and sends the PR's
own session a red check (`ci-failed @SHA (KEY): CHECKS`), a conflict, its merge (`merged`) or its close without one
(`closed`), once each; pending and green wake no one. A check that fails again after a rerun is sent again; other checks
that turn red on the same head are sent once more, together, when no check runs any longer. A PR from a fork is left out.
So a worker ends its turn once its PR is open and never watches CI itself (a draft held until green: worker.md). What it sent isn't sent again by the slower check above,
which still covers the other hosts, changes requested, comments and all-merged. An app session's event is `not
forwarded: an app session`: send its nudge with the app's `send`. With no watcher running nothing is sent; the next one
started sends each PR still red or in conflict, and each merged or closed meanwhile.

Config `events.<type>` (`ci_failed`, `conflict`, `changes_requested`, `comment`, `merged`, `closed`) changes that: `off` neither
sends nor lists it, `batch` holds an unsent one for a later wake (`Batched events`), `forward` sends it, drops an
unsent one and leaves its rows out of `Forwarded` (status-reference.md, `swarm status changes`).

**A CI failure or changes request is triaged before it is sent.** The watcher first has a read-only copy of the owner (a
`--fork-session` on haiku with no hooks and git denied, reading through gh, `pr-triage ID8` while it runs, up to
`SESSION_STATUS_TRIAGE_S` (300) seconds) read it and answer flake, noise or real. Real goes out with its reason
appended; noise isn't sent, and shows under `Forwarded` as `triage: noise, not sent: WHY`; a CI flake has the failed
runs it can rerun rerun once (`gh run rerun --failed`) and isn't sent (`triage: flake, reran run(s) …`): a failure on
that head again is held while those runs run or once they passed, then sent saying it failed again after one rerun (at
once when gh can't tell how they went), never triaged or rerun twice. No answer, or flake on a changes request: the
plain nudge; a flake it can't rerun: the nudge, asking the owner to rerun it once if it agrees. No copy when the owner
holds more context than `SESSION_STATUS_MAX_RESUME` or its cwd's origin isn't the PR's repo. Each verdict is a line of
`~/.cache/session-status/<project>.triage`. `features.pr_triage: false` in `.claude/coordination.local.json` turns it
off.

## Repeats and reloads

- **Change a running session's model, effort or mode with `swarm session set`**
  ([agent-settings.md](../../features/agent-settings.md)), which keeps its context, not with a handover you start for
  it. A session too big to keep (`swarm session set` exits 4) is handed over instead: `swarm session set --how fresh`, or the handover below
  (in the coordinator app both refuse: [app.md](../../interfaces/app.md), Handover).
- **The same failure twice: step it up a rung, don't nudge again.** When a session reports the same failure after
  you've already sent it back with feedback once, step it up in place, which keeps its context: `swarm session set
  <id> --up --why '<what fails>'` (one rung: effort, then model; [agent-settings.md](../../features/agent-settings.md);
  on a large context a model rung may cost more than the handover below: the cache cost is in
  [choosing-model-effort](../choosing-model-effort/SKILL.md), Stepping down), then send it back with the feedback. Hand its task over instead, `swarm session handover <id> --escalate --
  '<what fails, what was tried>'`, only when it is too big to keep (`swarm session set` exits 4) or hands off anyway. A third time,
  or when no rung is left (`--up` refuses; `--escalate` refuses too, as it does for a review session or with no
  `<KEY>.md` or chunk handoff to start from), tell the user what fails and what was tried, and stop re-sending it. Each round trip wakes both contexts. A repeated ask for an approval isn't a failure: it's still the user's to answer.
- **After a plugin update** (the host's plugin update, the plugin repo's release flow), call `reload_plugins`
  (tool search: `mcp__session-orchestration__reload_plugins`): the host's plugin reload runs in your session when the turn
  ends. Load a new tool by tool search the turn after. To reload a worker, message it to call `reload_plugins`
  itself. A plugin tool that goes missing mid-session (the host can retract them after an interrupted call) is
  registered again when the turn ends: load it the turn after; if it still doesn't show, reload the plugins by hand (your host doc).
  Hooks and tools change on the reload, never before it. Where it fails (your turn ends with `Reloading plugins
  failed`, as in a desktop app session, which refuses it) or the reload can't run in your session, only a new session has the new version: hand over
  ([handover.md](handover.md)).
