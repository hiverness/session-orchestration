#!/usr/bin/env bash
# Self-check for section.sh. Run: bash section.test.sh  (prints "ok" or the failure).
set -euo pipefail
unset CLAUDE_PROJECT_DIR SO_HOST SO_APP_PID   # a session running this has it set to its own project or app
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export XDG_STATE_HOME=$tmp/state XDG_CONFIG_HOME=$tmp/cfg XDG_CACHE_HOME=$tmp/cache CLAUDE_CONFIG_DIR=$tmp/claude
mkdir -p "$CLAUDE_CONFIG_DIR/sessions"
st=$XDG_CACHE_HOME/session-status; mkdir -p "$st"
# root: set up (an adapter and setup's section); bare: an adapter but no section; plain: neither
root=$(mkdir -p "$tmp/proj/.claude" && cd "$tmp/proj" && pwd -P)
bare=$(mkdir -p "$tmp/bare/.claude" && cd "$tmp/bare" && pwd -P)
for d in "$root" "$bare"; do printf '#!/bin/sh\n' > "$d/.claude/session-status-adapter"; chmod +x "$d/.claude/session-status-adapter"; done
printf '## Cross-session messages\n\n- **Reserved**: merging into main.\n' > "$root/CLAUDE.local.md"
echo '{"approvals":{"delegate":false}}' > "$root/.claude/coordination.local.json"
plain=$(mkdir -p "$tmp/plain" && cd "$tmp/plain" && git init -q && pwd -P)
head='## Coordination (session-orchestration hook, from config)'
fail() { echo "FAIL $1"; exit 1; }
# mk FILE PROMPT…: a transcript whose user rows are the PROMPTs
mk() { local f=$tmp/$1.jsonl p; shift; : > "$f"; for p in "$@"; do jq -nc --arg p "$p" '{type: "user", message: {role: "user", content: $p}}' >> "$f"; done; echo "$f"; }
# fire EVENT SID [SOURCE] [TRANSCRIPT] [PROMPT] [AGENT_ID] [CWD]: the context section.sh adds (empty when none); fails on
# output that isn't EVENT's JSON
host=(env)
app=(node -e 'process.env.SO_HOST = "app"; process.env.SO_APP_PID = String(process.pid)
const r = require("child_process").spawnSync(process.argv[1], process.argv.slice(2), {stdio: "inherit"}); process.exit(r.status ?? 1)' \
  python3 -I -c 'import subprocess,sys; sys.exit(subprocess.run(sys.argv[1:]).returncode)')
nested=(node -e 'process.env.SO_HOST = "app"; process.env.SO_APP_PID = String(process.pid)
const r = require("child_process").spawnSync(process.argv[1], process.argv.slice(2), {stdio: "inherit"}); process.exit(r.status ?? 1)' \
  bash -c '"$@"; exit $?' _ python3 -I -c 'import subprocess,sys; sys.exit(subprocess.run(sys.argv[1:]).returncode)')
fire() {
  local o; o=$(jq -nc --arg e "$1" --arg i "$2" --arg s "${3:-}" --arg t "${4:-}" --arg p "${5:-}" --arg a "${6:-}" --arg c "${7:-$root}" \
    '{hook_event_name: $e, session_id: $i, source: $s, transcript_path: $t, cwd: $c} + (if $p == "" then {} else {prompt: $p} end)
      + (if $a == "" then {} else {agent_id: $a} end)' | "${host[@]}" bash "$here/section.sh")
  [ -z "$o" ] || jq -er --arg e "$1" 'select(.hookSpecificOutput.hookEventName == $e) | .hookSpecificOutput.additionalContext' <<<"$o"
}
P=$XDG_STATE_HOME/session-orchestration/projects/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$root")
work=$(mk work 'Work on PROJ-1: fix the bug.'); chat=$(mk chat 'What does this function do?')

# the gate: nothing at startup; a coordinated first prompt gets it once, a plain one never until a message
[ -z "$(fire SessionStart k1 startup)" ] || fail 'startup adds nothing'
o=$(fire UserPromptSubmit k1 '' "$tmp/none.jsonl" 'Work on PROJ-1: fix the bug.'); [ "$(head -1 <<<"$o")" = "$head" ] || fail 'a keyed first prompt (no transcript yet)'
[ -z "$(fire UserPromptSubmit k1 '' "$work" 'go on')" ] && [ -z "$(fire PostToolUse k1 '' "$work")" ] || fail 'once per context'
for p in 'Act as a coordinator.' 'Coordinate PROJ-9: the big one.' 'Chunk: PROJ-1/2' 'Session task: PROJ-1 review'; do
  [ -n "$(fire UserPromptSubmit "c$RANDOM" '' "$tmp/none.jsonl" "$p")" ] || fail "a coordinated first prompt: $p"
done
# the coordinator app's handoff names no key: the session's given name does (no transcript yet: Claude Code's registry)
echo '{"sessionId":"named","name":"proj-fix","nameSource":"user"}' > "$CLAUDE_CONFIG_DIR/sessions/1.json"
o=$(fire UserPromptSubmit h1 '' "$tmp/named.jsonl" $'Handoff from your predecessor (session 12345678):\n\nGo on.'); [ "$(head -1 <<<"$o")" = "$head" ] || fail 'a named session with a handoff first line'
[ -z "$(fire UserPromptSubmit p1 '' "$tmp/none.jsonl" 'What does this function do?')" ] && [ "$(cat "$st/handoff-p1.section")" = - ] || fail 'a plain first prompt: nothing, stamped plain'
[ -z "$(fire UserPromptSubmit p1 '' "$chat" 'Work on PROJ-1: later.')" ] || fail 'a later keyed prompt does not reclassify'
[ -z "$(fire PostToolUse p1 '' "$chat")" ] || fail 'a plain tool call'
: > "$st/handoff-p1.msg"; [ -n "$(fire PostToolUse p1 '' "$chat")" ] || fail 'a plain session at its first message, mid-turn'
[ -z "$(fire PostToolUse p1 '' "$chat")" ] || fail 'the message adds it once'
fire UserPromptSubmit p2 '' "$chat" 'hi' >/dev/null
[ -n "$(fire UserPromptSubmit p2 '' "$chat" '<cross-session-message from="x">hello</cross-session-message>')" ] || fail 'a prompt that is a peer message'
[ -z "$(fire UserPromptSubmit p3 '' "$tmp/none.jsonl" '/model')" ] && [ ! -e "$st/handoff-p3.section" ] || fail 'a slash command first decides nothing'
[ -n "$(fire UserPromptSubmit p3 '' "$work" 'Work on PROJ-1: fix the bug.')" ] || fail 'the prompt after a slash command decides'

# compact: .kind, else the transcript; a session that got a message counts as coordinated
printf 'coordinator - - 0 0\n' > "$st/handoff-m1.kind"; printf 'task - - 0 0\n' > "$st/handoff-m2.kind"
[ -n "$(fire SessionStart m1 compact "$chat")" ] || fail 'compact: a coordinator by .kind'
[ -z "$(fire SessionStart m2 compact "$work")" ] || fail 'compact: a keyless task by .kind'
[ -n "$(fire SessionStart m3 compact "$work")" ] && [ -z "$(fire SessionStart m4 compact "$chat")" ] || fail 'compact without .kind: the first prompt'
: > "$st/handoff-m2.msg"; [ -n "$(fire SessionStart m2 compact "$chat")" ] || fail 'compact: a plain session that got a message'
[ -z "$(fire UserPromptSubmit m2 '' "$chat" 'go on')" ] || fail 'compact stamps it sent'
[ -z "$(fire SessionStart m5 clear "$(mk empty)")" ] || fail 'clear with no prompt yet'
for s in clear compact; do o=$(fire SessionStart "s$s" "$s" "$work"); [ "$(head -1 <<<"$o")" = "$head" ] || fail "$s adds the section"; done
grep -qF "Replies folder (status reports, plans, review reports): \`$P/replies/\`" <<<"$o" || fail 'the replies folder in the state folder'
grep -qF '(`proj-coordinator`)' <<<"$o" && grep -qF 'approvals.delegate is false here' <<<"$o" || fail 'coordinator and the delegate value'
grep -qF -- '- Branches: `<key>` from `origin/main`.' <<<"$o" && ! grep -q Worktrees <<<"$o" || fail 'default branches, no worktrees line'
grep -qF "Coordinator handoff file: \`$P/pending.md\`" <<<"$o" && ! grep -q 'Project memory' <<<"$o" || fail 'handoff, and no memory before memory.md exists'
! grep -q 'Parent coordinator' <<<"$o" || fail 'no parent line while coordinator.parent is unset'
# coordinator.parent: its line, unless CLAUDE.md's own line names the parent already
echo '{"approvals":{"delegate":false},"coordinator":{"parent":"org-coordinator"}}' > "$root/.claude/coordination.local.json"
grep -qxF -- '- Parent coordinator: `org-coordinator`. Work for this project comes from it as requests; report to it only the outcome, a block, or a decision for the user on that work.' <<<"$(fire SessionStart q1 compact "$work")" || fail 'the parent line'
printf -- '- Parent coordinator: `org-coordinator`, by hand.\n' >> "$root/CLAUDE.local.md"
o=$(fire SessionStart q2 compact "$work"); [ -n "$o" ] && [ "$(grep -c 'Parent coordinator' <<<"$o")" = 0 ] || fail 'a hand-written parent line is not repeated'
printf '## Cross-session messages\n\n- **Reserved**: merging into main.\n' > "$root/CLAUDE.local.md"
echo '{"approvals":{"delegate":false}}' > "$root/.claude/coordination.local.json"

# features.mail: no line while off, and the rest as it is without the key; one when on, at the first prompt and after a
# compaction, naming a script that is there; not the repo file's to turn on; a hand-written line isn't repeated
off=$(fire SessionStart e1 compact "$work"); ! grep -qi mail <<<"$off" || fail 'a mail line while features.mail is unset'
echo '{"approvals":{"delegate":false},"features":{"mail":false}}' > "$root/.claude/coordination.local.json"
[ "$(fire SessionStart e2 compact "$work")" = "$off" ] || fail 'features.mail false changes the section'
echo '{"approvals":{"delegate":false}}' > "$root/.claude/coordination.local.json"
mkdir -p "$root/.claude/coordination"; echo '{"features":{"mail":true}}' > "$root/.claude/coordination/coordination.json"
[ "$(fire SessionStart e3 compact "$work")" = "$off" ] || fail "the repo file turned the mail line on"
rm -r "$root/.claude/coordination"
echo '{"approvals":{"delegate":false},"features":{"mail":true}}' > "$root/.claude/coordination.local.json"
o=$(fire UserPromptSubmit e4 '' "$tmp/none.jsonl" 'Work on PROJ-1: fix the bug.'); plug=$(cd "$here/.." && pwd)
[ "$(grep -c '^- Email: ' <<<"$o")" = 1 ] && grep -qF "\`$plug/features/mail.py read icloud|gmail --reason WHY (--from TEXT | --subject TEXT)\`" <<<"$o" &&
  grep -qF "\`$plug/features/mail.py send icloud|gmail --reason WHY --to ADDRESS --subject TEXT --body-file FILE\`" <<<"$o" &&
  grep -qF "More: \`$plug/features/mail.md\`." <<<"$o" && [ -x "$plug/features/mail.py" ] && [ -f "$plug/features/mail.md" ] || fail "the mail line: $o"
[ "$(grep -v '^- Email: ' <<<"$o")" = "$off" ] || fail 'the mail line changes the others'
[ "$(fire SessionStart e4 compact "$work" | grep -c '^- Email: ')" = 1 ] || fail 'the mail line after a compaction'
printf -- '- Email: ask me.\n' >> "$root/CLAUDE.local.md"
[ "$(fire SessionStart e5 compact "$work")" = "$off" ] || fail 'a hand-written mail line is not repeated'
printf '## Cross-session messages\n\n- **Reserved**: merging into main.\n' > "$root/CLAUDE.local.md"
echo '{"approvals":{"delegate":false}}' > "$root/.claude/coordination.local.json"

# Rules in AGENTS.md: a line there counts when CLAUDE.md imports it or is a symlink to it, and not otherwise
mv "$root/CLAUDE.local.md" "$tmp/cl.keep"; [ ! -e "$root/CLAUDE.md" ] || mv "$root/CLAUDE.md" "$tmp/c.keep"
{ cat "$tmp/cl.keep"; echo '- Parent coordinator: `org-coordinator`, by hand.'; } > "$root/AGENTS.md"
echo '{"approvals":{"delegate":false},"coordinator":{"parent":"org-coordinator"}}' > "$root/.claude/coordination.local.json"
printf '@AGENTS.md' > "$root/CLAUDE.md"; o1=$(fire SessionStart ag1 compact "$work")
[ -n "$o1" ] && ! grep -q 'Parent coordinator' <<<"$o1" || fail "an imported AGENTS.md: $o1"
ln -sf AGENTS.md "$root/CLAUDE.md"; [ "$(fire SessionStart ag2 compact "$work")" = "$o1" ] || fail 'a CLAUDE.md linked to AGENTS.md'
rm "$root/CLAUDE.md"; cp "$tmp/cl.keep" "$root/CLAUDE.md"
grep -q 'Parent coordinator' <<<"$(fire SessionStart ag3 compact "$work")" || fail 'an AGENTS.md that CLAUDE.md does not name was read'
rm "$root/CLAUDE.md" "$root/AGENTS.md"; mv "$tmp/cl.keep" "$root/CLAUDE.local.md"; [ ! -e "$tmp/c.keep" ] || mv "$tmp/c.keep" "$root/CLAUDE.md"
echo '{"approvals":{"delegate":false}}' > "$root/.claude/coordination.local.json"

# resume: the section's hook row since the last compaction means a plain resume, whose startup text is sent again
w=$(jq -nc --arg p 'Work on PROJ-1: fix the bug.' '{type: "user", message: {role: "user", content: $p}}')
row() { jq -nc --arg m "$o" --arg e "$1" '{attachment: {type: "hook_additional_context", content: [$m], hookEvent: $e}, type: "attachment"}'; }
bnd='{"parentUuid":null,"isSidechain":false,"type":"system","subtype":"compact_boundary","content":"Conversation compacted"}'
quote=$(jq -nc --arg m "$o" '{type: "user", message: {content: [{type: "tool_result", content: $m}]}}')
pre=$(jq -nc --arg m "rtk: echo '$head'" '{attachment: {type: "hook_additional_context", content: [$m], hookEvent: "PreToolUse"}, type: "attachment"}')
printf '%s\n%s\n' "$w" "$(row SessionStart)" > "$tmp/seen.jsonl"
printf '%s\n%s\n' "$w" "$(row UserPromptSubmit)" > "$tmp/seenups.jsonl"
printf '%s\n%s\n%s\n' "$w" "$(row SessionStart)" "$bnd" > "$tmp/compacted.jsonl"
printf '%s\n%s\n' "$w" "$quote" > "$tmp/quoted.jsonl"
printf '%s\n%s\n' "$w" "$pre" > "$tmp/pretool.jsonl"
[ -z "$(fire SessionStart r1 resume "$tmp/seen.jsonl")" ] && [ "$(cat "$st/handoff-r1.section")" = sent ] || fail 'a plain resume adds it again'
[ -z "$(fire SessionStart r2 resume "$tmp/seenups.jsonl")" ] || fail 'a resume whose section came at the first prompt'
[ -n "$(fire SessionStart r3 resume "$tmp/compacted.jsonl")" ] || fail 'a resume whose section row is only before a compaction'
[ -n "$(fire SessionStart r4 resume "$tmp/quoted.jsonl")" ] || fail 'a resume where only a tool result quotes the header'
[ -n "$(fire SessionStart r5 resume "$tmp/pretool.jsonl")" ] || fail "a resume where only a PreToolUse hook row holds the header"
[ -z "$(fire SessionStart r6 resume "$chat")" ] || fail 'a plain session resumed'

mkdir -p "$root/.worktrees/x"
[ "$(fire SessionStart w1 compact "$work" '' '' "$root/.worktrees/x")" = "$(fire SessionStart w2 compact "$work")" ] || fail "a task session's worktree gets its project's section"
[ -z "$(fire UserPromptSubmit a1 '' "$work" 'Work on PROJ-1: x' agent-1)" ] || fail 'a subagent'
[ -z "$(fire SessionStart g1 compact "$work" '' '' "$plain")" ] || fail 'a git repo that is not set up'
[ -z "$(fire SessionStart g2 compact "$work" '' '' "$bare")" ] || fail 'an adapter but no section (no Reserved list)'
[ "$(export CLAUDE_PROJECT_DIR=$root; fire SessionStart g3 compact "$work" '' '' "$plain" | head -1)" = "$head" ] || fail 'CLAUDE_PROJECT_DIR over a .cwd the shell left'
# a CLAUDE.md line leaves its item out, the rest stay; set keys show
printf -- '- Replies folder (reports): `notes/`\n' > "$root/CLAUDE.md"
mkdir -p "$root/.claude/coordination" "$P"; : > "$P/memory.md"
echo '{"tasks":{"example":"PROJ-123","branch":"feature/<key>"},"worktrees":{"command":"wt add <key>"},"default_branch":"dev"}' > "$root/.claude/coordination/coordination.json"
o=$(fire SessionStart g4 compact "$work")
! grep -q 'Replies folder' <<<"$o" && grep -qF 'proj-coordinator' <<<"$o" || fail 'a CLAUDE.md line leaves only its item out'
grep -qF '"Work on PROJ-123"' <<<"$o" && grep -qF -- '- Branches: `feature/<key>` from `origin/dev`.' <<<"$o" &&
  grep -qF -- '- Worktrees: `wt add <key>`' <<<"$o" && grep -qF "Project memory: \`$P/memory.md\`." <<<"$o" ||
  fail 'tasks.example, tasks.branch, default_branch, worktrees.command and memory.md'
# the limits line: this account's weekly and 5-hour use from its usage file, and the mark from .kind (else the config)
mkdir -p "$st/usage"; now=$(date +%s)
printf '91.5\t%s\n' $(( now + 86400 )) > "$st/usage/acct"; printf '42\t%s\n' $(( now + 3600 )) > "$st/usage/acct.five"
printf 'task PROJ-1 - 120000 140000 x\n' > "$st/handoff-l1.kind"
o=$(CLAUDE_CONFIG_DIR=$tmp/acct fire SessionStart l1 compact "$work")
grep -qE -- "^- Limits: this account's use: weekly 91% \(resets [0-9-]+ [0-9:]+\), 5-hour 42% \(resets [0-9:]+\), as of its last reading; handoff mark: 120000 tokens of context" <<<"$o" ||
  fail "the limits line with both windows and .kind's mark: $o"
printf '50\t%s\n' $(( now + 86400 )) > "$st/usage/acct"; printf '42\t%s\n' $(( now - 60 )) > "$st/usage/acct.five"
o=$(CLAUDE_CONFIG_DIR=$tmp/acct fire SessionStart l2 compact "$work")
grep -qE -- "^- Limits: this account's use: weekly 50% \([^)]*\), as of its last reading; handoff mark: [1-9][0-9]* tokens" <<<"$o" && ! grep -q 5-hour <<<"$o" ||
  fail "a reset 5-hour window left out, the configured mark without .kind: $o"
o=$(CLAUDE_CONFIG_DIR=$tmp/none fire SessionStart l3 compact "$work")
grep -q -- '^- Limits: handoff mark: ' <<<"$o" && ! grep -q -- '^- Handovers:' <<<"$o" || fail "no reading: the mark alone, no app line: $o"
# In the coordinator app: one always-on Handovers line on fresh starts, app handoffs and compactions; never outside or nested.
ho_line="- Handovers: invisible in the app — in chat don't mention a handover, taking over, a successor or predecessor, or your context limit; say only what is done, blocked or waits on the user (report a handover only if it failed or needs the user). Details: ${here%/hooks}/interfaces/app.md (Handover)."
host=("${app[@]}")
for o in "$(fire UserPromptSubmit ah1 '' "$tmp/none.jsonl" 'Act as a coordinator.')" \
         "$(fire UserPromptSubmit ah2 '' "$tmp/none.jsonl" 'Work on PROJ-1: fix the bug.')" \
         "$(fire UserPromptSubmit ah3 '' "$tmp/named.jsonl" 'Handoff from your predecessor (session 12345678):')" \
         "$(fire SessionStart ah4 compact "$work" '')"; do
  grep -qxF -- "$ho_line" <<<"$o" || fail "app Handovers line: $o"
done
host=("${nested[@]}")
o=$(fire UserPromptSubmit ah5 '' "$tmp/none.jsonl" 'Work on PROJ-1: fix the bug.')
! grep -q -- '^- Handovers:' <<<"$o" || fail "nested CLI got app Handovers line: $o"
host=(env)
# it runs inside a compaction's wait (5 s hook timeout): it never runs a session-status. Classifying included,
# it takes about two thirds of one run's CPU, and with a run inside about five thirds: the limit is six fifths
# cpu: CPU, the CPU milliseconds of what this shell ran and waited for: unlike elapsed time, a busy machine barely moves it
cpu() { times > "$tmp/times"; CPU=$(awk 'NR == 2 { gsub(",", "."); for (i = 1; i <= 2; i++) { split($i, a, /[ms]/); s += a[1] * 60 + a[2] } printf "%d", s * 1000 }' "$tmp/times"); }
cpu; c0=$CPU; (cd "$root" && bash "$here/../skills/orchestrating-sessions/session-status" >/dev/null) || fail "the session-status run to compare with failed"; cpu; b=$(( (CPU - c0) * 6 / 5 )) c0=$CPU
fire SessionStart t1 compact "$work" >/dev/null; cpu; (( CPU - c0 < b )) || fail "took $(( CPU - c0 )) ms of CPU (budget $b)"
echo ok
