#!/usr/bin/env bash
# Labels a red test.yml run flake or real: one Messages API call (Haiku, on the API credit, not Claude Code) on the
# failed jobs' logs trimmed to the failing part, judged by diagnosing-a-red-ci-run's step 3. The verdict goes to the
# job summary and a notice annotation (`gh run view <RUN>` lists it). Never fails the job: a skip or an API error
# only says so. Env: GITHUB_REPOSITORY, RUN_ID, PR (empty on main), ANTHROPIC_API_KEY, GITHUB_STEP_SUMMARY.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
summary=${GITHUB_STEP_SUMMARY:-/dev/stdout}
if [ -z "${ANTHROPIC_API_KEY:-}" ]; then
  echo "ci-triage skipped: no ANTHROPIC_API_KEY secret (unset, or a fork's PR)" >> "$summary"
  exit 0
fi
repo=$GITHUB_REPOSITORY
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
pat='section .* failed|FAIL|not ok|##\[error\]'

# Each failed job's log, timestamps stripped, the lines around each failure (or its tail), at most 12 KB a job.
gh api "repos/$repo/actions/runs/$RUN_ID/jobs" --jq '.jobs[] | select(.conclusion == "failure") | "\(.id)\t\(.name)"' |
  while IFS=$'\t' read -r id name; do
    echo "### job: $name"
    gh api "repos/$repo/actions/jobs/$id/logs" | sed -E 's/^[0-9]{4}-[0-9-]+T[0-9:.]+Z //' > "$t/job.log"
    # The head: the first failure is usually the cause, later ones its fallout.
    if [ ! -s "$t/job.log" ]; then echo "(log unavailable)"
    elif grep -qE "$pat" "$t/job.log"; then grep -B30 -A5 -E "$pat" "$t/job.log" | head -c 12000
    else tail -n 150 "$t/job.log" | head -c 12000; fi
  done > "$t/logs"
{
  echo "## Failed jobs (trimmed logs)"
  cat "$t/logs"
  echo
  echo "## Files this PR changes"
  if [ -n "${PR:-}" ]; then
    gh api --paginate "repos/$repo/pulls/$PR/files" --jq '.[].filename'
  else
    echo "(a push run on main: no PR)"
  fi
  echo
  echo "## Recent test.yml runs on main, newest first (conclusion, sha, title)"
  gh api "repos/$repo/actions/workflows/test.yml/runs?branch=main&per_page=6" \
    --jq '.workflow_runs[] | "\(.conclusion // .status) \(.head_sha[0:7]) \(.display_title)"'
} > "$t/user"

# The criteria live in the skill (one doc owns them): its step 3, verbatim.
criteria=$(awk '/^3\. \*\*Is it yours/ {on=1} /^4\. / {on=0} on' "$here/../.claude/skills/diagnosing-a-red-ci-run/SKILL.md")
system="You triage a failed CI run of a shell-script repository (test.yml: shell suites on Ubuntu and macOS, and a plugin job).
Label it flake (a timeout, a runner or network problem, a race, a failure unrelated to the change that a rerun would likely pass) or real (a break a rerun won't fix: in the PR's change, or already red on main).
You can't run commands: judge from the trimmed logs, the PR's changed files and main's recent runs below, by these criteria from the repo's diagnosing-a-red-ci-run skill:
$criteria
Answer with one plain line only, no markdown: flake: <reason>, or real: <reason>, the reason naming the failing suite or section and the line that shows it, under 300 characters."

if ! grep -qv -e '^### job: ' -e '^(log unavailable)$' "$t/logs"; then
  verdict=unknown; reason="no verdict: no failed job's log could be read"   # a guess on nothing would read as a label
else
  jq -n --arg system "$system" --rawfile user "$t/user" \
    '{model: "claude-haiku-5-5", max_tokens: 300, system: $system, messages: [{role: "user", content: $user}]}' > "$t/body"
  resp=$(curl -sS --max-time 60 https://api.anthropic.com/v1/messages -H "x-api-key: $ANTHROPIC_API_KEY" \
    -H 'anthropic-version: 2023-06-01' -H 'content-type: application/json' --data-binary @"$t/body")
  line=$(jq -r '.content[0].text // empty' <<<"$resp" 2>/dev/null | sed -n '/[^[:space:]]/{p;q;}')
  # Tolerates markdown around the label (`flake:`, **Real**:).
  verdict=$(printf '%s' "${line%%:*}" | tr -d '`* ' | tr '[:upper:]' '[:lower:]')
  case $line:$verdict in
    *:*:flake|*:*:real) reason=$(printf '%s' "${line#*:}" | sed -E 's/^[`* ]+//') ;;
    *) verdict=unknown; reason="no verdict: $(jq -r '.error.message // empty' <<<"$resp" 2>/dev/null)${line:+ (answer: $line)}" ;;
  esac
fi
reason=${reason//%/%25}; reason=${reason//$'\r'/%0D}; reason=${reason//$'\n'/%0A}
{
  echo "## CI triage: $verdict"
  echo "$reason"
  echo
  echo "_One Haiku call on the failed jobs' logs; diagnosing-a-red-ci-run decides before a rerun or fix._"
} >> "$summary"
echo "::notice title=ci-triage::$verdict: $reason"
