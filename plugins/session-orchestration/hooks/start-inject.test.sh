#!/usr/bin/env bash
# Self-check for start-inject.sh. Run: bash start-inject.test.sh  (prints "ok" or the failure).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
root=$(mkdir -p "$tmp/proj/.claude" "$tmp/proj/mem/memory" && cd "$tmp/proj" && pwd -P)
echo '{}' > "$root/.claude/coordination.local.json"
printf -- '- Project memory: `mem/memory.md`.\n' > "$root/CLAUDE.md"
echo 'MEMORY INDEX' > "$root/mem/memory.md"; echo 'COORD TOPIC' > "$root/mem/memory/coordinator.md"
# a fake --start: STATUS LINES lines of 100 characters, after SLEEP seconds
cat > "$tmp/ss" <<'EOF'
sleep "${SLEEP:-0}"; echo "sid=$CLAUDE_CODE_SESSION_ID"
i=0; while [ "$i" -lt "${LINES_N:-3}" ]; do printf 'row %04d %s\n' "$i" "$(printf '%090d' 0)"; i=$((i + 1)); done
EOF
echo '{"type":"user","message":{"content":"x"}}' > "$tmp/new.jsonl"
printf '{"type":"user"}\n{"type":"assistant"}\n' > "$tmp/old.jsonl"
fail() { echo "FAIL $1"; exit 1; }
# run SID TRANSCRIPT PROMPT: parts 1-4 in parallel, as hooks.json runs them; each part's context in $tmp/out.N. Each
# part's stdout is read to its end, as Claude Code does, so a process still holding it keeps run waiting
run() {
  local i; for i in 1 2 3 4; do
    jq -nc --arg s "$1" --arg t "$tmp/$2" --arg p "$3" --arg c "$root" '{session_id: $s, transcript_path: $t, prompt: $p, cwd: $c, hook_event_name: "UserPromptSubmit"}' |
      XDG_CACHE_HOME=$tmp/.cache START_INJECT_SS=$tmp/ss bash "$here/start-inject.sh" "$i" | cat > "$tmp/raw.$i" &
  done; wait
  for i in 1 2 3 4; do jq -r '.hookSpecificOutput.additionalContext // empty' "$tmp/raw.$i" > "$tmp/out.$i" 2>/dev/null || : > "$tmp/out.$i"; done
}
run s1 new.jsonl 'Act as a coordinator.'
grep -q 'sid=s1' "$tmp/out.1" || fail 'status in part 1, run as the session'
grep -q 'MEMORY INDEX' "$tmp/out.1" && grep -q 'COORD TOPIC' "$tmp/out.1" || fail 'memory index and coordinator topic'
grep -q 'part 1 of 1' "$tmp/out.1" || fail 'one part when it fits'
[ ! -s "$tmp/out.2" ] && [ ! -s "$tmp/out.3" ] && [ ! -s "$tmp/out.4" ] || fail 'parts 2 to 4 silent when one fits'
! grep -q -e 'successor.md' -e 'name_session' "$tmp/out.1" || fail 'a plain coordinator gets no successor text'
run s9 missing.jsonl 'Act as a coordinator.'
grep -q 'sid=s9' "$tmp/out.1" || fail 'a new session: no transcript file yet at its first prompt'
run s2 new.jsonl 'Fix the bug. Act as a coordinator.'
[ ! -s "$tmp/out.1" ] || fail 'a task prompt'
run s3 old.jsonl 'Act as a coordinator.'
[ ! -s "$tmp/out.1" ] || fail 'a resumed session'
LINES_N=150 run s4 new.jsonl 'You succeed "c" (12345678).'
for i in 1 2; do grep -q "part $i of 2" "$tmp/out.$i" || fail "two parts: part $i"; done
[ "$(LC_ALL=C wc -c < "$tmp/out.1")" -lt 10000 ] || fail 'a part under the 10,000 cap'
[ "$(cat "$tmp/out.1" "$tmp/out.2" | grep -c '^row ')" = 150 ] || fail 'no row lost or doubled across parts'
grep -q 'select:mcp__session-orchestration__open_pane,mcp__session-orchestration__name_session' "$tmp/out.1" &&
  grep -q 'You are a coordinator, succeeding "c": act as one, and end your Start with the successor step: successor.md is below' "$tmp/out.1" && grep -q '^# Succeeding a coordinator' "$tmp/out.1" ||
  fail 'a successor: name_session in the first ToolSearch, successor.md in part 1'
