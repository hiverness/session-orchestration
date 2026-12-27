# Section: units

## Gather

`units 7 P > units.tsv 2> units.txt`, adding `units <slice days> P` for the slice after last run's end. Project scope
only: pass the brief's regexes with `--merge`/`--done`/`--post` when its commands differ from the defaults (`retro.py`
usage). Where reviewers press merge, a session's merge command never runs: write the window's task keys with
`units 7 P --keys keys.txt > /dev/null 2>&1`, then from the project root the adapter's merges for them to `merged.txt`
(`.claude/session-status-adapter yesterday <window start, epoch s> $(cat keys.txt)`), and pass `--merged merged.txt`
to both `units` calls. With a GitHub host, first write the PR list to `prs.json` (`gh pr list
--state all --limit 1000 --json number,createdAt,mergedAt,headRefName,isCrossRepository,reviews,title,body -R
OWNER/REPO`) and pass `--prs prs.json --repo OWNER/REPO` to both `units` calls: it adds the PRs merged from a branch
named after a session or its task. With neither an adapter's `yesterday` nor a PR list, say merges count only the ones
sessions (`merge_ran`) and Gemini runs (`merge_gemini`) made. Time to merge and quality: the repo's CI runs to
`runs.json` (`gh run list --limit 1000 --json headBranch,conclusion,attempt,createdAt -R OWNER/REPO`), then `merges <dir> prs.json 7 OWNER/REPO runs.json P > merges.txt` (`waste`'s `sessions.tsv` first:
it reads it for $ per PR).

A project with neither tracker nor code host gets `stand-in` rows (one per task with a commit) and a `stand-in` line in
`units.txt`: give that figure as a stand-in, by that name, and never beside a per-merge or per-ticket one.

## Measure

Claude $ per Claude-merged PR: `per_claude_merge` in `units.txt` (main threads only) and the `Claude $` line of
`merges.txt` (subagents too); say which of the two a figure is. Gemini goes beside it, never into it: `merges.txt`'s
`Gemini, apart` line (merges, runs, share of the weekly pool; `~` when a run waited for an answer, so other use counts too) with its Claude-side overhead (reviewing its PRs,
coordinating its runs), which the Claude $ already holds. Never print one $ per PR over both: Gemini's merges cost no
Claude $, so each one lowers it without anything getting cheaper. Work picked for Gemini that ran on Claude is Claude's.
Compare with last run only after rerunning its window (`--until`) with this `retro.py`, the same figure and scope.

$ and tokens (output + cache write + cache read) per finished ticket and per review (posted, or a PR
review session's done reply when it posted nothing: `post` rows whose command is `reply done`): `units.tsv`
and its totals line, counted from the sessions' own transcripts (only commands that ran), not a tracker sweep. Time to
done: review written → posted, "merge it" → merged. Weekly $ only as context, one line.

Quality beside cost, from `merges.txt`'s `quality` lines: per kind, with n, first-try CI green, green only on a CI
flake's rerun (the runner's fault, not the PR's: count it apart from red), red, PRs with changes requested (the host's,
or a re-review round `review-REPO-N-rK` sent back by the round before), and follow-ups (the branch came back as a new PR, or a later PR fixes or reverts it), next to the merging
session's $ per PR it merged (the merger's cost: where a reviewer, a Gemini run or the coordinator merges, `host`,
`gemini` or the coordinator's kind, not the author's). A red run may be one a later push overtook: the run list
doesn't tell, so open the runs before you blame a kind for its red PRs. A cheaper kind whose PRs need more CI rounds, reviews or follow-ups is not cheaper: say so, and
rank a proposal on cost and quality together. Under 5 PRs a kind, or one CI flake, is noise: give n and don't rank on
it alone.
