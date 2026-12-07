#!/usr/bin/env bash
# ci-triage.sh with gh and curl stubbed: a skip with no key, the request it sends, and a flake, a real and a failed
# verdict. No network, no real key.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
fail() { echo "ci-triage.test: $1${2:+: $2}" >&2; exit 1; }
mkdir "$t/bin"
cat > "$t/bin/gh" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  *runs/42/jobs*) printf '7\tshell (ubuntu-latest)\n' ;;
  *jobs/7/logs*) printf '2026-12-08T10:00:00.1234567Z == plugins/x/foo.test.sh\n2026-12-08T10:00:01.5Z FAIL: foo prints bar\n2026-12-08T10:00:02.5Z ##[error]Process completed with exit code 1.\n' ;;
  *pulls/5/files*) echo plugins/x/foo.sh ;;
  *workflows/test.yml/runs*) echo 'success abc1234 earlier landing' ;;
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

# no secret: says it skipped, exits 0, calls nothing
: > "$t/summary"
ANTHROPIC_API_KEY='' run || fail "a skip exited non-zero"
grep -q 'skipped: no ANTHROPIC_API_KEY' "$t/summary" || fail "no skip line" "$(cat "$t/summary")"
[ ! -e "$t/curl.args" ] || fail "called the API with no key"

# flake: the request's shape, and the verdict in the summary and an annotation, the key in neither
: > "$t/summary"; reply 'flake: foo.test.sh timed out on the runner'
ANTHROPIC_API_KEY=sk-test-123 run || fail "a flake run exited non-zero"
b=$t/curl.body
[ "$(jq -r .model "$b")" = claude-haiku-5-5 ] && [ "$(jq -r .max_tokens "$b")" = 300 ] || fail "model or max_tokens" "$(cat "$b")"
[ "$(jq -r '.messages | length' "$b")" = 1 ] && [ "$(jq -r '.messages[0].role' "$b")" = user ] || fail "messages"
u=$(jq -r '.messages[0].content' "$b")
grep -qx 'FAIL: foo prints bar' <<<"$u" || fail "the FAIL line, timestamp stripped" "$u"
grep -q '### job: shell (ubuntu-latest)' <<<"$u" && grep -qx plugins/x/foo.sh <<<"$u" && grep -q 'success abc1234' <<<"$u" ||
  fail "job name, changed files or main's runs missing" "$u"
jq -r .system "$b" | grep -q 'Is it yours' || fail "the skill's step 3 isn't in the system prompt"
grep -qx 'https://api.anthropic.com/v1/messages' "$t/curl.args" && grep -qx 'x-api-key: sk-test-123' "$t/curl.args" &&
  grep -qx 'anthropic-version: 2023-06-01' "$t/curl.args" || fail "url or headers" "$(cat "$t/curl.args")"
grep -q '^## CI triage: flake$' "$t/summary" || fail "flake summary" "$(cat "$t/summary")"
grep -qx '::notice title=ci-triage::flake: foo.test.sh timed out on the runner' "$t/out" || fail "flake notice" "$(cat "$t/out")"
! grep -q sk-test-123 "$t/out" "$t/summary" || fail "the key was printed"

# real
: > "$t/summary"; reply 'real: foo.test.sh fails on the line foo.sh changed'
ANTHROPIC_API_KEY=sk-test-123 run || fail "a real run exited non-zero"
grep -q '^## CI triage: real$' "$t/summary" || fail "real summary" "$(cat "$t/summary")"

# an API error: unknown with its message, still exit 0
: > "$t/summary"; echo '{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}' > "$t/reply"
ANTHROPIC_API_KEY=sk-bad run || fail "an API error exited non-zero"
grep -q '^## CI triage: unknown$' "$t/summary" && grep -q 'invalid x-api-key' "$t/summary" || fail "error summary" "$(cat "$t/summary")"

# markdown around the label still parses, with no doubled label
: > "$t/summary"; reply '**Real**:foo.test.sh broke'
ANTHROPIC_API_KEY=sk-test-123 run || fail "a markdown run exited non-zero"
grep -qx '::notice title=ci-triage::real: foo.test.sh broke' "$t/out" || fail "markdown answer" "$(cat "$t/out")"

# no readable log: unknown, and no API call
: > "$t/summary"; rm -f "$t/curl.args"
sed -i.bak 's/^  \*jobs\/7\/logs\*).*/  *jobs\/7\/logs*) exit 1 ;;/' "$t/bin/gh"
ANTHROPIC_API_KEY=sk-test-123 run || fail "a no-log run exited non-zero"
grep -q '^## CI triage: unknown$' "$t/summary" && [ ! -e "$t/curl.args" ] || fail "no-log run" "$(cat "$t/summary")"
echo "ci-triage.test: ok"
