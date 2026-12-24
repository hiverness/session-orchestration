#!/usr/bin/env bash
# rerun-runnerless.sh: rerun a finished PR run of test.yml whose only failure is that GitHub gave a job no runner
# ("not acquired by Runner of type hosted": cancelled after about 15 minutes with 0 steps). Only the jobs without a
# runner, and the summary jobs behind them, run again. Anything else that failed: no rerun, the red stands.
# rerun-runnerless.yml runs it from main with RUN_ID, RUN_ATTEMPT and BRANCH; it prints what it decided.
set -euo pipefail
api=repos/$GITHUB_REPOSITORY/actions
no() { echo "no rerun: $1"; exit 0; }
[ "$RUN_ATTEMPT" -lt 4 ] || no "attempt $RUN_ATTEMPT already"
# The summary jobs and triage only follow the shards. A timed-out job is `cancelled` too, but has steps.
bad=$(gh api "$api/runs/$RUN_ID/jobs?per_page=100" --jq '.jobs[] | select(.conclusion != "success" and .conclusion != "skipped")
  | select(.name | test("^(shell \\(|triage$)") | not) | "\(.id) \(.conclusion) \(.steps | length) \(.name)"')
[ -n "$bad" ] || no "no shard failed"
while read -r id conclusion steps name; do
  [ "$conclusion $steps" = "cancelled 0" ] || no "$name failed ($conclusion, $steps steps)"
  # a run cancelled by a newer push has such jobs too: only the annotation tells
  notes=$(gh api "repos/$GITHUB_REPOSITORY/check-runs/$id/annotations" --jq '.[].message')
  [[ $notes == *'not acquired by Runner'* ]] || no "$name was cancelled, not left without a runner"
done <<<"$bad"
# A rerun shares the PR's concurrency group, so rerunning an old run would cancel the newer push's.
newest=$(gh api -X GET "$api/workflows/test.yml/runs" -f branch="$BRANCH" -f event=pull_request -f per_page=1 --jq '.workflow_runs[0].id')
[ "$newest" = "$RUN_ID" ] || no "run $newest is newer"
gh api -X POST "$api/runs/$RUN_ID/rerun-failed-jobs" >/dev/null
echo "rerun: no runner for $(cut -d' ' -f4- <<<"$bad" | paste -sd, -)"
