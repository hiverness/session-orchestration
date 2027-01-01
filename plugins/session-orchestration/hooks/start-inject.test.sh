#!/usr/bin/env bash
# Self-check for start-inject.sh. Run: bash start-inject.test.sh  (prints "ok" or the failure).
set -euo pipefail; unset SO_HOST SO_APP_PID
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export HOME=$tmp/home XDG_CONFIG_HOME=$tmp/config XDG_STATE_HOME=$tmp/state CLAUDE_CONFIG_DIR=$tmp/claude
mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$CLAUDE_CONFIG_DIR/sessions"
root=$(mkdir -p "$tmp/proj/.claude" "$tmp/proj/mem/memory" &&cd "$tmp/proj" && pwd -P)
echo '{}' > "$root/.claude/coordination.local.json"
printf -- '- Project memory: `mem/memory.md`.\n' > "$root/CLAUDE.md"
echo 'MEMORY INDEX' > "$root/mem/memory.md"; echo 'COORD TOPIC' > "$root/mem/memory/coordinator.md"
# a fake --start: STATUS LINES lines of 100 characters, after SLEEP seconds
cat > "$tmp/ss" <<'EOF'
sleep "${SLEEP:-0}"; echo "sid=$CLAUDE_CODE_SESSION_ID"; echo "in-prompt=${SS_HANDOFF_IN_PROMPT:-}"; echo "progress=${SESSION_STATUS_PROGRESS:-}"
i=0; while [ "$i" -lt "${LINES_N:-3}" ]; do printf 'row %04d %s\n' "$i" "$(printf '%090d' 0)"; i=$((i + 1)); done
EOF
echo '{"type":"user","message":{"content":"x"}}' > "$tmp/new.jsonl"
printf '{"type":"user"}\n{"type":"assistant"}\n' > "$tmp/old.jsonl"
fail() { echo "FAIL $1"; exit 1; }
# run SID TRANSCRIPT PROMPT: parts 1-4 in parallel, as hooks.json runs them; each part's context in $tmp/out.N. Each
# part's stdout is read to its end, as Claude Code does, so a process still holding it keeps run waiting
host=(env)
app=(node -e 'process.env.SO_HOST = "app"; process.env.SO_APP_PID = String(process.pid)
const r = require("child_process").spawnSync(process.argv[1], process.argv.slice(2), {stdio: "inherit"}); process.exit(r.status ?? 1)' \
  python3 -I -c 'import subprocess,sys; sys.exit(subprocess.run(sys.argv[1:]).returncode)')
nested=(node -e 'process.env.SO_HOST = "app"; process.env.SO_APP_PID = String(process.pid)
const r = require("child_process").spawnSync(process.argv[1], process.argv.slice(2), {stdio: "inherit"}); process.exit(r.status ?? 1)' \
  bash -c '"$@"; exit $?' _ python3 -I -c 'import subprocess,sys; sys.exit(subprocess.run(sys.argv[1:]).returncode)')
run() {
  local i; for i in 1 2 3 4; do
    jq -nc --arg s "$1" --arg t "$tmp/$2" --arg p "$3" --arg c "$root" '{session_id: $s, transcript_path: $t, prompt: $p, cwd: $c, hook_event_name: "UserPromptSubmit"}' |
      XDG_CACHE_HOME=$tmp/.cache START_INJECT_SS=$tmp/ss "${host[@]}" bash "$here/start-inject.sh" "$i" | cat > "$tmp/raw.$i" &
  done; wait
  for i in 1 2 3 4; do jq -r '.hookSpecificOutput.additionalContext // empty' "$tmp/raw.$i" > "$tmp/out.$i" 2>/dev/null || : > "$tmp/out.$i"; done
}
run s1 new.jsonl 'Act as a coordinator.'
grep -q 'sid=s1' "$tmp/out.1" || fail 'status in part 1, run as the session'
grep -q 'MEMORY INDEX' "$tmp/out.1" && grep -q 'COORD TOPIC' "$tmp/out.1" || fail 'memory index and coordinator topic'
grep -q 'part 1 of 1' "$tmp/out.1" || fail 'one part when it fits'
grep -qx 'in-prompt=' "$tmp/out.1" && grep -qx 'progress=0' "$tmp/out.1" && grep -q 'the handoff file and the handover note: Read neither' "$tmp/out.1" ||
  fail 'a CLI Start: --start prints the note, progress is off, and nothing is Read again'
[ ! -s "$tmp/out.2" ] && [ ! -s "$tmp/out.3" ] && [ ! -s "$tmp/out.4" ] || fail 'parts 2 to 4 silent when one fits'
! grep -q -e 'successor.md' -e 'name_session' -e 'Go on as the same role' "$tmp/out.1" || fail 'a plain coordinator gets no successor or app-handover text'
run s9 missing.jsonl 'Act as a coordinator.'
grep -q 'sid=s9' "$tmp/out.1" || fail 'a new session: no transcript file yet at its first prompt'
# Case-insensitive English openings, optional Please, ui.language=uk, and config start.phrases (issue #773)
i=0
for p in 'act as a coordinator' 'Please act as a coordinator.' '  PLEASE, ACT AS A COORDINATOR'; do
  i=$((i + 1)); run "s19_$i" new.jsonl "$p"
  grep -q "sid=s19_$i" "$tmp/out.1" || fail "case-insensitive English opening: $p"
done
echo '{"ui":{"language":"uk"}}' > "$root/.claude/coordination.local.json"
i=0
for p in 'стань координатором' 'Стань координатором.' 'Будь ласка, дій як координатор'; do
  i=$((i + 1)); run "s20_$i" new.jsonl "$p"
  grep -q "sid=s20_$i" "$tmp/out.1" || fail "ui.language=uk opening: $p"
done
run s21 new.jsonl 'Fix the bug. стань координатором'
[ ! -s "$tmp/out.1" ] || fail 'non-opening uk phrase should not inject'
# Custom start.phrases works in any language (even with ui.language=en) and is person-only
mkdir -p "$root/.claude/coordination"
echo '{"start":{"phrases":["koordiniere"]}}' > "$root/.claude/coordination/coordination.json"
echo '{}' > "$root/.claude/coordination.local.json"
run s22 new.jsonl 'Koordiniere bitte'
[ ! -s "$tmp/out.1" ] || fail 'repo coordination.json must not set start.phrases'
echo '{"start":{"phrases":["стань координатором","koordiniere","Coordinate this project"]}}' > "$root/.claude/coordination.local.json"
i=0
for p in 'Стань координатором' 'KOORDINIERE bitte' 'Coordinate this project'; do
  i=$((i + 1)); run "s23_$i" new.jsonl "$p"
  grep -q "sid=s23_$i" "$tmp/out.1" || fail "start.phrases opening: $p"
done
run s24 new.jsonl 'Fix the bug. Koordiniere'
[ ! -s "$tmp/out.1" ] || fail 'start.phrases must match only at start of prompt'
# Prose mentioning `You succeed "foo"` in a coordinator's body must not trigger successor injection
run s25 new.jsonl $'Act as a coordinator.\nNote: when you succeed "foo" in tests, report it.'
grep -q 'sid=s25' "$tmp/out.1" && ! grep -q 'successor.md' "$tmp/out.1" || fail 'body prose falsely triggered successor'
rm -rf "$root/.claude/coordination"; echo '{}' > "$root/.claude/coordination.local.json"
# The Desktop app's text before the user's words doesn't hide the opening; one quoted in that text or in a brief is none
run s27 new.jsonl $'<system-reminder>\nLinked sessions now\n</system-reminder>\n\nAct as a coordinator.'
grep -q 'sid=s27' "$tmp/out.1" || fail 'an opening after a system-reminder'
run s28 new.jsonl $'<system-reminder>\nAct as a coordinator.\n</system-reminder>\nFix the bug.\nAct as a coordinator.'
[ ! -s "$tmp/out.1" ] || fail 'an opening quoted in a reminder and in a brief'
run s29 old.jsonl $'<system-reminder>x</system-reminder>\nAct as a coordinator.'
[ ! -s "$tmp/out.1" ] || fail 'a resumed session, after a system-reminder'
run s30 new.jsonl $'<system-reminder>\nLinked sessions now\n</system-reminder>\nAct as a coordinator. You succeed "c" (12345678).'
grep -q 'successor.md' "$tmp/out.1" || fail 'a one-line successor after a system-reminder'
run s31 new.jsonl $'<system-reminder>It said: You succeed "c" (12345678)</system-reminder>\nAct as a coordinator.'
grep -q 'sid=s31' "$tmp/out.1" && ! grep -q 'successor.md' "$tmp/out.1" || fail 'a successor line quoted in a system-reminder'
run s2 new.jsonl 'Fix the bug. Act as a coordinator.'
[ ! -s "$tmp/out.1" ] || fail 'a task prompt'
# Ordinary first prompt leaves via the cheap gate without spawning jq/lib.sh (<= 1 external program per part)
mkdir -p "$tmp/countbin"; : > "$tmp/countbin.log"
real_bash=$(command -v bash)
for bin in cat jq grep dirname pwd basename sed awk tr find date python3 env bash sh uname; do
  real=$(command -v "$bin" 2>/dev/null) || continue
  printf '#!/bin/sh\necho %s >> "%s"\nexec "%s" "$@"\n' "$bin" "$tmp/countbin.log" "$real" > "$tmp/countbin/$bin"
  chmod +x "$tmp/countbin/$bin"
done
jq -nc --arg t "$tmp/new.jsonl" --arg c "$root" '{session_id: "s26", transcript_path: $t, prompt: "Fix the bug.", cwd: $c, hook_event_name: "UserPromptSubmit"}' |
  XDG_CACHE_HOME=$tmp/.cache PATH="$tmp/countbin:$PATH" "$real_bash" "$here/start-inject.sh" 1 > "$tmp/raw.fast"
n_prog=$(wc -l < "$tmp/countbin.log" | tr -d ' ')
[ ! -s "$tmp/raw.fast" ] && [ "$n_prog" -le 1 ] ||
  fail "ordinary first prompt started $n_prog programs (want <= 1): $(tr '\n' ' ' < "$tmp/countbin.log")"
run s3 old.jsonl 'Act as a coordinator.'
[ ! -s "$tmp/out.1" ] || fail 'a resumed session'
LINES_N=150 run s4 new.jsonl 'You succeed "c" (12345678).'
for i in 1 2; do grep -q "part $i of 2" "$tmp/out.$i" || fail "two parts: part $i"; done
[ "$(LC_ALL=C wc -c < "$tmp/out.1")" -lt 10000 ] || fail 'a part under the 10,000 cap'
[ "$(cat "$tmp/out.1" "$tmp/out.2" | grep -c '^row ')" = 150 ] || fail 'no row lost or doubled across parts'
grep -q 'select:mcp__session-orchestration__open_pane,mcp__session-orchestration__name_session' "$tmp/out.1" &&
  grep -q 'You are a coordinator, succeeding "c": act as one, and end your Start with the successor step: successor.md is below' "$tmp/out.1" && grep -q '^# Succeeding a coordinator' "$tmp/out.1" ||
  fail 'a successor: name_session in the first ToolSearch, successor.md in part 1'
grep -qx 'in-prompt=' "$tmp/out.1" && ! grep -q 'Go on as the same role' "$tmp/out.1" || fail 'a CLI successor: its note comes from --start, no app-handover text'
run s10 new.jsonl 'Act as a coordinator. You succeed "c" (12345678): end your Start with the successor step.'
grep -q 'succeeding "c"' "$tmp/out.1" && grep -q 'sid=s10' "$tmp/out.1" || fail 'the old long successor prompt'
run s14 new.jsonl $'Background: the app\'s text.\nYou succeed "c" (12345678). First run `x --successor --started c`.'
grep -q 'succeeding "c"' "$tmp/out.1" && grep -q 'sid=s14' "$tmp/out.1" || fail 'a Desktop successor: the line after the app text'
# the coordinator app's handoff: by the session's given name, in the transcript or (none yet) Claude Code's registry
handoff=$'Handoff from your predecessor (session 12345678-1234-1234-1234-123456789abc):\n\nYou are proj-coordinator, running in the hivemind app (SO_HOST=app). Run the plugin\'s coordinator Start as usual, with no --successor step.'
named() { printf '{"type":"agent-name","agentName":"%s"}\n{"type":"user","message":{"content":"x"}}\n' "$2" > "$tmp/$1.jsonl"; }
reg() { jq -nc --arg s "$1" --arg n "$2" --arg o "$3" '{sessionId: $s, name: $n, nameSource: $o}' > "$CLAUDE_CONFIG_DIR/sessions/$1.json"; }
app_ho="Go on as the same role: in your summary and chat, don't mention taking over, the handover, your predecessor or successor, or a context limit — say only what is done, blocked or waits on the user (report a handover only if it failed or needs the user)."
named h1 proj-coordinator; run h1 h1.jsonl "$handoff"
grep -q 'sid=h1' "$tmp/out.1" && grep -qx 'in-prompt=1' "$tmp/out.1" && ! grep -q 'successor.md' "$tmp/out.1" &&
  grep -qF "$app_ho" "$tmp/out.1" || fail "an app coordinator's handoff, named in the transcript"
reg h2 proj-coordinator user; run h2 h2.jsonl "$handoff"
grep -q 'sid=h2' "$tmp/out.1" && grep -qF "$app_ho" "$tmp/out.1" || fail "an app coordinator's handoff, named in the registry alone"
named h3 PROJ-12-coordinator; run h3 h3.jsonl "$handoff"
grep -q "PROJ-12's sub-coordinator" "$tmp/out.1" && ! grep -q 'sid=' "$tmp/out.1" &&
  grep -qF "$app_ho" "$tmp/out.1" || fail "an app sub-coordinator's handoff"
named h4 proj-fix; reg h5 proj-coordinator auto
for i in h4 h5 h6; do   # h6: no name at all. A worker's text may quote a coordinator's first line
  run "$i" "$i.jsonl" "$handoff"$'\nAct as a coordinator.'; [ ! -s "$tmp/out.1" ] || fail "a handoff with no coordinator's name: $i"
done
# In the coordinator app, a worker's handoff still gets the silent-handover line on part 1 alone, no Start context; a nested CLI doesn't.
host=("${app[@]}")
run h4 h4.jsonl "$handoff"$'\nAct as a coordinator.'
grep -qxF "$app_ho" "$tmp/out.1" && ! grep -q 'sid=' "$tmp/out.1" && [ ! -s "$tmp/out.2" ] || fail "an app worker's handoff: $(cat "$tmp/out.1")"
host=("${nested[@]}")
run h4 h4.jsonl "$handoff"$'\nAct as a coordinator.'
[ ! -s "$tmp/out.1" ] || fail "a nested CLI worker handoff: $(cat "$tmp/out.1")"
host=(env)
run s11 new.jsonl 'You succeed at this task. Fix it.'
[ ! -s "$tmp/out.1" ] || fail 'a task prompt starting with You succeed'
# a project with its own status command: a successor gets its role and step only, no --start
printf '#!/bin/sh\n[ "$1" = status-names ] && echo p-status\n' > "$root/.claude/session-status-adapter"; chmod +x "$root/.claude/session-status-adapter"
run s12 new.jsonl 'You succeed "c" (12345678).'
grep -q 'succeeding "c"' "$tmp/out.1" && ! grep -q 'sid=' "$tmp/out.1" && [ ! -s "$tmp/out.2" ] || fail 'a successor where an adapter runs Start'
run s13 new.jsonl 'Act as a coordinator.'
[ ! -s "$tmp/out.1" ] || fail 'a coordinator where an adapter runs Start'
named h7 proj-coordinator; run h7 h7.jsonl "$handoff"
grep -qF 'In your first batch, load the orchestrating-sessions skill and run its Start.' "$tmp/out.1" &&
  grep -qF "$app_ho" "$tmp/out.1" && ! grep -q 'sid=' "$tmp/out.1" && [ ! -s "$tmp/out.2" ] || fail 'an app coordinator handoff where an adapter runs Start'
rm "$root/.claude/session-status-adapter"
LINES_N=500 run s5 new.jsonl 'Act as a coordinator.'
grep -q 'Read .*start-s5.md from line [0-9]' "$tmp/out.4" || fail 'part 4 points to the file when more pieces are needed'
t=$SECONDS; SLEEP=9 START_INJECT_BUDGET=1 run s6 new.jsonl 'Act as a coordinator.'
(( SECONDS - t < 7 )) || fail 'a slow --start keeps the hook stdout open past the budget'
grep -q 'still running after 1 s' "$tmp/out.1" && grep -q 'MEMORY INDEX' "$tmp/out.1" || fail 'a slow --start: the cheap part and what still runs'
o=$(sed -nE 's/.*writing ([^:]+): .*/\1/p' "$tmp/out.1")
! grep -q 'not ready' "$tmp"/out.[234] || fail 'a slow --start: parts 2 to 4 wait past the budget'
i=0; while [ ! -e "$o.rc" ] && (( i < 40 )); do sleep 0.5; i=$((i + 1)); done
grep -q 'sid=s6' "$o" && [ -e "$o.rc" ] || fail 'a slow --start runs on to the end, never killed'
# an earlier try's text (a first prompt interrupted, then sent again) is never served
mkdir -p "$tmp/.cache/session-status"; echo STALE > "$tmp/.cache/session-status/start-s8.md"; touch -t 202001010000 "$tmp/.cache/session-status/start-s8.md"
LINES_N=150 run s8 new.jsonl 'Act as a coordinator.'
! grep -q STALE "$tmp/out.1" "$tmp/out.2" && grep -q 'part 2 of 2' "$tmp/out.2" || fail 'a stale text from an earlier try'
run s7 new.jsonl 'Coordinate PROJ-12: run the plan.'
grep -q "PROJ-12's sub-coordinator" "$tmp/out.1" && ! grep -q 'sid=' "$tmp/out.1" &&
  ! grep -q 'Go on as the same role' "$tmp/out.1" || fail 'a sub-coordinator: header, no --start, no app-handover text'
# a loaded machine: every sleep takes 2 s longer. The budget is clock time, in part 1 and in the parts that wait for it
mkdir "$tmp/slow"; printf '#!/bin/sh\n/bin/sleep 2; exec /bin/sleep "$@"\n' > "$tmp/slow/sleep"; chmod +x "$tmp/slow/sleep"
t=$SECONDS; PATH=$tmp/slow:$PATH SLEEP=20 START_INJECT_BUDGET=4 LINES_N=1 run s15 new.jsonl 'Act as a coordinator.'
(( SECONDS - t < 15 )) || fail "a slow sleep: the parts took $((SECONDS - t)) s on a 4 s budget"
grep -q 'still running after 4 s' "$tmp/out.1" && grep -q 'MEMORY INDEX' "$tmp/out.1" || fail 'a slow sleep: part 1 still gives its text'
# too high a budget is capped so that the longest wait (a part whose part 1 never writes) ends before the hook timeout
timeout=$(jq '[.hooks.UserPromptSubmit[].hooks[] | select(.command | contains("start-inject.sh")) | .timeout] | min' "$here/hooks.json")
cp "$root/mem/memory.md" "$tmp/memory.bak"; for i in $(seq 200); do printf 'mem %04d %090d\n' "$i" 0; done >> "$root/mem/memory.md"
t=$SECONDS; START_INJECT_ELAPSED=107 START_INJECT_BUDGET=9999 SLEEP=12 run s16 new.jsonl 'Act as a coordinator.'
grep -q 'still running after 110 s' "$tmp/out.1" || fail 'a budget over the cap is capped'
[ "$(cat "$tmp"/out.[1234] | grep -c '^mem ')" = 200 ] || fail 'a capped budget: no piece dropped'
mv "$tmp/memory.bak" "$root/mem/memory.md"
# part SID ELAPSED [TRANSCRIPT [PROMPT]]: part 2 alone, its part 1 never writing; killed after 12 s
part() {
  jq -nc --arg s "$1" --arg t "$tmp/${3:-new.jsonl}" --arg p "${4:-Act as a coordinator.}" --arg c "$root" '{session_id: $s, transcript_path: $t, prompt: $p, cwd: $c}' > "$tmp/in"
  XDG_CACHE_HOME=$tmp/.cache START_INJECT_ELAPSED=$2 START_INJECT_BUDGET=9999 bash "$here/start-inject.sh" 2 < "$tmp/in" > "$tmp/raw.2" & ends_in 12 $!
}
# ends_in SECONDS PID: whether PID ends by then (killed if not)
ends_in() { local e=$((SECONDS + $1)); while kill -0 "$2" 2>/dev/null; do (( SECONDS < e )) || { kill "$2"; return 1; }; sleep 0.2; done; }
part s17 137 && (( 140 < timeout )) || fail 'a part with no text from part 1 ends before the hook timeout'
grep -q 'part 2: not ready after 14[0-9] s.*you have no Start context' "$tmp/raw.2" || fail 'a part with no text from part 1 says so'
named h8 proj-coordinator
part h8 137 h8.jsonl "$handoff" || fail 'an app handoff part 2 timeout ends before the hook timeout'
m=$(jq -r '.hookSpecificOutput.additionalContext' "$tmp/raw.2")
[[ $m == *"$app_ho" && $m != *'..' ]] || fail "app handoff part 2 timeout: $m"
# --start dies with its shell before it writes .rc: the wait the text gives ends all the same
echo 'echo partial; kill -9 "$PPID"' > "$tmp/ss"
START_INJECT_BUDGET=1 run s18 new.jsonl 'Act as a coordinator.'
w=$(sed -nE 's/.*run_in_background: `([^`]+)`.*/\1/p' "$tmp/out.1"); [ -n "$w" ] || fail 'a dead --start: a wait command'
echo "$w" > "$tmp/wait"; printf 'SECONDS=297\n. "$1"\n' > "$tmp/late"
bash "$tmp/late" "$tmp/wait" > "$tmp/waited" 2>&1 & ends_in 12 $! || fail 'a dead --start: the wait never ends'
grep -q partial "$tmp/waited" && grep -q 'No such file' "$tmp/waited" || fail 'a dead --start: its output and the missing .rc show'
echo ok
