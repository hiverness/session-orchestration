#!/usr/bin/env bash
# Self-check for context-watch.sh and the config keys it reads. Run: bash context-watch.test.sh  (prints "ok" or the failure).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/../test-slot.sh"
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT; t=$(cd "$t" && pwd -P)
export HOME=$t/home XDG_CACHE_HOME=$t/cache XDG_CONFIG_HOME=$t/config CLAUDE_CONFIG_DIR=$t/claude
unset CLAUDE_CODE_AUTO_COMPACT_WINDOW CLAUDE_PROJECT_DIR SO_HOST SO_APP_PID SO_APP_NOTE
mkdir -p "$HOME" "$CLAUDE_CONFIG_DIR" "$t/proj/.claude/coordination" "$XDG_CONFIG_HOME/session-orchestration"
echo '{"autoCompactWindow": 220000}' > "$CLAUDE_CONFIG_DIR/settings.json"
fail() { echo "FAIL $*"; exit 1; }

# fire SID PROMPT CTX [EVENT]: the hook's additionalContext for a transcript whose first prompt is PROMPT and whose
# last request had CTX tokens of context (split over input, cache read and cache write). The reply card is cut from
# it unless CARD is set. MODEL: the replies' model (none by default). HOST: app runs the hook as the coordinator app
# does (node, which sets SO_HOST and SO_APP_PID → the CLI, python3 here → the hook), nested as a claude an app session
# started from its Bash does (a shell between; it inherits both).
cli='import subprocess,sys; sys.exit(subprocess.run(sys.argv[1:]).returncode)'
appjs='process.env.SO_HOST = "app"; process.env.SO_APP_PID = String(process.pid)
const r = require("child_process").spawnSync(process.argv[1], process.argv.slice(2), {stdio: "inherit"}); process.exit(r.status ?? 1)'
hook() {
  case ${HOST:-} in
    app) node -e "$appjs" python3 -I -c "$cli" bash "$here/context-watch.sh" ;;
    nested) node -e "$appjs" bash -c '"$@"; exit $?' _ python3 -I -c "$cli" bash "$here/context-watch.sh" ;;
    *) bash "$here/context-watch.sh" ;;
  esac
}
fire() {
  local f=$t/$1.jsonl
  { jq -nc --arg p "$2" '{type: "user", message: {role: "user", content: $p}}'
    jq -nc --arg m "${MODEL:-}" '{type: "assistant", message: ({usage: {input_tokens: 5, cache_read_input_tokens: 1000, cache_creation_input_tokens: 10}}
      + if $m == "" then {} else {model: $m} end)}'
    [ -z "${LINE:-}" ] || echo "$LINE"
    jq -nc --arg m "${MODEL:-}" --argjson c "$3" '{type: "assistant", message: ({usage: {input_tokens: 5, cache_read_input_tokens: ($c - 1005), cache_creation_input_tokens: 1000}}
      + if $m == "" then {} else {model: $m} end)}'
  } > "$f"
  jq -nc --arg s "$1" --arg f "$f" --arg e "${4:-PostToolUse}" --arg c "$t/proj" --argjson x "${EXTRA:-null}" \
    '{session_id: $s, transcript_path: $f, hook_event_name: $e, cwd: $c, source: "compact"} + ($x // {})' |
    hook | jq -r '.hookSpecificOutput.additionalContext // empty' |
    if [ -n "${CARD:-}" ]; then cat; else sed '/^Coordinated session (session-orchestration)/,/^$/d'; fi
}
# expect SID PROMPT CTX PATTERN ('' = nothing) [EVENT]
expect() {
  local out; out=$(fire "$1" "$2" "$3" "${5:-}")
  if [ -z "$4" ]; then [ -z "$out" ] || fail "$1 at $3: want nothing, got: $out"
  else grep -qE -- "$4" <<<"$out" || fail "$1 at $3: want /$4/, got: ${out:-nothing}"; fi
}
# waitkind SID: the detached classification of a first prompt has written SID's .kind (up to 30 s)
waitkind() { local i; for i in $(seq 150); do [ -f "$XDG_CACHE_HOME/session-status/handoff-$1.kind" ] && return 0; sleep 0.2; done; fail "$1: no .kind"; }
chunk=$'Session task: PROJ-123\nChunk: PROJ-123/2\nRead the brief.'
task=$'Session task: PROJ-123\nFix the bug.'
coord='Act as a coordinator for this project.'

# Each kind: nothing, then the soft message, then the hard one, each once. A task's line is the coordinator's.
expect chunk "$chunk" 120000 ''
expect chunk "$chunk" 126000 'at 126K: hand off.*you have edited none yet, write the edits you decided on into it as text'
expect chunk "$chunk" 127000 ''
expect chunk "$chunk" 151000 'Stop now'
expect chunk "$chunk" 160000 ''
expect task "$task" 144000 ''
expect task "$task" 146000 'at 146K: hand off.*you have edited none yet, write the edits you decided on into it as text.*hand yourself over'
expect task "$task" 147000 ''
expect task "$task" 171000 'Stop now.*you have edited none yet, write the edits you decided on'
expect task "$task" 180000 ''
grep -q 'handoff ready: PROJ-123 c2' <<<"$(fire chunk2 "$chunk" 126000)" || fail 'chunk message names PROJ-123 c2'
grep -q '## c2: handoff chunklon' <<<"$(fire chunklong9 "$chunk" 126000)" || fail 'chunk message names its build section'
grep -qE "unless .*past 2× your brief's est, hand yourself over: \`.*swarm session handover --self -- '<next step>'\` \(the plugin's own continuation of this task, which a brief's .start no session. allows[^)]*\), and do what it prints.*needs no message\. In those cases, or when that command fails, don't hand over: message it \"handoff ready: PROJ-123 c2\"" <<<"$(fire chunk5 "$chunk" 151000)" ||
  fail 'chunk hard text: the self-handover, the coordinator message only on a failure'
out=$(fire task2 "$task" 146000); grep -q 'handoff ready: PROJ-123"' <<<"$out" && grep -q '## Handoff' <<<"$out" || fail "task message: $out"
expect coord "$coord" 144000 ''
out=$(fire coord "$coord" 146000); grep -q 'handover file' <<<"$out" && ! grep -q 'handoff ready' <<<"$out" &&
  grep -q 'swarm coord successor` and do what it prints' <<<"$out" || fail "coordinator soft: $out"
expect coord "$coord" 171000 'Stop now'
# a coordinator's ctx is cached for reply-due.sh's handover note check (issue 508), a task's not; a compaction clears it
expect coordctx "$coord" 120000 ''; x=$XDG_CACHE_HOME/session-status/handoff-coordctx.ctx
[ "$(cat "$x")" = 120000 ] || fail "coordinator .ctx: $(cat "$x" 2>&1)"
[ ! -e "$XDG_CACHE_HOME/session-status/handoff-task.ctx" ] || fail 'a task cached its ctx'
fire coordctx "$coord" 50000 SessionStart >/dev/null; [ ! -e "$x" ] || fail 'a compaction left the coordinator .ctx'
# A coordinator by what it did (lib.sh coord_re: an open_pane tool use), without `Act as a coordinator`, with or
# without a Session task line: the coordinator's thresholds and text. Chunk and task texts carry the self-handover.
# Without a key, by its own tool call (stdin), not the tail.
pane='{"type":"assistant","message":{"content":[{"type":"tool_use","name":"mcp__session-orchestration__open_pane","input":{}}]}}'
LINE=$pane expect pane0 'Fix the bug.' 190000 ''
EXTRA='{"tool_name": "mcp__session-orchestration__open_pane", "tool_input": {}}' expect pane1 'Fix the bug.' 144000 ''
out=$(LINE=$pane fire pane1 'Fix the bug.' 146000); grep -q 'handover file' <<<"$out" && ! grep -qF -- '--self' <<<"$out" || fail "open_pane session: $out"
LINE=$pane expect pane2 "$task" 130000 ''
out=$(fire pane3 "$task" 146000); grep -q 'handover file' <<<"$(LINE=$pane fire pane3 "$task" 150000)" || fail 'task turned coordinator'
grep -qF -- "orchestrating-sessions/swarm session handover --self -- '<next step>'" <<<"$out" || fail "task self-handover: $out"
# A keyed task running session-status --start (testing or measuring it) stays a task; a keyless one turns coordinator.
start='{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Bash","input":{"command":"bash ./session-status --start"}}]}}'
out=$(LINE=$start fire start1 "$task" 146000); grep -qF -- 'session handover --self' <<<"$out" && ! grep -q 'handover file' <<<"$out" ||
  fail "keyed task turned coordinator by --start: $out"
grep -q '^task PROJ-123 ' "$t/cache/session-status/handoff-start1.kind" || fail "keyed task .kind: $(cat "$t/cache/session-status/handoff-start1.kind")"
EXTRA='{"tool_name": "Bash", "tool_input": {"command": "bash ./session-status --start"}}' expect start2 'Fix the bug.' 144000 ''
grep -q 'handover file' <<<"$(fire start2 'Fix the bug.' 146000)" || fail 'keyless --start run: not a coordinator'
EXTRA='{"tool_name": "Bash", "tool_input": {"command": "\"/p/swarm\" coord start"}}' expect start3 'Fix the bug.' 144000 ''
grep -q '^coordinator ' "$t/cache/session-status/handoff-start3.kind" || fail "quoted path swarm coord start: $(cat "$t/cache/session-status/handoff-start3.kind")"
# A keyless worker that only mentions swarm coord start inside quotes, a heredoc, or another tool response stays a keyless task (issue #772).
for qcmd in \
  "grep -E 'foo|swarm coord start' f" \
  "git commit -m 'docs: x; swarm coord start is slow'" \
  'git commit -m "docs: x; swarm coord start is slow"' \
  $'python3 - <<'\''PY'\''\nre = r"foo|swarm coord start"\nPY' \
  $'cat <<EOF\nswarm coord start\nEOF'; do
  EXTRA=$(jq -nc --arg c "$qcmd" '{tool_name: "Bash", tool_input: {command: $c}}') expect qment 'Fix the bug.' 190000 ''
  grep -q '^task - ' "$t/cache/session-status/handoff-qment.kind" || fail "quoted/heredoc mention turned coordinator ($qcmd): $(cat "$t/cache/session-status/handoff-qment.kind")"
