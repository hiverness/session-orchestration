#!/usr/bin/env bash
# UserPromptSubmit, part N of 4 (hooks.json runs one entry per part, in parallel): a coordinator's Start context in its
# first prompt, as gastown's `gt prime` does, so Start needs no --start in the background, no wait for it and no
# memory reads (orchestrating-sessions SKILL.md, Start). A successor's (first line `You succeed "NAME" (ID8)`, all
# swarm coord successor puts in its prompt) gets its coordinator role and the successor step from here, carries
# successor.md too, and its first ToolSearch loads name_session beside open_pane (its name wake calls it).
# - Fires only on a session's first prompt (no transcript file yet, or no assistant line in it) whose first line is a
#   coordinator opening (lib.sh coord_prompt, which reads past leading <system-reminder> blocks:
#   `Act as a coordinator` case-insensitively with optional `Please`, Ukrainian openings under ui.language=uk, or
#   config start.phrases), `You succeed "NAME" (ID8)` (a successor),
#   `Coordinate KEY: …` (a sub-coordinator: the header
#   alone, no --start), or the coordinator app's `Handoff from your predecessor (session ID):` where the session's given
#   name is a (sub)coordinator's (lib.sh name_kind: the name alone, since a worker's handoff may quote the other forms;
#   no successor step, the app keeps the name; --start then only names the handover note, which that handoff replaces:
#   SS_HANDOFF_IN_PROMPT; any app handover — coordinator, sub-coordinator, or an app_hosted worker — also gets the
#   silent-handover rule for its first summary). In a project with its own status command (adapter status-names) its
#   Start runs that, as before: a successor there gets only its role and step (or the app silent-handover line).
# - Part 1 runs `swarm coord start` (env START_INJECT_BUDGET seconds by the clock, 90, at most 110; past it the
#   run goes on, never killed mid-migration, and the text says how to wait for it) and writes the whole text to
#   start-<sid>.md in the cache folder (files there over 3 days old are deleted); parts 2 to 4 wait for that file, up
#   to 30 s past the budget. Text: a header, a successor's successor.md, --start's output, then the project memory
#   index and its coordinator.md topic (lib.sh memory_path).
# - Claude Code saves an additionalContext over 10,000 characters to a file and shows a preview, so each part carries
#   one piece of at most 9,500 bytes, cut at line ends; part 4 points to the file when the text needs more pieces.
# Self-test: bash start-inject.test.sh
SECONDS=${START_INJECT_ELAPSED:-0}   # the tests' clock offset
part=${1:-1}
IFS= read -r -d '' input || :
# cheap gate first (zero external programs on an ordinary prompt): this runs on every prompt of every session, 4x in
# parallel. Proceed to jq/lib.sh only when the prompt could be an opening or starts with the Desktop app's
# <system-reminder>, or when person config sets start.phrases or ui.language=uk (and for uk alone, only when the input
# has non-ASCII or \u escapes).
_has_non_ascii() { local LC_ALL=C; [[ $1 == *[![:print:][:space:]]* ]]; }
_open_re='"prompt":[[:space:]]*"([[:space:]]|\\[ntr])*(([Pp][Ll][Ee][Aa][Ss][Ee],?([[:space:]]|\\t)+)?[Aa][Cc][Tt]([[:space:]]|\\t)+[Aa][Ss]([[:space:]]|\\t)+[Aa]([[:space:]]|\\t)+[Cc][Oo][Oo][Rr][Dd][Ii][Nn][Aa][Tt][Oo][Rr]|You[[:space:]]+succeed[[:space:]]|Handoff[[:space:]]+from[[:space:]]+your[[:space:]]+predecessor[[:space:]]+\(session[[:space:]]|Coordinate[[:space:]])'
if ! [[ $input =~ $_open_re ]] && [[ $input != *'\nYou succeed \"'* ]]; then
  _raw= _u=${XDG_CONFIG_HOME:-$HOME/.config}/session-orchestration/config.json _p= _d=
  if [ -f "$_u" ]; then IFS= read -r -d '' _c < "$_u" || :; _raw+=$_c; fi
  if [[ $input =~ \"cwd\":[[:space:]]*\"([^\"]+)\" ]]; then
    _d=${BASH_REMATCH[1]}
    if [[ $_d == *\\* ]]; then _raw+='"phrases"'
    else
      while [ -n "$_d" ] && [ "$_d" != / ]; do
        if [ -e "$_d/.claude/coordination.local.json" ]; then _p=$_d/.claude/coordination.local.json; break; fi
        [ -x "$_d/.claude/session-status-adapter" ] && break
        _d=${_d%/*}; _d=${_d:-/}
      done
      if [ -n "$_p" ] && [ -f "$_p" ]; then IFS= read -r -d '' _c < "$_p" || :; _raw+=$_c; fi
    fi
  fi
  # the Desktop app's text before the user's words: lib.sh coord_prompt reads past it
  _rem_re='"prompt":[[:space:]]*"([[:space:]]|\\[ntr])*<system-reminder>'
  [[ ! $input =~ $_rem_re ]] || _raw='"phrases"'
  if [[ $_raw != *'"phrases"'* ]]; then
    [[ $_raw == *'"language"'* && $_raw == *'"uk"'* ]] || exit 0
    [[ $input == *'\u'* ]] || _has_non_ascii "$input" || exit 0
  fi
  # even with start.phrases / uk configured, skip prompt 2+ without sourcing lib.sh
  [[ $input =~ \"transcript_path\":[[:space:]]*\"([^\"]+)\" ]] && [ -f "${BASH_REMATCH[1]}" ] &&
    grep -q -m1 '"type":"assistant"' "${BASH_REMATCH[1]}" 2>/dev/null && exit 0
fi
{ read -r sid; read -r tp; read -r cwd; read -r agent; } < <(jq -r '.session_id // "", .transcript_path // "", .cwd // "",
  .agent_id // ""' <<<"$input" 2>/dev/null)
# a new session's transcript doesn't exist yet at its first prompt: Claude Code writes it after this hook
[[ ${sid:-} =~ ^[A-Za-z0-9_-]+$ ]] && [ -n "${tp:-}" ] && [ -z "${agent:-}" ] || exit 0
! grep -q -m1 '"type":"assistant"' "$tp" 2>/dev/null || exit 0   # a resumed session: its Start is done
prompt=$(jq -r '.prompt // ""' <<<"$input"); first=$(grep -m1 . <<<"$prompt")
here=$(cd "$(dirname "$0")" && pwd); skill=${here%/hooks}/skills/orchestrating-sessions
ss=${START_INJECT_SS:-$skill/swarm}
d=${XDG_CACHE_HOME:-$HOME/.cache}/session-status; f=$d/start-$sid.md; lim=9500 parts=4
# by the clock, not in rounds of sleep: those stretch on a loaded machine, past the hook timeout (hooks.json, 150 s),
# which loses every part. The cap leaves part 1 time to write the text and the other parts time to read it
budget=${START_INJECT_BUDGET:-90}; (( budget <= 110 )) || budget=110
cd "${cwd:-.}" 2>/dev/null || exit 0
. "$here/../lib.sh"
# a successor: a line that starts with the line (a Desktop app's own text may come first; briefs defuse it)
succ=; sl=$(grep -m1 -E '^You succeed "[A-Za-z0-9._-]+" \([0-9a-f]{8}\)' <<<"$prompt")
key= named= cp=
app_ho="Go on as the same role: in your summary and chat, don't mention taking over, the handover, your predecessor or successor, or a context limit — say only what is done, blocked or waits on the user (report a handover only if it failed or needs the user)."
if [[ $first =~ ^[[:space:]]*Coordinate\  ]] && KEYRE=$(key_re "$(adapter_path . 2>/dev/null)") && key=$(sub_key "$prompt"); then :
elif [ -z "$sl" ] && [[ $first == 'Handoff from your predecessor (session '* ]]; then
  read -r named key < <(name_kind "$(given_name "$tp")")
  case $named in
    coordinator) key= ;;
    subcoordinator) ;;
    *) [ "$part" = 1 ] && . "$here/grants.sh" && app_hosted || exit 0
       jq -nc --arg m "$app_ho" '{hookSpecificOutput: {hookEventName: "UserPromptSubmit", additionalContext: $m}}'
       exit 0 ;;
  esac
elif coord_prompt "$prompt"; then
  cp=1; [ -n "$sl" ] || sl=$coord_line
fi
if [ -n "$key" ]; then
  [ "$part" = 1 ] || exit 0
  jq -nc --arg m "Start context (session-orchestration hook): you are $key's sub-coordinator. In your first batch, load the orchestrating-sessions skill and Read $skill/subcoordinator.md whole (and the KEY-coordinator.md your prompt names, if any). SKILL.md's Start isn't yours: no --start, no open_pane.${named:+ $app_ho}" \
    '{hookSpecificOutput: {hookEventName: "UserPromptSubmit", additionalContext: $m}}'
  exit 0
fi
[[ $sl =~ You\ succeed\ \"([A-Za-z0-9._-]+)\"\ \([0-9a-f]{8}\) ]] && succ=${BASH_REMATCH[1]}
[ -n "$cp$succ$named" ] || exit 0
role="You are a coordinator, succeeding \"$succ\": act as one, and end your Start with the successor step"
# a project with its own status command (adapter status-names) runs Start as before: the hook can't call it
a=$(adapter_path . 2>/dev/null)
if [ -n "$a" ] && [ -n "$("$a" status-names 2>/dev/null)" ]; then
  [ -n "$succ$named" ] && [ "$part" = 1 ] || exit 0
  m="Start context (session-orchestration hook): ${succ:+$role ($skill/successor.md). }In your first batch, load the orchestrating-sessions skill and run its Start.${named:+ $app_ho}"
  jq -nc --arg m "$m" '{hookSpecificOutput: {hookEventName: "UserPromptSubmit", additionalContext: $m}}'
  exit 0
fi
if [ "$part" = 1 ]; then
  mkdir -p "$d"; rm -f "$f"; out=$d/start-$sid.$$.out   # per run: a retried prompt never reads an older run's files
  find "$d" -maxdepth 1 -name 'start-*' -mtime +3 -delete 2>/dev/null
  set -m   # its own process group: a run past the budget (or the hook's end) goes on; --start may be migrating files
  # off the hook's stdout and stderr: Claude Code reads them to their end, so a run holding them times out every part
  (CLAUDE_CODE_SESSION_ID=$sid SESSION_STATUS_PROGRESS=0 SS_HANDOFF_IN_PROMPT=${named:+1} bash "$ss" coord start > "$out" 2>&1; echo "$?" > "$out.rc.tmp"; mv -f "$out.rc.tmp" "$out.rc") </dev/null >/dev/null 2>&1 & set +m
  while [ ! -e "$out.rc" ] && (( SECONDS < budget )); do sleep 0.5; done
  root=$(find_root)
  mem=$(memory_path "$root")
  {
    echo "# Start context (session-orchestration hook)"
    if [ -z "$succ" ]; then ts='ToolSearch mcp__session-orchestration__open_pane'
    else ts='one ToolSearch select:mcp__session-orchestration__open_pane,mcp__session-orchestration__name_session (your name wake calls name_session)'; fi
    echo "Injected at your first prompt so your Start needs no swarm coord start run and no memory reads (SKILL.md, Start). In your first batch: load the orchestrating-sessions skill, $ts, and Read the project's coordinator doc if its CLAUDE.md names one. Then go on from Start step 2 with the output below. It holds the handoff file and the handover note: Read neither.${succ:+ $role: successor.md is below, no Read of it.}${named:+ $app_ho}"
    [ -z "$succ" ] || printf '\n## %s\n%s\n' "$skill/successor.md" "$(cat "$skill/successor.md")"
    if [ -e "$out.rc" ]; then rc=$(cat "$out.rc")
      printf '\n## swarm coord start (run by the hook%s)\n' "$([ "$rc" = 0 ] || echo ", exit $rc")"; cat "$out"; rm -f "$out" "$out.rc"
    else
      printf '\n## swarm coord start\n(still running after %s s, writing %s: in your first batch, wait for it as Bash run_in_background: `while [ ! -e %s.rc ] && [ $SECONDS -lt 300 ]; do sleep 2; done; cat %s; ls %s.rc`, and use its output as Start step 3 says: it prints the handoff file and the handover note, so Read neither meanwhile; no .rc file after those 5 minutes: that run died or hangs, so run `swarm coord start` yourself)\n' "$budget" "$out" "$out" "$out" "$out"
    fi
    if [ -z "$mem" ]; then printf '\n(no project memory found: read the memory files yourself, if the project has any)\n'; fi
    for m in "$mem" "${mem%/*}/memory/coordinator.md"; do
      [ -n "$mem" ] && [ -f "$m" ] && printf '\n## %s\n%s\n' "$m" "$(cat "$m")"
    done
  } > "$f.$$"; mv -f "$f.$$" "$f"
else
  # only a text written since this prompt (a second's grace: part 1 may beat this part's start), not an earlier try's
  t0=$(( $(date +%s) - SECONDS - 1 )); fresh() { local m; [ -s "$f" ] && m=$(mtime "$f" 2>/dev/null) && (( m >= t0 )); }
  while ! fresh && (( SECONDS < budget + 30 )); do sleep 0.5; done
  fresh || { jq -nc --arg m "Start context, part $part: not ready after $SECONDS s. If part 1 came and counts $part parts or more, Read $f for the rest; if part 1 is missing too, you have no Start context: do what the orchestrating-sessions skill's Start says for that${succ:+. $role ($skill/successor.md)}${named:+. ${app_ho%.}}." \
    '{hookSpecificOutput: {hookEventName: "UserPromptSubmit", additionalContext: $m}}'; exit 0; }
fi
# piece N of the text, at most lim bytes, cut at line ends (a longer line cut at lim); stderr: the count and the line
# piece N starts at
LC_ALL=C awk -v lim="$lim" -v want="$part" '
  function flush() { if (len) { n++; if (n == want) printf "%s", buf; buf = ""; len = 0 } }
  function add(s) { if (!len && n + 1 == want) at = NR; buf = buf s "\n"; len += length(s) + 1 }
  { while (length($0) > lim) { flush(); add(substr($0, 1, lim)); flush(); $0 = substr($0, lim + 1) }
    if (len + length($0) + 1 > lim) flush(); add($0) }
  END { flush(); print n, at > "/dev/stderr" }' "$f" > "$f.p$part" 2> "$f.n$part"
read -r n at < "$f.n$part"; m=$(cat "$f.p$part"); rm -f "$f.p$part" "$f.n$part"
(( n > parts && part == parts )) && m="The rest of the Start context didn't fit the hook's $parts parts: Read $f from line $at on (offset $at)."
[ -n "$m" ] || exit 0
jq -nc --arg m "Start context, part $part of $(( n < parts ? n : parts )):
$m" '{hookSpecificOutput: {hookEventName: "UserPromptSubmit", additionalContext: $m}}'
