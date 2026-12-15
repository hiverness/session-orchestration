#!/usr/bin/env bash
# Self-check for doc-inject.sh. Run: bash doc-inject.test.sh  (prints "ok" or the failure).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT; t=$(cd "$t" && pwd -P)
export XDG_CACHE_HOME=$t/cache LC_ALL=C   # LC_ALL=C: ${#out} counts bytes, as the hook does
fail() { echo "FAIL $*"; exit 1; }
o=$(cd "$here/../skills/orchestrating-sessions" && pwd)
# fire SID PROMPT [EXTRA]: the hook's additionalContext for PROMPT (HOOK: another copy of the hook)
fire() { jq -nc --arg s "$1" --arg p "$2" --argjson x "${3:-null}" '{session_id: $s, hook_event_name: "UserPromptSubmit", prompt: $p} + ($x // {})' |
  bash "${HOOK:-$here/doc-inject.sh}" | jq -r '.hookSpecificOutput.additionalContext // empty'; }
# sec FILE HEADING: FILE's `## HEADING` section, to the next `## ` heading
sec() { awk -v h="## $2" '$0 == h { p = 1; print; next } p && /^## / { exit } p' "$1"; }
fits() { (( ${#1} <= 10000 )) || fail "$2: ${#1} bytes, past Claude Code's 10,000 (a preview and a path)"; }

# A relayed approval in a peer message: worker.md's Approvals with its Relayed approvals, once per context.
relay=$'<cross-session-message from="x-coordinator">\nAPPROVAL relayed from the user\nQuote: Approval pane answer for PROJ-7: Yes. Asked: Merge?\nAction: merge acme/app#3 (PROJ-7)\nSource: 00000000-0000-4000-8000-000000000000 /x\n</cross-session-message>'
out=$(fire r1 "$relay")
[ "$out" = "From $o/worker.md, the rules for a relayed approval (sent once per context):"$'\n\n'"$(sec "$o/worker.md" Approvals)" ] || fail "relay: $out"
[[ $out == *$'\n### Relayed approvals\n'* && $out != *'## Posting and merging'* ]] || fail "relay: Approvals to Posting and merging: $out"
fits "$out" relay
[ -z "$(fire r1 "$relay")" ] || fail 'relay: twice in one context'
[ -z "$(fire r2 'Quote this: APPROVAL relayed from the user')" ] || fail 'relay: a mention outside a peer message'

# A pane prompt, each kind register.tsx submits (still worded so there), at a line's start: pane.md, once per context.
n=0
for x in 'Coordinator pane action for ' 'Coordinator pane reply for the session ' 'Coordinator pane: the user ran the command session ' \
  'Coordinator pane: the user pressed Run on the command session ' 'Coordinator pane: the user pressed a project action,' \
  'Coordinator pane: the user cancelled the stale ask ' 'Coordinator pane: the user wants to talk about the ask '; do
  grep -qF -- "\`$x" "$here/register.tsx" || fail "register.tsx no longer submits a prompt starting '$x': update doc-inject.sh"
  n=$((n + 1)); out=$(fire p$n "${x}PROJ-1 and more.")
  [ "$out" = "pane.md, sent once per context:"$'\n\n'"$(cat "$o/pane.md")" ] || [[ $out == "From $o/pane.md"* ]] || fail "pane '$x': $out"
  fits "$out" "pane '$x'"
done
[ -z "$(fire p1 'Coordinator pane action for PROJ-2: tell it.')" ] || fail 'pane: twice in one context'
[[ $(fire p9 $'The session-orchestration plugin sent a message:\nCoordinator pane action for PROJ-1: tell it.') == 'pane.md'* ]] || fail 'pane: after the plugin wrapper line'
[ -z "$(fire p10 'Coordinator pane: where does PROJ-1 stand, and what'\''s next? Answer briefly.')" ] || fail 'pane: an Ask (status) press'
[ -z "$(fire p11 'See the Coordinator pane action for PROJ-1.')" ] || fail 'pane: a mention mid-line'
# Past the budget: the Card actions and Handed-over commands sections.
mkdir -p "$t/plug/hooks" "$t/plug/skills/orchestrating-sessions"; cp "$here/doc-inject.sh" "$t/plug/hooks/"
cp "$o/worker.md" "$o/relaying.md" "$t/plug/skills/orchestrating-sessions/"
{ head -c 300 /dev/zero | tr '\0' x; echo; cat "$o/pane.md"; } > "$t/plug/skills/orchestrating-sessions/pane.md"   # 300 bytes more, in its intro
out=$(HOOK=$t/plug/hooks/doc-inject.sh fire p12 'Coordinator pane action for PROJ-1: tell it.')
[ "$out" = "From $t/plug/skills/orchestrating-sessions/pane.md (the rest: read it before you edit the Actions buttons), sent once per context:"$'\n\n'"$(sec "$o/pane.md" 'Card actions')"$'\n\n'"$(sec "$o/pane.md" 'Handed-over commands')" ] ||
  fail "pane past the budget: $out"
out=$(HOOK=$t/plug/hooks/doc-inject.sh fire p13 'Coordinator pane: the user pressed a project action, Deploy.')
[[ $out == *$'\n'"$(sec "$o/pane.md" 'Project actions')"$'\n'*'## Card actions'*'## Handed-over commands'* && $out != *'## Stale flags'* ]] ||
  fail "pane past the budget, a project action: its section too: $out"
fits "$out" 'pane past the budget, a project action'

# A pane answer: relaying.md's Answers, The relay block and Relaying, once per context.
out=$(fire a1 'Approval pane answer for PROJ-1: Yes. Asked: Merge? Action: merge acme/app#3 (PROJ-1)')
[ "$out" = "From $o/relaying.md (the rest: Grants, Nested projects' asks), sent once per context:"$'\n\n'"$(sec "$o/relaying.md" Answers)"$'\n\n'"$(sec "$o/relaying.md" 'The relay block')"$'\n\n'"$(sec "$o/relaying.md" Relaying)" ] ||
  fail "pane answer: $out"
[[ $out != *'## Grants'* && $out != *"## Nested projects' asks"* ]] || fail "pane answer: a section left out came along: $out"
fits "$out" 'pane answer'
[ -z "$(fire a1 'Approval pane answer for PROJ-2: No. Asked: Merge?')" ] || fail 'pane answer: twice in one context'
grep -qF '`Approval pane answer for ${' "$here/register.tsx" || fail "register.tsx's answerText no longer starts 'Approval pane answer for '"

# An ancestor coordinator's forward of a nested ask's answer: relaying.md's Nested projects' asks, not the Answers rules.
fwd=$'<cross-session-message from="up-coordinator">\nApproval pane answer for so-plan-z: B. Asked: Which plan?\nCoordinator pane: the answer above is to ask #6 of the nested project /w/so (coordinator so-coordinator), asked there under plan-z: send so-coordinator …\n</cross-session-message>'
grep -qF 'Coordinator pane: the answer above is to ask #' "$here/register.tsx" || fail "register.tsx's nestedNote no longer starts 'Coordinator pane: the answer above is to ask #'"
out=$(fire n1 "$fwd")
[ "$out" = "From $o/relaying.md, the rules for an ancestor coordinator's forwarded answer (sent once per context):"$'\n\n'"$(sec "$o/relaying.md" "Nested projects' asks")" ] || fail "forwarded answer: $out"
fits "$out" 'forwarded answer'
[ -z "$(fire n1 "$fwd")" ] || fail 'forwarded answer: twice in one context'

# Not a subagent's, nor a session id that isn't one; the hook entry exists; context-watch.sh clears each stamp.
[ -z "$(fire s1 'Approval pane answer for PROJ-1: Yes.' '{"agent_id": "a1"}')" ] || fail 'a subagent'
[ -z "$(fire '../s2' 'Approval pane answer for PROJ-1: Yes.')" ] || fail 'a session id with a /'
jq -e '[.hooks.UserPromptSubmit[].hooks[].command | select(test("hooks/doc-inject\\.sh"))] | length == 1' "$here/hooks.json" >/dev/null || fail 'hooks.json: no doc-inject.sh entry'
for e in relaydoc panedoc relayingdoc nesteddoc; do grep -qF "\"\$s.$e\"" "$here/context-watch.sh" || fail "context-watch.sh doesn't clear .$e at a compaction"; done
echo ok