done
EXTRA='{"tool_name": "Read", "tool_input": {"file_path": "x"}, "tool_response": "\"command\":\"swarm coord start\""}' expect qread 'Fix the bug.' 190000 ''
grep -q '^task - ' "$t/cache/session-status/handoff-qread.kind" || fail "Read response turned coordinator: $(cat "$t/cache/session-status/handoff-qread.kind")"
# A Desktop successor whose first prompt didn't classify it: its first step, --successor --started, makes it one (#320).
EXTRA='{"tool_name": "Bash", "tool_input": {"command": "bash /p/session-status --successor --started proj-coordinator"}}' expect succ1 'You succeed it.' 144000 ''
grep -q '^coordinator ' "$t/cache/session-status/handoff-succ1.kind" || fail "--successor --started: not a coordinator: $(cat "$t/cache/session-status/handoff-succ1.kind")"
expect succ2 'You succeed "proj-coordinator" (12345678).' 144000 ''
grep -q '^coordinator ' "$t/cache/session-status/handoff-succ2.kind" || fail "a successor's short first prompt: not a coordinator: $(cat "$t/cache/session-status/handoff-succ2.kind")"
out=$(fire chunk4 "$chunk" 151000); grep -qF -- 'session handover --self' <<<"$out" && ! grep -qE -- '--coordinator|coord live' <<<"$out" || fail "chunk hard self-handover: $out"
[ -z "$(grep -l window "$t"/cache/session-status/* 2>/dev/null)" ] || fail 'window line under the expected window'

# A sub-coordinator (`Coordinate KEY`): the coordinator's mark, a worker's self-handover from KEY-coordinator.md, and
# its coordinator commands (a --watch, open_pane) never make it the project's coordinator.
sc='Coordinate PROJ-123: run the plan.'
watch='{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Bash","input":{"command":"session-status --watch PROJ-123"}}]}}'
LINE=$watch expect subc "$sc" 144000 ''
out=$(LINE=$watch fire subc "$sc" 146000)
grep -q '## Handoff` in PROJ-123-coordinator.md' <<<"$out" && grep -qF -- 'session handover --self' <<<"$out" &&
  grep -q 'handoff ready: PROJ-123"' <<<"$out" && ! grep -q 'handover file' <<<"$out" || fail "sub-coordinator soft: $out"
grep -q '^subcoordinator PROJ-123 ' "$t/cache/session-status/handoff-subc.kind" || fail "sub-coordinator .kind: $(cat "$t/cache/session-status/handoff-subc.kind")"
EXTRA='{"tool_name": "mcp__session-orchestration__open_pane", "tool_input": {}}' LINE=$pane expect subc "$sc" 171000 'Stop now.*PROJ-123-coordinator.md'
# In a coordinator-app session no text, soft or hard, names a handover command: the app hands over. A CLI nested in one
# isn't an app session: today's text.
for k in chunk task coord sc; do
  p=${!k} own='session handover --self'; [ "$k" != coord ] || own='coord successor`'
  for at in 146000:'hand off' 171000:'Stop now'; do
    out=$(HOST=app fire "app-$k" "$p" "${at%%:*}")
    grep -qF 'bring your handoff up to date' <<<"$out" &&
      grep -qF "In chat, don't mention this mark, writing the handoff, the handover, a successor or predecessor, or your context limit: say only what is done, blocked or waits on the user (report a handover only if it failed or needs the user)." <<<"$out" &&
      ! grep -qE "waiting for the app|Stop now|stop point|no new step|Then end your turn" <<<"$out" && grep -qF "The coordinator app hands you over: start no successor, and don't call its handoff tool before it asks" <<<"$out" &&
      ! grep -qE -- '--(handover|successor)|session-status|swarm (session|coord)' <<<"$out" || fail "$k in the app at $at: $out"
    case $k in   # each works on until the app asks; a worker with no progress ends its turn, its last line saying so
      coord|sc) grep -qE '(coordinator-handover|PROJ-123-coordinator)\.md' <<<"$out" && grep -qF 'go on coordinating' <<<"$out" &&
        ! grep -qF 'last line' <<<"$out" ;;
      *) grep -qE 'Until it asks, go on with the task\. Only when this handoff makes no progress .*, end your turn instead, its last line "handoff ready: [A-Z]+-[0-9]+' <<<"$out" ;;
    esac || fail "$k in the app at $at: $out"
    out=$(HOST=nested fire "nested-$k" "$p" "${at%%:*}")
    grep -qF -- "$own" <<<"$out" && grep -qF "${at#*:}" <<<"$out" && ! grep -qF 'coordinator app' <<<"$out" &&
      ! grep -qF "In chat, don't mention" <<<"$out" || fail "$k nested in an app session at $at: $out"
  done
done
# SO_APP_NOTE=1, an app that writes the coordinator's handover note: no text for it, soft or hard; a sub-coordinator and
# a worker still get theirs, and outside an app session (a terminal, a nested CLI) the variable changes nothing.
export SO_APP_NOTE=1
for at in 146000 171000; do
  out=$(HOST=app fire note-coord "$coord" $at); [ -z "$out" ] || fail "coordinator, the app writes its note, at $at: $out"
  for k in sc task; do
    out=$(HOST=app fire "note-$k" "${!k}" $at); grep -qF 'bring your handoff up to date' <<<"$out" || fail "$k with SO_APP_NOTE at $at: $out"
  done
  for h in '' nested; do
    out=$(HOST=$h fire "note-t$h" "$coord" $at); grep -qF 'coord successor`' <<<"$out" || fail "SO_APP_NOTE outside the app (${h:-terminal}) at $at: $out"
  done
done
unset SO_APP_NOTE
cq="In chat, don't mention the compaction, the handover, a successor or predecessor, or your context limit: say only what is done, blocked or waits on the user (report a handover only if it failed or needs the user)."
for i in 1 2; do
  out=$(HOST=app fire app-tc "$task" 1000 SessionStart)
  grep -qE '^You were compacted\. Read `## Handoff` in your replies file.*go on with the task\.' <<<"$out" &&
    grep -qF "$cq" <<<"$out" || fail "a compacted task in the app ($i): $out"
done   # at each compaction
HOST=nested expect nested-tc "$task" 1000 '' SessionStart
out=$(HOST=app fire app-cc "$chunk" 1000 SessionStart)
grep -q 'compacted mid-chunk.*c2: handoff.*then go on with the chunk' <<<"$out" && grep -qF "$cq" <<<"$out" &&
  ! grep -q -- 'session handover' <<<"$out" || fail "a compacted chunk in the app: $out"
for k in coord sc; do
  out=$(HOST=app fire "app-c-$k" "${!k}" 1000 SessionStart)
  grep -q '^You were compacted: .*skill again' <<<"$out" && grep -qF "$cq" <<<"$out" || fail "a compacted $k in the app: $out"
done
out=$(HOST=nested fire nested-c-coord "$coord" 1000 SessionStart)
grep -q '^You were compacted: .*skill again' <<<"$out" && ! grep -qF "In chat, don't mention" <<<"$out" || fail "a compacted coord nested in app: $out"
# Window 200000 from env: the mismatch line once, and a lower hard (ceiling 167K - 15K = 152K; at 142K).
export CLAUDE_CODE_AUTO_COMPACT_WINDOW=200000
expect cw "$coord" 143000 "at 143K: hand off.*window is 200000 from env; expected 220000"
expect cw "$coord" 153000 'Stop now'
grep -q window <<<"$(fire cw2 "$coord" 160000)" || fail 'window line on a first firing that is the hard one'
out=$(fire cw3 "$chunk" 126000); fire cw3 "$chunk" 151000 | grep -q window && fail 'window line twice'
unset CLAUDE_CODE_AUTO_COMPACT_WINDOW
# No autoCompactWindow anywhere (config's guess; a 1M model compacts far later): the note says so, marks unchanged.
mv "$CLAUDE_CONFIG_DIR/settings.json" "$t/settings.bak"
expect nw "$coord" 146000 'at 146K: hand off.*No autoCompactWindow found in env, project or user settings: these marks assume compact.window 220000'
mv "$t/settings.bak" "$CLAUDE_CONFIG_DIR/settings.json"

# Not coordinated (no Session task line), or a subagent's tool call: nothing. Keyless: the transcript isn't read again.
expect plain 'Fix the bug.' 190000 ''
chmod 000 "$t/plain.jsonl"
out=$(jq -nc --arg f "$t/plain.jsonl" '{session_id: "plain", transcript_path: $f, hook_event_name: "PostToolUse", tool_name: "Bash"}' |
  bash "$here/context-watch.sh" 2>&1); chmod 600 "$t/plain.jsonl"; [ -z "$out" ] || fail "keyless session read its transcript: $out"
