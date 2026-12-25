#!/usr/bin/env bash
# ci-triage.sh with gh and curl stubbed: a skip with no key, the request it sends, and a flake, a real and a failed
# verdict, a log with colour codes on a new and an old gh, and the TRIAGE_* settings, and which
# cancelled jobs it reads. No network, no real key.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
fail() { echo "ci-triage.test: $1${2:+: $2}" >&2; exit 1; }
mkdir "$t/bin"
cat > "$t/bin/gh" <<'EOF'
#!/usr/bin/env bash
# As gh 2.97.0+: a log with colour codes needs the flag. STUB_OLD_GH=1: a gh that doesn't know the flag.
case "${STUB_OLD_GH:-} $*" in
  '1 '*--allow-escape-sequences*) echo 'unknown flag: --allow-escape-sequences' >&2; exit 1 ;;
  ' '*--allow-escape-sequences*) ;;
  ' '*jobs/7/logs*) echo 'the response contains terminal escape sequences' >&2; exit 1 ;;
esac
case "$*" in
  'api --help') [ -n "${STUB_OLD_GH:-}" ] || echo '      --allow-escape-sequences   Allow printing terminal escape sequences' ;;
  *runs/42/jobs*) jq -r "${@: -1}" "$STUB_DIR/jobs" ;;   # the script's own --jq filter
  *jobs/7/logs*)
    [ -z "${STUB_NO_LOG:-}" ] || exit 1
    printf '2026-12-08T10:00:00.1234567Z == plugins/x/foo.test.sh\n2026-12-08T10:00:00.2Z item[3] broke\n'
    printf '2026-12-08T10:00:00.3Z filler %s\n' 1 2 3 4 5 6
    printf '2026-12-08T10:00:01.5Z \033[36;1mFAIL: foo prints bar\033[0m\n2026-12-08T10:00:02.5Z ##[error]Process completed with exit code 1.\n' ;;
  *jobs/8/logs*)    # an early failure that fills the 12 KB, then a suite that prints 40 lines and hangs
    printf '2026-12-08T09:59:00.1Z FAIL: early %0100d\n' {1..200}
    printf '2026-12-08T10:00:00.1Z == plugins/x/slow.test.sh\n'
    printf '2026-12-08T10:00:01.1Z ok %s\n' {1..40}
    printf '2026-12-08T10:30:00.1Z ##[error]The operation was canceled.\n2026-12-08T10:30:01.1Z cleanup\n' ;;
  *pulls/5/files*) echo plugins/x/foo.sh ;;
  *workflows/*/runs*) printf '%s\n' "$@" > "$STUB_DIR/runs.args"; echo 'success abc1234 earlier landing' ;;
  *) echo "gh stub: unexpected $*" >&2; exit 1 ;;
esac
EOF
cat > "$t/bin/curl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$STUB_DIR/curl.args"
for a; do case $a in @*) cp "${a#@}" "$STUB_DIR/curl.body" ;; esac; done
cat "$STUB_DIR/reply"
EOF
chmod +x "$t/bin/gh" "$t/bin/curl"
run() { PATH="$t/bin:$PATH" STUB_DIR=$t GITHUB_REPOSITORY=o/r RUN_ID=42 PR=5 GITHUB_STEP_SUMMARY=$t/summary \
  "$here/ci-triage.sh" > "$t/out"; }
reply() { jq -n --arg s "$1" '{content: [{type: "text", text: $s}]}' > "$t/reply"; }

job() { jq -nc --argjson id "$1" --arg name "$2" --arg c "$3" --argjson steps "$4" '{id: $id, name: $name, conclusion: $c, steps: $steps}'; }
jobs() { jq -s '{jobs: .}' > "$t/jobs"; }
job 7 'shell (ubuntu-latest)' failure '[{"name": "suites"}]' | jobs

# no secret: says it skipped, exits 0, calls nothing
: > "$t/summary"
ANTHROPIC_API_KEY='' run || fail "a skip exited non-zero"
grep -q 'skipped: no ANTHROPIC_API_KEY' "$t/summary" || fail "no skip line" "$(cat "$t/summary")"
grep -q '^::notice title=ci-triage::skipped: no ANTHROPIC_API_KEY' "$t/out" || fail "no skip notice" "$(cat "$t/out")"
[ ! -e "$t/curl.args" ] || fail "called the API with no key"

# flake: the request's shape, and the verdict in the summary and an annotation, the key in neither
: > "$t/summary"; reply 'flake: foo.test.sh timed out on the runner'
ANTHROPIC_API_KEY=sk-test-123 run || fail "a flake run exited non-zero"
b=$t/curl.body
[ "$(jq -r .model "$b")" = claude-haiku-5-5 ] && [ "$(jq -r .max_tokens "$b")" = 300 ] || fail "model or max_tokens" "$(cat "$b")"
[ "$(jq -r '.messages | length' "$b")" = 1 ] && [ "$(jq -r '.messages[0].role' "$b")" = user ] || fail "messages"
u=$(jq -r '.messages[0].content' "$b")
grep -qx 'FAIL: foo prints bar' <<<"$u" || fail "the FAIL line, colour codes and timestamp stripped" "$u"
grep -q '### job: shell (ubuntu-latest)' <<<"$u" && grep -qx plugins/x/foo.sh <<<"$u" && grep -q 'success abc1234' <<<"$u" ||
  fail "job name, changed files or main's runs missing" "$u"
jq -r .system "$b" | grep -q 'Is it yours' || fail "the skill's step 3 isn't in the system prompt"
grep -qx 'https://api.anthropic.com/v1/messages' "$t/curl.args" && grep -qx 'x-api-key: sk-test-123' "$t/curl.args" &&
  grep -qx 'anthropic-version: 2023-06-01' "$t/curl.args" || fail "url or headers" "$(cat "$t/curl.args")"
grep -q '^## CI triage: flake$' "$t/summary" || fail "flake summary" "$(cat "$t/summary")"
grep -qx '::notice title=ci-triage::flake: foo.test.sh timed out on the runner' "$t/out" || fail "flake notice" "$(cat "$t/out")"
! grep -q sk-test-123 "$t/out" "$t/summary" || fail "the key was printed"
# with no TRIAGE_* set, this repo's own URL and wording
grep -qxF 'repos/o/r/actions/workflows/test.yml/runs?branch=main&per_page=6' "$t/runs.args" || fail "default URL" "$(cat "$t/runs.args")"
grep -qxF '## Recent test.yml runs on main, newest first (conclusion, sha, title)' <<<"$u" || fail "default heading" "$u"
s=$(jq -r .system "$b")
grep -qxF 'You triage a failed CI run of a shell-script repository (test.yml: shell suites on Ubuntu, on main on macOS too, and a plugin job).' <<<"$s" ||
  fail "default repo kind" "$s"
grep -qxF "_One Haiku call on the failed jobs' logs: a hint, check it before a rerun or fix._" "$t/summary" ||
  fail "the summary's last line" "$(cat "$t/summary")"

# a gh too old to know the flag: the log still arrives
rm "$b"
STUB_OLD_GH=1 ANTHROPIC_API_KEY=sk-test-123 run || fail "an old-gh run exited non-zero"
u=$(jq -r '.messages[0].content' "$b")
grep -qx 'FAIL: foo prints bar' <<<"$u" || fail "the log on an old gh" "$u"

# another repo's settings. Only the pattern's second branch matches, so an altered | or [ ] would bring the log's end
rm "$b"
TRIAGE_WORKFLOW=other.yml TRIAGE_REPO_KIND='a web app (unit tests)' TRIAGE_PATTERN='no such line|item\[[0-9]\] broke' \
  ANTHROPIC_API_KEY=sk-test-123 run || fail "a run with settings exited non-zero"
u=$(jq -r '.messages[0].content' "$b"); s=$(jq -r .system "$b")
grep -qxF 'item[3] broke' <<<"$u" && grep -qx 'filler 5' <<<"$u" && ! grep -q -e 'filler 6' -e FAIL <<<"$u" ||
  fail "TRIAGE_PATTERN" "$u"
grep -qxF 'repos/o/r/actions/workflows/other.yml/runs?branch=main&per_page=6' "$t/runs.args" || fail "TRIAGE_WORKFLOW in the URL" "$(cat "$t/runs.args")"
grep -q '^## Recent other\.yml runs on main' <<<"$u" || fail "TRIAGE_WORKFLOW in the heading" "$u"
grep -qxF 'You triage a failed CI run of a web app (unit tests).' <<<"$s" || fail "TRIAGE_REPO_KIND" "$s"

# real, its % plain in the summary and escaped in the notice
: > "$t/summary"; reply 'real: foo.test.sh fails 100% on the line foo.sh changed'
ANTHROPIC_API_KEY=sk-test-123 run || fail "a real run exited non-zero"
grep -q '^## CI triage: real$' "$t/summary" || fail "real summary" "$(cat "$t/summary")"
grep -qxF 'foo.test.sh fails 100% on the line foo.sh changed' "$t/summary" || fail "a % in the summary" "$(cat "$t/summary")"
grep -qxF '::notice title=ci-triage::real: foo.test.sh fails 100%25 on the line foo.sh changed' "$t/out" || fail "a % in the notice" "$(cat "$t/out")"

# an API error: unknown with its message, still exit 0
: > "$t/summary"; echo '{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}' > "$t/reply"
ANTHROPIC_API_KEY=sk-bad run || fail "an API error exited non-zero"
grep -q '^## CI triage: unknown$' "$t/summary" && grep -q 'invalid x-api-key' "$t/summary" || fail "error summary" "$(cat "$t/summary")"

# markdown around the label still parses, with no doubled label
: > "$t/summary"; reply '**Real**:foo.test.sh broke'
ANTHROPIC_API_KEY=sk-test-123 run || fail "a markdown run exited non-zero"
grep -qx '::notice title=ci-triage::real: foo.test.sh broke' "$t/out" || fail "markdown answer" "$(cat "$t/out")"

# a job that hit its time limit (cancelled, with steps) is read; one with no runner (no steps) or that passed isn't
: > "$t/summary"; rm "$b"; reply 'flake: slow.test.sh hit the time limit'
{ job 8 'ubuntu (4)' cancelled '[{"name": "suites"}]'; job 9 'macos (2)' cancelled '[]'; job 10 plugin success '[{"name": "x"}]'; } | jobs
ANTHROPIC_API_KEY=sk-test-123 run || fail "a timed-out run exited non-zero"
grep -q '^## CI triage: flake$' "$t/summary" || fail "a timed-out job got no verdict" "$(cat "$t/summary")"
u=$(jq -r '.messages[0].content' "$b")
grep -qxF '### job: ubuntu (4) (cancelled: it hit its time limit or was stopped)' <<<"$u" && grep -q '^FAIL: early' <<<"$u" ||
  fail "the timed-out job's heading or its earlier failure" "$u"
grep -qxF '2026-12-08T10:00:00.1Z == plugins/x/slow.test.sh' <<<"$u" && ! grep -q cleanup <<<"$u" &&
  grep -qxF '2026-12-08T10:30:00.1Z ##[error]The operation was canceled.' <<<"$u" || fail "the end of the timed-out job's log" "$u"
[ "$(grep -c '^### job: ' <<<"$u")" = 1 ] || fail "a job with no runner, or one that passed, was read" "$u"
job 9 'macos (2)' cancelled '[]' | jobs
: > "$t/summary"; rm "$t/curl.args"
ANTHROPIC_API_KEY=sk-test-123 run || fail "a runner-less run exited non-zero"
[ ! -e "$t/curl.args" ] || fail "called the API for a job with no runner"

# no readable log: unknown, and no API call
: > "$t/summary"; rm -f "$t/curl.args"
job 7 'shell (ubuntu-latest)' failure '[{"name": "suites"}]' | jobs
STUB_NO_LOG=1 ANTHROPIC_API_KEY=sk-test-123 run || fail "a no-log run exited non-zero"
grep -q '^## CI triage: unknown$' "$t/summary" && [ ! -e "$t/curl.args" ] || fail "no-log run" "$(cat "$t/summary")"
echo "ci-triage.test: ok"
