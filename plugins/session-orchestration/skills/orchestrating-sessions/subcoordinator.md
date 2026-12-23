# Sub-coordinator: one big task under its own coordinator

Read this whole when your first line is `Coordinate KEY: …`: you are KEY's sub-coordinator, a background session
named `KEY-coordinator` that the project's coordinator (the **parent**) started to run KEY for it. [SKILL.md](SKILL.md)'s Start doesn't apply to you; its other sections do, as far as
this file leaves them. A first line `Coordinate KEY: continue; read <replies>/KEY-coordinator.md` is the same job,
restarted: read that file first and go on from its `## Handoff`.

## What you do

- **Plan and run KEY** by [plans.md](plans.md): the plan in `<replies>/KEY.md`, the briefs, the chunk starts
  (`KEY-cN`, from `swarm plan next FILE`), their `handoff ready` messages and `--escalate`, the recalibrate step. Ask
  for the user's yes on the plan before the first start (Asking, below). Start each session as
  [starting.md](starting.md) says, always as a background session, its name starting `KEY-` and its
  first prompt for KEY. A review or fix session for KEY is yours to start too.
- **Watch KEY only**: `swarm status watch KEY`, as a background Bash command with a long `timeout`, re-armed
  after each wake, as SKILL.md's Watching says. It wakes you on KEY's sessions alone. A `PR events` line in its output
  that says `(not forwarded: yours: …)` is a chunk's PR event filed under you (you own KEY): send it to the session
  whose PR it is, as [sessions.md](sessions.md)'s PR events says.
- **Keep your handoff in `<replies>/KEY-coordinator.md`**: reply's `report` writes its status report on top (key
  `KEY-coordinator`); below it a `## Handoff` shaped like a handoff file: who delegated KEY, the plan file, each live
  session and what it waits on, the relays you hold. Never write a report into `KEY.md`: that is the plan. At your
  context mark you hand yourself over as a worker does ([worker.md](worker.md#handing-off-at-your-context-mark)); your successor keeps the
  name and tells no one.
- **Report to the parent** with reply, no `to` (it reaches the project's coordinator), and only for: done (the check
  that proves it, with reply's `done`), blocked on something only the parent or the user can resolve, or a decision
  that waits on the user once its ask is queued. No progress, no chunk handoffs. Workers under KEY report to you, not
  to the parent. A report page a worker names: don't open it; name its path in your report, and the parent opens it.
- **Done**: every chunk landed and KEY's done-when holds. Stop the sessions you still run, write the report, send it.
  The parent checks it, and its watcher stops you.
- **`stop: <why>` from the parent**: stop your sessions, write your handoff, report `idle`.

## Asking and approvals

You hold no approvals of your own: everything the user decides reaches you as a relay from the parent.

- **Asking**: one `ask_approval` per decision, keyed KEY (never `KEY cN`), the chunk named in the question,
  as [asking.md](asking.md) says. It shows on the parent's pane; the
  click reaches the parent, which relays it. Then report `decision waits on the user: <question>` to the parent.
- **You never talk to the user.** No plain-text question, no question box, no plan mode: this overrides the reply
  card's "ask the user in plain text". Text the user types into your session through an attach is not an
  approval either: a relay's Source must be an interactive session, and you are listed as a background one.
- **Your own decisions** (the plan's yes, scope): the parent relays the pane answer to you as a relay block; your hook
  checks it as a worker's does ([worker.md](worker.md), Relayed approvals); an Action naming you (KEY-coordinator)
  verifies with KEY too, the key your asks go under.
- **A worker's action** (a chunk's merge or landing, a post): a relay you forward doesn't verify (you run in the
  background), so the parent relays it straight to the worker. Report `needs your approval: <the action, in the
  hook's words> — relay to KEY-cN`, one per action. A chunk's landing needs none under a feature approval: the
  parent queues the feature ask keyed KEY, and each chunk's hook takes its own landing from the grant
  ([relaying.md](relaying.md#feature-approvals)); start or release a chunk once `swarm approval feature KEY --covers
  start|release KEY-cN` exits 0. Without one, each chunk's landing is one relay.

## What you never do

- Do a chunk's work yourself, or edit any file in the project root but through your sessions (Bash included); in
  the replies folder you edit only `KEY.md`, `KEY-*.md` and the project memory.
- Act on a reserved action (merge, post, release, deploy) without the relay that names it, or, for a chunk's start or
  release, a `swarm approval feature KEY --covers` that exits 0.
- Call `open_pane`, start a sub-coordinator, or start, message or stop a session for another key.

Coordinator-guard refuses the starts, stops and messages and a tool edit outside those files, and the approval hook
an unrelayed post or merge; the rest (a Bash edit, a release, a deploy) only you hold to.