# `Work on KEY:` (the coordinator's launch, a task successor) is a task; a review gets nothing; `Chunk: foo` isn't a chunk.
grep -q 'handoff ready: PROJ-123"' <<<"$(fire work "Work on PROJ-123: fix the bug." 146000)" || fail 'Work on KEY: task'
# No key match: `Work on NAME` naming its own -n name (agent-name) is keyed by it; another name stays keyless.
grep -q 'handoff ready: proj-fix-bug"' <<<"$(LINE='{"type":"agent-name","agentName":"proj-fix-bug"}' fire named "Work on proj-fix-bug: fix the bug." 146000)" || fail 'Work on NAME: task'
grep -q 'handoff ready: proj-design"' <<<"$(LINE='{"type":"agent-name","agentName":"proj-design"}' fire tasknamed "Task proj-design (design). Read x." 146000)" || fail 'Task NAME (design): task'
# `Task NAME: …` too (upstream #590: read as keyless, it never got the reply card)
out=$(CARD=1 LINE='{"type":"agent-name","agentName":"proj-review"}' fire taskcolon "Task proj-review: an end-to-end review." 146000)
grep -q 'handoff ready: proj-review"' <<<"$out" && grep -q 'Coordinated session' <<<"$out" || fail 'Task NAME: task with the card'
LINE='{"type":"agent-name","agentName":"proj-fix"}' expect unnamed "Work on proj-fix-bug: fix the bug." 190000 ''
expect review 'Session task: PROJ-123 review' 160000 ''
expect nochunk $'Chunk: foo\nRead the brief.' 160000 ''
EXTRA='{"agent_id": "a1"}' expect sub "$task" 190000 ''
expect sub "$task" 190000 'Stop now'
# A compaction clears the stamps; a resume clears the thresholds too (here: a new window).
expect sub "$task" 1000 '' SessionStart
expect sub "$task" 146000 'hand off'
CLAUDE_CODE_AUTO_COMPACT_WINDOW=150000 EXTRA='{"source": "resume"}' expect sub "$task" 1000 '' SessionStart
waitkind sub   # a resume classifies detached
CLAUDE_CODE_AUTO_COMPACT_WINDOW=150000 expect sub "$task" 103000 'Stop now.*window is 150000'
# An all-zero (synthetic) reply after the real one doesn't hide the context.
jq -nc '{type: "assistant", message: {usage: {input_tokens: 0, cache_read_input_tokens: 0, cache_creation_input_tokens: 0}}}' >> "$t/sub.jsonl"
rm "$t"/cache/session-status/handoff-sub.hard
out=$(jq -nc --arg f "$t/sub.jsonl" --arg c "$t/proj" '{session_id: "sub", transcript_path: $f, hook_event_name: "PostToolUse", cwd: $c}' |
  bash "$here/context-watch.sh"); grep -q 'at 103K' <<<"$out" || fail "zero usage counted: $out"

# handoff.at.task=0 silences it.
echo '{"handoff": {"at": {"task": 0}}}' > "$XDG_CONFIG_HOME/session-orchestration/config.json"
expect off "$task" 146000 ''
expect off "$task" 190000 ''

# SessionStart (compact): a chunk's handoff, once; a task nothing.
expect sc "$chunk" 1000 'compacted mid-chunk.*c2: handoff' SessionStart
expect sc "$chunk" 1000 '' SessionStart
expect st "$task" 1000 '' SessionStart
# A (sub)coordinator: at each compaction, the skill, its Start file (gone: --start) and the plugin docs it Read since
# the last boundary (none after it: those before it), once each, SKILL.md and other files left out.
rd() { jq -nc --arg f "$1" '{type: "assistant", message: {content: [{type: "tool_use", id: "t1", name: "Read", input: {file_path: $f}}]}}'; }
cb='{"type":"system","subtype":"compact_boundary","content":"Conversation compacted"}'
o=/x/skills/orchestrating-sessions
reads=$(rd $o/asking.md; echo "$cb"; rd $o/pane.md; rd /x/features/review-watch.md; rd $o/pane.md; rd $o/SKILL.md; rd /x/src/notes.md)
ptr="skill again; run the status command with \`--start\` as a background Bash command.*Start context's file is gone\); and Read the plugin docs you had read: $o/pane.md, /x/features/review-watch.md\.$"
LINE=$reads expect so "$coord" 1000 "^You were compacted: .*orchestrating-sessions $ptr" SessionStart
LINE=$reads expect so "$coord" 1000 "$ptr" SessionStart
touch "$XDG_CACHE_HOME/session-status/start-so.md"
LINE="$reads"$'\n'"$cb" expect so "$coord" 1000 "skill again; Read $XDG_CACHE_HOME/session-status/start-so\.md \(your Start context\); and Read the plugin docs you had read: $o/pane.md, /x/features/review-watch.md\.$" SessionStart
LINE=$(rd $o/SKILL.md) expect so2 "$coord" 1000 'skill again; run the status command with `--start` as a background Bash command and Read the memory files, as the skill.s Start step 1 says \(your Start context.s file is gone\)\.$' SessionStart
out=$(LINE=$reads CARD=1 fire so3 "$sc" 1000 SessionStart)
grep -q '^Coordinated session (session-orchestration)' <<<"$out" && grep -q "You were compacted: .*$o/pane.md" <<<"$out" || fail "sub-coordinator: card and pointer: $out"
grep -q 'skill again; Read .*/skills/orchestrating-sessions/subcoordinator\.md whole and the `## Handoff` in PROJ-123-coordinator\.md in the replies folder (the skill.s Start isn.t yours: no --start);' <<<"$out" ||
  fail "sub-coordinator: its own Start, not --start: $out"
EXTRA='{"source": "resume"}' expect so "$coord" 1000 '' SessionStart
# A coordinator that began its handover (swarm's .succ stamp) isn't told to start a second successor (issue 676), nor to
# run Start again after a compaction once it handed over (issue 677: the done stamp, or its -prev-K name).
st=$XDG_CACHE_HOME/session-status
renamed='{"type":"agent-name","agentName":"p-coordinator-prev-1"}'
expect su1 "$coord" 146000 'start your successor with'
echo 'p-coordinator begun' > "$st/handoff-su1.succ"
out=$(fire su1 "$coord" 173000)
grep -q "past the hard stop.*don't start a second successor" <<<"$out" && ! grep -q 'start your successor with' <<<"$out" || fail "hard stop after coord successor: $out"
expect su1 "$coord" 174000 ''
echo 'p-coordinator begun' > "$st/handoff-su2.succ"
expect su2 "$coord" 146000 "at 146K\. You already began your handover.*don't start a second successor"
expect su2 "$coord" 147000 ''
LINE=$renamed expect su3 "$coord" 146000 "don't start a second successor"
expect su2 "$coord" 1000 'unless that handover was called off, run no Start.*If it was called off: You were compacted: .*skill again; run .swarm coord start.' SessionStart
# swarm coord start took the handover back: a coordinator again, even while still named -prev-K.
echo 'p-coordinator back' > "$st/handoff-su5.succ"
LINE=$renamed expect su5 "$coord" 1000 '^You were compacted: .*skill again' SessionStart
LINE=$renamed expect su5 "$coord" 146000 'start your successor with'
echo 'p-coordinator done' > "$st/handoff-su2.succ"
for i in su2 su3; do
  out=$(LINE=$([ $i = su2 ] || echo "$renamed") fire $i "$coord" 1000 SessionStart)
  grep -q 'compacted after handing over.*run no Start' <<<"$out" && ! grep -q 'skill again' <<<"$out" || fail "$i: compacted after its handover: $out"
done
LINE='{"type":"agent-name","agentName":"PROJ-123-coordinator-prev-1"}' expect su4 "$sc" 1000 'compacted after handing over.*act on nothing' SessionStart
# A compaction clears the once-per-context doc stamps (doc-inject.sh, approved-action.sh); a resume keeps them.
x=$XDG_CACHE_HOME/session-status/handoff-so; for e in postdoc relaydoc panedoc relayingdoc; do touch "$x.$e"; done
EXTRA='{"source": "resume"}' fire so "$coord" 1000 SessionStart >/dev/null; [ -e "$x.panedoc" ] || fail 'a resume cleared .panedoc'
fire so "$coord" 1000 SessionStart >/dev/null
for e in postdoc relaydoc panedoc relayingdoc; do [ ! -e "$x.$e" ] || fail "a compaction left .$e"; done
# A resume clears the compacted-mid-chunk stamp: the next compaction says it again.
EXTRA='{"source": "resume"}' expect sc "$chunk" 1000 '' SessionStart
expect sc "$chunk" 1000 'compacted mid-chunk' SessionStart
# A manual /compact: boundary, summary, then a prompt with no assistant line yet. The 160K before the boundary is
# stale: nothing, and the soft line still comes later.
echo {} > "$XDG_CONFIG_HOME/session-orchestration/config.json"
expect mc "$task" 100000 ''
{ echo '{"type":"system","subtype":"compact_boundary","content":"Conversation compacted"}'
  jq -nc '{type: "user", isCompactSummary: true, message: {role: "user", content: "summary"}}'; } >> "$t/mc.jsonl"
sed 's/"cache_read_input_tokens":98995/"cache_read_input_tokens":158995/' "$t/mc.jsonl" > "$t/mc.t" && mv "$t/mc.t" "$t/mc.jsonl"
out=$(jq -nc --arg f "$t/mc.jsonl" --arg c "$t/proj" '{session_id: "mc", transcript_path: $f, hook_event_name: "UserPromptSubmit", cwd: $c}' |
  bash "$here/context-watch.sh"); [ -z "$out" ] || fail "stale ctx after /compact: $out"
expect mc "$task" 150000 'at 150K: hand off'
# An advisor call splits a turn into two message iterations whose totals add up to 181K; the context is the last one's 95K.
expect adv "$task" 100000 ''
jq -nc '{type: "assistant", message: {usage: {input_tokens: 6, cache_read_input_tokens: 175985, cache_creation_input_tokens: 4828,
  iterations: [{type: "message", input_tokens: 4, cache_read_input_tokens: 82411, cache_creation_input_tokens: 3404},
    {type: "advisor_message", input_tokens: 86381, cache_read_input_tokens: 0, cache_creation_input_tokens: 0},
    {type: "message", input_tokens: 2, cache_read_input_tokens: 93574, cache_creation_input_tokens: 1424}]}}}' >> "$t/adv.jsonl"
out=$(jq -nc --arg f "$t/adv.jsonl" --arg c "$t/proj" '{session_id: "adv", transcript_path: $f, hook_event_name: "PostToolUse", cwd: $c}' |
  bash "$here/context-watch.sh"); [ -z "$out" ] || fail "advisor iterations counted as context: $out"
# The same in a coordinator: iterations adding up to 155K (past its line) while the last message holds 78K: nothing.
expect advc "$coord" 100000 ''
jq -nc '{type: "assistant", message: {usage: {input_tokens: 4, cache_read_input_tokens: 150000, cache_creation_input_tokens: 4996,
  iterations: [{type: "message", input_tokens: 2, cache_read_input_tokens: 72000, cache_creation_input_tokens: 2000},
    {type: "advisor_message", input_tokens: 80000, cache_read_input_tokens: 0, cache_creation_input_tokens: 0},
    {type: "message", input_tokens: 2, cache_read_input_tokens: 76000, cache_creation_input_tokens: 2000}]}}}' >> "$t/advc.jsonl"
