#!/usr/bin/env bash
# UserPromptSubmit: the rules a prompt calls for, sent with it once per context, where most sessions skipped the
# "read X when Y" pointer (skip rates measured 2026-12-11):
# - a peer message with a relayed approval (relaying.md's block): worker.md's Approvals, Relayed approvals with it
#   (stamp .relaydoc; 64% hadn't read it);
# - a coordinator pane prompt (register.tsx's fixText, replyText, chatText, cancelText, a handed-over command's and a
#   project action's): pane.md, whole while it fits, else its Card actions and Handed-over commands, plus Project
#   actions, Stale flags or Chat about an ask for the prompt that needs it (.panedoc; 78-88%);
# - an `Approval pane answer for` prompt (answerText): relaying.md's Answers, The relay block and Relaying (.relayingdoc;
#   33-42%);
# - a peer message forwarding a pane answer to a nested project's ask (nestedNote's routing line): relaying.md's
#   Nested projects' asks (.nesteddoc).
# Each additionalContext stays within 10,000 bytes: past 10,000 chars Claude Code saves it to a file and shows a
# preview. Its own hook entry, so context-watch.sh's text on the same prompt has its own budget. The stamps are
# ${XDG_CACHE_HOME:-~/.cache}/session-status/handoff-<sid>.<name>; context-watch.sh clears them at a compaction (which
# drops this context), a resume keeps them. Subagents skipped.
# A relay queued mid-turn fires UserPromptSubmit too, after the tool result and before the next model call (probed on
# CLI 2.1.346; every queued relay since 2026-11-26 has a hook text after it), so it gets this here as well.
# Self-test: bash doc-inject.test.sh
input=$(cat)
[[ $input == *'APPROVAL relayed from the user'* || $input == *'Coordinator pane'* || $input == *'Approval pane answer for '* ]] || exit 0
export LC_ALL=C   # ${#m} counts bytes, never fewer than the chars Claude Code counts
{ read -r sid; read -r agent; } < <(jq -r '.session_id // "", .agent_id // ""' <<<"$input" 2>/dev/null)
[[ ${sid:-} =~ ^[A-Za-z0-9_-]+$ ]] && [ -z "${agent:-}" ] || exit 0
p=$(jq -r '.prompt // ""' <<<"$input" 2>/dev/null) || exit 0
dir=$(cd "$(dirname "$0")/../skills/orchestrating-sessions" && pwd) || exit 0
s=${XDG_CACHE_HOME:-$HOME/.cache}/session-status/handoff-$sid
claim() { mkdir -p "${s%/*}" && (set -C; : > "$s.$1") 2>/dev/null; }
emit() { jq -nc --arg m "$1" '{hookSpecificOutput: {hookEventName: "UserPromptSubmit", additionalContext: $m}}'; }
# sections FILE 'HEADING|HEADING…': those `## ` sections of FILE (each to the next `## ` heading), in FILE's order
sections() { awk -v hs="$2" 'BEGIN { n = split(hs, a, "|"); for (i = 1; i <= n; i++) want["## " a[i]] = 1 } /^## / { p = ($0 in want) } p' "$1"; }
# A prompt's lines are tested, not only its start: a plugin-sent one may come after a line of its own.
if [[ $input == *'<cross-session-message from='*'APPROVAL relayed from the user'* ]]; then
  claim relaydoc || exit 0
  emit "From $dir/worker.md, the rules for a relayed approval (sent once per context):

$(sections "$dir/worker.md" 'Approvals')"
elif [[ $input == *'<cross-session-message from='*'Coordinator pane: the answer above is to ask #'* ]]; then
  # an ancestor coordinator's forward of a pane answer to this nested project's ask: not the Answers rules (a typed copy
  # doesn't count there), Nested projects' asks says when it does
  claim nesteddoc || exit 0
  emit "From $dir/relaying.md, the rules for an ancestor coordinator's forwarded answer (sent once per context):

$(sections "$dir/relaying.md" "Nested projects' asks")"
elif grep -qE '^Coordinator pane( action for | reply for the session |: the user (ran the command session |pressed Run on the command session |pressed a project action,|cancelled the stale ask |wants to talk about the ask ))' <<<"$p"; then
  claim panedoc || exit 0
  m="pane.md, sent once per context:

$(cat "$dir/pane.md")"
  x=; case $p in *'pressed a project action,'*) x='|Project actions' ;; *'cancelled the stale ask '*) x='|Stale flags' ;; *'wants to talk about the ask '*) x='|Chat about an ask' ;; esac
  (( ${#m} <= 9950 )) || m="From $dir/pane.md (the rest: read it before you edit the Actions buttons), sent once per context:

$(sections "$dir/pane.md" "Card actions|Handed-over commands$x")"
  emit "$m"
elif grep -q '^Approval pane answer for ' <<<"$p"; then
  claim relayingdoc || exit 0
  emit "From $dir/relaying.md (the rest: Grants, Nested projects' asks), sent once per context:

$(sections "$dir/relaying.md" 'Answers|The relay block|Relaying')"
fi
exit 0
