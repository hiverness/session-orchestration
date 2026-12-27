#!/usr/bin/env bash
# ci-triage.sh with gh and curl stubbed: a skip with no key, the request it sends, and a flake, a real and a failed
# verdict, a log with colour codes on a new and an old gh, and the TRIAGE_* settings, and which
# cancelled jobs it reads, and the way in without a key (federation). No network, no real key.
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
  *jobs/11/logs*)   # node --test: a test's title once it ends, a file's path only in a stack trace; then silence
    printf '2026-12-08T10:00:00.1Z > node --test src/**/*.test.ts\n2026-12-08T10:00:01.1Z     at file:///w/src/old.test.ts:3:1\n'
    printf '2026-12-08T10:00:01.2Z ✔ passes %s (0.3ms)\n' 1 2 3
    printf '2026-12-08T10:03:27.4Z ##[error]The operation was canceled.\n2026-12-08T10:03:28.1Z cleanup\n' ;;
  *jobs/12/logs*) cat "$STUB_DIR/log" ;;
  *pulls/5/files*) jq -r "${@: -1}" "$STUB_DIR/files" ;;
  *workflows/*/runs*) printf '%s\n' "$@" > "$STUB_DIR/runs.args"; echo 'success abc1234 earlier landing' ;;
  *) echo "gh stub: unexpected $*" >&2; exit 1 ;;
esac
EOF
cat > "$t/bin/curl" <<'EOF'
#!/usr/bin/env bash
# Headers from -H @FILE are recorded as if given inline; each endpoint has its own name, reply and HTTP code.
case "$*" in *v1/messages*) n=curl ;; *v1/oauth/token*) n=exchange ;; *oidc.example*) n=oidc ;; esac
printf '%s\n' "$@" > "$STUB_DIR/$n.args"; printf '%s\n' "$@" >> "$STUB_DIR/all.args"
: > "$STUB_DIR/$n.headers"; out=/dev/stdout; code=
while [ $# -gt 0 ]; do
  case $1 in
    -H) case $2 in @*) cat "${2#@}" ;; *) printf '%s\n' "$2" ;; esac >> "$STUB_DIR/$n.headers"; shift ;;
    --data-binary) cp "${2#@}" "$STUB_DIR/$n.body"; shift ;;
    -o) out=$2; shift ;;
    -w) code=1; shift ;;
  esac
  shift
done
case $n in curl) cat "$STUB_DIR/reply" ;; *) cat "$STUB_DIR/$n.reply" > "$out" ;; esac
[ -z "$code" ] || cat "$STUB_DIR/$n.code"
EOF
cat > "$t/bin/jq" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" >> "$STUB_DIR/all.args"
exec "$REAL_JQ" "$@"
EOF
chmod +x "$t/bin/gh" "$t/bin/curl" "$t/bin/jq"
REAL_JQ=$(command -v jq); export REAL_JQ
unset ANTHROPIC_FEDERATION_RULE_ID ANTHROPIC_ORGANIZATION_ID ANTHROPIC_SERVICE_ACCOUNT_ID ANTHROPIC_WORKSPACE_ID \
  ACTIONS_ID_TOKEN_REQUEST_URL ACTIONS_ID_TOKEN_REQUEST_TOKEN
run() { PATH="$t/bin:$PATH" STUB_DIR=$t GITHUB_REPOSITORY=o/r RUN_ID=42 PR=5 GITHUB_STEP_SUMMARY=$t/summary \
  "$here/ci-triage.sh" > "$t/out" 2> "$t/err"; }
# As the API answers when the model thinks: a thinking block, its text left out, before the text.
reply() { jq -n --arg s "$1" '{type: "message", role: "assistant", stop_reason: "end_turn",
  content: [{type: "thinking", thinking: "", signature: "sig"}, {type: "text", text: $s}]}' > "$t/reply"; }

job() { jq -nc --argjson id "$1" --arg name "$2" --arg c "$3" --argjson steps "$4" '{id: $id, name: $name, conclusion: $c, steps: $steps}'; }
file() { jq -nc --arg s "$1" --arg f "$2" --arg p "${3:-}" '{status: $s, filename: $f, patch: $p}'; }
files() { jq -s . > "$t/files"; }
file modified plugins/x/foo.sh | files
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
[ "$(jq -r .thinking.type "$b")" = disabled ] || fail "thinking is not off" "$(jq -c .thinking "$b")"
[ "$(jq -r '.messages | length' "$b")" = 1 ] && [ "$(jq -r '.messages[0].role' "$b")" = user ] || fail "messages"
u=$(jq -r '.messages[0].content' "$b")
grep -qx 'FAIL: foo prints bar' <<<"$u" || fail "the FAIL line, colour codes and timestamp stripped" "$u"
grep -q '### job: shell (ubuntu-latest)' <<<"$u" && grep -qxF 'plugins/x/foo.sh (modified)' <<<"$u" && grep -q 'success abc1234' <<<"$u" ||
  fail "job name, changed files or main's runs missing" "$u"
jq -r .system "$b" | grep -q 'Is it yours' || fail "the skill's step 3 isn't in the system prompt"
grep -qx 'https://api.anthropic.com/v1/messages' "$t/curl.args" && grep -qx 'x-api-key: sk-test-123' "$t/curl.headers" &&
  grep -qx 'anthropic-version: 2023-06-01' "$t/curl.headers" || fail "url or headers" "$(cat "$t/curl.args" "$t/curl.headers")"
! grep -q sk-test-123 "$t/all.args" || fail "the key is in a process's arguments"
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

# no verdict to read: unknown, and the notice says why
why() { ANTHROPIC_API_KEY=sk-test-123 run || fail "$1: exited non-zero"
  grep -qxF "::notice title=ci-triage::unknown: no verdict: $2" "$t/out" || fail "$1" "$(cat "$t/out")"; }
echo '{"type":"message","stop_reason":"max_tokens","content":[{"type":"thinking","thinking":"","signature":"sig"}]}' > "$t/reply"
why "an answer with only a thinking block" 'the answer has no text (stop_reason: max_tokens)'
echo '{"type":"message","stop_reason":"refusal","content":[]}' > "$t/reply"
why "an empty answer" 'the answer has no text (stop_reason: refusal)'
: > "$t/reply"; why "no response" 'the API gave no readable answer'
echo '<html>' > "$t/reply"; why "a response that is no JSON" 'the API gave no readable answer'
reply 'I cannot tell'; why "an answer with no label" 'the answer has no label: I cannot tell'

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

# a time-limit cut on a PR that adds or changes a test. Nothing names what hung: the model's flake becomes real
cut() { : > "$t/summary"; rm -f "$b"
  job "$1" check cancelled "[{\"name\": \"setup\", \"conclusion\": \"success\"}, {\"name\": \"$2\", \"conclusion\": \"cancelled\"}]" | jobs
  ANTHROPIC_API_KEY=sk-test-123 run || fail "a cut run exited non-zero"; u=$(jq -r '.messages[0].content' "$b"); }
is() { grep -q "^::notice title=ci-triage::$1: " "$t/out" || fail "$2: not $1" "$(cat "$t/out")"; }
reply 'flake: every listed test had passed'
{ file modified README.md '+readme'; file added src/new.test.ts '+test("waits", () => new Promise(() => {}))'; } | files
cut 11 'Run npm test'; is real "a hang the log doesn't name, with a test the PR adds"
grep -q '^check hit its time limit.*src/new\.test\.ts.*The model said flake: every listed test had passed' "$t/summary" ||
  fail "the reason for real" "$(cat "$t/summary")"
grep -qxF -e '--- cut during the step: Run npm test; seconds with no output before the cut: 206' <<<"$u" || fail "the step and the silence" "$u"
grep -qxF 'src/new.test.ts (added)' <<<"$u" && grep -qF '+test("waits"' <<<"$u" && ! grep -qF '+readme' <<<"$u" ||
  fail "the added test's status and diff" "$u"
grep -qF '"every listed test passed" clears nothing' <<<"$(jq -r .system "$b")" || fail "the time-limit rule isn't in the system prompt"
# the model says flake for each of these cuts. Side by side, each in its own folder: VERDICT WHAT STEP PR-FILE LAST-LINE [SILENT-UNTIL]
check() {
  local d; d=$(mktemp -d "$t/cut.XXXXXX"); cp "$t/reply" "$d/"
  file "${status:-modified}" "$4" | jq -s . > "$d/files"
  jq -n --arg s "$3" '{jobs: [{id: 12, name: "check", conclusion: "cancelled", steps: [{name: $s, conclusion: "cancelled"}]}]}' > "$d/jobs"
  printf '2026-12-08T10:00:00.1Z %s\n2026-12-08T10:%s.1Z ##[error]The operation was canceled.\n' "$5" "${6:-30:00}" > "$d/log"
  PATH="$t/bin:$PATH" STUB_DIR=$d GITHUB_REPOSITORY=o/r RUN_ID=42 PR=5 GITHUB_STEP_SUMMARY=$d/summary ANTHROPIC_API_KEY=sk-test-123 \
    "$here/ci-triage.sh" > "$d/out" 2>&1 || true
  grep -q "^::notice title=ci-triage::$1: " "$d/out" || { echo "$2: not $1"; cat "$d/out"; } > "$d/bad"
}
check real 'a suite the PR changes' 'shell suites' x/slow.test.sh '== x/slow.test.sh' &
check real 'only finished files named' 'Run npx vitest' src/new.test.ts 'PASS src/old.test.ts' &
check real 'an absolute path' 'Run npm test' src/new.test.ts 'RUNS /w/r/src/new.test.ts' &
check flake 'a suite the PR does not touch' 'shell suites' x/foo.test.sh '== x/slow.test.sh' &
wait
check flake 'a name inside a longer one' 'Run npm test' src/data.test.ts 'RUNS a.test.ts' &
check flake 'pytest -v names another file' 'Run pytest -v' tests/test_ui.py 'tests/test_net.py::test_fetch' &
check flake 'an install step' 'Run npm install -g pnpm@latest' src/new.test.ts 'fetching' &
check flake 'an install step for tests' 'Install test dependencies' src/new.test.ts 'fetching' &
wait
check flake 'a job stopped while printing' 'Run npm test' src/new.test.ts 'ok 1' 00:05 &
check flake 'a document called spec' 'Run npm test' docs/feature-spec.md 'ok 1' &
status=removed check flake 'a test the PR removes' 'Run npm test' src/old.test.ts 'ok 1' &
check flake 'a PR that changes no test' 'Run npm test' README.md 'ok 1' &
wait
[ "$(find "$t"/cut.* -name out | wc -l)" -eq 12 ] || fail "a time-limit case did not run"
bad=$(find "$t"/cut.* -name bad -size +0 -exec cat {} +)
[ -z "$bad" ] || fail "a time-limit case" "$bad"

job 9 'macos (2)' cancelled '[]' | jobs
: > "$t/summary"; rm "$t/curl.args"
ANTHROPIC_API_KEY=sk-test-123 run || fail "a runner-less run exited non-zero"
[ ! -e "$t/curl.args" ] || fail "called the API for a job with no runner"

# no readable log: unknown, and no API call
: > "$t/summary"; rm -f "$t/curl.args"
job 7 'shell (ubuntu-latest)' failure '[{"name": "suites"}]' | jobs
STUB_NO_LOG=1 ANTHROPIC_API_KEY=sk-test-123 run || fail "a no-log run exited non-zero"
grep -q '^## CI triage: unknown$' "$t/summary" && [ ! -e "$t/curl.args" ] || fail "no-log run" "$(cat "$t/summary")"

# no key, the federation settings: GitHub's token is exchanged, and the call carries the exchanged one
fed() { (export ANTHROPIC_API_KEY='' ANTHROPIC_FEDERATION_RULE_ID=fdrl_1 ANTHROPIC_ORGANIZATION_ID=org-uuid \
  ACTIONS_ID_TOKEN_REQUEST_URL='https://oidc.example/token?api-version=2' ACTIONS_ID_TOKEN_REQUEST_TOKEN=SECRET-request
  [ $# = 0 ] || export "$@"; run); }
fresh() { : > "$t/summary"; : > "$t/all.args"; rm -f "$t"/{curl,oidc,exchange}.{args,headers,body}
  echo '{"value": "SECRET-oidc"}' > "$t/oidc.reply"; echo 200 > "$t/oidc.code"
  echo '{"access_token": "SECRET-access", "token_type": "Bearer", "expires_in": 600}' > "$t/exchange.reply"; echo 200 > "$t/exchange.code"; }
quiet() { ! grep -q SECRET "$t/out" "$t/err" "$t/summary" "$t/all.args" || fail "$1: a token in the log or in arguments"; }
reply 'flake: runner lost'
fresh; fed || fail "a federated run exited non-zero"
grep -qxF 'https://oidc.example/token?api-version=2&audience=https://api.anthropic.com' "$t/oidc.args" &&
  grep -qx 'authorization: Bearer SECRET-request' "$t/oidc.headers" || fail "the OIDC request" "$(cat "$t/oidc.args")"
grep -qx 'https://api.anthropic.com/v1/oauth/token' "$t/exchange.args" && grep -qx 'content-type: application/json' "$t/exchange.headers" ||
  fail "the exchange request" "$(cat "$t/exchange.args")"
want='{"grant_type":"urn:ietf:params:oauth:grant-type:jwt-bearer","assertion":"SECRET-oidc","federation_rule_id":"fdrl_1","organization_id":"org-uuid"}'
[ "$(jq -c . "$t/exchange.body")" = "$want" ] || fail "the exchange body" "$(cat "$t/exchange.body")"
[ "$(sort "$t/curl.headers")" = "$(printf '%s\n' 'anthropic-version: 2026-10-21' 'authorization: Bearer SECRET-access' 'content-type: application/json')" ] ||
  fail "the federated call's headers" "$(cat "$t/curl.headers")"
grep -q '^## CI triage: flake$' "$t/summary" || fail "a federated verdict" "$(cat "$t/summary")"
quiet "a federated run"

# the optional ids are sent when set, and left out when empty
fresh; fed ANTHROPIC_SERVICE_ACCOUNT_ID=svac_1 ANTHROPIC_WORKSPACE_ID= || fail "a run with an account exited non-zero"
[ "$(jq -c '[.service_account_id, has("workspace_id")]' "$t/exchange.body")" = '["svac_1",false]' ] || fail "optional ids" "$(cat "$t/exchange.body")"
fresh; fed ANTHROPIC_WORKSPACE_ID=wrkspc_1 || fail "a run with a workspace exited non-zero"
[ "$(jq -r .workspace_id "$t/exchange.body")" = wrkspc_1 ] || fail "workspace id" "$(cat "$t/exchange.body")"

# both ways in: the key wins, nothing is exchanged
fresh; fed ANTHROPIC_API_KEY=sk-test-123 || fail "a run with both exited non-zero"
grep -qx 'x-api-key: sk-test-123' "$t/curl.headers" && [ ! -e "$t/oidc.args" ] && [ ! -e "$t/exchange.args" ] || fail "the key doesn't win"

# a fork's PR (no OIDC token offered), and half the settings: a clean skip, no call
fresh; fed ACTIONS_ID_TOKEN_REQUEST_URL= ACTIONS_ID_TOKEN_REQUEST_TOKEN= || fail "a fork's run exited non-zero"
grep -q '^::notice title=ci-triage::skipped: GitHub offers this job no OIDC token' "$t/out" && [ ! -s "$t/all.args" ] || fail "a fork's skip" "$(cat "$t/out")"
fresh; fed ANTHROPIC_ORGANIZATION_ID= || fail "a run with half the settings exited non-zero"
grep -q '^::notice title=ci-triage::skipped: no ANTHROPIC_API_KEY' "$t/out" && [ ! -s "$t/all.args" ] || fail "half the settings" "$(cat "$t/out")"

# GitHub gives no token, the exchange is refused, or it answers no JSON: unknown with the reason, exit 0, no API call
fresh; echo '{"message": "nope"}' > "$t/oidc.reply"; echo 403 > "$t/oidc.code"
fed || fail "a refused OIDC request exited non-zero"
grep -q '^::notice title=ci-triage::unknown: .*no OIDC token (HTTP 403)' "$t/out" && [ ! -e "$t/exchange.args" ] || fail "a refused OIDC request" "$(cat "$t/out")"
quiet "a refused OIDC request"
fresh; echo '{"type":"error","error":{"type":"authentication_error","message":"Authentication failed"}}' > "$t/exchange.reply"; echo 401 > "$t/exchange.code"
fed || fail "a refused exchange exited non-zero"
grep -q '^::notice title=ci-triage::unknown: .*exchange failed (HTTP 401): Authentication failed' "$t/out" && [ ! -e "$t/curl.args" ] ||
  fail "a refused exchange" "$(cat "$t/out")"
quiet "a refused exchange"
fresh; echo '<html>' > "$t/exchange.reply"; echo 502 > "$t/exchange.code"
fed || fail "a broken exchange exited non-zero"
grep -q '^::notice title=ci-triage::unknown: .*exchange failed (HTTP 502)' "$t/out" && [ ! -e "$t/curl.args" ] || fail "a broken exchange" "$(cat "$t/out")"
echo "ci-triage.test: ok"
