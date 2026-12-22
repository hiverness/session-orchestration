# Section: sizing

## Gather

`chunks 7 > chunks.tsv` and `trial > trial.tsv` when the usage log has chunk lines; `kinds 7 > kinds.tsv` when it has
start lines; `splits > splits.tsv` always. Exit 2 with `unmeasured: WHY` on stderr (no usage log, or one starting after the window's end) is no
measurement: write that line in the report, never a zero.

## Measure

The `ratio` per kind (median act/est) from `chunks.tsv`, and a new size multiplier for a kind whose median strays past
1.0 ± 0.3; `trial.tsv`'s arms week over week against last run's; from `kinds.tsv`, cost per start and done share per
kind beside last run's, and a plan.models change for a kind that costs more than the next kind up or reaches done less
than the one below it, or escalates in more than one start in four (its default is too low). A `gemini-…>opus` row is
starts picked for Gemini that a Claude session ran: judge that session's model by it, never Gemini, and report how many.

From `splits.tsv`: each task that ran split, with its minutes to the PR, cost and seam findings, then the file's last
line (how far the trial is). A `recommend:` line there is a proposal to the user: keep or remove plans.md's "Splitting
a large build".
