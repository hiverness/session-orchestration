#!/usr/bin/env bash
# Labels a red CI run flake or real: one Messages API call (Haiku, on the API credit, not Claude Code) on the
# failed jobs' logs trimmed to the failing part, judged by diagnosing-a-red-ci-run's step 3. The verdict goes to the
# job summary and a notice annotation (`gh run view <RUN>` lists it). Never fails the job: a skip or an API error
# only says so. Env: GITHUB_REPOSITORY, RUN_ID, PR (empty on main), GITHUB_STEP_SUMMARY, and one way into the API:
# - ANTHROPIC_API_KEY, which wins when both are set, as in Anthropic's SDKs (here an empty one counts as unset);
# - no stored key, Workload Identity Federation: ANTHROPIC_FEDERATION_RULE_ID and ANTHROPIC_ORGANIZATION_ID, optionally
#   ANTHROPIC_SERVICE_ACCOUNT_ID and ANTHROPIC_WORKSPACE_ID, in a job with `permissions: id-token: write`. Audience:
#   https://api.anthropic.com. https://platform.claude.com/docs/en/manage-claude/wif-providers/github-actions
# Another repo can run it from a checkout of this one (it reads that skill from there), with these optional settings:
# TRIAGE_WORKFLOW (the workflow's file name), TRIAGE_REPO_KIND (completes "a failed CI run of …"), TRIAGE_PATTERN (the
# grep -E pattern of a failing line).
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
summary=${GITHUB_STEP_SUMMARY:-/dev/stdout}
skip=
if [ -z "${ANTHROPIC_API_KEY:-}" ]; then
  if [ -z "${ANTHROPIC_FEDERATION_RULE_ID:-}" ] || [ -z "${ANTHROPIC_ORGANIZATION_ID:-}" ]; then
    skip="skipped: no ANTHROPIC_API_KEY secret or federation settings (unset, or a fork's PR)"
  elif [ -z "${ACTIONS_ID_TOKEN_REQUEST_URL:-}" ] || [ -z "${ACTIONS_ID_TOKEN_REQUEST_TOKEN:-}" ]; then
    skip="skipped: GitHub offers this job no OIDC token (a fork's PR, or no id-token: write permission)"
  fi
fi
if [ -n "$skip" ]; then
  echo "ci-triage $skip" >> "$summary"
  echo "::notice title=ci-triage::$skip"   # gh can't read the job summary
  exit 0
fi
repo=$GITHUB_REPOSITORY
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
workflow=${TRIAGE_WORKFLOW:-test.yml}
kind=${TRIAGE_REPO_KIND:-"a shell-script repository ($workflow: shell suites on Ubuntu, on main on macOS too, and a plugin job)"}
pat='section .* failed|FAIL|not ok|##\[error\]'
pat=${TRIAGE_PATTERN:-$pat}
# gh 2.97.0+ refuses a log with colour codes without this flag, even into a pipe; an older gh doesn't know the flag.
case $(gh api --help 2>&1) in *--allow-escape-sequences*) raw=--allow-escape-sequences ;; *) raw='' ;; esac
esc=$'\033'

# The PR's files, and the tests among them it adds or changes (a push run on main has none).
: > "$t/files"
[ -z "${PR:-}" ] || gh api --paginate "repos/$repo/pulls/$PR/files" --jq '.[]' > "$t/files"
# shortcut: knows a test file by foo.test.ts, foo_test.go, foo.spec.js or test_foo.py; add a form when a repo needs it
test_name='(test_[^/[:space:]]*|[^/[:space:]]*[._-](test|spec))\.(sh|bats|py|go|rb|[cm]?[jt]sx?)'
jq -r 'select(.status != "removed") | .filename' "$t/files" 2>/dev/null | grep -E "(^|/)$test_name\$" > "$t/tests"

