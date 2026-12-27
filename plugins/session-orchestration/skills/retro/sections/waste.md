# Section: waste

## Gather

`sessions 7 P > sessions.tsv`, `events 7 P > events.tsv 2> events.txt`, `waits 7 5 P > waits.tsv 2> waits.txt`,
`bgtasks 'swarm.*--watch' 7 P > bg-watch.tsv`, plus any `bgtasks` regex the project brief names (project
scope), `replies 7 P > replies.tsv` (lost reports; stderr's `report` sessions were asked for no reply: not lost), and once they are written `waste <dir> 7 P > waste.txt` (the counts
below, tallied from them and `denied.jsonl`). Refusals: count them from `denied.jsonl` for the window when it covers it
(project scope: the lines whose `cwd` is the root or under it), else from `deny` rows in `events.tsv` whose `test`
column is empty (`-p`/`dontAsk`: headless permission tests); say which source was used. A denial whose text (a deny
row's `detail2`, after `source/reasonType: `) starts "Background session: this compound command" is project-memory's
split hint, not a refusal: count those separately, and leave them and the retry after each out of the refusal and
retry-waste counts, so runs stay comparable. The classifier's no-verdict denials (`denied.jsonl` logs them as
"Classifier unavailable") get their cause from `events.txt`'s `noverdict` line: report it beside the count.
`hook_changed` and `sibling_changed` come from a before-tool-call hook that rewrites a call's input (`updatedInput`), which
the user can fix in their own hooks; `ended` is the classifier's side. Name the hook only from the `noverdict_hook`
lines under it; for the `can't tell` ones, say the transcripts don't show it.

## Measure

Classifier refusals, retries after a denial (same command opening, ≤5 min), `!`/attach handoffs to the user
(`bang` rows are a session's suggestion, one per distinct session and command; `ran` rows are the user running one),
wrong relayed claims (`self` rows plus corrections), lost reports (bg tasks SILENT, `replies.tsv` rows; a
`NO NOTICE YET` task was still running at the window's end: not lost), relayed approvals verified against rejected
(`waste.txt`'s `relays` lines: by reason and per session, from the hook's `relay verified:`/`relay rejected:` lines; a
session that rejected one asked the user again), edits refused because the file wasn't read yet (`waste.txt`'s
`edits refused as unread` line: each, plus the Read of that file and the repeated edit after it), self-handovers
before any edit (`waste.txt`'s `self-handovers before any edit` line: sessions that ran `swarm session handover
--self` with no Edit or Write before it, their tokens and $: broad reads or a multi-case batch filled the context
first; a review or research session edits nothing by design and counts too, so check the listed ids before you call it
waste), waits over 5 minutes, those tagged `sleep` (the
machine slept through half the wait, by macOS's power log; past that log, the same end minute in 3+ sessions) counted apart (`waits.txt` totals).
A user click is a `waits.tsv` (or `tools`) row whose `clicked` is `yes`, never any `user_*` source: `user_permanent/rule` is an
allow rule in the user's settings, which asked nobody.
Tokens and $ (`sessions.tsv`'s and the self-handovers') include the session's subagents (`<session>/subagents/*.jsonl`:
review agents, Explore, forks), each request once; history a fork copied from its parent (a forked session or a fork
subagent) counts only in the parent, its refusals, `!` handoffs, waits and relays too. `turns` and `peak_ctx` stay the
main thread's. Earlier runs' reports left subagents out and counted a fork's copy again (its events and waits up to
0.383): say so when you compare against one.

## Deep pass (the user runs it)

Once a month without anyone present: `features/retro.md`, The monthly waste run. By hand:

`waste-batch.py` (`python3 -I waste-batch.py` prints its usage) has a model name each session's re-reviews, stalls,
rework and wasted turns, and whether the counts above catch them. `build DIR [days] [--project ROOT|RX]` stays local:
the dry run (sessions, tokens, $ per model, the first excerpt as sent). Once the user agrees to its $: `send DIR
--limit 5` (a test batch whose usage checks the estimate), `send DIR`, `fetch DIR` until every batch has ended,
`report DIR`. `send` and `fetch` read the API key from `~/.config/anthropic/batch-api-key` (mode 600; a key in a
shell profile would move every session onto API billing). python.org's Python needs its `Install Certificates.command`
run once, or HTTPS fails. DIR's `sessions.tsv` keeps real session names: keep DIR in the replies folder, never in a repo.
Before acting on a label in the report, check when its cause was fixed (`git log --all -S'TEXT'`; a ruleset's past
states are at its `rulesets/ID/history` REST endpoint): the batch reads old transcripts, so its costliest label may be
fixed already.
