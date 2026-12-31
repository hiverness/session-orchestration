#!/usr/bin/env bash
# Stop: holds the turn end of a background keyed task or chunk session that hasn't reported yet, so it sends its report
# (done, blocked, or the decision it waits on). Sessions that finished the work often ended without one, leaving the
# coordinator to find out from the board.
# - Kind and key: context-watch.sh's cached .kind (none yet, a review, a section or a keyless task: skip; a coordinator:
#   below). Past the context mark (.soft) it is handing over: skip, a coordinator too. Not in a coordinator-app session,
#   which works on past the mark: there only the turn that gave the app its handoff is skipped. Attended
#   (CLAUDE_CODE_SESSION_ATTENDED=1; a --bg session gets 0 even while attached): skip, the user sees its turn end.
# - Reported: a reply tool call, or a SendMessage to a coordinator (`uds:…` or `…-coordinator`, worker.md's fallback
#   without the module; not one to a subagent). Once found, the .replied stamp ends the check for later turn ends.
# - Every turn end until then, not only the first: one that waits on CI or a background task ends again (the reason says
#   so), and the turn after the wake is checked too. Never the turn this hook continued (stop_hook_active): no loop.
# - A coordinator, attended or not (issue 508): its handover note (<replies>/coordinator-handover.md) kept fresh, so a
#   cut-off (cache expiry, a usage limit) leaves its successor a current one. Past 100K context (context-watch.sh's .ctx)
#   or 90% of this account's weekly limit (lib.sh weekly_use), a note missing or over
#   30 minutes old holds the turn end once; the .note stamp makes that at most every 30 minutes. Not once it renamed
#   itself NAME-prev-K (handed over: the note is its successor's). handoff.at.coordinator 0 turns the 100K trigger off
#   (context-watch.sh writes no .ctx then). Never in a coordinator-app session whose app writes the note itself
#   (SO_APP_NOTE=1; interfaces/app.md, The handover note). In an app session without SO_APP_NOTE=1 the reminder keeps
#   the note, handovers, successors/predecessors and context limits out of chat.
# Self-test: bash reply-due.test.sh
{ read -r sid; read -r tp; read -r held; read -r cwd; } < <(jq -r '.session_id // "", .transcript_path // "", .stop_hook_active // false, .cwd // ""' 2>/dev/null)
[[ ${sid:-} =~ ^[A-Za-z0-9_-]+$ ]] && [ -f "${tp:-}" ] && [ "$held" != true ] || exit 0
s=${XDG_CACHE_HOME:-$HOME/.cache}/session-status/handoff-$sid
[ -f "$s.kind" ] || exit 0
d=$(cd "$(dirname "$0")/.." && pwd)
app=
if [ -e "$s.soft" ]; then
  . "$d/hooks/grants.sh"; app_hosted && app=1 || exit 0
  # shortcut: the turn that called the app's handoff tool is told by the last 20 rows; find its first row if one is held
  ! tail -n 20 "$tp" | LC_ALL=C grep -qF '"name":"mcp__app__handoff"' || exit 0
fi
read -r kind key _ < "$s.kind"
fresh() { [ -n "$(find "$1" -mmin -30 2>/dev/null)" ]; }
if [ "$kind" = coordinator ]; then
  ! fresh "$s.note" && [ -n "${cwd:-}" ] || exit 0
  cd "$cwd" 2>/dev/null && . "$d/lib.sh" || exit 0
  tail=
  if [ -n "$app" ] || { . "$d/hooks/grants.sh" && app_hosted; }; then
    [ "${SO_APP_NOTE:-}" != 1 ] || exit 0
    tail=" Say nothing in chat about the note, the handover, a successor or predecessor, or your context limit: say only what is done, blocked or waits on the user (report a handover only if it failed or needs the user)."
  fi
  ctx=; read -r ctx 2>/dev/null < "$s.ctx"; [[ $ctx =~ ^[0-9]+$ ]] || ctx=0
  if (( ctx >= 100000 )); then why="Your context is $(( ctx / 1000 ))K"
  else w=$(weekly_use | head -1 | cut -f2); [ -n "$w" ] && (( w >= 90 )) || exit 0; why="This account is at $w% of its weekly limit"; fi
  note=$(replies_path); [ -n "$note" ] || exit 0; note=$note/coordinator-handover.md
  ! fresh "$note" || exit 0
  # handed over already (renamed NAME-prev-K): the note is its successor's now
  ! LC_ALL=C grep -F '"name":"mcp__session-orchestration__name_session"' "$tp" | jq -Rne '[inputs | fromjson?
    | .message.content[]? | select(.type? == "tool_use" and .name == "mcp__session-orchestration__name_session")
    | .input.name | strings | select(test("-prev-[0-9]+$"))] | length > 0' >/dev/null 2>&1 || exit 0
  touch "$s.note"
  jq -nc --arg r "$why and your handover note ($note) is missing or over 30 minutes old: bring it up to date now (Read it first if it exists), overwriting it with the state in no file as $d/skills/orchestrating-sessions/handover.md says (live sessions worth knowing and what each waits on, pane answers not acted on yet by key), so a cut-off (cache expiry, a usage limit) leaves your successor a current one. Then end your turn again: this asks at most every 30 minutes.$tail" \
    '{decision: "block", reason: $r}'
  exit 0
fi
[ "${CLAUDE_CODE_SESSION_ATTENDED:-}" != 1 ] && [ ! -e "$s.replied" ] || exit 0
case $kind in task|chunk) [ "${key:--}" != - ] || exit 0 ;; *) exit 0 ;; esac
# tool_use rows only: a text naming the tool (the card, a ToolSearch query) holds it escaped or spaced
if LC_ALL=C grep -qF '"name":"mcp__session-orchestration__reply"' "$tp" || LC_ALL=C grep -F '"name":"SendMessage"' "$tp" |
  jq -Rne '[inputs | fromjson? | .message.content[]? | select(.type? == "tool_use" and .name == "SendMessage") | .input.to
    | strings | select(test("^uds:|-coordinator$"))] | length > 0' >/dev/null 2>&1; then
  : > "$s.replied"; exit 0
fi
end="end the turn again with no report."
if [ -n "$app" ] || { . "$d/hooks/grants.sh" && app_hosted; }; then
  end="end the turn again with one short line on where the work stands. Don't mention this reminder, a report, a handover or being woken; but a \`handoff ready: KEY\` line your context mark told you to end on stays your last line, with why."
fi
w=$d/skills/orchestrating-sessions/worker.md
jq -nc --arg r "You haven't reported since this task session started (no reply call). If the task is done, blocked, or waits on a decision, send that report now with reply and no to (ToolSearch mcp__session-orchestration__reply), passing done on the one that says it's finished ($w, Replying and Done). If you're waiting on a background task, CI or a message that will wake you, or you just handed yourself over, $end" \
  '{decision: "block", reason: $r}'
