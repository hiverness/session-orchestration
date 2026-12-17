#!/usr/bin/env bash
# UserPromptSubmit: the coordinator's held messages (reply's hold: session-status --inbox-add --hold) ride with every
# prompt it gets (a worker's report, the user's words, a pane answer), as that prompt's context, so a held report costs
# no turn of its own; the watcher wakes with what is left once the first is events.batch_s old. Cheap first: a session
# classified as anything but a coordinator (context-watch.sh's .kind), or no unread ` · held` heading in the inbox, is
# no output and no session-status call. Else `session-status --inbox --take-held --max-bytes 9000`, which takes them
# only in this project's coordinator and marks them read under the inbox lock (what doesn't fit waits for the next
# prompt or the cap; additionalContext stays under Claude Code's 10,000). Subagents skipped. Its hooks.json timeout
# (120) is above --take-held's worst case (a 20 s listing budget, then up to 60 s for the inbox lock): a kill after the
# take would lose entries already marked read.
# Self-test: bash held-inject.test.sh
{ read -r sid; read -r agent; read -r cwd; } < <(jq -r '.session_id // "", .agent_id // "", .cwd // ""' 2>/dev/null)
[[ ${sid:-} =~ ^[A-Za-z0-9_-]+$ ]] && [ -z "${agent:-}" ] && [ -n "${cwd:-}" ] || exit 0
k=${XDG_CACHE_HOME:-$HOME/.cache}/session-status/handoff-$sid.kind
# no .kind yet (a first prompt): --take-held's own coordinator check decides
kind=coordinator; [ ! -f "$k" ] || read -r kind _ < "$k"
[ "$kind" = coordinator ] || exit 0
d=$(cd "$(dirname "$0")/.." && pwd); cd "$cwd" 2>/dev/null && . "$d/lib.sh" || exit 0
f=$(replies_path)/coordinator-inbox.md
grep -q '^## [0-9]* · unread · .* · held$' "$f" 2>/dev/null || exit 0
m=$(CLAUDE_CODE_SESSION_ID=$sid "${HELD_INJECT_SS:-$d/skills/orchestrating-sessions/session-status}" --inbox --take-held --max-bytes 9000 2>/dev/null) &&
  [ -n "$m" ] || exit 0
jq -nc --arg m "$m" '{hookSpecificOutput: {hookEventName: "UserPromptSubmit", additionalContext: $m}}'
exit 0
