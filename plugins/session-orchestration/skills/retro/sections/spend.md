# Section: spend

## Gather

`spend 7 <dir> > spend.md` (it writes `spend-*.tsv` into `<dir>` too, and reads `protocol`'s `start.tsv` when `<dir>`
has it, for the Coordinator Starts lines).

## Measure

From `spend.md`, the week's $ by account and the three largest shares by project, kind, model and trigger; the cost of
rebuilding big contexts (cache writes after a gap), wakes that did nothing, test runs (full suites against sections),
gh calls (and the reasons they failed, by first line of output) and handovers (a task's `swarm session handover` and an old coordinator's `swarm coord successor`; successors and chains join on
`Supersedes:`, `You replace` and a coordinator's `You succeed "NAME" (ID8)`); each beside last run's, and one proposal for the largest share that is waste rather than work.
