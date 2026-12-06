#!/usr/bin/env bash
# Self-check for reply-due.sh. Run: bash reply-due.test.sh  (prints "ok" or the failure).
set -euo pipefail; unset CLAUDE_CODE_SESSION_ATTENDED
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
c=$tmp/.cache/session-status; mkdir -p "$c"
# t SID KIND_LINE TRANSCRIPT_ROWS [STOP_HOOK_ACTIVE [ATTENDED]]: the decision at SID's turn end ("none": it printed nothing)
t() { printf '%s\n' "$3" > "$tmp/$1.jsonl"; [ -z "$2" ] || printf '%s\nre\n' "$2" > "$c/handoff-$1.kind"
  jq -nc --arg s "$1" --arg p "$tmp/$1.jsonl" --argjson a "${4:-false}" '{session_id: $s, transcript_path: $p, hook_event_name: "Stop", stop_hook_active: $a}' |
    CLAUDE_CODE_SESSION_ATTENDED=${5:-0} XDG_CACHE_HOME=$tmp/.cache bash "$here/reply-due.sh" | jq -r '.decision // empty' | grep . || echo none; }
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
[[ $r == *'mcp__session-orchestration__reply'*'worker.md'*'end the turn again with no report'* ]] || { echo "FAIL the reason: $r"; exit 1; }
echo ok