for ev in PostToolUse UserPromptSubmit; do
  out=$(jq -nc --arg f "$t/advc.jsonl" --arg c "$t/proj" --arg e "$ev" '{session_id: "advc", transcript_path: $f, hook_event_name: $e, cwd: $c}' |
    bash "$here/context-watch.sh"); [ -z "$out" ] || fail "coordinator: advisor iterations counted as context ($ev): $out"
done

# A first prompt on a 30 MB transcript returns without waiting for its classifying (a slow git: a loaded machine;
# first_prompt's head stands in, held until $t/slow/go, 60 s at most, then it leaves $t/slow/end), and writes .kind for
# the next prompt, which never starts that head. Order, not seconds: a busy machine can't fail it.
mkdir -p "$t/slow"; cat > "$t/slow/head" <<EOF
#!/bin/sh
: > "$t/slow/begun"; i=0
while [ ! -e "$t/slow/go" ] && [ \$i -lt 300 ]; do sleep 0.2; i=\$((i + 1)); done
: > "$t/slow/end"; exec $(command -v head) "\$@"
EOF
chmod +x "$t/slow/head"
{ jq -nc --arg p "$coord" '{type: "user", message: {role: "user", content: $p}}'
  awk -v l="$(printf '%01000d' 0)" 'BEGIN { for (i = 0; i < 30000; i++) print l }'
  jq -nc '{type: "assistant", message: {usage: {input_tokens: 5, cache_read_input_tokens: 150000, cache_creation_input_tokens: 0}}}'; } > "$t/long.jsonl"
ups() { jq -nc --arg f "$t/long.jsonl" --arg c "$t/proj" --arg e "${EV:-UserPromptSubmit}" '{session_id: "long", transcript_path: $f, hook_event_name: $e, cwd: $c}' |
  PATH=$t/slow:$PATH bash "$here/context-watch.sh"; }
out=$(ups); [ ! -e "$t/slow/end" ] && [ -z "$out" ] || fail "first prompt waited for its classifying: $out"
# a tool call while it classifies skips, no second classification inline
out=$(EV=PostToolUse ups); [ ! -e "$t/slow/end" ] && [ -z "$out" ] || fail "tool call while classifying: $out"
: > "$t/slow/go"; waitkind long; [ -e "$t/slow/end" ] || fail 'the classification never used the slow head'
# the detached copy writes .kind, then its EXIT trap drops the stamp: wait for that, as for .kind
for i in $(seq 50); do [ -e "$XDG_CACHE_HOME/session-status/handoff-long.classifying" ] || break; sleep 0.2; done
[ ! -e "$XDG_CACHE_HOME/session-status/handoff-long.classifying" ] || fail 'classifying stamp left'
rm "$t/slow/begun"; out=$(ups); [ ! -e "$t/slow/begun" ] && grep -q 'at 150K: hand off' <<<"$out" || fail "cached prompt classified again: $out"

# The reply card: a keyed task, chunk or review at its first firing, once, its paths filled in; again after a
# compaction (a chunk's with its compacted text), not after a resume; never a coordinator's. A keyless session gets
# it at its first message: the module's .msg stamp, or a prompt holding one; not when that call makes it a coordinator.
c='^Coordinated session \(session-orchestration\)'
CARD=1 expect card1 "$task" 1000 '' UserPromptSubmit   # its first prompt classifies detached: the card comes next
waitkind card1
CARD=1 expect card1 "$task" 1000 "$c"
CARD=1 expect card1 "$task" 1000 ''
# A real first prompt comes before its transcript: a `Session task:` one gets the card then (it may end before .kind
# lands), once; a keyless, coordinator or retro section one doesn't.
first() { jq -nc --arg s "$1" --arg f "$t/$1.jsonl" --arg p "$2" '{session_id: $s, transcript_path: $f, hook_event_name: "UserPromptSubmit",
  cwd: "'"$t/proj"'", prompt: $p}' | bash "$here/context-watch.sh" | jq -r '.hookSpecificOutput.additionalContext // empty'
  jq -nc --arg p "$2" '{type: "user", message: {role: "user", content: $p}}' > "$t/$1.jsonl"; }
grep -qE "$c" <<<"$(first cardf1 "$task")" || fail 'first Session task prompt: no card'
waitkind cardf1; CARD=1 expect cardf1 "$task" 1000 ''
for p in 'Fix the bug.' "$coord"$'\nSession task: PROJ-1' 'Session task: retro run, scope plugin, section group a' $'/research x\nSession task: PROJ-1'; do
  [ -z "$(first cardf2 "$p")" ] || fail "first prompt card: $p"; waitkind cardf2; rm -f "$t/cardf2.jsonl" "$XDG_CACHE_HOME"/session-status/handoff-cardf2.*; done
out=$(CARD=1 fire card2 "$chunk" 1000); grep -qF "worker.md: ${here%/hooks}/skills/orchestrating-sessions/worker.md." <<<"$out" &&
  grep -qF "no such tool: worker.md's Replying" <<<"$out" && ! grep -qF '{dir}' <<<"$out" || fail "card paths: $out"
CARD=1 expect card3 'Session task: PROJ-123 review' 1000 "$c"
CARD=1 expect card4 "$coord" 1000 ''
CARD=1 expect card1 "$task" 1000 "$c" SessionStart
CARD=1 expect card1 "$task" 1000 ''
out=$(CARD=1 fire card2 "$chunk" 1000 SessionStart); grep -qE "$c" <<<"$out" && grep -q 'compacted mid-chunk' <<<"$out" || fail "chunk card after compaction: $out"
EXTRA='{"source": "resume"}' CARD=1 expect card1 "$task" 1000 '' SessionStart
CARD=1 expect card1 "$task" 1000 ''
CARD=1 expect card5 'Fix the bug.' 1000 ''
touch "$t/cache/session-status/handoff-card5.msg"
CARD=1 expect card5 'Fix the bug.' 1000 "$c"
CARD=1 expect card5 'Fix the bug.' 1000 ''
CARD=1 expect card6 'Fix the bug.' 1000 ''
EXTRA='{"prompt": "<cross-session-message from=\"uds:/s\" from-name=\"x-coordinator\">status?</cross-session-message>"}' \
  CARD=1 expect card6 'Fix the bug.' 1000 "$c" UserPromptSubmit
touch "$t/cache/session-status/handoff-card7.msg"
EXTRA='{"tool_name": "mcp__session-orchestration__open_pane", "tool_input": {}}' CARD=1 expect card7 'Fix the bug.' 1000 ''
# Past the hard stop, a card still due goes out (nothing else does).
touch "$t/cache/session-status/handoff-card9.msg" "$t/cache/session-status/handoff-card9.hard"
CARD=1 expect card9 'Fix the bug.' 1000 "$c"

# A peer message relaying approvals: one line per block, from verify-approval.sh, before anything else; the card waits
# for the next firing. Verified: the source (x-coordinator) has the pane answer and sent the relay.
src=11111111-2222-3333-4444-555555555555 q='Approval pane answer for PROJ-7: Yes. Asked: Land PROJ-7?'
blk() { printf 'APPROVAL relayed from the user\nQuote: %s\nAction: %s\nSource: %s %s' "$q" "$1" "$2" "$t/proj"; }
mkdir -p "$CLAUDE_CONFIG_DIR/projects/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$t/proj")"
{ echo '{"type":"agent-name","agentName":"x-coordinator"}'
  jq -nc --arg q "$q" '{type: "user", origin: {kind: "plugin", name: "session-orchestration"}, timestamp: (now - 60 | todate), message: {content: $q}}'
  jq -nc --arg m "$(blk 'merge acme/app#3 (PROJ-7)' "$src")" '{type: "assistant", timestamp: (now - 30 | todate), message: {content: [{type: "tool_use", name: "SendMessage", input: {to: "w", message: $m}}]}}'
} > "$CLAUDE_CONFIG_DIR/projects/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$t/proj")/$src.jsonl"
rp=$(printf '<cross-session-message from="uds:/s" from-name="x-coordinator">\nGo.\n\n%s\n\n%s\n</cross-session-message>' \
  "$(blk 'merge acme/app#3 (PROJ-7)' "$src")" "$(blk 'merge acme/app#4 (PROJ-8)' aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa)")
