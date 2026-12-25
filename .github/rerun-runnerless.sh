#!/usr/bin/env bash
# rerun-runnerless.sh: rerun a finished run of test.yml on main whose only failure is that GitHub gave a job no runner
# ("not acquired by Runner of type hosted": cancelled after about 15 minutes with 0 steps). Only the jobs without a
# runner run again. Anything else that failed: no rerun, the red stands.
# rerun-runnerless.yml runs it from main with RUN_ID and RUN_ATTEMPT; it prints what it decided.
set -euo pipefail
api=repos/$GITHUB_REPOSITORY/actions
no() { echo "no rerun: $1"; exit 0; }
[ "$RUN_ATTEMPT" -lt 4 ] || no "attempt $RUN_ATTEMPT already"
# triage only follows the shards. A timed-out job is `cancelled` too, but has steps.
bad=$(gh api "$api/runs/$RUN_ID/jobs?per_page=100" --jq '.jobs[] | select(.conclusion != "success" and .conclusion != "skipped")
  | select(.name != "triage") | "\(.id) \(.conclusion) \(.steps | length) \(.name)"')
[ -n "$bad" ] || no "no shard failed"
while read -r id conclusion steps name; do
  [ "$conclusion $steps" = "cancelled 0" ] || no "$name failed ($conclusion, $steps steps)"
  # a run cancelled by hand has such jobs too: only the annotation tells
  notes=$(gh api "repos/$GITHUB_REPOSITORY/check-runs/$id/annotations" --jq '.[].message')
  [[ $notes == *'not acquired by Runner'* ]] || no "$name was cancelled, not left without a runner"
done <<<"$bad"
# `swarm land` reruns such a run once too.
now=$(gh api "$api/runs/$RUN_ID" --jq '"\(.status) \(.run_attempt)"')
[ "$now" = "completed $RUN_ATTEMPT" ] || no "it runs again already ($now)"
gh api -X POST "$api/runs/$RUN_ID/rerun-failed-jobs" >/dev/null
echo "rerun: no runner for $(cut -d' ' -f4- <<<"$bad" | paste -sd, -)"
