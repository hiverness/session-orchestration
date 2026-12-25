#!/usr/bin/env bash
# The samples beside this file are what the coordinator app (hivemind) parses: one per command, named in
# ../interfaces/app.md, "What the app reads from the plugin". This runs each command on a made-up home with a pinned
# clock and prices, and compares its stdout byte for byte. A difference is a format change: agree it with hivemind first,
# then rewrite the samples. Run: bash fixtures.test.sh [--update]  (prints "ok", or a diff per changed sample).
set -euo pipefail; unset XDG_CONFIG_HOME XDG_CACHE_HOME XDG_STATE_HOME CLAUDECODE SO_HOST SO_APP_PID CLAUDE_CODE_SESSION_ID SESSION_STATUS_MAX_RESUME
here=$(cd "$(dirname "$0")" && pwd); update=; [ "${1:-}" != --update ] || update=1
. "$here/../hooks/grants.sh"
tmp=$(cd "$(mktemp -d)" && pwd -P); pids=(); trap 'kill ${pids[@]+"${pids[@]}"} 2>/dev/null || :; rm -rf "$tmp"' EXIT
home=$tmp/home root=$tmp/home/proj other=$tmp/home/other bin=$tmp/bin now=1791892800   # 2026-10-13T12:00:00Z
munge() { sed 's/[^A-Za-z0-9]/-/g' <<<"$1"; }
export TZ=UTC HOME=$home CLAUDE_CONFIG_DIR=$home/.claude RATES=4,20,0.2,8
sd=$home/.local/state/session-orchestration tr=$home/.claude/projects/$(munge "$root") u=$home/.cache/session-status/usage
mkdir -p "$bin" "$root" "$other" "$sd" "$tr" "$home/.claude/projects/$(munge "$other")" "$u"

# the clock: `date +FORMAT` without a time of its own prints the pinned one
real=$(command -v date)
cat > "$bin/date" <<EOF
#!/bin/bash
for a; do case \$a in -r|-d*|-j|-v*) exec $real "\$@" ;; esac; done
$real -r $now "\$@" 2>/dev/null || exec $real -d @$now "\$@"
EOF
# the session listing, and agy's usage: AGY_USED percent of its weekly pools, back in 3.5 days
cat > "$bin/claude" <<EOF
#!/bin/bash
[ "\${1:-}" != agents ] || cat $tmp/agents.json
EOF
cat > "$bin/agy" <<EOF
#!/bin/bash
case "\$1 \${2:-}" in
  "usage --json") w="{\"window\":\"weekly\",\"remaining_fraction\":\$(awk -v p="\${AGY_USED:-4}" 'BEGIN { print (100 - p) / 100 }'),\"reset_time\":\"2026-10-17T00:00:00Z\"}"
    echo "{\"command\":{\"data\":{\"groups\":[{\"name\":\"Gemini Models\",\"buckets\":[\$w]},{\"name\":\"Claude and GPT models\",\"buckets\":[\$w]}]}}}" ;;