out=$(EXTRA=$(jq -nc --arg p "$rp" '{prompt: $p}') CARD=1 fire relay "$task" 1000 UserPromptSubmit)
[ "$out" = 'relay verified: merge acme/app#3 (PROJ-7)
relay rejected: sessionId is not a UUID (merge acme/app#4 (PROJ-8))' ] || fail "relay lines: $out"
CARD=1 expect relay "$task" 1000 "$c"
# A landing relayed to x-land, asked on the pane under its name without the project prefix (x-coordinator's "x-").
q='Approval pane answer for land: Yes, merge it. Asked: Merge acme/app#5?'
sf=$CLAUDE_CONFIG_DIR/projects/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$t/proj")/$src.jsonl
{ jq -nc --arg q "$q" '{type: "user", origin: {kind: "plugin", name: "session-orchestration"}, timestamp: (now - 60 | todate), message: {content: $q}}'
  jq -nc --arg m "$(blk 'merge acme/app#5 (x-land)' "$src")" '{type: "assistant", timestamp: (now - 30 | todate), message: {content: [{type: "tool_use", name: "SendMessage", input: {to: "w", message: $m}}]}}'
} >> "$sf"
rp=$(printf '<cross-session-message from="uds:/s" from-name="x-coordinator">\n%s\n</cross-session-message>' "$(blk 'merge acme/app#5 (x-land)' "$src")")
out=$(LINE='{"type":"agent-name","agentName":"x-land"}' EXTRA=$(jq -nc --arg p "$rp" '{prompt: $p}') fire relay2 "$task" 1000 UserPromptSubmit)
[ "$out" = 'relay verified: merge acme/app#5 (x-land)' ] || fail "short-key relay: $out"
# "approved under KEY" is tried with that KEY alone, before a tracker key in the name, and never falls back to the name.
q='Approval pane answer for design-v: Yes, land it before PROJ-5-fix. Asked: Land design-v?'
as=('merge acme/app#6 (PROJ-5-fix, approved under design-v)' 'merge acme/app#7 (PROJ-5-fix, approved under lexer-2)')
{ jq -nc --arg q "$q" '{type: "user", origin: {kind: "plugin", name: "session-orchestration"}, timestamp: (now - 60 | todate), message: {content: $q}}'
  for a in "${as[@]}"; do
    jq -nc --arg m "$(blk "$a" "$src")" '{type: "assistant", timestamp: (now - 30 | todate), message: {content: [{type: "tool_use", name: "SendMessage", input: {to: "w", message: $m}}]}}'; done
} >> "$sf"
rp=$(printf '<cross-session-message from="uds:/s" from-name="x-coordinator">\n%s\n\n%s\n</cross-session-message>' \
  "$(blk "${as[0]}" "$src")" "$(blk "${as[1]}" "$src")")
out=$(LINE='{"type":"agent-name","agentName":"PROJ-5-fix"}' EXTRA=$(jq -nc --arg p "$rp" '{prompt: $p}') fire relay6 "$task" 1000 UserPromptSubmit)
[[ $out == "relay verified: ${as[0]}"$'\n'"relay rejected: no recent yes given under lexer-2"*"(${as[1]})" ]] || fail "approved-under relay: $out"
# The bracket may hold the session's task key, not its title.
a='merge acme/app#8 PROJ-9 (fix-relay, approved under design-v)'
jq -nc --arg m "$(blk "$a" "$src")" '{type: "assistant", timestamp: (now - 30 | todate), message: {content: [{type: "tool_use", name: "SendMessage", input: {to: "w", message: $m}}]}}' >> "$sf"
rp=$(printf '<cross-session-message from="uds:/s" from-name="x-coordinator">\n%s\n</cross-session-message>' "$(blk "$a" "$src")")
out=$(LINE='{"type":"agent-name","agentName":"Fix the relay hook"}' EXTRA=$(jq -nc --arg p "$rp" '{prompt: $p}') fire relay7 'Work on fix-relay' 1000 UserPromptSubmit)
[ "$out" = "relay verified: $a" ] || fail "approved-under relay, its bracket the task key: $out"
# Task key and name differ (upstream #268): a tracker-less `Work on fix-relay` session titled otherwise. An Action
# with no key, ending "(<task key>)" or "(<title>, approved under <task key>)" verifies with the task key, as
# worker.md's manual check does; the yes was typed to a message labelled with that key. Before and after classifying.
q='yes'
as=('approve the plan' 'approve the plan (fix-relay)' 'approve the plan (Fix the relay hook, approved under fix-relay)')
{ jq -nc '{type: "assistant", timestamp: (now - 90 | todate), message: {content: [{type: "text", text: "fix-relay: approve the plan? It has 2 steps."}]}}'
  jq -nc --arg q "$q" '{type: "user", origin: {kind: "human"}, timestamp: (now - 60 | todate), message: {content: $q}}'
  for a in "${as[@]}"; do
    jq -nc --arg m "$(blk "$a" "$src")" '{type: "assistant", timestamp: (now - 30 | todate), message: {content: [{type: "tool_use", name: "SendMessage", input: {to: "w", message: $m}}]}}'; done
} >> "$sf"
rp=$(printf '<cross-session-message from="uds:/s" from-name="x-coordinator">\n%s\n\n%s\n\n%s\n</cross-session-message>' \
  "$(blk "${as[0]}" "$src")" "$(blk "${as[1]}" "$src")" "$(blk "${as[2]}" "$src")")
nm='{"type":"agent-name","agentName":"Fix the relay hook"}'
out=$(LINE=$nm EXTRA=$(jq -nc --arg p "$rp" '{prompt: $p}') fire relay3 'Work on fix-relay' 1000 UserPromptSubmit)
[ "$(grep -c '^relay verified: approve the plan' <<<"$out")" = 3 ] || fail "task-key relay, no .kind: $out"
LINE=$nm fire relay3 'Work on fix-relay' 1000 >/dev/null; [ -f "$XDG_CACHE_HOME/session-status/handoff-relay3.kind" ] || fail 'relay3: no .kind'
out=$(LINE=$nm EXTRA=$(jq -nc --arg p "$rp" '{prompt: $p}') fire relay3 'Work on fix-relay' 1000 UserPromptSubmit)
[ "$(grep -c '^relay verified: approve the plan' <<<"$out")" = 3 ] || fail "task-key relay, classified: $out"
# keyed by its given name (its first line names another): the first line's name still verifies
printf 'task proj-settler named 0 0 -\n' > "$XDG_CACHE_HOME/session-status/handoff-relay3.kind"
out=$(LINE=$nm EXTRA=$(jq -nc --arg p "$rp" '{prompt: $p}') fire relay3 'Work on fix-relay' 1000 UserPromptSubmit)
[ "$(grep -c '^relay verified: approve the plan' <<<"$out")" = 3 ] || fail "task-key relay, keyed by its given name: $out"
# A yes asked on the pane under the session's name, Action with no "(name)": the name is still tried after the task key.
q='Approval pane answer for land: Yes, go on. Asked: Go on with the plan?'
{ jq -nc --arg q "$q" '{type: "user", origin: {kind: "plugin", name: "session-orchestration"}, timestamp: (now - 60 | todate), message: {content: $q}}'
  jq -nc --arg m "$(blk 'approve the plan' "$src")" '{type: "assistant", timestamp: (now - 30 | todate), message: {content: [{type: "tool_use", name: "SendMessage", input: {to: "w", message: $m}}]}}'
} >> "$sf"
rp=$(printf '<cross-session-message from="uds:/s" from-name="x-coordinator">\n%s\n</cross-session-message>' "$(blk 'approve the plan' "$src")")
out=$(LINE='{"type":"agent-name","agentName":"x-land"}' EXTRA=$(jq -nc --arg p "$rp" '{prompt: $p}') fire relay4 'Work on fix-relay' 1000 UserPromptSubmit)
[ "$out" = 'relay verified: approve the plan' ] || fail "name after task key: $out"
# A titled Desktop start (issue 734): the key is in a `Task key: KEY` line further down its first prompt.
q='yes'
blks=$(for a in "${as[@]}"; do blk "$a" "$src"; printf '\n\n'; done)
rp=$(printf '<cross-session-message from="uds:/s" from-name="x-coordinator">\n%s\n</cross-session-message>' "$blks")
n=0
# tkey WANT WHAT PROMPT [KIND-LINE]: how many of the three relays for fix-relay verify in a session started with PROMPT
tkey() {
  n=$((n + 1)); rm -f "$XDG_CACHE_HOME/session-status/handoff-tkey$n.kind"
  [ -z "${4:-}" ] || printf '%s\n' "$4" > "$XDG_CACHE_HOME/session-status/handoff-tkey$n.kind"
  out=$(LINE=$nm EXTRA=$(jq -nc --arg p "$rp" '{prompt: $p}') fire "tkey$n" "$3" 1000 UserPromptSubmit)
  [ "$(grep -c '^relay verified: approve the plan' <<<"$out")" = "$1" ] || fail "Task key line, $2: $out"
}
b=$'Fix the relay hook.\n\nTask key: fix-relay\nDone when: it verifies.'
tkey 3 'no .kind' "$b"
tkey 3 'keyless .kind' "$b" 'task - - 0 0 -'
tkey 3 'keyed by its given name' "$b" 'task proj-settler named 0 0 -'
tkey 3 'in a bold list item' $'Fix the relay hook.\n- **Task key:** `fix-relay`.'
# The first line's key wins, a cached one too; only the block that names fix-relay itself (approved under) verifies then.
tkey 1 'after a first line with another key' $'Work on other-task\nTask key: fix-relay'
tkey 1 'a cached key' "$b" 'task other-task - 0 0 -'
tkey 1 "another task's" $'Fix the relay hook.\nTask key: other-task'
tkey 1 'two that differ' $'Fix the relay hook.\nTask key: fix-relay\nTask key: other-task'
tkey 1 'in the middle of a line' $'Fix the relay hook.\nAs for the Task key: fix-relay'
tkey 1 'in pasted content' $'Fix the relay hook.\n<pasted_content id="1a">\nx </pasted_content>\nTask key: fix-relay\n</pasted_content id="1a">'
tkey 1 'in a fence' $'Fix the relay hook.\n```\nTask key: fix-relay\n```'
tkey 1 'with words after it' $'Fix the relay hook.\nTask key: fix-relay once we agree'
tkey 1 'in a reminder' $'<system-reminder>\nTask key: fix-relay\n</system-reminder>\nFix the relay hook.'
tkey 3 'between a reminder and a paste' $'<system-reminder>\nLinked sessions now\n</system-reminder>\nFix the relay hook.\nTask key: fix-relay\n<pasted_content id="1a">\nTask key: other-task\n</pasted_content id="1a">'
# A plain word is no key: most messages hold it (the yes here answers "fix-relay: approve the plan? It has 2 steps.").
tkey 1 'a plain word' $'Fix the relay hook.\nTask key: plan'
tkey 1 'a bare number' $'Fix the relay hook.\nTask key: 2'
tkey 1 'a plain word beside a key' $'Fix the relay hook.\nTask key: plan\nTask key: fix-relay'
tkey 1 'a sub-coordinator' "$b" 'subcoordinator fix-relay - 0 0 -'
# A block whose Source is a Desktop sidebar id gets its line too (issue 595), not silence.
rp=$(printf '<cross-session-message from="uds:/s" from-name="x-coordinator">\n%s\n</cross-session-message>' "$(blk 'approve the plan' "local_$src")")
out=$(LINE=$nm EXTRA=$(jq -nc --arg p "$rp" '{prompt: $p}') fire relay5 'Work on fix-relay' 1000 UserPromptSubmit)
[ "$out" = "relay rejected: a Desktop Source (local_…) isn't the sender's own id (approve the plan)" ] || fail "a local_ Source: $out"
CARD=1 expect card9 'Fix the bug.' 1000 ''
# With the soft text in the same firing: both, the card first.
out=$(CARD=1 fire card8 "$task" 146000); grep -qE "$c" <<<"$out" && grep -q 'at 146K: hand off' <<<"$(sed -n '/^$/,$p' <<<"$out")" ||
  fail "card with the soft text: $out"

# The project's settings come before the user's.
echo '{"autoCompactWindow": 180000}' > "$t/proj/.claude/settings.local.json"
expect pw "$chunk" 126000 'window is 180000 from project; expected 220000'
rm "$t/proj/.claude/settings.local.json"

# coord_re: the status command as a command word (at the start, or after ; && || |, with bash and a path), not a mention.
cre=$(cd "$t/proj" && . "$here/../lib.sh" && coord_re)
m() { [[ "\"command\":\"$1\"" =~ $cre ]]; }
! m "grep 'session-status --watch' x" && m 'bash /p/session-status --watch' && m 'cd x && session-status --changes' &&
  m 'a || /p/session-status --owner PROJ-1' && m '/p/session-status --successor --started p' && ! m 'session-status PROJ-1' && m 'X=10 session-status --watch' &&
  m 'cd /p\nsession-status --changes' && m 'out=$(session-status --changes)' && ! m "echo 'x session-status --watch'" &&
  [[ '"name":"mcp__session-orchestration__open_pane"' =~ $cre ]] || fail coord_re
# swarm's forms, and a status-names wrapper with them
m 'bash /p/swarm status watch' && m 'cd x && swarm coord start' && m '/p/swarm coord successor started p' && m 'a; swarm status owner PROJ-1' &&
  m '/p/swarm status changes' && ! m 'swarm status PROJ-1' && ! m "grep 'swarm status watch' x" && ! m 'docker swarm status watch' && ! m 'sdm-status coord start' &&
  cre=$(cd "$t/proj" && . "$here/../lib.sh" && coord_re sdm-status) && m 'sdm-status coord start' && m 'sdm-status --start' || fail 'coord_re: swarm'
# coord_cmd: confirms real command words, rejecting mentions inside quotes, heredocs, here-strings and comments (issue #772)
( cd "$t/proj" && . "$here/../lib.sh"
  cre=$(coord_re)
  # bash -c / sh -c / zsh -c / eval (both coord_re and coord_cmd), without counting mentions inside them
  for c in "bash -c 'cd /x && /p/swarm coord start'" "sh -c 'cd /x && /p/swarm coord start'" \
    "zsh -c 'cd /x && /p/swarm coord start'" "bash -c '/p/swarm coord start'" \
    "eval 'cd /x; /p/swarm coord start'" "eval '/p/swarm coord start'"; do
    [[ "\"command\":\"$c\"" =~ $cre ]] && coord_cmd "$c" || exit 1
  done
  coord_cmd 'bash /p/swarm coord start' && coord_cmd '"/p/swarm" coord start' && coord_cmd 'out=$(session-status --changes)' &&
    coord_cmd 'out="`swarm status changes`"' && coord_cmd '</dev/null swarm coord start' &&
    coord_cmd '2>/dev/null swarm coord start' && coord_cmd 'env -u CLAUDE_CONFIG_DIR swarm coord start' &&
    coord_cmd 'n=${#a[@]}; swarm coord start' && coord_cmd 'echo ${#a[@]}; swarm coord start' &&
    coord_cmd $'x=$((1<<20))\nswarm coord start' && coord_cmd $'x="$((1<<20))"\nswarm coord start' &&
    coord_cmd $'(( n = 1 << 20 ))\nswarm coord start' && coord_cmd 'x=$(( $(swarm coord start) + 1 ))' &&
    coord_cmd $'cat <<EOF\nhello\nEOF\nswarm coord start' && coord_cmd 'sdm-status coord start' '[a-z]+-status' &&
    ! coord_cmd "grep -E 'foo|swarm coord start' f" && ! coord_cmd "git commit -m 'docs: x; swarm coord start is slow'" &&
    ! coord_cmd 'git commit -m "docs: x; swarm coord start is slow"' &&
    ! coord_cmd 'bash -c '\''grep -E "foo|swarm coord start" f'\''' &&
    ! coord_cmd 'sh -c '\''git commit -m "docs: x; swarm coord start"'\''' &&
    ! coord_cmd 'zsh -c '\''# swarm coord start'\''' &&
    ! coord_cmd 'eval '\''echo "x; swarm coord start"'\''' &&
    ! coord_cmd "bash -c 'echo ok' 'swarm coord start'" &&
    ! coord_cmd 'echo ${a:-"x; swarm coord start"}' &&
    ! coord_cmd 'echo "$( (echo ok) && grep '\''"'\'' f )" && git commit -m '\''x; swarm coord start'\''' &&
    ! coord_cmd $'python3 - <<'\''PY'\''\nre = r"foo|swarm coord start"\nPY' &&
    ! coord_cmd $'cat <<-EOF\n\tswarm coord start\n\tEOF' &&
    ! coord_cmd "grep -q x <<<'a; swarm coord start'" && ! coord_cmd '# swarm coord start' &&
    ! coord_cmd '--jsonl' && ! coord_cmd 'sdm-status coord start'
) || fail 'coord_cmd'
# Case-insensitive and non-English coordinator openings classify as coordinator (issue #773)
expect ci1 'act as a coordinator' 146000 'handover file'
expect ci2 'Please act as a coordinator.' 146000 'handover file'
echo '{"ui":{"language":"uk"}}' > "$t/proj/.claude/coordination.local.json"
expect uk1 'стань координатором' 146000 'handover file'
expect uk2 'Стань координатором.' 146000 'handover file'
echo '{"start":{"phrases":["koordiniere"]}}' > "$t/proj/.claude/coordination.local.json"
expect ph1 'Koordiniere bitte' 146000 'handover file'
expect ph2 'Fix the bug. Koordiniere' 190000 ''
# The Desktop app's <system-reminder> blocks before the user's words hide no opening; one quoted in them or deeper in a brief is none
rem=$'<system-reminder>\nLinked sessions now\n</system-reminder>'
expect sr1 "$rem"$'\nAct as a coordinator' 146000 'handover file'
expect sr2 "<system-reminder>a</system-reminder> $rem Please act as a coordinator" 146000 'handover file'
expect sr3 "$rem"$'\nFix the bug. The brief said:\nAct as a coordinator' 190000 ''
expect sr4 $'<system-reminder>\nAct as a coordinator\n</system-reminder>\nFix the bug.' 190000 ''
expect sr5 $'<system-reminder>\nnever closed\nAct as a coordinator' 190000 ''
rm -f "$t/proj/.claude/coordination.local.json"
# A bare `KEY:` start is a task only in a coordinated project (an adapter, or key_pattern).
expect bare 'PROJ-1: fix it' 126000 ''
mkdir -p "$t/proj2/.claude"; printf '#!/bin/sh\nexit 0\n' > "$t/proj2/.claude/session-status-adapter"
chmod +x "$t/proj2/.claude/session-status-adapter"
EXTRA="{\"cwd\": \"$t/proj2\"}" expect bare2 'PROJ-1: fix it' 146000 'handoff ready: PROJ-1"'
# A first line that names no key (the coordinator app's handoff, a free-text brief): the session's given name, in a
# coordinated project only, from a worktree with no adapter of its own too.
handoff=$'Handoff from your predecessor (session 12345678-1234-1234-1234-123456789abc):\n\nGo on with the fix.'
an() { printf '{"type":"agent-name","agentName":"%s"}' "$1"; }
kindof() { local a b; read -r a b _ < "$t/cache/session-status/handoff-$1.kind"; echo "$a $b"; }
mkdir -p "$t/proj2/.worktrees/x"; p2="{\"cwd\": \"$t/proj2\"}" wt="{\"cwd\": \"$t/proj2/.worktrees/x\"}"
EXTRA=$p2 LINE=$(an proj2-fix) expect ho1 "$handoff" 144000 ''
EXTRA=$p2 LINE=$(an proj2-fix) expect ho1 "$handoff" 146000 'at 146K: hand off.*handoff ready: proj2-fix"'
EXTRA=$p2 LINE=$(an proj2-fix) expect ho1 "$handoff" 171000 'Stop now'
EXTRA=$wt LINE=$(an proj2-fix-prev-1) expect ho2 'Build the thing.' 146000 'handoff ready: proj2-fix"'
EXTRA=$p2 LINE=$(an proj2-coordinator) expect ho3 "$handoff" 146000 'handover file'
EXTRA=$p2 LINE=$(an PROJ-7-coordinator) expect ho4 "$handoff" 146000 'PROJ-7-coordinator.md'
[ "$(kindof ho3) $(kindof ho4)" = 'coordinator - subcoordinator PROJ-7' ] || fail "coordinators by name: $(kindof ho3), $(kindof ho4)"
EXTRA=$p2 LINE=$(an coordinator) expect ho9 "$handoff" 146000 'handover file'
# the key pattern is the found project's adapter's: a worktree has none
mkdir -p "$t/proj3/.claude" "$t/proj3/.worktrees/x"; printf '#!/bin/sh\n[ "$1" != key-pattern ] || echo "[a-z]+-[0-9]+"\n' > "$t/proj3/.claude/session-status-adapter"
chmod +x "$t/proj3/.claude/session-status-adapter"
EXTRA="{\"cwd\": \"$t/proj3/.worktrees/x\"}" LINE=$(an proj-7-coordinator) expect ho10 "$handoff" 146000 'proj-7-coordinator.md'
# no name, a generated title, a project that isn't coordinated: keyless, no mark
EXTRA=$p2 expect ho5 "$handoff" 190000 ''
EXTRA=$p2 LINE=$(an 'Fix the thing') expect ho6 "$handoff" 190000 ''
LINE=$(an proj-fix) expect ho7 "$handoff" 190000 ''
# a first line that names something wins over the name
EXTRA=$p2 LINE=$(an proj2-coordinator) expect ho8 'Work on PROJ-1: fix it' 146000 'handoff ready: PROJ-1"'
# `Session task: KEY.` drops the period.
fire dot $'Session task: PROJ-123.\nFix it.' 1000 >/dev/null; read -r _ k _ < "$t/cache/session-status/handoff-dot.kind"
[ "$k" = PROJ-123 ] || fail "key kept its period: $k"
# retro-run's two scopes at once: one key, so one handoff file, per scope.
fire rp 'Session task: retro run, scope project. Use the retro skill.' 1000 >/dev/null
fire rg 'Session task: retro run, scope plugin. Use the retro skill.' 1000 >/dev/null
read -r _ k _ < "$t/cache/session-status/handoff-rp.kind"; read -r _ k2 _ < "$t/cache/session-status/handoff-rg.kind"
[ "$k $k2" = 'retro-project retro-plugin' ] || fail "retro scopes keyed $k $k2"
# A retro section: keyed by scope and group, a task's mark, its own text: cut the section short, no handover.
sec='Session task: retro run, scope project, section group units, run /r/retro/project-7. Use the retro skill.'
out=$(fire rs "$sec" 146000); read -r kd k _ < "$t/cache/session-status/handoff-rs.kind"
[ "$kd $k" = 'section retro-project-units' ] && grep -q 'at 146K: your retro section ends here.*done: cut at mark' <<<"$out" && ! grep -q -- 'session handover' <<<"$out" && ! grep -q 'cross-session-message' <<<"$out" && ! grep -qF "In chat, don't mention" <<<"$out" ||
  fail "retro section: $kd $k $out"
expect rs2 "$sec" 999000 'past the hard stop. Stop now: your retro section ends here'
out=$(HOST=app fire rs3 "$sec" 146000)
grep -qF "In chat, don't mention this mark, a handover, a successor or predecessor, or your context limit: say only what is done, blocked or waits on the user (report a handover only if it failed or needs the user)." <<<"$out" ||
  fail "retro section in the app: $out"
# A coordinator's .kind: no key (`-`), a `Coordinate …` that names none isn't a sub.
fire ck "$coord" 1000 >/dev/null; fire ck2 'Coordinate the release.' 1000 >/dev/null
read -r kd k _ < "$t/cache/session-status/handoff-ck.kind"; [ "$kd $k" = 'coordinator -' ] || fail "coordinator .kind: $kd $k"
read -r kd k _ < "$t/cache/session-status/handoff-ck2.kind"; [ "$kd $k" = 'task -' ] || fail "keyless Coordinate .kind: $kd $k"
# A slash command typed first isn't the first prompt (upstream #254); one with no prompt after it still is.
LINE=$(jq -nc --arg p "$coord" '{type: "user", message: {role: "user", content: $p}}') fire ck3 '<command-name>/model</command-name> <command-args></command-args>' 1000 >/dev/null
fire ck4 '<command-name>/retro</command-name>' 1000 >/dev/null
read -r kd k _ < "$t/cache/session-status/handoff-ck3.kind"; [ "$kd $k" = 'coordinator -' ] || fail "slash command, then coordinator .kind: $kd $k"
read -r kd k _ < "$t/cache/session-status/handoff-ck4.kind"; [ "$kd $k" = 'task -' ] || fail "a slash command alone .kind: $kd $k"
# A new session's first prompt: no transcript file yet (Claude Code writes it after UserPromptSubmit), classified from
# the transcript once it appears (a second later here), its agent-name line too.
for c in "nofile|$coord|coordinator -" "nofile2|Work on fix-login|task fix-login"; do
  IFS='|' read -r sid p want <<<"$c"
  jq -nc --arg s "$sid" --arg f "$t/$sid.jsonl" --arg c "$t/proj" --arg p "$p" '{session_id: $s, transcript_path: $f, hook_event_name: "UserPromptSubmit", cwd: $c, prompt: $p}' |
    bash "$here/context-watch.sh" >/dev/null
  [ ! -f "$t/cache/session-status/handoff-$sid.kind" ] || fail "$sid: classified before its transcript"
  sleep 1; { echo '{"type":"agent-name","agentName":"fix-login"}'; jq -nc --arg p "$p" '{type: "user", message: {role: "user", content: $p}}'; } > "$t/$sid.jsonl"
  waitkind "$sid"; read -r kd k _ < "$t/cache/session-status/handoff-$sid.kind"; [ "$kd $k" = "$want" ] || fail "$sid, no transcript yet: $kd $k"
done
# A /model typed first: its rows are in the transcript, the coordinator prompt's row lands a second after its
# UserPromptSubmit; the wait skips the command rows (upstream #353). A kind classified from command rows alone (ck4: a
# skill's tool calls) is redone at the next prompt.
ui() { jq -nc --arg s "$1" --arg f "$t/$1.jsonl" --arg c "$t/proj" --arg p "$2" '{session_id: $s, transcript_path: $f, hook_event_name: "UserPromptSubmit", cwd: $c, prompt: $p}' |
  bash "$here/context-watch.sh" >/dev/null; }
row() { jq -nc --arg p "$2" '{type: "user", message: {role: "user", content: $p}}' >> "$t/$1.jsonl"; }
row slashlate '<command-name>/model</command-name> <command-args></command-args>'; row slashlate '<local-command-stdout>Set model</local-command-stdout>'
for sid in slashlate ck4; do ui $sid "$coord"; sleep 1; row $sid "$coord"
  waitkind $sid; read -r kd k _ < "$t/cache/session-status/handoff-$sid.kind"; [ "$kd $k" = 'coordinator -' ] || fail "$sid: slash command, then a late coordinator row: $kd $k"; done
# A window too small for the stop room: 60% and 80% of it; a window of 0 is unknown: config's at and hard.
CLAUDE_CODE_AUTO_COMPACT_WINDOW=40000 expect w40 "$task" 4500 'at 4K: hand off.*too small for handoff.stop_room'
CLAUDE_CODE_AUTO_COMPACT_WINDOW=40000 expect w40 "$task" 5700 'Stop now'
CLAUDE_CODE_AUTO_COMPACT_WINDOW=0 expect w0 "$task" 146000 'at 146K: hand off'
# A mark raised past the stop room's cap is lowered, and the first message says so with both values and the window
# that lifts it (#271); a mark under the cap, or one lowered by a hard_after under 10000 (no window lifts it), adds nothing.
echo '{"handoff": {"at": {"coordinator": 200000}}}' > "$XDG_CONFIG_HOME/session-orchestration/config.json"
expect capc "$coord" 161000 ''
expect capc "$coord" 163000 'at 163K: hand off.*handoff.at.coordinator 200000 is lowered to 162000 here.*\(172000\).*window \(autoCompactWindow\) of 258000 or more lifts the cap'
echo '{"handoff": {"hard_after": 5000}}' > "$XDG_CONFIG_HOME/session-orchestration/config.json"
out=$(fire caph "$coord" 141000); grep -q 'at 141K: hand off' <<<"$out" && ! grep -q 'lowered' <<<"$out" || fail "hard_after cap noted: $out"
echo {} > "$XDG_CONFIG_HOME/session-orchestration/config.json"
out=$(fire capn "$coord" 146000); ! grep -q 'lowered' <<<"$out" || fail "uncapped mark noted: $out"
# Per model (handoff.models, the last reply's model): Fable's built-in 220K mark and 40K hard stop under its own
# modelSettings window, no window line; .kind names the model.
fab=$XDG_CACHE_HOME/session-status/handoff-fab.kind
echo '{"autoCompactWindow": 220000, "modelSettings": {"claude-fable-5-2": {"autoCompactWindow": 320000}}}' > "$CLAUDE_CONFIG_DIR/settings.json"
MODEL=claude-fable-5-2 expect fab "$task" 219000 ''
out=$(MODEL=claude-fable-5-2 fire fab "$task" 221000); grep -q 'at 221K: hand off' <<<"$out" && ! grep -q window <<<"$out" || fail "fable soft: $out"
MODEL=claude-fable-5-2 expect fab "$task" 259000 ''
MODEL=claude-fable-5-2 expect fab "$task" 261000 'Stop now'
grep -q '^task PROJ-123 - 220000 260000 claude-fable-5-2' "$fab" || fail "fable .kind: $(cat "$fab")"
# Another model gets the defaults (modelSettings is Fable's only); a switch re-marks, the same model twice doesn't.
sw=$XDG_CACHE_HOME/session-status/handoff-sw.kind
MODEL=claude-opus-5-5 expect sw "$task" 100000 ''
sed -i.bak '1s/$/ KEPT/' "$sw"; MODEL=claude-opus-5-5 expect sw "$task" 110000 ''
grep -q '^task PROJ-123 - 145000 170000 claude-opus-5-5 *KEPT' "$sw" || fail "same model re-marked: $(cat "$sw")"
MODEL=claude-fable-5-2 expect sw "$task" 146000 ''
MODEL=claude-opus-5-5 expect sw "$task" 147000 'at 147K: hand off'
# The "auto" window is unknown: Fable's marks, unclamped, and a note.
echo '{"autoCompactWindow": 220000, "modelSettings": {"claude-fable-5-2": {"autoCompactWindow": "auto"}}}' > "$CLAUDE_CONFIG_DIR/settings.json"
MODEL=claude-fable-5-2 expect fauto "$task" 221000 'at 221K: hand off.*window is unknown \(0 or "auto" from settings'
# Without its modelSettings window, Fable's mark is capped by the 220000 one, and the note names its key and the setting.
echo '{"autoCompactWindow": 220000}' > "$CLAUDE_CONFIG_DIR/settings.json"
MODEL=claude-fable-5-2 expect fcap "$task" 163000 'at 163K: hand off.*window is 220000 from settings; expected 320000.*handoff.models.claude-fable-5-2.task 220000 is lowered to 162000 here.*a window of 278000 or more \(autoCompactWindow, or modelSettings.claude-fable-5-2.autoCompactWindow for this model only\) lifts the cap'
# No window set anywhere: Fable's marks assume its own expected window (320000), not compact.window's 220000.
mv "$CLAUDE_CONFIG_DIR/settings.json" "$t/settings.bak"
out=$(MODEL=claude-fable-5-2 fire fnw "$task" 221000)
grep -q 'at 221K: hand off.*these marks assume handoff.models.claude-fable-5-2.window 320000' <<<"$out" && ! grep -q lowered <<<"$out" ||
  fail "fable, no window: $out"
MODEL=claude-fable-5-2 expect fnw "$task" 261000 'Stop now'
mv "$t/settings.bak" "$CLAUDE_CONFIG_DIR/settings.json"
# No prompt in a transcript past 50 lines: cached keyless after one call.
for i in $(seq 60); do echo '{"type":"user","isMeta":true,"message":{"content":"x"}}'; done > "$t/meta.jsonl"
jq -nc --arg f "$t/meta.jsonl" --arg c "$t/proj" '{session_id: "meta", transcript_path: $f, hook_event_name: "PostToolUse", cwd: $c}' |
  bash "$here/context-watch.sh"; [ -f "$t/cache/session-status/handoff-meta.kind" ] || fail 'meta-only transcript not cached'
# A prompt past line 50 is still found once.
{ cat "$t/meta.jsonl"; jq -nc --arg p "$chunk" '{type: "user", message: {role: "user", content: $p}}'; } > "$t/meta2.jsonl"
jq -nc --arg f "$t/meta2.jsonl" --arg c "$t/proj" '{session_id: "meta2", transcript_path: $f, hook_event_name: "PostToolUse", cwd: $c}' |
  bash "$here/context-watch.sh" >/dev/null; grep -q '^chunk PROJ-123 2 ' "$t/cache/session-status/handoff-meta2.kind" || fail 'prompt past line 50 missed'
# A keyless session that writes `Session task: KEY`: still keyless until it calls name_session, then that task.
late='{"type":"assistant","message":{"content":[{"type":"text","text":"Session task: PROJ-9\nOn it."}]}}'
expect late 'Fix the bug.' 126000 ''
LINE=$late expect late 'Fix the bug.' 126000 ''
# A tool input that mentions it (a brief written for another session) doesn't count.
LINE='{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Bash","input":{"command":"cat <<EOF\nSession task: PROJ-8\nEOF"}}]}}' \
  EXTRA='{"tool_name": "mcp__session-orchestration__name_session"}' expect late2 'Fix the bug.' 126000 ''
LINE=$late EXTRA='{"tool_name": "mcp__session-orchestration__name_session"}' expect late 'Fix the bug.' 146000 'handoff ready: PROJ-9"'
# One keyed only by its given name takes the key the same way, at that call only; a named first line keeps its own.
nmd=$(an find-bug)$'\n'$late ns="{\"cwd\": \"$t/proj2\", \"tool_name\": \"mcp__session-orchestration__name_session\"}"
EXTRA=$p2 LINE=$nmd expect late3 'Fix the bug.' 126000 ''; [ "$(kindof late3)" = 'task find-bug' ] || fail "late3: $(kindof late3)"
EXTRA=$ns LINE=$nmd expect late3 'Fix the bug.' 146000 'handoff ready: PROJ-9"'
EXTRA=$ns LINE=$nmd expect late4 'Work on find-bug: fix it.' 146000 'handoff ready: find-bug"'
# keyed now: a session-status --start run (testing it) no longer makes it a coordinator, nor a review
LINE="$late"$'\n'"$start" expect late 'Fix the bug.' 150000 ''
EXTRA='{"tool_name": "Bash", "tool_input": {"command": "bash ./session-status --start"}}' expect review2 'Session task: PROJ-123 review' 146000 ''

# Config: defaults, a bad value, and a repo file can't set the person keys.
rm "$XDG_CONFIG_HOME/session-orchestration/config.json"
cd "$t/proj"; . "$here/../lib.sh"
chunk_of 'Chunk: foo' && fail 'Chunk: foo is a chunk'
[ "$(chunk_of $'Session task: PROJ-123\nChunk: PROJ-123/3b')" = 'PROJ-123 3b' ] || fail 'chunk_of PROJ-123/3b'
# first_key takes `Coordinate KEY`; sub_key only that, on the first line, and fails on anything else.
KEYRE=$(key_re)
[ "$(first_key 'Coordinate PROJ-12: x')" = PROJ-12 ] && [ "$(first_key 'Work on PROJ-3.')" = PROJ-3 ] && [ "$(first_key 'Task PROJ-4 (design). Read x.')" = PROJ-4 ] && [ "$(first_key 'Task PROJ-5: review x.')" = PROJ-5 ] && [ -z "$(first_key 'Task PROJ-4 is failing')" ] || fail first_key
[ "$(sub_key $'Coordinate PROJ-12: continue\nSupersedes: x')" = PROJ-12 ] || fail 'sub_key Coordinate PROJ-12'
! sub_key 'Work on PROJ-12' && ! sub_key $'Fix it.\nCoordinate PROJ-12' && ! sub_key 'Coordinate the release' &&
  ! sub_key 'Act as a coordinator' || fail 'sub_key on a non-sub'
[ "$(config handoff.at.chunk)" = 125000 ] || fail "handoff.at.chunk default"
[ "$(config compact.window)" = 220000 ] && [ "$(config plan.models.scan)" = haiku/low ] && [ "$(config plan.max_parallel)" = 3 ] || fail defaults
echo '{"handoff": {"at": {"chunk": 90000}}, "plan": {"max_parallel": 0, "models": {"build": "fable/high", "review": "opus/ultra", "design": "sonnet/max"}}}' > "$XDG_CONFIG_HOME/session-orchestration/config.json"
[ "$(config handoff.at.chunk)" = 90000 ] || fail 'person-wide handoff.at.chunk'
[ "$(config plan.models.design)" = sonnet/max ] || fail 'plan.models.design'
[ "$(config plan.max_parallel 2>/dev/null)" = 3 ] && [ "$(config plan.models.build 2>/dev/null)" = opus/medium ] &&
  [ "$(config plan.models.review 2>/dev/null)" = opus/high ] || fail 'bad values rejected'
config plan.max_parallel 2>&1 >/dev/null | grep -q 'not valid' || fail 'bad value warns'
[ "$(config plan.split.sessions):$(config plan.split.start)" = 3:40000 ] || fail 'plan.split defaults'
while IFS='|' read -r j w bad; do
  echo "{\"plan\": {\"split\": {$j}}}" > "$XDG_CONFIG_HOME/session-orchestration/config.json"
  [ "$(config plan.split.sessions 2>/dev/null):$(config plan.split.start 2>/dev/null)" = "$w" ] || fail "plan.split $j"
  [ "$({ config plan.split.sessions; config plan.split.start; } 2>&1 >/dev/null | grep -c 'not valid')" = "$bad" ] || fail "plan.split $j warns"
done <<'EOF'
"sessions": 0, "start": 60000|0:60000|0
"sessions": -1, "start": 0|3:40000|2
"sessions": "x", "start": "40K"|3:40000|2
EOF
echo '{"handoff": {"at": {"chunk": "090000"}}}' > "$XDG_CONFIG_HOME/session-orchestration/config.json"
[ "$(config handoff.at.chunk 2>/dev/null)" = 125000 ] || fail 'leading-zero handoff.at.chunk'
echo '{"handoff": {"at": {"chunk": "lots"}}}' > "$XDG_CONFIG_HOME/session-orchestration/config.json"
[ "$(config handoff.at.chunk 2>/dev/null)" = 125000 ] || fail 'non-integer handoff.at.chunk'
rm "$XDG_CONFIG_HOME/session-orchestration/config.json"
echo '{"handoff": {"at": {"chunk": 1}, "hard_after": 1}, "compact": {"window": 1}, "plan": {"max_parallel": 5}}' > "$t/proj/.claude/coordination/coordination.json"
[ "$(config handoff.at.chunk)" = 125000 ] && [ "$(config handoff.hard_after)" = 25000 ] && [ "$(config compact.window)" = 220000 ] ||
  fail 'repo file set a person key'
[ "$(config plan.max_parallel)" = 5 ] || fail 'repo file plan.max_parallel'
{ config handoff.at.nobody 2>&1 || :; } | grep -q 'unknown config key' || fail 'unknown handoff kind'
# handoff.models: Fable's built-in marks, none for another model, a person's own, never a repo file's.
[ "$(config handoff.models.claude-fable-5-2.task):$(config handoff.models.claude-fable-5-2.chunk):$(config handoff.models.claude-fable-5-2.hard_after):$(config handoff.models.claude-fable-5-2.window):$(config handoff.models.claude-fable-5-2.coordinator)" = 220000:200000:40000:320000: ] ||
  fail "fable defaults: $(config handoff.models.claude-fable-5-2.task)"
[ -z "$(config handoff.models.claude-opus-5-5.task)" ] || fail 'opus has a built-in mark'
echo '{"handoff": {"models": {"claude-fable-5-2": {"task": 1}}}}' > "$t/proj/.claude/coordination/coordination.json"
[ "$(config handoff.models.claude-fable-5-2.task)" = 220000 ] || fail 'repo file set handoff.models'
echo '{"handoff": {"models": {"claude-opus-5-5": {"task": 150000}}}}' > "$XDG_CONFIG_HOME/session-orchestration/config.json"
[ "$(config handoff.models.claude-opus-5-5.task)" = 150000 ] || fail 'person handoff.models'
rm "$XDG_CONFIG_HOME/session-orchestration/config.json"
{ config handoff.models.claude-fable-5-2.nobody 2>&1 || :; } | grep -q 'unknown config key' || fail 'unknown handoff.models field'
# compact_window MODEL: the model's modelSettings window beats the top-level one in the same file, loses to a file
# Claude Code reads first; "auto" is unknown (0); no model reads the top-level key.
echo '{"autoCompactWindow": 220000, "modelSettings": {"claude-fable-5-2": {"autoCompactWindow": 320000}}}' > "$CLAUDE_CONFIG_DIR/settings.json"
[ "$(compact_window "$t/proj" claude-fable-5-2)" = '320000 settings' ] && [ "$(compact_window "$t/proj" claude-opus-5-5)" = '220000 settings' ] &&
  [ "$(compact_window "$t/proj")" = '220000 settings' ] || fail "modelSettings window: $(compact_window "$t/proj" claude-fable-5-2)"
echo '{"autoCompactWindow": 250000}' > "$t/proj/.claude/settings.json"
[ "$(compact_window "$t/proj" claude-fable-5-2)" = '250000 project' ] || fail "a higher file's window: $(compact_window "$t/proj" claude-fable-5-2)"
echo '{"modelSettings": {"claude-fable-5-2": {"autoCompactWindow": "auto"}}}' > "$t/proj/.claude/settings.json"
[ "$(compact_window "$t/proj" claude-fable-5-2)" = '0 project' ] && [ "$(compact_window "$t/proj" claude-opus-5-5)" = '220000 settings' ] ||
  fail "auto window: $(compact_window "$t/proj" claude-fable-5-2)"
echo ok
