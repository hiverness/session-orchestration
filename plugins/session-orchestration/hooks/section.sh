#!/usr/bin/env bash
# SessionStart, UserPromptSubmit and PostToolUse: a configured project's coordination lines (lib.sh section_text: the
# coordinator, approvals.delegate's value, task names, branches, worktrees, the replies folder, project memory and the
# handoff file), which setup wrote into CLAUDE.md before layout 19 (migration m16), for a coordinated session only. A
# plain session in a configured project gets none.
# - Coordinated: its first prompt or given name classifies (lib.sh classify, context-watch.sh's rule) as a chunk, a (sub)coordinator,
#   a review, a retro section or a keyed task, or it got a peer message (.msg, the module's session.receive hook; or a
#   prompt holding one), or context-watch.sh's .kind says so (a task that turned coordinator).
# - startup: nothing (no prompt yet). The first prompt (UserPromptSubmit) classifies and adds it when coordinated, else
#   stamps the session plain; later prompts and tool calls add it at the first .msg (PostToolUse: a message can arrive
#   mid-turn, where no prompt fires). Once per context: the .section stamp ("sent" or "-", plain).
# - compact: .kind (it survives a compaction), else the transcript's first prompt; clear and resume: the transcript's
#   first prompt (.kind is re-derived detached then, racing this hook). Each clears .section first.
# - resume: not added again when the transcript has a SessionStart or UserPromptSubmit hook context row with the
#   section's header since its last compaction (a plain resume re-sends the startup text; a session started before this
#   hook, whose CLAUDE.md lines m16 took out meanwhile, has none).
# - Nothing for a subagent (agent_id set) or a folder that isn't set up.
# - The project is CLAUDE_PROJECT_DIR, else .cwd: a resume's or compaction's .cwd follows the shell's cd.
# - No swarm and no git scan: it runs inside a compaction's wait.
# - In a coordinator-app session (grants.sh app_hosted), adds one always-on Handovers line keeping handovers and
#   context limits out of chat (interfaces/app.md, Handover).
# Stamps: ${XDG_CACHE_HOME:-~/.cache}/session-status/handoff-<sid>.section (context-watch.sh's folder).
# Self-test: bash section.test.sh
input=$(cat)
# A tool call (every one, every session) stops at a stat or two before jq: nothing to do unless a message came since
# a plain (or unclassified) start. A tool's own text holds these keys only escaped, so it can't match here.
if [[ $input =~ \"hook_event_name\":\ *\"PostToolUse\" ]]; then
  [[ $input =~ \"session_id\":\ *\"([A-Za-z0-9_-]+)\" ]] || exit 0
  s=${XDG_CACHE_HOME:-$HOME/.cache}/session-status/handoff-${BASH_REMATCH[1]}
  [ -e "$s.msg" ] && { [ ! -f "$s.section" ] || [ "$(<"$s.section")" != sent ]; } || exit 0
fi
{ read -r ev; read -r sid; read -r src; read -r tp; read -r cwd; read -r agent; } < <(jq -r '.hook_event_name // "",
  .session_id // "", .source // "", .transcript_path // "", .cwd // "", .agent_id // ""' <<<"$input" 2>/dev/null)
[ -z "${agent:-}" ] && [[ ${sid:-} =~ ^[A-Za-z0-9_-]+$ ]] || exit 0
d=${XDG_CACHE_HOME:-$HOME/.cache}/session-status; s=$d/handoff-$sid
st=; [ ! -f "$s.section" ] || st=$(<"$s.section")
msg=; { [ -e "$s.msg" ] || [[ $ev == UserPromptSubmit && $input == *'<cross-session-message from='* ]]; } && msg=1
# the same gate, for an input the regex above didn't read
if [ "$ev" = PostToolUse ]; then [ "$st" != sent ] && [ -n "$msg" ] || exit 0; fi
[ "$ev" = SessionStart ] || [ "$st" != sent ] || exit 0
cd "${CLAUDE_PROJECT_DIR:-${cwd:-.}}" 2>/dev/null || exit 0
here=$(cd "$(dirname "$0")" && pwd); . "$here/../lib.sh"
mkdir -p "$d"
stamp() { printf '%s' "$1" > "$s.section"; }
# coordinated FIRST: FIRST classifies as a coordinated kind (anything but a keyless task)
coordinated() { classify "$1" "$tp" "$(adapter_path . 2>/dev/null)"; [ "$kind $key" != 'task -' ]; }
if [ "$ev" = SessionStart ]; then
  rm -f "$s.section"
  [ "$src" != startup ] || exit 0
  k=; [ "$src" != compact ] || [ ! -f "$s.kind" ] || read -r k kk _ < "$s.kind"
  if [ -z "$msg" ]; then
    if [ -n "$k" ]; then [ "$k $kk" != 'task -' ] || { stamp -; exit 0; }
    else f=$(first_prompt "$tp" 50); [ -n "$f" ] || exit 0; coordinated "$f" || { stamp -; exit 0; }; fi
  fi
  if [ "$src" = resume ] && [ -f "${tp:-}" ]; then
    b=$(grep -n '"type":"system","subtype":"compact_boundary"' "$tp" | tail -1); b=${b%%:*}
    # a hook's attachment row only: a Read of this file, its test output, or a PreToolUse row echoing a command holds
    # the header too (a row's own field is unescaped; in escaped content it can't match)
    tail -n +"${b:-1}" "$tp" | grep -F '"type":"hook_additional_context"' | grep -E '"hookEvent":"(SessionStart|UserPromptSubmit|PostToolUse)"' |
      grep -qF "$SECTION_HEAD" && { stamp sent; exit 0; }
  fi
elif [ -z "$msg" ]; then
  # the first prompt decides once (a new session's transcript doesn't hold it yet: the prompt itself); a slash or `!`
  # command typed first waits for a real one
  [ -z "$st" ] && [ "$ev" = UserPromptSubmit ] || exit 0
  f=$(first_prompt "$tp" 50); [ -n "$f" ] || f=$(jq -r '.prompt // ""' <<<"$input" 2>/dev/null)
  [ -n "$f" ] && [[ $f != [/!]* && ! $f =~ ^\<(command-(name|message)|local-command-[a-z]+|bash-(input|stdout|stderr))\> ]] || exit 0
  coordinated "$f" || { stamp -; exit 0; }
fi
m=$(section_text) && [ -n "$m" ] || exit 0
# the mark context-watch.sh worked out (.kind's 4th field), else the kind's configured one before its first tool call
at=; [ ! -f "$s.kind" ] || read -r _ _ _ at _ < "$s.kind"
[ -n "$at" ] || [ -z "${kind:-}" ] || { k=${kind#sub}; [ "$k" != section ] || k=task; at=$(config "handoff.at.$k" 2>/dev/null); }
l=$(limits_line "$at"); [ -z "$l" ] || m+=$'\n'$l
if . "$here/grants.sh" && app_hosted; then
  m+=$'\n'"- Handovers: invisible in the app — in chat don't mention a handover, taking over, a successor or predecessor, or your context limit; say only what is done, blocked or waits on the user (report a handover only if it failed or needs the user). Details: ${here%/hooks}/interfaces/app.md (Handover)."
fi
stamp sent
jq -nc --arg e "$ev" --arg m "$m" '{hookSpecificOutput: {hookEventName: $e, additionalContext: $m}}'
