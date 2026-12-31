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
echo ok