# A job that hit its time limit is `cancelled` with steps; one that never got a runner has none, and no log.
# Each such job's log, colour codes and timestamps stripped, the lines around each failure (or its tail), at most 12 KB a job;
# then a cancelled job's last lines before the cancel, 12 KB more, timestamps kept: a hang shows only there, as a gap.
# $t/suspect lists the jobs cut while tests ran, a minute or more silent (a job stopped with its failed sibling isn't), on a
# PR that touches tests, whose log names no other test file as running.
gh api "repos/$repo/actions/runs/$RUN_ID/jobs" --jq '.jobs[]
  | select(.conclusion == "failure" or (.conclusion == "cancelled" and (.steps | length) > 0))
  | "\(.id)\t\(.name)\(if .conclusion == "cancelled" then " (cancelled: it hit its time limit or was stopped)" else "" end)\t\(first(.steps[]? | select(.conclusion == "cancelled") | .name) // "")"' |
  while IFS=$'\t' read -r id name step; do
    echo "### job: $name"
    gh api ${raw:+"$raw"} "repos/$repo/actions/jobs/$id/logs" |
      sed -E "s/$esc\\[[0-9;?]*[A-Za-z]//g" > "$t/job.raw"
    sed -E 's/^[0-9]{4}-[0-9-]+T[0-9:.]+Z //' "$t/job.raw" > "$t/job.log"
    # The head: the first failure is usually the cause, later ones its fallout.
    if [ ! -s "$t/job.log" ]; then echo "(log unavailable)"
    elif grep -qE -e "$pat" "$t/job.log"; then grep -B30 -A5 -E -e "$pat" "$t/job.log" | head -c 12000
    else tail -n 150 "$t/job.log" | head -c 12000; fi
    if [ -s "$t/job.raw" ] && [[ $name == *' (cancelled: '* ]]; then
      sed '/##\[error\]The operation was canceled/q' "$t/job.raw" > "$t/job.cut"
      silent=$(tail -n 2 "$t/job.cut" | cut -c1-19 |
        jq -Rrs 'split("\n")[0:2] | map(. + "Z" | fromdateiso8601) | .[1] - .[0]' 2>/dev/null)
      echo "--- cut during the step: ${step:-unknown}; seconds with no output before the cut: ${silent:-unknown}"
      echo "--- the end of this log, with timestamps:"
      tail -n 150 "$t/job.cut" | tail -c 12000
      # A runner's heading for a file it starts: the path first on its line, or after == or RUNS. PASS or a tick is a result.
      running=$(sed -E 's/^[0-9]{4}-[0-9-]+T[0-9:.]+Z //' "$t/job.cut" |
        grep -E "^[ =#>-]*(RUNS +)?([[:alnum:]_.@/-]*/)?$test_name([[:space:]]|::|:?\$)" | tail -n 1 |
        grep -oE "([[:alnum:]_.@/-]*/)?$test_name" | head -n 1)
      if [ -s "$t/tests" ] && [ "${silent:-0}" -ge 60 ] &&
        grep -qiE '(^|[^[:alnum:]])((py|vi)?tests?|suites?|specs?)([^[:alnum:]]|$)' <<<"$step" &&
        ! grep -qiE 'install|set ?up|download' <<<"$step" &&
        { [ -z "$running" ] || awk -v run="$running" '
          function ends(a, b) { a = "/" a; b = "/" b; return length(a) >= length(b) && substr(a, length(a) - length(b) + 1) == b }
          ends(run, $0) || ends($0, run) { hit = 1 } END { exit !hit }' "$t/tests"; }; then
        echo "${name%% (cancelled: *}" >> "$t/suspect"
      fi
    fi
  done > "$t/logs"
{
  echo "## Failed jobs (trimmed logs)"
  cat "$t/logs"
  echo
  echo "## Files this PR changes"
  if [ -n "${PR:-}" ]; then
    jq -r '"\(.filename) (\(.status))"' "$t/files"
    if [ -s "$t/tests" ]; then
      echo
      echo "## What this PR changes in its tests (trimmed)"
      jq -r --rawfile tests "$t/tests" 'select(.filename | IN($tests | split("\n")[]))
        | "--- \(.filename)\n\(.patch // "(no diff given)")"' "$t/files" | head -c 8000
    fi
  else
    echo "(a push run on main: no PR)"
  fi
  echo
  echo "## Recent $workflow runs on main, newest first (conclusion, sha, title)"
  gh api "repos/$repo/actions/workflows/$workflow/runs?branch=main&per_page=6" \
    --jq '.workflow_runs[] | "\(.conclusion // .status) \(.head_sha[0:7]) \(.display_title)"'
} > "$t/user"

# Writes the API call's credential headers to $t/auth, or says in $reason why it can't. Tokens and the key go only
# through files in $t: never in an argument (any process can read those) and never printed.
authorize() {
  local code
  if [ -n "${ANTHROPIC_API_KEY:-}" ]; then
    printf 'x-api-key: %s\nanthropic-version: 2023-06-01\n' "$ANTHROPIC_API_KEY" > "$t/auth"
    return
  fi
  printf 'authorization: Bearer %s\n' "$ACTIONS_ID_TOKEN_REQUEST_TOKEN" > "$t/oidc-auth"
  code=$(curl -sS --max-time 30 -o "$t/oidc" -w '%{http_code}' -H @"$t/oidc-auth" \
    "$ACTIONS_ID_TOKEN_REQUEST_URL&audience=https://api.anthropic.com")
  # An empty optional setting is left out: the exchange refuses a malformed id.
  if ! jq -e '{grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion: (.value | strings | select(. != "")),
      federation_rule_id: env.ANTHROPIC_FEDERATION_RULE_ID, organization_id: env.ANTHROPIC_ORGANIZATION_ID,
      service_account_id: env.ANTHROPIC_SERVICE_ACCOUNT_ID, workspace_id: env.ANTHROPIC_WORKSPACE_ID}
      | with_entries(select((.value // "") != ""))' "$t/oidc" > "$t/exchange" 2>/dev/null; then
    reason="no verdict: GitHub gave no OIDC token (HTTP $code)"
    return 1
  fi
  code=$(curl -sS --max-time 30 -o "$t/token" -w '%{http_code}' -H 'content-type: application/json' \
    --data-binary @"$t/exchange" https://api.anthropic.com/v1/oauth/token)
  if ! jq -er '.access_token | strings | select(. != "") | "authorization: Bearer \(.)\nanthropic-version: 2026-10-21"' \
      "$t/token" > "$t/auth" 2>/dev/null; then
    reason="no verdict: the token exchange failed (HTTP $code): $(jq -r '.error.message // empty' "$t/token" 2>/dev/null) (a 401's cause is in the Claude Console, Workload identity, History)"
    return 1
  fi
}

# The criteria live in the skill (one doc owns them): its step 3, verbatim.
criteria=$(awk '/^3\. \*\*Is it yours/ {on=1} /^4\. / {on=0} on' "$here/../.claude/skills/diagnosing-a-red-ci-run/SKILL.md")
system="You triage a failed CI run of $kind.
Label it flake (a timeout or hang the change can't have caused, a runner or network problem, a race, a failure unrelated to the change that a rerun would likely pass) or real (a break a rerun won't fix: in the PR's change, a hang in a test or suite it adds or touches or that tests what it touches included, or already red on main).
You can't run commands: judge from the trimmed logs, the PR's changed files and main's recent runs below, by these criteria from the repo's diagnosing-a-red-ci-run skill:
$criteria
Answer with one plain line only, no markdown: flake: <reason>, or real: <reason>, the reason naming the failing suite or section and the line that shows it, under 300 characters."

if ! grep -qv -e '^### job: ' -e '^(log unavailable)$' "$t/logs"; then
  verdict=unknown; reason="no verdict: no failed job's log could be read"   # a guess on nothing would read as a label
elif ! authorize; then
  verdict=unknown
else
  # Without `thinking: disabled` this model thinks first, and can spend all of max_tokens before any text.
  jq -n --arg system "$system" --rawfile user "$t/user" \
    '{model: "claude-haiku-5-5", max_tokens: 300, thinking: {type: "disabled"}, system: $system, messages: [{role: "user", content: $user}]}' > "$t/body"
  resp=$(curl -sS --max-time 60 https://api.anthropic.com/v1/messages -H @"$t/auth" \
    -H 'content-type: application/json' --data-binary @"$t/body")
  line=$(jq -r 'first(.content[]? | select(.type == "text") | .text) // empty' <<<"$resp" 2>/dev/null | sed -n '/[^[:space:]]/{p;q;}')
  # Tolerates markdown around the label (`flake:`, **Real**:).
  verdict=$(printf '%s' "${line%%:*}" | tr -d '`* ' | tr '[:upper:]' '[:lower:]')
  case $line:$verdict in
    *:*:flake|*:*:real) reason=$(printf '%s' "${line#*:}" | sed -E 's/^[`* ]+//') ;;
    *) verdict=unknown
      if [ -n "$line" ]; then reason="no verdict: the answer has no label: $line"
      else
        reason=$(jq -r '.error.message // "the answer has no text (stop_reason: \(.stop_reason // "none"))"' <<<"$resp" 2>/dev/null)
        reason="no verdict: ${reason:-the API gave no readable answer}"
      fi ;;
  esac
  # The model has called such a hang a flake because every test the log lists had passed.
  if [ "$verdict" = flake ] && [ -s "$t/suspect" ]; then
    verdict=real
    reason="$(paste -sd, "$t/suspect") hit its time limit while tests ran, the log names no other test file as running, and this PR adds or changes $(head -n 3 "$t/tests" | paste -sd, -): suspect a hang there first. (The model said flake: $reason)"
  fi
fi
{
  echo "## CI triage: $verdict"
  echo "$reason"
  echo
  echo "_One Haiku call on the failed jobs' logs: a hint, check it before a rerun or fix._"
} >> "$summary"
# Only the notice needs a workflow command's escapes.
reason=${reason//%/%25}; reason=${reason//$'\r'/%0D}; reason=${reason//$'\n'/%0A}
echo "::notice title=ci-triage::$verdict: $reason"
