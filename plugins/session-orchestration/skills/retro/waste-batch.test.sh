#!/usr/bin/env bash
# Self-check for waste-batch.py's build (the dry run): which sessions it keeps, and that the excerpt it would send
# carries none of the secrets planted in the transcript. send/fetch need the API and aren't run.
# Run: bash waste-batch.test.sh  (prints "ok" or the failed check).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
# A home whose path matches B64 (40+ chars of [A-Za-z0-9+/] with upper, lower and digit, as macOS's $TMPDIR can):
# HOME must turn into ~ before B64 runs, never <masked>.
home=$tmp/t.a/0123456789abcdef0123456789abcdef01234567/T/tmp.Aa1/home; p=$home/.claude/projects/-x-proj
mkdir -p "$p"
ts=$(python3 -c 'import datetime as d; print((d.datetime.now(d.timezone.utc) - d.timedelta(hours=2)).strftime("%Y-%m-%dT%H:%M:%S.000Z"))')
key='sk-ant-api03-Zq9xVb7Rt2LmN4pK8sW1yH6dF3gJ0cE5'
req() { printf '{"type":"assistant","timestamp":"%s","requestId":"r%s","message":{"usage":{"output_tokens":10},"content":[%s]}}\n' "$ts" "$1" "$2"; }
{
  printf '{"type":"agent-name","agentName":"acmecorp-task"}\n'
  printf '{"type":"user","timestamp":"%s","message":{"content":"Deploy with ANTHROPIC_API_KEY=%s, mail ops@acmecorp.example, cwd %s/work"}}\n' "$ts" "$key" "$home"
  req 1 '{"type":"tool_use","id":"t1","name":"Bash","input":{"command":"gh pr merge 7"}}'
  printf '{"type":"user","timestamp":"%s","permissionDecision":{"decision":"reject"},"message":{"content":[{"type":"tool_result","tool_use_id":"t1","is_error":true,"content":"denied by classifier"}]}}\n' "$ts"
  req 2 '{"type":"tool_use","id":"t2","name":"Bash","input":{"command":"gh pr merge 7"}}'
  req 3 '{"type":"text","text":"-----BEGIN RSA PRIVATE KEY-----\\nMIIEowIBAAKCAQEA0Zq9xVb7Rt2LmN4pK8sW1yH6dF3gJ0cE5/abc+def\\n-----END RSA PRIVATE KEY-----"}'
  req 4 '{"type":"text","text":"working"}'
  req 4 '{"type":"text","text":"working"}'
  req 4 "{\"type\":\"text\",\"text\":\"tail /tmp/claude-501/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$home")-x-proj/t.output\"}"
  req 5 "{\"type\":\"tool_use\",\"id\":\"t3\",\"name\":\"Edit\",\"input\":{\"file_path\":\"/a.txt\",\"old_string\":\"x\",\"new_string\":\"$(printf 'y%.0s' {1..55}) $home/z\"}}"
  # a denied call whose label is clipped to 60 chars right inside the home path
  req 6 "{\"type\":\"tool_use\",\"id\":\"t4\",\"name\":\"Bash\",\"input\":{\"command\":\"cat $(printf 'x%.0s' {1..40}) $home/notes.txt\"}}"
  printf '{"type":"user","timestamp":"%s","permissionDecision":{"decision":"reject"},"message":{"content":[{"type":"tool_result","tool_use_id":"t4","is_error":true,"content":"no"}]}}\n' "$ts"
  printf '{"type":"assistant","timestamp":"%s","isApiErrorMessage":true,"error":"rate_limit","message":{"content":[{"type":"text","text":"API Error: 429"}]}}\n' "$ts"
  # a key that scrub's first cut (2000 chars) splits: its head is too short for a mask, so it must be dropped
  printf '{"type":"user","timestamp":"%s","message":{"content":"x%s Wm4kTz8Qp2Lr7Yx3Nv6Bh1Dj5Gc9Fs0"}}\n' "$ts" "$(printf ' %.0s' {1..1989})"
  printf '"a stray line"\n'
} > "$p/aaaaaaaa-1111.jsonl"
# Under 5 requests, and a headless -p test session: both left out.
req 1 '{"type":"text","text":"hi"}' > "$p/bbbbbbbb-2222.jsonl"
{ printf '{"type":"user","entrypoint":"sdk-cli","timestamp":"%s","message":{"content":"probe"}}\n' "$ts"
  for i in 1 2 3 4 5 6; do req "$i" '{"type":"text","text":"x"}'; done; } > "$p/cccccccc-3333.jsonl"

