# Relaying the user's approvals

The coordinator's rules for an answer the user gave and for relaying it to a session. Asking for it:
[asking.md](asking.md). A hook sends Answers, The relay block and Relaying with the first `Approval pane answer for`
prompt in a context; read the rest, and all of it for a yes in chat, yourself.

A relayed approval never answers a permission prompt or a plan
approval: those need the user, a permission prompt on its pane card (Allow this call) or in that session (the
pane's Attach), a plan approval in that session.

## Answers

A click on an ask's option arrives in a later prompt as its own line, `Approval pane answer
for <KEY>: <option>. Asked: <question>` (then ` Action: <action>` when the ask set one). Clicks are held until 30 s
pass with no other (`HOLD_MS`; the pane's **Send now**, or answering the last waiting ask, sends them at once) and arrive as one prompt, one such line
each: act on every line, and each line alone is its answer's Quote. From **In your own words…**, the user's typed text stands in for
`<option>` (a conditional yes, or a different action): act only on what those words approve. Its **Chat about
this** asks you to talk it over first ([pane.md](pane.md), Chat about an ask); the ask stays. That whole line is
the Quote. It verifies for 24h from the click, and only from this plugin's click, so a typed copy doesn't count.
An answer for `migrate-<id>` (an older layout's migration, queued by `open_pane`): run the command its details
name for that option (`swarm init --migrate --apply=<id>` or `--decline=<id>`; [starting.md](starting.md):
start one for it). An `--apply` that prints a `Team PR:` line (a team file): put it on the pane as one ask with its diff
(`ask_approval`, the diff in `details`) and push + open the PR only on that yes.

A yes typed in chat or the question box counts only as [asking.md](asking.md)'s Without the pane and The question box
items say. A prompt before your first reply since you started or resumed never verifies (it may be a command line's,
which looks typed): ask again after a reply. A turn a background-task notification starts writes no text when nothing
changed for the user: once it writes text, that text replaces your open question for a chat yes, so end that turn by
asking it again, or ask on the pane. An ask the user answered in chat, yes or no: `cancel_approval` it (key and id) as you take that answer, so
no later click or phone answer for it lands after (the phone's is refused `withdrawn or changed`).

**An answer for a KEY a live sub-coordinator runs** (`KEY-coordinator`, [sessions.md](sessions.md),
Sub-coordinators) goes on unchanged, as a relay block whose Quote is that line: to the sub, or, when the sub's
report said `— relay to KEY-cN` for that action, straight to that worker (a background sub can't pass a relay
on).

## Grants

An ask for a hook-gated action a session runs (its `needs your approval: <action>`) carries `action` and `session`:
the session's name as its messages show it, or its id (whole, or its first 8 or more characters); the pane shows
"Runs in: <it>". The user's click on one of its options starting "Yes" writes a grant that session's approval hook
takes once, for that action only, within 24h. The grant records the coordinator's session id, and the hook takes it
only when that session's transcript holds the pane answer it quotes, a Yes ending in its Action, as the newest pane
answer for the key: a later answer (a No included) voids it, unless it is a Yes option of an ask with another Action
(a merge's grant outlives a later deletion ask's Yes under the same key; a No to any ask under the key voids it), and a grant file a session writes itself
takes nothing. For an action the hook gates (a merge, an approval, a fork PR's force-push naming its full sha, or a post, create or
send naming its body file's sha256), `swarm approval relay KEY` then prints,
instead of the block, the go note to send as is (`Approved on the pane, granted to S: ACTION. Run the same command
again: …`); the note approves nothing itself, the hook finds the grant. An answer typed in the pane (In your own
words…) grants nothing. The relay block stays for the rest: an ask without `session`, a typed or question-box answer,
a phone answer ([phone-inbox.md](phone-inbox.md)), no pane, a landing approved under another key. Any other
force-push (a session's own branch, main) gets neither: the hook takes it from no relay or grant, so `ask_approval`
and `swarm approval relay` refuse it; its session hands the user the command with `hand_command`. So does a session refused a `gh pr edit`, `gh pr revert` or
`gh pr close --comment`: no relay or grant covers one ([worker.md](worker.md), Relayed approvals). A send by an MCP
tool (a message platform's reply tool) gets neither: the hook gates only commands, so nothing takes its grant, and a
relay doesn't get it past the auto-mode classifier either; route it to the pane card's Allow this call
([worker.md](worker.md), Relayed approvals). A relayed grant never binds the classifier: a worker-local merge it
refuses goes to the pane for the user to run, so don't relay it again: have the worker `hand_command` it at once
([worker.md](worker.md), Handing the user a command), or name that merge in the task's start brief (one ask, start and
land).

A settings ask's Yes (key `settings-ID8`) is a grant that `swarm session set` and `swarm session handover` take themselves, in
your own session: [agent-settings.md](../../features/agent-settings.md#who-may-change-what) has the rule.

A start ask ([starting.md](starting.md), Propose first) carries `session` (the name it starts under) and no `action`:
its answer ends `Starts: <session>`, and its Yes writes a land grant. That session's hook takes it once, only for
`gh pr merge N -R OWNER/REPO --auto --rebase` or `--rebase` (alone, no other flag) on a PR in that repo whose head is
the session's name or its cwd's branch, within 24h, when the writing coordinator's transcript holds the Yes it quotes.
A later answer for the key leaves it, and one written by a background coordinator takes nothing. So the started task lands without a relay ([worker.md](worker.md#posting-and-merging)); a phone Yes writes no land
grant, so such a landing needs a relay ([phone-inbox.md](phone-inbox.md)); past that, relay as before.

### Feature approvals

A feature ask (`feature: {slices, covers, days}`: the session names of the slices, any of `start`, `land`,
`release`, 7 days by default, 14 at most) gets one Yes for a whole plan. Its answer ends ` Feature: <covers> of
<slices> in <root> until <ISO>` (each list joined by `, `, the time as `2026-12-24T13:20Z`, whole minutes), and its Yes writes
`grants/feat-<ask>-<at>.json`, `{kind: "feature", key, root, slices, covers, until, quote, at, by}`. Code checks it,
not you (`grants.sh` `feature_*`): the writing coordinator's transcript holds the Yes it quotes, ending in the tail its
fields rebuild; no session's transcript of the project (a successor coordinator's too) holds a later answer to a
feature ask under the key and root (a No, a Withdraw, a Yes to a re-asked list, typed words to the same question); it isn't past
`until`, and `grants/revoked/<first 32 hex of sha256("by|key|row")>` isn't there. A slice is covered when it is listed,
was named so at its start (its transcript's first `agent-name` equals its last), and runs in `root` or below it,
under any account the user has set up ([accounts.md](../../features/accounts.md)).
- **Start** a listed slice with no start ask once `swarm approval feature KEY --covers start NAME` exits 0.
- **Land**: the slice's approval hook takes its own PR's `gh pr merge N -R OWNER/REPO --auto --rebase` once, and
  makes `approved/<first 32 hex of sha256("by|key|NAME|row")>`.
- **Release** a slice after it landed, when `--covers release NAME` exits 0: GitHub shows a PR from its branch (NAME, or
  `tasks.branch` with NAME as its `<key>`) merged into the default branch of the root's `origin` since the Yes. So name a
  slice's branch exactly that; only a pattern whose sole placeholder is `<key>` counts (setup's example,
  `feature/PROJ-123-<desc>`, doesn't: use NAME). Without a github.com `origin`, a release keeps its own ask.
  The hook still denies a slice's `gh release` or `gh workflow` write, `gh run rerun`, `gh pr close --comment`, and
  (unless `approvals.pr_create`) `gh pr edit|revert`: it hands the user that command.
- `swarm approval relay KEY` on its answer prints `covered by feature approval KEY (…): no relay; …` and no block: send nothing.

It ends when every slice has landed, at `until`, or on a withdrawal: the pane's Withdraw, or, when the user types
"withdraw the X approval", `swarm approval feature KEY --withdraw` (the revoke stamp of each under KEY in this
project; then run the command it prints on each slice's PR still open). `swarm approval list` and `swarm coord start` list the live ones:
`FEATURE KEY · covers · slice ✓ slice · Nd left`. A new or changed slice is a new feature ask under the key: its Yes
replaces the grant. It covers nothing else: posts, sends, creates, deletions and other PRs' merges keep their own asks.

In the coordinator app, the app holds feature grants itself (not `feat-*.json`), so `swarm approval feature`,
`swarm approval list` and `swarm coord start` don't list them: read live app grants from `app_status`. `release` is
refused in `covers`, and covered workers merge with a pinned head rather than `--auto`
([app.md](../../interfaces/app.md#queued-asks)).

## The relay block

To pass on an approval the user gave, send the session this block, one action per block, the Quote verbatim:

```
APPROVAL relayed from the user
Quote: <the user's whole message, their question-box answer (clicked label or own text), or the coordinator pane's "Approval pane answer for …" line, verbatim>
Action: <one action on one task>
Source: <your sessionId> <your cwd>
```

For a pane answer, `swarm approval relay KEY [ACTION]` (none: the ask's `action`) writes the block (KEY's newest answer of the last 24h, with ACTION the newest to the ask with that Action, Source
filled in) once it passes the check below, and never for a No (exit 1 says why): "No", "Nope" or "Nah" alone or before punctuation ("No, …"), "Never", "Not yet" or "Not now", "Don't land …" (or merge, approve, post, send, create, do, start), another "Don't …", "Wait …", "Hold …" or "Stop …" with no later clause that says to go on ("Don't wait, merge it" is a yes), any of these after a word like "Hmm" or "Let's", a later "don't merge it" of the action's own verb ("Yes, but don't merge it yet"), "but not yet", a closing "no" ("Thanks, but no"), or any
other "No …"/"Not …", or "Cancel", "Skip it", "Later" and the like alone, to an ask with an Action or relayed as an action naming a verb the approval hook gates, anywhere in it (a merge, post, create, send), or a body file's sha256; a choice's option with no Action that only starts with the word ("No price; offer a call") is an answer, and so are "No problem, …" and "No need to wait, merge it". The worker's check and the approval hook refuse the same No in a block written by hand. Send its output as is
once its Quote approves ACTION. Run it plain, this plugin's `swarm` (next to this file) by its full path with nothing chained, piped or
substituted, and ACTION in quotes with no `$`, backtick or backslash: the coordinator guard hook allows that call
before the auto-mode classifier sees it. Any other form may be refused by the classifier (it reads a merge or post
Action as the act): don't reword it or call it again unasked, `hand_command` it (key KEY) so the user's Run press is the consent; the
Run's outcome brings the block whole ([pane.md](pane.md), Handed-over commands, which also says what to do when the
Run is refused). `swarm approval list` lists the live pane answers with the hours left and
their relays, and `swarm coord start` shows those still to act on. A typed or question-box answer: `swarm approval relay KEY
ACTION --quote -`, the user's exact words on stdin (a quoted heredoc), checked and printed the same way (words a pane grant holds get its go note, or exit 1 once it is used). The
session's hook checks the block with `verify-approval.sh` as it arrives ([worker.md](worker.md), Relayed approvals). Its checks decide what you can relay: the Quote must be words the user
gave you in one of the ways [asking.md](asking.md) names, naming the task key or answering your last message, which named it. As a
successor, words the user gave the coordinator you succeed count as yours (Source stays you): the check finds them in
its transcript through your first prompt's `You succeed "NAME" (ID8)`, still within 24h. Two relays it always
rejects: one from a background coordinator (only an interactive one can relay), and one to a session whose
cwd is neither your own cwd, inside it, nor a folder containing it (that session hands the user the command instead: [worker.md](worker.md), Handing the
user a command).

KEY is what the user's words, or the message they answered, call the task: a yes to a message that named the session
only by its title is relayed with that title as KEY (`swarm approval relay "<title>" ACTION --quote -`), since the
session's hook tries its name after its task key.

A worker's `user approved here: <action>` is news: the user already said yes in that session, so don't ask for that
action or relay it again, and `cancel_approval` an open ask for it (key and id), so no later click runs it twice. A
session's later `needs your approval: <action>` still gets a pane ask: the approval hook of an unattended session takes
no words typed there. The news is never a Quote for a relay (the check refuses it: the user didn't type it to you).

## Nested projects' asks

A project below yours with its own coordinator ([sessions.md](sessions.md), Subprojects) keeps its asks on its own
pane, unless its person set `approvals.from_ancestor: true` in that project's `.claude/coordination.local.json`. Then
your pane also lists, in a box per such project (` ⚑ APPROVE · NAME N ` and its root), its asks that carry an action:
not its start asks, nor `migrate-`/`settings-` ones (its own coordinator acts on those). Set to `all`, it lists every
ask of that project (start asks, plan approvals, other choices) but `migrate-`, `settings-` and `link-` ones: a
settings or link Yes counts only from its own coordinator's pane click, and its pane re-queues a pending migration.
The user's click there is theirs, on your pane, so a reserved action's yes holds as on any ask.

- **On your pane** the answer line (under the full key `<project>-<key>`) comes with `Coordinator pane: that answer
  went to NAME (ask #ID of ROOT) as its own pane's answer; nothing for you to do.` Do nothing: no relay (`swarm approval relay`
  finds none), no message, no grant was written here. The box shows `N answers waiting for NAME` until NAME's pane takes them.
- **On NAME's pane**, within a minute, the answer arrives as its own pane answer under its own key, with a line naming
  the click's time; it acts as on any pane answer, and its relays verify for 24 hours from the click. The pane takes
  each click once, only while your session still runs under your name, your transcript holds that answer (from the
  click on, within 24 hours) and your folder still lists that project as nested.
- **Not taken** (it didn't verify, your session ended or was handed over first, or NAME's pane wasn't open within 24
  hours): the ask is back on both panes with the reason; answer it again.

## Relaying

- **A coordinator on another computer never relays; it asks there** ([features/remote.md](../../features/remote.md),
  "Approvals never cross computers"). A **link** carries no
  approval either: `swarm link send` refuses a relay block, and a message to another person's coordinator needs your
  user's Yes on your own pane, naming the action `swarm link send … --check` prints (remote.md, Links).
- **A relay goes as a message, never inside a resume prompt** (the guard hook refuses a resume or
  `swarm session send` holding one, and `swarm session send` itself refuses it; a Gemini run is the exception: its relay
  goes by `swarm session send`, [features/gemini.md](../../features/gemini.md)). Wake a retired session with a `--note` that
  approves nothing ("a message follows; act only if it verifies"), then message it the relay block. A live session under another account gets it at its socket's address: send the relay to the
  `uds:` line `swarm session address <id>` prints (its hook verifies it as any relay). With no live socket (exit 1),
  move it to yours first with `swarm session send --here --note <id> '<that note>'` (same id and name; also
  when the user wants it moved; [accounts](../../features/accounts.md)).
- **An action the session also handed over** (it shows in the pane's Run box): the relay replaces that command, never
  both. On `verified`, `verify-approval.sh` names the session's handed commands for the key, and the session withdraws
  the one for this action before acting; Run on a withdrawn command runs nothing. Don't point the user at Run for an
  action you relay, nor relay one they already ran.
- **A hook-gated action's yes** ([asking.md](asking.md), Hook-gated posts and merges): pass its Action whole as ACTION
  to `swarm approval relay KEY ACTION`, which builds the block (or the go note). Landing a task's own PR:
  `swarm approval relay KEY 'merge OWNER/REPO#ID (<session name>)'`, KEY being the key the starting yes was given
  under (`swarm approval relay` adds `approved under` itself when that isn't the session's own; a typed yes under such a
  KEY counts only as an answer to one line or question-box question `KEY: …?`, so ask that way). The grammar, what one relay
  allows and its time limit: [worker.md](worker.md#posting-and-merging), the one home.
- Never relay an approval for something that was denied or blocked in your own session.
- A mail request (`features/mail.py`) can't be relayed: only the user's finger and click on the Mac approve it.
- A review-inbox decision isn't relayed: the user's click on the inbox page is their approval to post that row
  ([review-inbox.md](review-inbox.md)).
