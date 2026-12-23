# Starting a session

The coordinator's rules for starting a task session: a new task, a later start, a first prompt of your own, and the
start mode. Owners, sub-coordinators and the rest: [sessions.md](sessions.md).

From the project root, after confirming the owner ([sessions.md](sessions.md), Owners). A live session gets a message. Anything else (stopped,
closed, retired, too big, stuck on a prompt, a message for later, stopping one): [resuming.md](resuming.md). A long
task, or one split into parallel chunks: [plans.md](plans.md).

A new task (its kind and size: [choosing-model-effort](../choosing-model-effort/SKILL.md)): `session-status --launch <KEY>-<short-desc> --kind <kind> --
'<what>' '<who needs it, what it unblocks>' '<the end state of the whole job and the check that proves it>'`, as its
own call. Write the done-when as one check per line, each in the user's own words where they gave them (the brief
numbers them D1, D2, …, and the done report answers each by number); a single line is D1. It runs `--kind` (below), builds the brief, adds "Read <memory file> first." when the project has one,
starts the session and prints `started "NAME" (ID8) · KIND M/E`, then an `also changed by #N (session X): PATHS` line
per open PR or running session's worktree that already changes a path the brief names (a backticked word, or one with a
`/` or a file extension; shared files such as README.md left out): a warning, never a refusal. Pass it on to the user
and, when X is live, to the new session, so they rebase early. Exit 3 or 2: nothing started, read on. A review of
another task (named `<KEY>-<more>`) takes its own first prompt (sessions.md, Owners) by `--brief-file`, below; a successor
coordinator's start isn't a launch ([handover.md](handover.md)), a sub-coordinator's is (sessions.md, Sub-coordinators); a review
that owns its own task (a docs audit) launches with a name that has no task key or is one whole. On a host with app
sessions ([interfaces/](../../interfaces/README.md)) and `start.sidebar` on (a person key the user sets, never you) it
starts nothing and prints the host's call to make instead, for a task the user asks to run as an app session; your
host's doc says what such a session lacks. The status lists an app session only as an Other sessions line, with no task row: follow it through the user and its
replies, and name each one (title and what it works on) in your handoff file for your successor. A started session
needs no "started" line in your handoff file: the status lists it and `--owner` gives its first prompt.

**A browser the user acts in**: a task's Playwright browser runs headless (`research` and coordinators keep the window).
When the user must log in, pay or watch in it, add `--visible-browser` before the `--`; a resume or handover keeps it.

**Later, not now**: add `--at 'HH:MM'` (today, tomorrow when that is past), `--at 'YYYY-MM-DD HH:MM'` or
`--after-reset [ACCOUNT]` (a minute after that account's weekly limit resets; ACCOUNT is its config dir, default
yours) before the `--`. It
prints `scheduled …` and starts nothing: a running watcher starts it within a minute of its time and wakes you with
`Scheduled start (due …): started …`, or with why it didn't (then it stays queued, marked failed, until you run
`session-status --launch --now NAME` or `--cancel NAME`). The queue is yours (a cache file), listed under `Scheduled
starts` on the pane and by `session-status --launch --list`, and a successor's watcher starts what you left. No
watcher running (the project's own, not a sub's `--watch KEY`), nothing starts: arm one. It starts under the
watcher's account, whichever account's reset it waited for.

**A first prompt of your own** (a review of another task, a sub-coordinator, plugin feedback, a review-inbox job, a
retro's followups): write it to a file and run `session-status --launch NAME --kind KIND --brief-file FILE` in place
of the three texts; the file's text is the first prompt verbatim, so keep its numbered Done-when checks (D1, D2, …) and closing "When
finished: reply with done, answering each check by number." (a Sonnet or Haiku session skips a done report the brief doesn't ask for), and the why
and done-when a new session needs to make your judgement calls. `feedback apply NAME WHY CASE…` does it for plugin
feedback. By hand (your host's start call, named NAME, with the flags `--kind` printed and the prompt) only for a handover or fresh restart of
a started task: it takes the same flags without running `--kind` again, so the task logs one start.
- **`--kind` exits 3, printing nothing: not yours to start** (ownership on start: `--kind`
  runs `session-status --claim` on the key the name starts with). The task is assigned to someone else, or a branch on
  origin naming it has another person's commits. Don't start: queue the ask its stderr names (`ask_approval`: "KEY:
  REASON: start anyway on a separate branch / leave it"). On "start anyway", run the line it names (`--kind` or
  `--launch` again with `--anyway`, `--launch --now NAME --anyway` for a scheduled one), and brief the session to work on a new branch of its own; never take over, push to, rebase or force-push
  another person's branch. An unassigned task (the adapter's `owner` says `none`) is assigned to the user as `--kind`
  runs (`claim`), before the start: the start is their yes to it, by `start.mode` or their own request; a start
  dropped after that leaves it assigned, so unassign it in the tracker. A GitHub issue (`#N`) can't lead a session
  name: check and claim it with `session-status --claim '#N'` before the start.
- The first prompt names the task. `-n` names the session by its ticket (e.g. `PROJ-1234-fix-settler`: no spaces).
  With the key not known yet, leave it out, and the session names itself with `name_session` once it finds it.
  Without `-n` the real name shows in the host's session list a few seconds later and may repeat one: then message `name [ref]`.

**Propose first, or start at once.** How you start new work is the person key `start.mode` (`start=` on `--start`'s
`active:` line; `session-status --config start.mode`), with `start.kinds.feedback_apply` overriding it for plugin
feedback apply sessions (`,feedback_apply:<mode>` after it when it differs). When the user names a mode, set it
through the setting-up-coordination skill (its Config), not in memory, so the next coordinator follows it. Being a
person key, it is never read from a committed file: in a shared project each person's coordinator follows their
own. A start mode still written in a memory topic file: the key wins; set the key to it on the user's yes, then
delete the line. A per-kind rule no key holds (e.g. "reviews at once") stays a memory line until it's a key. A
follow-up for a task that already has a session goes to that session in any mode.
- **Read-only at once** (`read_only`, the default): a session that only reads and writes local files (a PR review into the review
  inbox, an investigation, a draft) starts at once, then you tell the user in one line; its brief says so in words
  (`Read-only: push, post, send and publish nothing, and start no session.`), since nothing else holds it to that;
  one that would push, post, send, spend (a paid service, a large batch) or change settings is proposed, as below.
  A session whose work is unclear is proposed.
- **Propose first** (`propose`, "ask before starting"): when the user gives you work that needs new sessions, queue one
  `ask_approval` per session you'd start, on the pane (the task key or a 3–5 word name, what it does, its done-when, its
  kind and why, with the brief in `details`, and each line `session-status --overlap NAME '<the brief>'` prints (or
  `--brief-file FILE`), so the user sees an open PR or running session that changes the same files; the ask also
  approves landing its PR). Give it `session`, the name you'll
  start it under, and no `action`: a Yes click then grants that session the landing of its own PR, so its merge needs
  no relay ([relaying.md](relaying.md#grants)); its brief says it was started on the pane's Yes. Say in chat only
  that they're queued, then stop and wait. A yes starts that session; a no or an amendment changes it. Never start
  one the user hasn't approved. A slice a live feature approval lists needs no start ask: start it once
  `session-status --feature KEY --covers start NAME` exits 0, and its brief says "started under feature approval KEY:
  land your own PR with `gh pr merge N -R OWNER/REPO --auto --rebase`" ([relaying.md](relaying.md#feature-approvals)).
- **Start at once** (`at_once`, "start without asking", "just go"): start each as you'd have proposed it, then tell
  the user in one line per session.

