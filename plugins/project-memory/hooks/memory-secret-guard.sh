#!/usr/bin/env bash
# PreToolUse on Edit|MultiEdit|Write|Bash: refuses writes to project memory files (memory.md, memory/*.md,
# or any `Project memory:` path from CLAUDE.md/AGENTS.md) and friction case files (feedback-projects/, feedback/)
# when the text looks like a password, token, API key or private key. Runs in every session (interactive and
# background), before anything reaches disk.
# Fast-path exits 0 in pure bash with no forks when the tool input mentions no .md file, memory dir or case store.
# Self-test: bash memory-secret-guard.test.sh
input=$(cat)
case "$input" in
  *.md*|*[!A-Za-z0-9_-]memory[!A-Za-z0-9_-]*|*feedback-projects/*|*session-orchestration/feedback/*) ;;
  *) exit 0 ;;
esac

here=$(cd "$(dirname "$0")" && pwd)
python3 -I "$here/memory-secret-guard.py" "$here/../skills/project-memory/secret-check" <<<"$input" && exit 0
printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Refused: memory-secret-guard failed to run (failing closed before writing memory or case files)."}}'
