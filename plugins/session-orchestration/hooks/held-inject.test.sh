#!/usr/bin/env bash
# Self-check for held-inject.sh. Run: bash held-inject.test.sh  (prints "ok" or the failure).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
root=$(mkdir -p "$tmp/proj/.claude" "$tmp/replies" && cd "$tmp/proj" && pwd -P)
echo '{}' > "$root/.claude/coordination.local.json"
echo "Replies folder: \`$tmp/replies\`" > "$root/CLAUDE.local.md"
ib=$tmp/replies/coordinator-inbox.md
# a fake session-status: logs its call, prints a block when it is the coordinator (sid c1), as --take-held does
cat > "$tmp/ss" <<'EOF'
echo "$CLAUDE_CODE_SESSION_ID $*" >> "$CALLS"
[ "$CLAUDE_CODE_SESSION_ID" = c1 ] || exit 2
sed -i.bak 's/ · unread · / · read · /' "$INBOX"; printf 'Held messages (1, oldest first; none needs an action or a reply):\n[12-17 14:02 w]\n  PROJ-1 · done\n'
EOF
chmod +x "$tmp/ss"
fail() { echo "FAIL $1"; exit 1; }
# fire SID [AGENT]: the hook's additionalContext, empty when none
fire() {
  jq -nc --arg s "$1" --arg a "${2:-}" --arg c "$root" '{session_id: $s, cwd: $c, prompt: "x", hook_event_name: "UserPromptSubmit"} + (if $a == "" then {} else {agent_id: $a} end)' |
    XDG_CACHE_HOME=$tmp/.cache HELD_INJECT_SS=$tmp/ss CALLS=$tmp/calls INBOX=$ib bash "$here/held-inject.sh" | jq -r '.hookSpecificOutput.additionalContext // empty'
}
calls() { cat "$tmp/calls" 2>/dev/null || :; }
printf '# Coordinator inbox\n\n## 1 · unread · 12-17 14:00 · from w (12345678)\nnot held\n' > "$ib"
[ -z "$(fire c1)" ] && [ -z "$(calls)" ] || fail 'nothing held: no output, no session-status call'
printf '\n## 2 · unread · 12-17 14:02 · from "w" (12345678) · held\nPROJ-1 · done\n' >> "$ib"
mkdir -p "$tmp/.cache/session-status"; echo 'task PROJ-1 - 0 0 -' > "$tmp/.cache/session-status/handoff-w1.kind"
[ -z "$(fire w1)" ] && [ -z "$(calls)" ] || fail 'a worker (its .kind a task): nothing, no call'
[ -z "$(fire c1 sub1)" ] && [ -z "$(calls)" ] || fail 'a subagent: nothing, no call'
[ -z "$(fire w2)" ] && [ "$(calls)" = 'w2 --inbox --take-held --max-bytes 9000' ] || fail "an unclassified non-coordinator: refused by session-status: $(calls)"
echo 'coordinator - - 0 0 -' > "$tmp/.cache/session-status/handoff-c1.kind"
out=$(fire c1)
[[ $out == 'Held messages (1, oldest first; none needs an action or a reply):'* ]] && grep -q '^## 2 · read · ' "$ib" ||
  fail "the coordinator gets the block and the entries are read: $out"
: > "$tmp/calls"; [ -z "$(fire c1)" ] && [ -z "$(calls)" ] || fail 'taken already: no call'
echo ok