run s10 new.jsonl 'Act as a coordinator. You succeed "c" (12345678): end your Start with the successor step.'
grep -q 'succeeding "c"' "$tmp/out.1" && grep -q 'sid=s10' "$tmp/out.1" || fail 'the old long successor prompt'
run s14 new.jsonl $'Background: the app\'s text.\nYou succeed "c" (12345678). First run `x --successor --started c`.'
grep -q 'succeeding "c"' "$tmp/out.1" && grep -q 'sid=s14' "$tmp/out.1" || fail 'a Desktop successor: the line after the app text'
run s11 new.jsonl 'You succeed at this task. Fix it.'
[ ! -s "$tmp/out.1" ] || fail 'a task prompt starting with You succeed'
# a project with its own status command: a successor gets its role and step only, no --start
printf '#!/bin/sh\n[ "$1" = status-names ] && echo p-status\n' > "$root/.claude/session-status-adapter"; chmod +x "$root/.claude/session-status-adapter"
run s12 new.jsonl 'You succeed "c" (12345678).'
grep -q 'succeeding "c"' "$tmp/out.1" && ! grep -q 'sid=' "$tmp/out.1" && [ ! -s "$tmp/out.2" ] || fail 'a successor where an adapter runs Start'
run s13 new.jsonl 'Act as a coordinator.'
[ ! -s "$tmp/out.1" ] || fail 'a coordinator where an adapter runs Start'
rm "$root/.claude/session-status-adapter"
LINES_N=500 run s5 new.jsonl 'Act as a coordinator.'
grep -q 'Read .*start-s5.md from line [0-9]' "$tmp/out.4" || fail 'part 4 points to the file when more pieces are needed'
t=$SECONDS; SLEEP=9 START_INJECT_BUDGET=1 run s6 new.jsonl 'Act as a coordinator.'
(( SECONDS - t < 7 )) || fail 'a slow --start keeps the hook stdout open past the budget'
grep -q 'still running after 1 s' "$tmp/out.1" && grep -q 'MEMORY INDEX' "$tmp/out.1" || fail 'a slow --start: the cheap part and what still runs'
o=$(sed -nE 's/.*writing ([^:]+): .*/\1/p' "$tmp/out.1")
i=0; while [ ! -e "$o.rc" ] && (( i < 40 )); do sleep 0.5; i=$((i + 1)); done
grep -q 'sid=s6' "$o" && [ -e "$o.rc" ] || fail 'a slow --start runs on to the end, never killed'
# an earlier try's text (a first prompt interrupted, then sent again) is never served
mkdir -p "$tmp/.cache/session-status"; echo STALE > "$tmp/.cache/session-status/start-s8.md"; touch -t 202001010000 "$tmp/.cache/session-status/start-s8.md"
LINES_N=150 run s8 new.jsonl 'Act as a coordinator.'
! grep -q STALE "$tmp/out.1" "$tmp/out.2" && grep -q 'part 2 of 2' "$tmp/out.2" || fail 'a stale text from an earlier try'
run s7 new.jsonl 'Coordinate PROJ-12: run the plan.'
grep -q "PROJ-12's sub-coordinator" "$tmp/out.1" && ! grep -q 'sid=' "$tmp/out.1" || fail 'a sub-coordinator: header, no --start'
echo ok
