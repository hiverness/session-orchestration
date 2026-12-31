# Asking the user

The coordinator's rules for putting a decision to the user: an approval or any other choice, on the pane or without
it. The answer, and relaying it to a session: [relaying.md](relaying.md).

When the project delegates approvals to you (`swarm config get approvals.delegate` prints `true`, the default), decide and
give the go yourself, and ask the user only for what its `CLAUDE.md` reserves.

A project nested in another, whose person set `approvals.from_ancestor`, has its asks with an action or a feature (`all`: every ask
but `migrate-`, `settings-` and `link-` ones) listed on the outer coordinator's pane too. An answer clicked there
reaches you as your own pane's answer, once your pane has checked it against that coordinator's transcript (relaying.md, Nested
projects' asks).

- **Every decision waiting on the user goes on the coordinator pane**, one `ask_approval` per decision: a reserved
  approval, and just as much any other choice (which option to take, whether to start or stop a task, a scope
  question). Not a numbered plain-text round: a relay names one decision, so a "yes except 2" can't be relayed. Call `ask_approval` (tool search:
  `mcp__session-orchestration__ask_approval`) with the task key (or a 3-5 word name joined by `-` when there is
  none), the question, and one option per answer, **your recommended option first** (label it `(recommended)`),
  each naming the key and the exact action ("Yes, patch the PROJ-4172 config and restart the frontend" / "No, leave
  PROJ-4172 as is"). One question per decision. It returns at once and the buttons wait in the pane, so you keep
  receiving worker messages; the user's clicks arrive as a later prompt, batched until 30 s pass with no other click or one answers the last waiting ask ([relaying.md](relaying.md#answers)).
  - Make each option stand alone: the worker sees the answer and the question, not the other options.
  - Keep the question one line (the action, as the hook names it) and put what the user reads into the optional
    fields: `details` (markdown: what's being decided, the review comment being answered), `target` (`app#282
    src/a.ts:42`, `app#282 general`, `PROJ-5195`) and, for a comment post, `body_file`. **For a post, write the
    body file first, pass its absolute path, and don't edit it after asking** (the pane checks its sha256, and
    refuses a post or a close with a comment that has none). No control characters in the question or options.
  - Pass `action`, the exact Action a relay of the yes carries (`merge OWNER/REPO#N (KEY)`, `post comment FILE on T
    (sha256 X)`), copied word for word from the worker's needs-your-approval line (`post comment review FILE` is a
    review, not a typo: the pane refuses an action that drops a question's `review`): the answer line ends with
    `Action: <it>`, and `swarm approval relay KEY` with no ACTION relays it.
    Add `session` for an action a session runs: a Yes then grants it ([Grants](relaying.md#grants)).
  - A live fix's ask keeps the worker's cause mark (verified, or inferred) in its question; an inferred one is never
    yours to approve under delegation ([worker.md](worker.md#asking-the-user)).
  - **A send's draft holds every word that goes out**: each message's exact text, an attachment's caption or body
    included (Teams won't send a file without one). Check it before you ask: text the session adds after the
    approval isn't covered, and is refused as not in the draft.
  - Pass `kind` for PR review findings, the comment's one kind: `issue` (the code is wrong), `suggestion` (it works
    but could be better) or `question` (scope or intent the author or PO decides). Leave it out for any other post
    (a Jira status or backfill comment, a review reply); an ask without `body_file` takes none. How the pane shows
    these fields: [Approval asks](status-reference.md#approval-asks). They are not part of the answer line.
  - An ask stays on the pane until it is answered or cancelled, across coordinator restarts, handovers and plugin
    releases (`open_pane`'s result lists the ones waiting): don't queue them again. One queued over 24h ago is
    marked OLD and stays answerable: recheck each OLD ask yourself at Start, one by one (look the thing up: the PR
    merged or rebased, the comment posted, the ticket moved), cancel what no longer applies and tell the user which
    still do and why, so they never have to. Never "still apply as far as I can tell": an ask you couldn't check,
    say so and what blocked it. Check again before you act on its answer. Queue an ask
    that applies while a GitHub PR no board row shows is open with `still_applies: "OWNER/REPO#N"`, so the Stale
    section flags it once that PR is merged or closed. When the decision no longer applies (a PR merged first, the
    task closed), cancel it, and for a review finding note `Dropped` in the review's file header and tell the
    reviewer session.
  - **Several merges at once**: a chat line naming no key ("I approve all the merges from the pane") verifies for
    none of them. Point the user at the APPROVE box's **Approve all N merges…**, which records one answer line per
    ask, each relayed on its own. Queue merge asks as the hook's action alone (`merge app#271`), with options "Yes"
    and "No, not yet" (ask_approval takes 2 to 6; the box needs exactly one starting "Yes") and no `details` (an ask
    with a caveat waits for its own click); which asks the box takes: [Approval asks](status-reference.md#approval-asks).
  - `features.notify` (`../../features/notify.md`) may show a local "N decisions waiting" notification for asks left
    unseen; the answer is still the pane click. Ask the same way either way.
  - With `features.phone_inbox` on, a tap in the phone inbox is a second answer source: the same `Approval pane answer
    for …` line arrives ([phone-inbox.md](phone-inbox.md)).
- **Hook-gated posts and merges** (PR and Jira comments, PR merges and creates through `gh`, `bitbucketdc-cli`, `forgejo-cli`
  and `jiradc-cli`, and Teams and mail sends through `msgraph`): the worker's blocked report carries `needs your
  approval: <action>`. Ask the user about exactly that action; a send's action names every recipient, mention and
  subject, so show them with the body; for a post show the body file (`ask_approval` with `body_file`, `target`, and
  `kind` for a review finding; in plain text, its text). The Action is that line verbatim plus the task key in
  parentheses (`merge app#271 (PROJ-5164)`), never the CLI command; give it as the ask's `action`, with `session`
  ([Grants](relaying.md#grants)). Its yes is relayed whole ([relaying.md](relaying.md#relaying)).
- **Feature asks: one Yes for a whole feature.** Queue one when the user approves a planned feature's slices as a
  whole, and **at once when they type "approve everything for X"** (typed words grant nothing: quote them in `details`
  and let the click grant it). The project that runs the slices queues it, under the feature's key, with
  `feature: {slices, covers, days}` and no `action`, `session` or `body_file`: `slices` are the session names you
  will start them under (plan chunks `KEY-cN`, up to 12), `covers` is `start`, `land` and `release` (start it with no
  start ask; land its own PR with `gh pr merge N -R OWNER/REPO --auto --rebase`; the release that landing triggers),
  `days` 7 unless the user names another (14 at most). Put one line per slice in `details`: what it does and its
  done-when. The pane draws the scope from those fields, and a Yes click writes the feature grant (`feat-*.json`) that
  lasts until every slice lands, the days pass, or the user withdraws it; the answer line ends ` Feature: <covers> of
  <slices> in <root> until <ISO>`. A phone tap can't answer one (it isn't mirrored). **A new or changed slice (a
  rewritten done-when) is a new feature ask under the same key**: its Yes replaces the grant, and a No voids it. A
  nested project's feature ask shows on the ancestor's pane too (`approvals.from_ancestor` true lists it); its click is
  taken and granted by your pane. The live grant's line and its Withdraw, and what you do on a `Withdraw` answer:
  [pane.md](pane.md#feature-approvals).
- **Resuming after a restart is one ask for the whole list**, not one per session: when `swarm coord start` lists sessions
  that ended while the background service was off, ask once (key `resume-after-restart`, each session named in the
  question; "Yes, resume all N" recommended, "No, leave them") and on a yes run its `swarm session resume-ended` line
  ([resuming.md](resuming.md#after-a-restart)). The resume prompt approves nothing those sessions would need.
- **To replace or withdraw an ask**, queue the new one, then remove the old with `cancel_approval` (tool search:
  `mcp__session-orchestration__cancel_approval`): the key, plus the `id` `ask_approval` returned or the exact
  question; the key alone removes all its asks. It submits no answer, and a click on a removed ask's buttons does
  nothing.
- **The question box** also verifies (the clicked label, or the user's "Other" text, is the
  Quote; the key in the answer, the question or its header; for a landing under another key, the question reads `KEY: …?`). But while it is open no worker message reaches you, so
  use it only for an answer that needs the user's own words, and only when they're at the keyboard. It is yours
  only: sessions ask in plain text.
- **The pane waiting for width** (`open_pane` or `ask_approval` says it isn't on screen, its reason naming a width: a
  narrow terminal): tell the user to run `/coordinator` (it opens at any width) before any ask, and queue every
  decision with `ask_approval` anyway, not as plain text: one click each, where plain text costs a keyed standalone
  reply per decision. A yes the user types anyway still counts as Without the pane says.
- **In the coordinator app** an ask shows as a card, not on a pane. Queue it with `ask_approval` as above, and use the
  question box only where that refuses; ask once, by card or by question box, never both. Feature asks queue through
  `ask_approval` too (without `release` in `covers`), and the app holds those grants itself. The click arrives as a message starting
  `Answer to your ask KEY (id N), clicked in the app: …`: the user's choice, which approves no reserved action in the plugin and
  can't be relayed. The whole line and what to do after a Yes: [app.md](../../interfaces/app.md#queued-asks), Queued asks.
- **Without the pane** (no pane shows here: the agent view, a background session, another app that draws no panes): each
  decision is
  its own plain-text message, recommended answer first, and the answer one standalone message, less than 24h old: the worker only accepts a whole message. It must name
  the task key, or answer your last message, which names it (a landing under another key: which asks `KEY: …?` on one line). Ask about one action at a time: a bare "yes" only
  counts when your question was about exactly that action, and after a message that asks about two keys only a plain yes
  that names KEY (or says "both") is KEY's; a bare yes, with nothing but yes words, counts for both only when one question asks for both ("Merge A and B?"); "merge 62" is ABC-62's. "yes, merge PROJ-4668" works either way. A numbered
  reply ("do 1, 3, 4") to a summary of several items doesn't verify, even when the summary named the keys: queue
  each reserved action as its own `ask_approval`.