esac
EOF
printf '#!/bin/sh\nexit 1\n' > "$bin/gh"; chmod +x "$bin"/*; export PATH=$bin:$PATH

for r in "$root" "$other"; do
  git -C "$r" init -q -b main; git -C "$r" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
  mkdir -p "$r/.claude"; printf '#!/bin/sh\nexit 2\n' > "$r/.claude/session-status-adapter"; chmod +x "$r/.claude/session-status-adapter"
  mkdir -p "$sd/projects/$(munge "$r")/replies"
done
echo '{"coordinator": {"purpose": "the web shop", "parent": "org-coordinator"}, "plan": {"models": {"build": "gemini-4-neon/high,opus/medium"}, "advisor": {"mechanical": "opus"}}}' > "$root/.claude/coordination.local.json"
echo '{"coordinator": {"purpose": "the API"}}' > "$other/.claude/coordination.local.json"
printf '%s\t%s\t2\tapp\n%s\t%s\t1\n' "$root" "$home/.claude" "$other" "$home/.claude" > "$sd/coordinators.tsv"

# live processes, for the host column: one the app started, one in a terminal
lproc() { env -i PATH="$PATH" "$@" python3 -c 'import time; time.sleep(300)' >/dev/null 2>&1 & pids+=($!); }
lproc SO_HOST=app; lproc A=b
co=c0c0c0c0-1111-4111-8111-111111111111 wk=aaaaaaaa-1111-4111-8111-111111111111 ad=dddddddd-1111-4111-8111-111111111111
cat > "$tmp/agents.json" <<EOF
[{"sessionId":"$co","name":"proj-coordinator","cwd":"$root","kind":"interactive","status":"idle","pid":${pids[0]}},
 {"sessionId":"$wk","name":"proj-cart","cwd":"$root/.worktrees/proj-cart","kind":"background","status":"busy","state":"working","pid":${pids[1]}},
 {"sessionId":"$ad","name":"other-fix","cwd":"$other","kind":"interactive","status":"waiting","pid":${pids[1]}}]
EOF

# Transcripts. proj-cart (build): a todo in progress, a denied and an approved call, a PR opened and merged, done;
# proj-cart-review, its review; the coordinator; other-fix, in the other project.
mkdir -p "$home/.claude/projects/$(munge "$root/.worktrees/proj-cart")"
cat > "$home/.claude/projects/$(munge "$root/.worktrees/proj-cart")/$wk.jsonl" <<EOF
{"type":"agent-name","agentName":"proj-cart"}
{"type":"user","timestamp":"2026-10-13T09:00:00.000Z","cwd":"$root/.worktrees/proj-cart","message":{"content":"Work on proj-cart: round the totals"}}
{"type":"assistant","timestamp":"2026-10-13T09:00:10.000Z","requestId":"w1","message":{"model":"claude-opus-5-6","usage":{"input_tokens":1000,"output_tokens":500,"cache_read_input_tokens":20000,"cache_creation_input_tokens":30000},"content":[{"type":"text","text":"Reading the cart."},{"type":"tool_use","id":"t1","name":"Bash","input":{"command":"git push origin main","description":"Push"}}]}}
{"type":"user","timestamp":"2026-10-13T09:00:12.000Z","permissionDecision":{"decision":"reject","source":"hook","reasonType":"hook","reasonCode":"hook:PreToolUse"},"message":{"content":[{"type":"tool_result","tool_use_id":"t1","is_error":true,"content":"blocked"}]}}
{"type":"assistant","timestamp":"2026-10-13T09:20:00.000Z","requestId":"w2","message":{"model":"claude-opus-5-6","usage":{"input_tokens":10,"output_tokens":800,"cache_read_input_tokens":60000,"cache_creation_input_tokens":4000},"content":[{"type":"tool_use","id":"t2","name":"Bash","input":{"command":"gh pr create -R o/proj --title cart --body x"}}]}}
{"type":"user","timestamp":"2026-10-13T09:20:05.000Z","permissionDecision":{"decision":"accept","source":"user_temporary","grantScope":"once","reasonCode":"safetyCheck"},"message":{"content":[{"type":"tool_result","tool_use_id":"t2","content":"https://github.com/o/proj/pull/5"}]}}
{"type":"assistant","timestamp":"2026-10-13T10:00:00.000Z","requestId":"w3","message":{"model":"claude-opus-5-6","usage":{"input_tokens":10,"output_tokens":200,"cache_read_input_tokens":64000,"cache_creation_input_tokens":900},"content":[{"type":"tool_use","id":"t3","name":"Bash","input":{"command":"gh pr merge 5 -R o/proj --rebase"}}]}}
{"type":"user","timestamp":"2026-10-13T10:00:04.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"t3","content":"merged"}]}}
{"type":"assistant","timestamp":"2026-10-13T10:05:00.000Z","requestId":"w4","message":{"model":"claude-opus-5-6","usage":{"input_tokens":10,"output_tokens":100,"cache_read_input_tokens":65000,"cache_creation_input_tokens":300},"content":[{"type":"tool_use","id":"t4","name":"mcp__session-orchestration__reply","input":{"text":"proj-cart done","done":"pr"}}]}}
{"type":"user","timestamp":"2026-10-13T10:05:02.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"t4","content":"Sent to proj-coordinator."}]}}
{"type":"assistant","timestamp":"2026-10-13T11:50:00.000Z","requestId":"w5","message":{"model":"claude-opus-5-6","usage":{"input_tokens":10,"output_tokens":90,"cache_read_input_tokens":65400,"cache_creation_input_tokens":200},"content":[{"type":"text","text":"Watching the run on main."},{"type":"tool_use","id":"t5","name":"TodoWrite","input":{"todos":[{"content":"Watch main","status":"in_progress","activeForm":"Watching main"}]}}]}}
EOF
cat > "$tr/bbbbbbbb-1111-4111-8111-111111111111.jsonl" <<EOF
{"type":"agent-name","agentName":"proj-cart-review-proj-5-r1"}
{"type":"user","timestamp":"2026-10-13T09:30:00.000Z","cwd":"$root","message":{"content":"Review o/proj#5"}}
{"type":"assistant","timestamp":"2026-10-13T09:31:00.000Z","requestId":"v1","message":{"model":"claude-sonnet-5-6","usage":{"input_tokens":2000,"output_tokens":1000,"cache_creation_input_tokens":20000},"content":[{"type":"text","text":"No findings."}]}}
EOF
cat > "$tr/$co.jsonl" <<EOF
{"type":"agent-name","agentName":"proj-coordinator"}
{"type":"user","timestamp":"2026-10-13T08:00:00.000Z","cwd":"$root","message":{"content":"Act as a coordinator."}}
{"type":"assistant","timestamp":"2026-10-13T08:00:20.000Z","requestId":"k1","message":{"model":"claude-opus-5-6[1m]","usage":{"input_tokens":500,"output_tokens":300,"cache_read_input_tokens":15000,"cache_creation_input_tokens":25000},"content":[{"type":"text","text":"One task runs: proj-cart."},{"type":"tool_use","id":"c1","name":"Bash","input":{"command":"/p/swarm coord start"}}]}}
EOF
cat > "$home/.claude/projects/$(munge "$other")/$ad.jsonl" <<EOF
{"type":"agent-name","agentName":"other-fix"}
{"type":"user","timestamp":"2026-10-13T11:00:00.000Z","cwd":"$other","message":{"content":"Work on other-fix: the parser"}}
{"type":"assistant","timestamp":"2026-10-13T11:01:00.000Z","requestId":"o1","message":{"model":"claude-haiku-5-5","usage":{"input_tokens":3000,"output_tokens":100},"content":[{"type":"tool_use","id":"o1","name":"Bash","input":{"command":"npm test","description":"Run the tests"}}]}}
EOF
find "$home/.claude/projects" -name '*.jsonl' -exec touch -t 202610131150 {} +

# Starts for kinds, a Gemini run beside them (its merge is #6), and the host's PRs and CI runs for merges.
h() { printf %s "$1" | sha256_of | cut -c1-12; }
cat > "$sd/usage.jsonl" <<EOF
{"t":1791881990,"k":"start","what":"build","model":"opus","effort":"medium","sess":"$(h proj-cart)","alt":1,"pick":"order"}
{"t":1791883790,"k":"start","what":"review","model":"sonnet","effort":"high","sess":"$(h proj-cart-review-proj-5-r1)"}
{"t":1791885000,"k":"start","what":"build","model":"gemini-4-neon","effort":"high","sess":"$(h proj-stock)","alt":0,"pick":"order"}
{"t":1791885600,"k":"start","what":"scan","model":"haiku","effort":"low"}
EOF
agy=$home/.cache/session-status/agy; mkdir -p "$agy"
printf 'proj-stock · proj-stock · merged\nPR: https://github.com/o/proj/pull/6\n' > "$sd/projects/$(munge "$root")/replies/proj-stock.md"
echo "{\"name\":\"proj-stock\",\"kind\":\"build\",\"model\":\"gemini-4-neon\",\"effort\":\"high\",\"root\":\"$root\",\"report\":\"$sd/projects/$(munge "$root")/replies/proj-stock.md\",\"at\":1791885010,\"u0\":4}" > "$agy/proj-stock.meta"
echo '{"status":"SUCCESS","rc":0,"at":1791886810,"u1":7}' > "$agy/proj-stock.end"
echo '{"type":"user","message":{"content":"brief"}}' > "$agy/proj-stock.transcript.jsonl"
cat > "$tmp/prs.json" <<'EOF'
[{"number":5,"createdAt":"2026-10-13T09:20:05Z","mergedAt":"2026-10-13T10:02:00Z","headRefName":"proj-cart","title":"cart","reviews":[{"state":"CHANGES_REQUESTED"}]},
 {"number":6,"createdAt":"2026-10-13T10:10:00Z","mergedAt":"2026-10-13T10:40:00Z","headRefName":"proj-stock","title":"stock","reviews":[]},
 {"number":7,"createdAt":"2026-10-13T11:00:00Z","mergedAt":null,"headRefName":"proj-cart-2","title":"cart again","body":"Fixes #5","reviews":[]}]
EOF
cat > "$tmp/runs.json" <<'EOF'
[{"headBranch":"proj-cart","conclusion":"failure","createdAt":"2026-10-13T09:21:00Z"},{"headBranch":"proj-cart","conclusion":"success","createdAt":"2026-10-13T09:40:00Z"},
 {"headBranch":"proj-stock","conclusion":"success","createdAt":"2026-10-13T10:11:00Z"}]
EOF

fail=0
# same NAME FILE: FILE, the made-up home as /home/u, is the sample NAME. The rows of retro.py's per-session tables are
# sorted: it reads the folders in the file system's order, which differs between machines.
same() {
  sed -e "s|$home|/home/u|g" -e "s|$(munge "$home")|-home-u|g" -e 's/(as of [0-9:]*)/(as of 12:00)/g' "$2" > "$tmp/now.txt"
  case $1 in tools.tsv|units.tsv|sessions.tsv|spend-*) { head -1 "$tmp/now.txt"; tail -n +2 "$tmp/now.txt" | LC_ALL=C sort; } > "$tmp/sorted"; mv "$tmp/sorted" "$tmp/now.txt" ;; esac
  [ -z "$update" ] || cp "$tmp/now.txt" "$here/$1"
  diff -u "$here/$1" "$tmp/now.txt" || { echo "$1 changed"; fail=1; }
  grep -qF "\`$1\`" "$here/../interfaces/app.md" || { echo "$1: not named in interfaces/app.md"; fail=1; }
}
# check NAME RC CMD…: CMD, run in the project, exits RC and prints the sample NAME
check() {
  local n=$1 want=$2 rc=0; shift 2
  (cd "$root" && "$@") > "$tmp/out" 2> "$tmp/err" || rc=$?
  [ "$rc" = "$want" ] || { echo "$n: exit $rc, not $want: $*"; cat "$tmp/err"; fail=1; }
  same "$n" "$tmp/out"
}
sw=$here/../skills/orchestrating-sessions/swarm
retro() { python3 -I "$here/../skills/retro/retro.py" --until 2026-10-13T12:00:00 "$@"; }

check activity.tsv 0 "$sw" status activity --all-projects
check activity-header.tsv 0 "$sw" status activity --header --all-projects
check activity-header.tsv 0 "$sw" status activity --all-projects --header
check activity-roots.tsv 0 "$sw" status activity --header --roots "$root" "$other"
check coordinators.tsv 0 "$sw" coord list --tsv
check coordinators-header.tsv 0 "$sw" coord list --tsv --header
log=$(cksum < "$sd/usage.jsonl")
check model-pick.txt 0 "$sw" model pick review
check model-pick.json 0 "$sw" model pick mechanical:L --json
check model-pick-gemini.json 0 "$sw" model pick build --json
printf '100\t%s\n' $((now + 86400)) > "$u/.claude"
check model-pick-none.json 4 env AGY_USED=100 "$sw" model pick build --json
[ "$(cksum < "$sd/usage.jsonl")" = "$log" ] || { echo "model pick without a name logged a start"; fail=1; }
check config-models.txt 0 "$sw" config get plan.models.build
check config-tracker.txt 0 "$sw" config get tracker
check config-batch.txt 0 "$sw" config get events.batch_s
check config-telemetry.txt 0 "$sw" config get telemetry
check resume-limit.txt 0 "$sw" session resume-limit
check stop-busy.txt 3 "$sw" session stop $wk
touch "$tr/$co.jsonl"   # the live coordinator is looked for in recently written transcripts only
(cd "$root" && printf 'proj-cart · proj-cart · merged\nDone: the totals' | CLAUDE_CODE_SESSION_ID=$wk "$sw" inbox add --hold $wk) > /dev/null
check take-held.txt 0 env CLAUDE_CODE_SESSION_ID=$co "$sw" inbox take-held

check tools.tsv 0 retro tools 7
check units.tsv 0 retro units 7
check sessions.tsv 0 retro sessions 7
check kinds.tsv 0 retro kinds 7
check kinds.json 0 retro kinds 7 --json
check kinds-unmeasured.json 0 env XDG_STATE_HOME="$tmp/none" python3 -I "$here/../skills/retro/retro.py" --until 2026-10-13T12:00:00 kinds 7 --json
retro spend 7 "$tmp/spend" > /dev/null 2>&1; same spend-req.tsv "$tmp/spend/spend-req.tsv"; same spend-sess.tsv "$tmp/spend/spend-sess.tsv"
mkdir "$tmp/m"; retro units 7 > "$tmp/m/units.tsv" 2>/dev/null; retro sessions 7 > "$tmp/m/sessions.tsv" 2>/dev/null
check merges.txt 0 retro merges "$tmp/m" "$tmp/prs.json" 7 o/proj "$tmp/runs.json"
check merges.json 0 retro merges "$tmp/m" "$tmp/prs.json" 7 o/proj "$tmp/runs.json" --json
# the JSON says what the sentences say
python3 -I - "$here/merges.txt" "$here/merges.json" <<'EOF' || fail=1
import json, re, sys
text, o = open(sys.argv[1]).read(), json.load(open(sys.argv[2])); t, g = o["totals"], o["gemini"]
one = lambda p: re.search(p, text, re.M).groups()
assert one(r"^merge rows (\d+) distinct (\d+)") == (str(t["merge_rows"]), str(t["distinct"]))
assert one(r"^host: merged in window (\d+) opened (\d+)") == (str(t["host_merged"]), str(t["host_opened"]))
assert one(r"per Claude-merged PR .*: ([\d.]+) \(\$([\d.]+), rates (\w+), n=(\d+)") == (f"{t['claude_usd_per_pr']:.2f}", f"{t['claude_usd']:.2f}", t["rates"], str(t["claude_merged"]))
assert one(r"^Gemini, apart: merged (\d+), runs (\d+), weekly pool used (\d+)%") == (str(g["merged"]), str(g["runs"]), str(g["pool_pct"]))
assert len(re.findall(r"^quality\t", text, re.M)) == len(o["quality"]) and len(re.findall(r"^quality \w+ n=", text, re.M)) == len(o["kinds"])
EOF
# Shared sample line for an app feature ask's answer (interfaces/app.md, Queued asks): built with grants.sh's
# feature_def tail, refused by verify-approval.sh, and tested in hooks/register.test.ts.
until=$(( (now + 7 * 86400) / 60 * 60 ))
jq -rn --arg r "$root" --argjson u "$until" "$feature_def"'
  {covers: ["start", "land"], slices: ["proj-shop-c1", "proj-shop-c2"], root: $r, until: $u}
  | "Answer to your ask proj-shop (id 7), clicked in the app: Yes, approve proj-shop. Asked: Approve the proj-shop feature?\(tail)"' > "$tmp/out"
same app-feature-answer.txt "$tmp/out"
va_out=$(cd "$root" && bash "$here/../skills/orchestrating-sessions/verify-approval.sh" "$co" "$root" proj-coordinator proj-shop < "$here/app-feature-answer.txt") || :
[[ $va_out == "rejected: an answer clicked on a card in the app approves no action"* ]] || { echo "app-feature-answer.txt not refused by verify-approval.sh: $va_out"; fail=1; }
grep -qF -- "$(cat "$here/app-feature-answer.txt")" "$here/../hooks/register.test.ts" || { echo "app-feature-answer.txt not tested in hooks/register.test.ts"; fail=1; }
[ "$fail" = 0 ] && echo ok || exit 1
