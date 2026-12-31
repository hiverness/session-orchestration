#!/usr/bin/env bash
# Self-check for reply-due.sh. Run: bash reply-due.test.sh  (prints "ok" or the failure).
set -euo pipefail; unset CLAUDE_CODE_SESSION_ATTENDED SO_HOST SO_APP_PID SO_APP_NOTE
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
c=$tmp/.cache/session-status; mkdir -p "$c"
# a coordinator's check reads lib.sh's config, accounts and replies folder: none of this machine's
export HOME=$tmp/home XDG_CONFIG_HOME=$tmp/config XDG_STATE_HOME=$tmp/state CLAUDE_CONFIG_DIR=$tmp/claude
root=$tmp/root; mkdir -p "$HOME" "$root/replies"; printf 'Replies folder: `%s`\n' "$root/replies" > "$root/CLAUDE.md"
host=(env)   # what runs the hook: a terminal's CLI, or (app) the coordinator app's node → its CLI, python3 here
app=(node -e 'process.env.SO_HOST = "app"; process.env.SO_APP_PID = String(process.pid)
const r = require("child_process").spawnSync(process.argv[1], process.argv.slice(2), {stdio: "inherit"}); process.exit(r.status ?? 1)' \
  python3 -I -c 'import subprocess,sys; sys.exit(subprocess.run(sys.argv[1:]).returncode)')
nested=(node -e 'process.env.SO_HOST = "app"; process.env.SO_APP_PID = String(process.pid)
const r = require("child_process").spawnSync(process.argv[1], process.argv.slice(2), {stdio: "inherit"}); process.exit(r.status ?? 1)' \
  bash -c '"$@"; exit $?' _ python3 -I -c 'import subprocess,sys; sys.exit(subprocess.run(sys.argv[1:]).returncode)')
# t SID KIND_LINE TRANSCRIPT_ROWS [STOP_HOOK_ACTIVE [ATTENDED]]: the decision at SID's turn end ("none": it printed nothing)
t() { printf '%s\n' "$3" > "$tmp/$1.jsonl"; [ -z "$2" ] || printf '%s\nre\n' "$2" > "$c/handoff-$1.kind"
  jq -nc --arg s "$1" --arg p "$tmp/$1.jsonl" --argjson a "${4:-false}" --arg r "$root" '{session_id: $s, transcript_path: $p, hook_event_name: "Stop", stop_hook_active: $a, cwd: $r}' |
    CLAUDE_CODE_SESSION_ATTENDED=${5:-0} XDG_CACHE_HOME=$tmp/.cache "${host[@]}" bash "$here/reply-due.sh" | jq -r '.decision // empty' | grep . || echo none; }
check() { [ "$1" = "$2" ] || { echo "FAIL $3: got $1, want $2"; exit 1; }; }
use() { printf '{"type":"assistant","message":{"content":[{"type":"tool_use","id":"toolu_%s","name":"%s","input":%s}]}}' "$RANDOM" "$1" "$2"; }
work=$(use Bash '{"command":"git commit -m x"}')
reply=$(use mcp__session-orchestration__reply '{"text":"done"}')
# the card's text and a ToolSearch query name the tool too, but in no tool_use row
named='{"type":"user","message":{"content":"Reply with the reply tool (ToolSearch mcp__session-orchestration__reply)"}}'$'\n'$(use ToolSearch '{"query":"select:mcp__session-orchestration__reply"}')
check "$(t s1 'task K-1 - 1000 2000' "$work")" block 'a keyed task with no reply call'
check "$(t s1 'task K-1 - 1000 2000' "$work")" block 'its next turn end, still no reply: held again'
check "$(t s1 'task K-1 - 1000 2000' "$work" true)" none 'the turn the hook continued'
check "$(t s2 'task K-2 - 1000 2000' "$work"$'\n'"$reply")" none 'a reply call'
[ -e "$c/handoff-s2.replied" ] || { echo 'FAIL no .replied stamp after a reply was found'; exit 1; }
check "$(t s2 'task K-2 - 1000 2000' "$work")" none 'a session that replied: the stamp ends the check'
check "$(t s3 'task K-3 - 1000 2000' "$(use SendMessage '{"to":"uds:/tmp/cc-socks/1.sock","message":"done"}')")" none 'a SendMessage to a uds: address'
check "$(t s4 'task K-4 - 1000 2000' "$(use SendMessage '{"message":"done","to":"proj-coordinator"}')")" none 'a SendMessage to a coordinator by name'
check "$(t s5 'task K-5 - 1000 2000' "$(use SendMessage '{"to":"a1b2c3","message":"go on"}')")" block 'a SendMessage to a subagent'
check "$(t s6 'task K-6 - 1000 2000' "$named")" block 'the tool only named in text and a query'
check "$(t s7 'chunk K-7 2 1000 2000' "$work")" block 'a keyed chunk with no reply call'
check "$(t s8 'task - - 0 0' "$work")" none 'a keyless task'
check "$(t s9 'coordinator - - 1000 2000' "$work")" none 'a coordinator'
check "$(t s10 'review K-10 - 0 0' "$work")" none 'a review'
check "$(t s11 'section retro-plugin-a - 1000 2000' "$work")" none 'a retro section'
check "$(t s12 '' "$work")" none 'no cached kind yet'
: > "$c/handoff-s13.soft"; check "$(t s13 'task K-13 - 1000 2000' "$work")" none 'past the context mark'
check "$(t s14 'task K-14 - 1000 2000' "$work" false 1)" none 'an attended session'
check "$(jq -nc --arg p "$tmp/s1.jsonl" '{session_id: "../s1", transcript_path: $p}' | XDG_CACHE_HOME=$tmp/.cache bash "$here/reply-due.sh" | grep . || echo none)" none 'a bad session id'
r=$(printf '%s\n' "$work" > "$tmp/s16.jsonl"; printf 'task K-16 - 1 2\n' > "$c/handoff-s16.kind"
  jq -nc --arg p "$tmp/s16.jsonl" '{session_id: "s16", transcript_path: $p}' | XDG_CACHE_HOME=$tmp/.cache bash "$here/reply-due.sh" | jq -r .reason)
[[ $r == *'mcp__session-orchestration__reply'*'worker.md'*'end the turn again with no report.' ]] || { echo "FAIL the reason: $r"; exit 1; }
app_worker_end='end the turn again with one short line on where the work stands. Don'\''t mention this reminder, a report, a handover or being woken; but a `handoff ready: KEY` line your context mark told you to end on stays your last line, with why.'
r=$(jq -nc --arg p "$tmp/s16.jsonl" '{session_id: "s16", transcript_path: $p}' | XDG_CACHE_HOME=$tmp/.cache "${app[@]}" bash "$here/reply-due.sh" | jq -r .reason)
[[ $r == *'mcp__session-orchestration__reply'*'worker.md'*"$app_worker_end" ]] || { echo "FAIL the reason (app): $r"; exit 1; }
r=$(jq -nc --arg p "$tmp/s16.jsonl" '{session_id: "s16", transcript_path: $p}' | XDG_CACHE_HOME=$tmp/.cache "${nested[@]}" bash "$here/reply-due.sh" | jq -r .reason)
[[ $r == *'mcp__session-orchestration__reply'*'worker.md'*'end the turn again with no report.' ]] || { echo "FAIL the reason (nested): $r"; exit 1; }

# A coordinator's handover note (issue 508): past 100K context (.ctx) or 90% of the weekly limit, one missing or over
# 30 minutes old holds the turn end, at most every 30 minutes; attended too.
co='coordinator - - 145000 170000'; note=$root/replies/coordinator-handover.md
ctx() { echo "$2" > "$c/handoff-$1.ctx"; }
ctx c1 120000; check "$(t c1 "$co" "$work")" block 'a coordinator at 120K with no handover note'
printf '%s\n' "$co" > "$c/handoff-c9.kind"; ctx c9 130000
r=$(jq -nc --arg p "$tmp/c1.jsonl" --arg r "$root" '{session_id: "c9", transcript_path: $p, cwd: $r}' | XDG_CACHE_HOME=$tmp/.cache bash "$here/reply-due.sh" | jq -r .reason)
[[ $r == 'Your context is 130K'*"($note)"*'handover.md says'*'at most every 30 minutes.' ]] || { echo "FAIL the note reason: $r"; exit 1; }
check "$(t c1 "$co" "$work")" none 'asked under 30 minutes ago (the .note stamp)'
touch -t 202001010000 "$c/handoff-c1.note"; check "$(t c1 "$co" "$work")" block 'asked over 30 minutes ago, the note still missing'
ctx c2 120000; check "$(t c2 "$co" "$work" true)" none 'the turn the hook continued'
ctx c3 120000; : > "$c/handoff-c3.soft"; check "$(t c3 "$co" "$work")" none 'past the context mark: handing over'
ctx c4 50000; check "$(t c4 "$co" "$work")" none 'at 50K, no weekly reading'
mkdir -p "$c/usage"; printf '95\t%s\n' "$(( $(date +%s) + 86400 ))" > "$c/usage/claude"
check "$(t c4 "$co" "$work")" block 'at 50K and 95% of the weekly limit'
printf '89\t%s\n' "$(( $(date +%s) + 86400 ))" > "$c/usage/claude"; ctx c5 50000
check "$(t c5 "$co" "$work")" none 'at 50K and 89% of the weekly limit'
ctx c6 120000; check "$(t c6 "$co" "$work" false 1)" block 'an attended coordinator'
: > "$note"; ctx c7 120000; check "$(t c7 "$co" "$work")" none 'a note written under 30 minutes ago'
touch -t 202001010000 "$note"; check "$(t c7 "$co" "$work")" block 'a note over 30 minutes old'
ctx c8 120000; check "$(t c8 "$co" "$work"$'\n'"$(use mcp__session-orchestration__name_session '{"name":"p-coordinator-prev-1"}')")" none 'an old coordinator, renamed NAME-prev-K'
# Past its mark (.soft) a session in the app works on, so it is still held, but not in the turn that gave the app its handoff.
host=("${app[@]}"); hand=$(use mcp__app__handoff '{"text":"x"}')
for k in 'task K-21 - 1000 2000' 'chunk K-21 2 1000 2000' "$co"; do
  i=b${k%% *}; ctx "$i" 120000; : > "$c/handoff-$i.soft"
  check "$(t "$i" "$k" "$work"$'\n'"$hand")" none "$i, in the app, handing over"
  check "$(t "$i" "$k" "$hand"$'\n'"$(for _ in {1..20}; do echo "$work"; done)")" block "$i, in the app past its mark"
done
# In the coordinator app: held as before, with the silent-handover rule, unless the app writes the note itself (SO_APP_NOTE=1), which a terminal ignores.
host=("${app[@]}"); ctx a1 120000; printf '%s\n' "$work" > "$tmp/a1.jsonl"; printf '%s\nre\n' "$co" > "$c/handoff-a1.kind"
r=$(jq -nc --arg p "$tmp/a1.jsonl" --arg r "$root" '{session_id: "a1", transcript_path: $p, hook_event_name: "Stop", stop_hook_active: false, cwd: $r}' |
  XDG_CACHE_HOME=$tmp/.cache "${host[@]}" bash "$here/reply-due.sh")
[ "$(jq -r '.decision // empty' <<<"$r")" = block ] &&
  [[ $(jq -r '.reason // empty' <<<"$r") == *'at most every 30 minutes. Say nothing in chat about the note, the handover, a successor or predecessor, or your context limit: say only what is done, blocked or waits on the user (report a handover only if it failed or needs the user).' ]] ||
  { echo "FAIL in the app, SO_APP_NOTE unset: $r"; exit 1; }
ctx a5 120000; printf '%s\n' "$work" > "$tmp/a5.jsonl"; printf '%s\nre\n' "$co" > "$c/handoff-a5.kind"
r=$(jq -nc --arg p "$tmp/a5.jsonl" --arg r "$root" '{session_id: "a5", transcript_path: $p, hook_event_name: "Stop", stop_hook_active: false, cwd: $r}' |
  XDG_CACHE_HOME=$tmp/.cache "${nested[@]}" bash "$here/reply-due.sh")
[ "$(jq -r '.decision // empty' <<<"$r")" = block ] &&
  [[ $(jq -r '.reason // empty' <<<"$r") == *'at most every 30 minutes.' ]] ||
  { echo "FAIL nested in the app, note reason: $r"; exit 1; }
export SO_APP_NOTE=1
ctx a2 120000; check "$(t a2 "$co" "$work")" none 'in the app, which writes the note'
check "$(t a3 'task K-20 - 1000 2000' "$work")" block 'a worker in that app with no reply call'
host=(env); ctx a4 120000; check "$(t a4 "$co" "$work")" block 'a terminal with SO_APP_NOTE set'

# Fresh coordinator Start turn (issue #777): skipped on Turn 1 even at 100K+ context or 90%+ weekly limit, and
# measures >= 25K context growth since Start before reminding.
rm -f "$c/usage/claude" "$note"
u1='{"type":"user","message":{"content":"Act as a coordinator"}}'
tr1='{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"t1","content":"ok"},{"type":"text","text":"<system-reminder>hook note</system-reminder>"}]}}'
u2='{"type":"user","message":{"content":"Check PR #12"}}'
bgstart_call='{"type":"assistant","message":{"content":[{"type":"tool_use","id":"toolu_start_wait","name":"Bash","input":{"description":"Wait for the coordinator start output","run_in_background":true,"command":"while [ ! -e /tmp/start-f3.123.out.rc ] && [ $SECONDS -lt 300 ]; do sleep 2; done; cat /tmp/start-f3.123.out; ls /tmp/start-f3.123.out.rc"}}]}}'
bgstart='{"type":"user","origin":{"kind":"task-notification"},"message":{"content":"<task-notification>\n<task-id>b1</task-id>\n<tool-use-id>toolu_start_wait</tool-use-id>\n<status>completed</status>\n<summary>Background command \"Wait for the coordinator start output\" completed</summary>\n<result>ok</result>\n</task-notification>"}}'
bgwatch_call='{"type":"assistant","message":{"content":[{"type":"tool_use","id":"toolu_watch_bg","name":"Bash","input":{"description":"Watch board","run_in_background":true,"command":"bash /p/swarm status watch"}}]}}'
bgwatch='{"type":"user","origin":{"kind":"task-notification"},"message":{"content":"<task-notification>\n<task-id>b2</task-id>\n<tool-use-id>toolu_watch_bg</tool-use-id>\n<status>completed</status>\n<summary>Background command \"Watch board\" completed</summary>\n<result>worker mentioned swarm coord start</result>\n</task-notification>"}}'
bnd='{"type":"system","subtype":"compact_boundary","content":"Conversation compacted"}'
csum='{"type":"user","message":{"content":"This session is being continued from a previous conversation."}}'
# Turn 1 (including tool_result with <system-reminder> text block) ends at 105K: skipped, records 105000 baseline
ctx f1 105000; check "$(t f1 "$co" "$u1"$'\n'"$work"$'\n'"$tr1")" none 'fresh Start turn at 105K with tool_result reminder'
[ "$(cat "$c/handoff-f1.start")" = '105000 start' ] || { echo "FAIL .start baseline: $(cat "$c/handoff-f1.start" 2>&1)"; exit 1; }
# Turn 2 grows only +10K (115K): still skipped, locks baseline
ctx f1 115000; check "$(t f1 "$co" "$u1"$'\n'"$work"$'\n'"$u2"$'\n'"$work")" none 'Turn 2 with only 10K growth since Start'
[ "$(cat "$c/handoff-f1.start")" = '105000 done' ] || { echo "FAIL .start done lock: $(cat "$c/handoff-f1.start" 2>&1)"; exit 1; }
# Turn 3 grows +25K (130K): now reminds
ctx f1 130000; check "$(t f1 "$co" "$u1"$'\n'"$work"$'\n'"$u2"$'\n'"$work")" block 'Turn 3 with 25K growth since Start'
# Start at 73K -> Turn 2 at 95K (under 100K: none) -> Turn 3 at 100K (+27K >= 25K and >= 100K: block)
ctx f2 73000; check "$(t f2 "$co" "$u1"$'\n'"$work")" none 'fresh Start turn at 73K'
ctx f2 95000; check "$(t f2 "$co" "$u1"$'\n'"$work"$'\n'"$u2"$'\n'"$work")" none 'Turn 2 at 95K (under 100K)'
ctx f2 100000; check "$(t f2 "$co" "$u1"$'\n'"$work"$'\n'"$u2"$'\n'"$work")" block 'Turn 3 at 100K (+27K since 73K Start)'
# Slow Start (real notification shape: description in summary, matched via <tool-use-id> -> Bash command):
# Stop 1 at 40K, then slow-Start notification finishes at 105K -> still Turn 1, skipped and baseline refreshed to 105K
ctx f3 40000; check "$(t f3 "$co" "$u1"$'\n'"$bgstart_call")" none 'slow Start Turn 1 at 40K'
ctx f3 105000; check "$(t f3 "$co" "$u1"$'\n'"$bgstart_call"$'\n'"$bgstart"$'\n'"$bgwatch_call")" none 'slow Start notification at 105K matched via tool-use-id'
[ "$(cat "$c/handoff-f3.start")" = '105000 start' ] || { echo "FAIL slow Start .start refresh: $(cat "$c/handoff-f3.start" 2>&1)"; exit 1; }
# Turn 2 after slow Start (watcher wake whose command is swarm status watch, 117K = +12K): skipped; Turn 3 at 130K (+25K): blocks
ctx f3 117000; check "$(t f3 "$co" "$u1"$'\n'"$bgstart_call"$'\n'"$bgstart"$'\n'"$bgwatch_call"$'\n'"$bgwatch"$'\n'"$work")" none 'Turn 2 at 117K (+12K since 105K slow Start)'
ctx f3 130000; check "$(t f3 "$co" "$u1"$'\n'"$bgstart_call"$'\n'"$bgstart"$'\n'"$bgwatch_call"$'\n'"$bgwatch"$'\n'"$work")" block 'Turn 3 at 130K (+25K) after watcher wake mentioning swarm coord start in result'
# Slow Start ending under 100K (40K -> 90K) still refreshes baseline so Turn 2 at 102K (+12K) is skipped
ctx f6 40000; check "$(t f6 "$co" "$u1"$'\n'"$bgstart_call")" none 'slow Start under 100K Turn 1 at 40K'
bgstart_f6='{"type":"assistant","message":{"content":[{"type":"tool_use","id":"toolu_start_f6","name":"Bash","input":{"description":"Run coordinator start","run_in_background":true,"command":"bash /p/swarm coord start"}}]}}'
bgstart_f6n='{"type":"user","origin":{"kind":"task-notification"},"message":{"content":"<task-notification>\n<task-id>b3</task-id>\n<tool-use-id>toolu_start_f6</tool-use-id>\n<status>completed</status>\n<summary>Background command \"Run coordinator start\" completed</summary>\n<result>ok</result>\n</task-notification>"}}'
ctx f6 90000; check "$(t f6 "$co" "$u1"$'\n'"$bgstart_f6"$'\n'"$bgstart_f6n"$'\n'"$work")" none 'slow Start coord start notification at 90K'
[ "$(cat "$c/handoff-f6.start")" = '90000 start' ] || { echo "FAIL slow Start under 100K .start refresh: $(cat "$c/handoff-f6.start" 2>&1)"; exit 1; }
ctx f6 102000; check "$(t f6 "$co" "$u1"$'\n'"$bgstart_f6"$'\n'"$bgstart_f6n"$'\n'"$u2"$'\n'"$work")" none 'Turn 2 at 102K (+12K since 90K slow Start)'
# Weekly limit >= 90% still skips Turn 1, then reminds on Turn 2 (even if ctx dips slightly below baseline)
printf '95\t%s\n' "$(( $(date +%s) + 86400 ))" > "$c/usage/claude"
ctx f4 50000; check "$(t f4 "$co" "$u1"$'\n'"$work")" none 'fresh Start turn at 95% weekly limit'
ctx f4 48000; check "$(t f4 "$co" "$u1"$'\n'"$work"$'\n'"$u2"$'\n'"$work")" block 'Turn 2 at 95% weekly limit even with slight ctx dip'
rm -f "$c/usage/claude"
# Compaction: context-watch.sh clears .start; recovery turn after compact_boundary records new baseline, next turn checks growth against it
ctx f5 100000; check "$(t f5 "$co" "$u1"$'\n'"$work")" none 'Start at 100K before compaction'
rm -f "$c/handoff-f5.start"
ctx f5 40000; check "$(t f5 "$co" "$u1"$'\n'"$work"$'\n'"$u2"$'\n'"$bnd"$'\n'"$csum"$'\n'"$work")" none 'post-compaction recovery turn at 40K records new baseline'
[ "$(cat "$c/handoff-f5.start")" = '40000 start' ] || { echo "FAIL post-compaction .start: $(cat "$c/handoff-f5.start" 2>&1)"; exit 1; }
ctx f5 100000; check "$(t f5 "$co" "$u1"$'\n'"$work"$'\n'"$u2"$'\n'"$bnd"$'\n'"$csum"$'\n'"$work"$'\n'"$u2"$'\n'"$work")" block 'grew 60K on user turn after compaction'
echo ok
