# Section: protocol

## Gather

`start 7 > start.tsv` (each coordinator's Start by part and its `start_ctx`, the medians last), `loads 7 > loads.tsv`
(messages, skill, `worker.md`, card and reply loads by session kind) and `reads 7 > reads.tsv 2> reads.txt` (per doc
read: reads, re-reads, first-send and carried tokens), and `injections > injections.tsv` (the docs the hooks send at
their event, before vs after the hooks' install).

## Measure

Against its targets: `start.tsv`'s median and `target` rows (per entrypoint when there are several: the app's harness
base runs ~30K above the CLI's; the base itself is the harness's, no target, but for `injected`, the hook's Start
context inside it: report its median and growth; `skill` and `coord_docs` apart, since
Start reads asking.md by design) and `loads.tsv`'s workers' skill loads (0 to reply: the card replaces them) and
`reply_target`. Name the part furthest over. Over on `reqs` or `status+rest`: name what fills them from `start.tsv`'s
`calls` rows (the tool calls that took a request of their own) and `rest` rows (rest by tool call, hook text and model
output). `start_ctx_cancelled` (target 0, a count with no percentage: any is a finding of its own, beside the part furthest over): Starts whose hook-injected context a cancelled hook lost, so they ran
without it; name their sessions (`cancelled` in the `start_ctx` column). From `reads.tsv`: the docs most carried, and
whole re-reads since the last compaction, against the protocol baseline.

From `injections.tsv`: each `gate` row (posting, relaying, pane, relay) with its coverage, n, outcome against the
before cohort's read group (relaying: the before cohort as a whole), and verdict. A `pass` lets that doc's pointer cut go ahead (the docs cleanup's PRs C1 and
C2) once no new feedback case names the doc; a `fail` keeps the pointer: name the `coverage` or `outcome` rows behind
it. Report the injected `bytes` per session too, and the `gated call blocked by a hook timeout` row: a slow hook
stopped those calls, so they are neither denials nor missed rules.
