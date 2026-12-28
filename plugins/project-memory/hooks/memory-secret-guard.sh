#!/usr/bin/env bash
# PreToolUse on Edit|MultiEdit|Write|Bash: refuses writes to project memory files (memory.md, memory/*.md,
# or any `Project memory:` path from CLAUDE.md/AGENTS.md) and friction case files (feedback-projects/, feedback/)
# when the text looks like a password, token, API key or private key, and an Edit or Write that adds a dated entry to an
# index with topic files (entries go in memory/<topic>.md). Runs in every session (interactive and background), before
# anything reaches disk.
# PostToolUse and PostToolUseFailure on Bash (argument `after`): says so when the command added such an entry.
# Fast-path exits 0 in pure bash with no forks when the tool input mentions no .md file, memory dir or case store.
# Self-test: bash memory-secret-guard.test.sh
input=$(cat)
here=$(cd "$(dirname "$0")" && pwd)
if [ "${1-}" = after ]; then   # the quotes in a command or its output are escaped, so only the real key matches
  [[ $input =~ \"tool_use_id\":\ *\"([A-Za-z0-9_-]+)\" ]] || exit 0
  snap=${XDG_STATE_HOME:-$HOME/.local/state}/session-orchestration/index-watch/${BASH_REMATCH[1]}
  [ -f "$snap" ] || exit 0
  event=PostToolUse; [[ $input =~ \"hook_event_name\":\ *\"PostToolUseFailure\" ]] && event=PostToolUseFailure
  python3 -I "$here/memory-secret-guard.py" after "$snap" "$event" 2>/dev/null; exit 0
fi
case "$input" in
  *.md*|*[!A-Za-z0-9_-]memory[!A-Za-z0-9_-]*|*feedback-projects/*|*session-orchestration/feedback/*) ;;
  *) exit 0 ;;
esac

python3 -I "$here/memory-secret-guard.py" "$here/../skills/project-memory/secret-check" <<<"$input" && exit 0
printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Refused: memory-secret-guard failed to run (failing closed before writing memory or case files)."}}'