# Never the real config: no deny file, no API key (send stops at "no API key" where it would POST). An empty
# SCRUB_DENY reads the deny file, which $home hasn't.
wb() { env -u XDG_CONFIG_HOME -u ANTHROPIC_API_KEY HOME="$home" CLAUDE_CONFIG_DIR="$home/.claude" SCRUB_DENY="$deny" python3 -I "$here/waste-batch.py" "$@"; }
fail() { echo "FAIL: $1"; echo "$out"; exit 1; }
deny=
out=$(wb build "$tmp/nd" --project x-proj 2>&1) && fail "built with no deny pattern"
grep -q 'no deny pattern' <<<"$out" || fail "no deny pattern"
out=$(wb build "$tmp/nd" --project x-proj --no-deny)
grep -q 'sessions: 1 to classify' <<<"$out" || fail "--project with no days"
# A class Python has no form for would be read as a literal set (failing open): it stops instead.
deny='acme[[:punct:]]'
out=$(wb build "$tmp/np" 7 2>&1) && fail "built with an unmapped class"
grep -q 'has no Python form' <<<"$out" || fail "unmapped class"
# The deny pattern is an ERE, as scrub-check's grep -E reads it: a POSIX class and a word edge.
deny='\<acme[[:alpha:]]+'
out=$(wb build "$tmp/out" 7)
sent=$(cat "$tmp/out/requests.jsonl")
grep -q 'sessions: 1 to classify · skipped 1 headless (-p, dontAsk), 1 under 5 requests' <<<"$out" || fail "session filter"
[ "$(wc -l < "$tmp/out/requests.jsonl")" -eq 1 ] || fail "one request"
for leak in "$key" Zq9xVb7Rt2LmN4pK8sW1yH6dF3gJ0cE5 Wm4kTz8Qp MIIEowIBAAKCAQEA ops@ acmecorp "$home" "$(sed 's/[^A-Za-z0-9]/-/g' <<<"$home")"; do
  ! grep -qF -- "$leak" <<<"$sent" || fail "leaked: $leak"
done
for row in 'U Deploy with ANTHROPIC_API_KEY=<masked>, mail <email>, cwd ~/work' 'D Bash: gh pr merge 7 -> denied' 'A working x2' \
           "T Edit: /a.txt -\\\"x\\\" +\\\"$(printf 'y%.0s' {1..55}) ~/z\\\"" 'E rate_limit: API Error: 429' 'Session: <private>-task' 'A tail /tmp/claude-501/~-x-proj/t.output' ' ~/notes.\u2026 -> no'; do
  grep -qF -- "$row" <<<"$sent" || fail "missing row: $row"
done
grep -q '"output_config": {"format": {"type": "json_schema", "schema": {' <<<"$sent" || fail "structured output"
! grep -q '"model"' <<<"$sent" || fail "the model is send's"

# send: a request whose batch hasn't ended is left out; one whose result errored goes again.
printf 'msgbatch_p\taaaaaaaa-1111\n' > "$tmp/out/sent.tsv"
out=$(wb send "$tmp/out" 2>&1) && fail "send with nothing to send"
grep -q 'nothing left to send' <<<"$out" || fail "a pending request is left out"
printf '{"custom_id": "aaaaaaaa-1111", "result": {"type": "expired"}}\n' > "$tmp/out/results-msgbatch_p.jsonl"
out=$(wb send "$tmp/out" 2>&1) && fail "send with no API key"
grep -q 'no API key' <<<"$out" || fail "an expired request goes again"

# report: a canned batch result (one session, two findings, its JSON as the text block), an errored one, a cut one.
# msgbatch_p's expired result for the same session is superseded by it, not counted as failed.
printf 'msgbatch_x\tclaude-sonnet-5-5\t3\t\n' > "$tmp/out/batches.tsv"
f1='{"type":"stall","label":"Idle after rate limit","turns":0,"minutes":120,"evidence":"+0 E rate_limit","cause":"429","heuristic":"countable","fix":"wake on 429"}'
f2='{"type":"wasted_turns","label":"retry after denial","turns":2,"minutes":1,"evidence":"+0 D","cause":"retry","heuristic":"counted","fix":"none"}'
python3 -I -c 'import json, sys
msg = lambda text, stop: {"type": "succeeded", "message": {"usage": {"input_tokens": 1000000, "output_tokens": 0}, "stop_reason": stop, "content": [{"type": "text", "text": text}]}}
print(json.dumps({"custom_id": "aaaaaaaa-1111", "result": msg(json.dumps({"outcome": "abandoned", "waste_share": 0.5, "findings": [json.loads(a) for a in sys.argv[1:]]}), "end_turn")}))
print(json.dumps({"custom_id": "zzz", "result": {"type": "errored"}}))
print(json.dumps({"custom_id": "yyy", "result": msg("{\"outcome\": \"do", "max_tokens")}))' "$f1" "$f2" > "$tmp/out/results-msgbatch_x.jsonl"
out=$(python3 -I "$here/waste-batch.py" report "$tmp/out")
for row in 'Sessions classified: 1 of 1 · failed: 1 errored, 1 no JSON report (max_tokens) · batch cost $2.00' '| stall | 1 | 1 | 0 | 120 | 0 | 1 | 0 |' \
           '| stall | idle after rate limit | 1 | 0 | 120 | acmecorp-task (aaaaaaaa): +0 E rate_limit | wake on 429 |' 'abandoned 1'; do
  grep -qF -- "$row" <<<"$out" || fail "report row: $row"
done
! grep -q 'retry after denial' <<<"$out" || fail "a counted finding isn't a miss"
out=$(wb send "$tmp/out" 2>&1) && fail "send with nothing to send"
grep -q 'nothing left to send' <<<"$out" || fail "an answered request is left out"
echo ok
