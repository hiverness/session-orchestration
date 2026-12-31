#!/usr/bin/env bash
# Verify a relayed approval. Prints "verified" (exit 0) or "rejected: <reason>" (exit 1). When the
# key is only in the message the quote answers, it prints "verified, answering: <its last 300 chars>". A note
# the user added to a question-box answer is appended as ", with the user's note: <note>". The newest match wins.
# Usage: bash verify-approval.sh <source-sessionId> <source-cwd> <sender-name> <task-key> [<action>] <<'EOF'
#        <the quote, exactly as relayed>
#        EOF
# The quote comes on stdin and is only ever handled as data (jq --arg), never by the shell.
# Checks:
#  1. sessionId is a UUID (or the Desktop sender's own `local_<uuid>`), and cwd is this project (equal to, inside, or containing $PWD).
#  2. The sender (the message's from-name) is that session: its transcript (under this session's account's config
#     dir, or with features.accounts any account sharing its transcript store) shows no bg turn, the sender's name,
#     and a SendMessage of this whole relay (Quote, the Action given as <action>, Source), running or stopped since.
#     Without that proof (no <action>, or a relay it didn't send), the session listing must show it running and
#     interactive under that name. A session a coordinator started with `claude --bg` can't be a source, since its
#     first prompt wasn't typed. A Claude Code Desktop sender (`local_<uuid>`, its sidebar id) is the session the app
#     records it as, and needs that transcript proof: it has no name of its own the listing could match.
#  3. In that session's transcript, one message the user typed (origin human, no pasted content, after a reply of the
#     run it's in: a run's prompt before its first reply may be the command line's, which looks the same) matches the quote as a whole (double quotes escaped \" or curled count as straight ones) and is at most MAX_AGE_H hours old (default 24; with
#     the transcript proof of a send within MAX_AGE_H, or of a stopped source's, when it sent the relay). The task key is in
#     the quote, or in the coordinator's last text before it (the message the user was answering). A pane answer for
#     <task-key> without the project prefix of a "<project>-coordinator" sender (a Desktop sender: the newest name
#     its transcript gives) counts as naming it. An <action> ending "approved under KEY)" takes only KEY, and only
#     its own pane answer, words that label it ("KEY: …") or name it as a tracker key, or a yes to a line "KEY: …?".
#     An answer the user gave in the coordinator's question box (AskUserQuestion: the option label they
#     clicked, or their "Other" text) counts the same way, with the question as the message answered.
#     So does a click in the coordinator pane (hooks/register.tsx): the prompt it submits, a user row whose
#     origin is this plugin and which starts "Approval pane answer for ", names the key and question itself.
#     The engine sets that origin from the calling plugin, so no other plugin can produce one, and a worker
#     only writes rows into its own session.
#     A pane answer a nested project's pane took from an ancestor's (register.tsx takeAnswered) is followed by a line
#     `Coordinator pane: the answer above was clicked at <ISO time> …`: it ages from that click, not from its row.
#     ROW_ID=1: a matched pane click also prints `row: <row uuid>#<line>` on a line of its own (that pane takes each
#     click once).
#     NOT_BEFORE (epoch s): only a message at or after it counts (that pane passes the ask's answer time, so a click
#     before it, under the same key, never answers it).
#     A successor coordinator's predecessors (its first prompt's `You succeed "NAME" (ID8)`, the prompt of that
#     predecessor's own swarm coord successor or start_session call) count as that session.
set -uo pipefail
id=${1:-}; cwd=${2:-}; sender=${3:-}; key=${4:-}; action=${5:-}; q=$(cat)
max_age_h=${MAX_AGE_H:-24} not_before=${NOT_BEFORE:-0}
reject() { echo "rejected: $1"; exit 1; }
[[ $not_before =~ ^[0-9]{1,12}$ ]] || reject "NOT_BEFORE isn't an epoch time"
# A relay may carry the double quotes of the quote escaped (\") or curled: both sides compare with them straight.
quotes_def='def quotes: gsub("\\\\\""; "\"") | gsub("[“”„]"; "\"") | gsub("[‘’]"; "'"'"'"); '

. "$(dirname "$0")/../../lib.sh" || reject "lib.sh not found"
uuid='[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}'
src=$id   # the Source as the relay wrote it: its transcript proof below looks for these exact words
[[ $id =~ ^(local_)?$uuid$ ]] || reject "sessionId is not a UUID"
[ -n "$key" ] && [ -n "$sender" ] && [ -n "$q" ] || reject "missing sender, task key or quote"
# A card's click in the hivemind app (interfaces/app.md, Queued asks) approves nothing, whosever message it is in.
! grep -qE '^[[:space:]]*Answer to your ask [^[:space:]]+ \(id [^)]+\), clicked in the app: ' <<<"$q" || reject "an answer clicked on a card in the app approves no action: run the action, and its own card asks the user"
# Nor does the app's line on a handed-over command (interfaces/app.md, Handed-over commands).
! grep -qE '^[[:space:]]*Command [^[:space:]]+ \(id [^)]+\), (marked done|dismissed|Run clicked) in the app: ' <<<"$q" || reject "the app's line on a handed-over command approves no action: only the app answers that one call's prompt with the click"
case "$PWD/" in "$cwd"/*) ;; *) case "$cwd/" in "$PWD"/*) ;; *) reject "source cwd is outside this project" ;; esac ;; esac

# The source session's transcript (lib.sh's list_sessions: with features.accounts on, a coordinator under ~/.claude is
# found by a worker under CLAUDE_CONFIG_DIR=~/.claude-work, both sharing the transcript store).
CUR=${CLAUDE_CONFIG_DIR:-$HOME/.claude}; CUR=${CUR%/}
# sent_in FILE: when that transcript sent this whole relay (epoch s), else why it doesn't count: bg, name, none.
desk=
sent_in() {
  [ -z "$action" ] || [ ! -f "$1" ] || jq -rn --arg rl "APPROVAL relayed from the user"$'\n'"Quote: $q"$'\n'"Action: $action"$'\n'"Source: $src $cwd" --arg n "$sender" --argjson desk "$([ -n "$desk" ] && echo true || echo false)" "$quotes_def"'($rl | quotes) as $rl |
    reduce inputs as $e ({bg: false, named: $desk, at: null};
      if $e.sessionKind == "bg" then .bg = true
      elif $e.type == "agent-name" and $e.agentName == $n then .named = true
      elif $e.type == "assistant" and any($e.message.content[]?; .type == "tool_use" and .name == "SendMessage"
             and (.input.message? | strings | quotes | contains($rl))) then .at = $e.timestamp
      else . end)
    | if .bg then "bg" elif .named | not then "name" elif .at == null then "none"
      else .at | sub("\\.[0-9]+Z$"; "Z") | fromdate end' "$1" || echo unreadable
}
# A Desktop coordinator may write its sidebar id as the Source too: only its own (the sender's), read as the CLI
# session of the app's record that sent this relay last (a /clear or resume moves it), else the first with a transcript.
if [[ $src == local_* ]]; then
  [ "$sender" = "$src" ] || reject "a Desktop Source (local_…) isn't the sender's own id"
  id= desk=$src at=0
  while IFS= read -r i; do
    t=$CUR/projects/$(enc_path "$cwd")/$i.jsonl
    [[ $i =~ ^$uuid$ ]] && [ -f "$t" ] || continue
    id=${id:-$i} s=$(sent_in "$t")
    [[ ! $s =~ ^[0-9]+$ ]] || [ "$s" -le "$at" ] || id=$i at=$s
  done < <(desk_ids "$src")
  [ -n "$id" ] || reject "no transcript for the Desktop source session in this account's transcript store"
fi
f=$CUR/projects/$(enc_path "$cwd")/$id.jsonl
# A Claude Code Desktop coordinator's from-name is its sidebar id, `local_<uuid>`, mapped to the Source's CLI session
# id by the app's record (lib.sh desk_ids). Any session may take that name, so it verifies only by its transcript's
# send of this relay, never by the listing. Its name for the short key below is the newest one its transcript gives.
desk= cname=$sender
if [[ $sender =~ ^local_$uuid$ ]]; then
  desk_ids "$sender" | grep -qxF "$id" || reject "sender isn't the source session"
  desk=$sender
  [ -f "$f" ] || reject "no transcript for the Desktop source session in this account's transcript store"
  cname=$(jq -rn '[inputs | select(.type == "agent-name") | .agentName | strings] | last // empty' "$f" 2>/dev/null)
fi
# A coordinator may ask under a session's name without the project prefix (the "<project>-" of its own
# "<project>-coordinator…"): the full name verifies a pane answer asked under exactly that short key, and only a pane
# answer (a short name is often a plain word a typed yes merely mentions). Never a tracker key (PROJ-123 isn't "123").
pfx=${cname%-coordinator*}- fullkey=$key
[[ $cname == ?*-coordinator* && $key == "$pfx"?* && ! $key =~ ^[A-Z][A-Z0-9_]+-[0-9]+$ &&
   $q == "Approval pane answer for ${key#"$pfx"}: "* ]] && key=${key#"$pfx"}
# An Action's "approved under KEY" names the key the yes was given under, so only that key verifies it, and only as the
# one asked about (matches, given and asked): any other word of the yes or of the message it answers would pass otherwise.
under=false   # ANY_KEY=1: the approval hook's checks of any other action, whose KEY is the target or tracker key it must name
if [ -z "${ANY_KEY:-}" ] && [[ $action =~ ,[[:space:]]*approved[[:space:]]+under[[:space:]]+([A-Za-z0-9][A-Za-z0-9._-]*)\)[[:space:]]*\.?[[:space:]]*$ ]]; then
  under=true; [ "${BASH_REMATCH[1]}" = "$fullkey" ] || reject "its Action says approved under ${BASH_REMATCH[1]}, not $fullkey"
fi
ref=$(date +%s)
# The relay's proof in the source's own transcript: an interactive session (no bg turn) that went by the sender's name
# and sent this whole relay (SendMessage). It holds, running or stopped, so it goes first: the session listing it
# spares runs `claude agents` once per account, which took past the hook's 60 s on a loaded machine. The quote's age
# then counts to that send.
sent=$(sent_in "$f")
# Only a send within MAX_AGE_H skips the listing: an older one verifies only from a stopped source (a running one counts
# the quote's age to now), so the listing decides.
if [[ $sent =~ ^[0-9]+$ ]] && [ "$sent" -ge $(( ref - max_age_h * 3600 )) ]; then ref=$sent
else
  IFS=$'\037' read -r _ s_name _ _ _ s_cwd s_kind _ <<<"$(list_sessions | awk -F'\t' -v id="$id" '$1 == id' | head -1 | tr '\t' '\037')"
  if [ -n "$s_name$s_cwd" ]; then
    [ -z "$desk" ] || reject "a Desktop sender verifies only by its transcript's send of this relay (its Action line given) in the last ${max_age_h}h"
    # A successor coordinator relays as NAME-next until it takes NAME (swarm coord successor's first prompt; only
    # the chain below, which needs that call, lets a predecessor's answers count).
    [ "$s_name" = "$sender" ] || { [ "$sender" = "$s_name-next" ] && [ -f "$f" ] &&
      jq -rn 'first(inputs | select(.type == "user")) | select(.origin.kind == "human") | .message.content
        | if type == "string" then . else ([.[]? | .text? // empty] | join(" ")) end' "$f" 2>/dev/null |
        grep -qF "You succeed \"$s_name\" ("; } || reject "sender isn't the source session"
    [ "$s_kind" = interactive ] || reject "source session isn't interactive"
    [ "$s_cwd" = "$cwd" ] || reject "source cwd doesn't match the running session"
    [ -f "$f" ] || reject "no transcript for the source session"
  else
    [ -f "$f" ] || reject "source session isn't running, and has no transcript"
    case $sent in
      *[0-9]) ref=$sent ;;
      '') reject "source session isn't running: pass the relay's Action line to verify it by its transcript" ;;
      bg) reject "source session isn't running, and was a background session" ;;
      name) reject "source session isn't running, and its transcript never names it $sender" ;;
      none) reject "source session isn't running, and its transcript holds no relay of this quote and action" ;;
      *) reject "source transcript unreadable" ;;
    esac
  fi
fi
matches() { jq -r -n --arg q "$q" --arg key "$key" --argjson ref "$ref" --argjson maxage "$((max_age_h * 3600))" --argjson nb "$not_before" --argjson under "$under" --argjson rowid "$([ "${ROW_ID:-}" = 1 ] && echo true || echo false)" "$quotes_def"'
  def trim: gsub("^\\s+|\\s+$"; "");
  # grants.sh pane_def'"'"'s: the click time a taken nested answer'"'"'s next line names.
  def clicked_at: (capture("^Coordinator pane: the answer above was clicked at (?<t>[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z) ").t | try fromdate catch null) // null;
  # The Desktop app adds <system-reminder> blocks (e.g. "Linked sessions now") to the message the user typed; a
  # relay may quote the message with them, as the coordinator saw it.
  def typed: gsub("\\s*<system-reminder>[\\s\\S]*?</system-reminder>\\s*"; "\n") | trim;
  ($q | quotes | typed) as $qn |
  def key_re: $key | gsub("(?<c>[.*+?^${}()|\\[\\]\\\\/-])"; "\\\(.c)");
  def names_key: test("(^|[^A-Za-z0-9._-])" + key_re + "($|[^A-Za-z0-9_-])");
  # An "approved under KEY": the yes is a pane answer of KEY, or words that label it ("KEY: …") or name it as a tracker
  # key (given); or it answers a message with a line "KEY: …?", the question on that same line (asked).
  # shortcut: any label that asks counts (Note: ok?), a list of the asked keys would tell; upgrade if one is misused.
  def tagged: "(^|\n)(?:[\\s>*_`#+-]|[0-9]+[.)]\\s)*" + . + "[*_`]*:(?=$|[\\s*_`])";
  def given: if startswith("Approval pane answer for ") then startswith("Approval pane answer for \($key): ")
    else test(key_re | tagged) or (($key | test("^[A-Z][A-Z0-9_]+-[0-9]+$")) and names_key) end;
  def asked: test((key_re | tagged) + "[^\n]*(?:\\?(?!\\w)|？)");   # ?x=1 in a link asks nothing
  # A click in the coordinator pane: the prompt this plugin submits, and nothing else it might submit.
  def pane($o): $o.kind == "plugin" and $o.name == "session-orchestration";
  # A run (the transcript'"'"'s start, or a SessionStart startup or resume row) has no reply yet: its prompt so far may
  # be the command line'"'"'s (claude "…", claude --resume ID "…"), which no row tells from a typed one, so it isn'"'"'t typed.
  # Not a compact: it writes SessionStart:compact rows and a hook_additional_context row named plain "SessionStart".
  def run_start($e): $e.type == "attachment" and ($e.attachment.hookName? | . == "SessionStart:startup" or . == "SessionStart:resume");
  [foreach inputs as $e ({turn: "", asks: {}, start: true};
     ($e | if .type == "user" and (.origin.kind == "human" or pane(.origin)) then
             [.origin, (.message.content | if type == "string" then . else ([.[]? | .text? // empty] | join(" ")) end | typed)]
           elif .type == "attachment" and .attachment.type == "queued_command" and (.attachment.origin.kind == "human" or pane(.attachment.origin)) then
             [.attachment.origin, (.attachment.prompt | tostring | typed)]
           else [null, null] end
         # A row of reminders only is no message: it neither matches nor ends the turn a real answer answers.
         | if .[1] == "" then [null, null] else . end
         | if pane(.[0]) and (.[1] | startswith("Approval pane answer for ") | not) then [null, null] else . end) as [$o, $text]
     # The message a typed message answers: the assistant text of the turn just before it. A pane answer
     # carries its own question, so it answers nothing before it.
     # Held answers the pane sent as one prompt: each "Approval pane answer for " line is a message of its own.
     | if $text != null and .start and (pane($o) | not) then .turn = "" | .cands = []
       elif $text != null then (if pane($o) then "" else .turn end) as $answered
       | .cands = [(if pane($o) then [$text | splits("\n")] as $ls | range($ls | length) | select($ls[.] | startswith("Approval pane answer for "))
                      | {text: $ls[.], c: ($ls[. + 1] // "" | clicked_at), row: "\($e.uuid // $e.timestamp)#\(.)"} else {text: $text, c: null} end)
                   | . + {answered: $answered, ts: $e.timestamp}] | .turn = ""
       # Another prompt from the pane (the Ask button of an item) ends the turn too: a later answer answers
       # what follows it. A slash command it ran is no prompt: the turn before it stays the one a typed answer
       # answers (the isMeta "named this session" reminder of the /rename name_session runs at turn end; the
       # <command-name> row and isMeta caveat of /reload-plugins).
       elif ($e.type == "user" and ($e.origin.kind == "peer" or (pane($e.origin) and $e.isMeta != true and
              ($e.message.content | if type == "string" then . else ([.[]? | .text? // empty] | join(" ")) end
               | test("^\\s*<command-name>") | not)))) or
            ($e.type == "attachment" and $e.attachment.type == "queued_command" and pane($e.attachment.origin)) then .turn = "" | .cands = []
       elif run_start($e) then .start = true | .cands = []
       # A turn a background-task notification starts asks its own question: once it writes text, that text replaces
       # the turn before it; with none, a typed answer still answers the question before the notification. One taken
       # mid-turn is a queued_command attachment (commandMode task-notification, not always an origin).
       elif ($e.type == "user" and $e.origin.kind? == "task-notification") or ($e.type == "attachment"
              and $e.attachment.type == "queued_command" and $e.attachment.commandMode? == "task-notification")
         then .fresh = true | .cands = []
       elif $e.type == "assistant" and $e.isSidechain != true then
         # An API error row (isApiErrorMessage, e.g. the computer slept mid-response) is no question of its own.
         [if $e.isApiErrorMessage == true then empty else $e.message.content[]? | select(.type == "text") | .text | select(. != "") end] as $t
         | (if .fresh == true and ($t | length) > 0 then .turn = "" | .fresh = false else . end)
         | .turn = ([.turn, $t[]] | map(select(. != "")) | join("\n")) | .start = false
         | reduce ($e.message.content[]? | select(.type == "tool_use" and .name == "AskUserQuestion") | .id) as $i (.; .asks[$i] = true)
         | .cands = []
       # A question-box answer: each question (with its header) is the message its answer (the clicked
       # label or "Other" text) answers. A note the user added to the answer goes into the output.
       elif $e.type == "user" and (.asks as $a | any($e.message.content[]?; $a[.tool_use_id? // ""] == true)) then
         ($e.toolUseResult | objects // {}) as $r
         | .cands = [$r.answers | objects | to_entries[] | .key as $qn
                     | {text: (.value | tostring), ts: $e.timestamp, question: $qn,
                        answered: ([first($r.questions[]? | select(.question == $qn) | .header // empty), $qn] | join(": ")),
                        note: ($r.annotations[$qn]?.notes? // "")}]
       else .cands = [] end;
     .cands[]
     | select(.text | contains("<pasted_content") | not)
     | ([(.ts | sub("\\.[0-9]+Z$"; "Z") | fromdate), (.c // 1e18)] | min) as $at
     | select($at >= ($ref - $maxage) and $at >= $nb)
     | select((.text | quotes | trim) == $qn)
     | (if (.note // "") != "" then ", with the user'"'"'s note: \(.note | gsub("\\s+"; " "))" else "" end
        + if $rowid and .row != null then "\nrow: \(.row)" else "" end) as $note
     | if .text | if $under then given else names_key end then "verified\($note)"
       elif if $under then .question // .answered | asked else .answered | names_key end then "verified, answering: \(.answered | gsub("\\s+"; " ") | .[-300:])\($note)"
       else empty end)] | last // empty' "$1"; }
# A successor coordinator (its first prompt `You succeed "NAME" (ID8)`, from its predecessor's own swarm
# --successor or start_session call) relays what the user told the coordinator it took over from: that one's
# transcript counts too, back along the chain, while it was written to within the quote's age window. Each must have
# been interactive (no bg turn) and gone by NAME (lib.sh chain_transcripts). A rejection says why the chain stopped.
r= stop=
# A successor call through the project's status-names wrapper counts too (the adapter at the source cwd).
a=$(adapter_path "$cwd" 2>/dev/null) || a=; names=; [ -z "$a" ] || names=$("$a" status-names 2>/dev/null) || names=
# The break leaves the chain unread: its next echo hits a closed pipe, which is no error here.
while IFS= read -r t; do
  case $t in "stop: "*) stop="; the predecessor chain stopped: ${t#stop: }"; continue ;; esac
  # Only a session transcript beside the source's: no other line is ever read as one.
  [[ ${t%/*} == "${f%/*}" && ${t##*/} =~ ^$uuid\.jsonl$ ]] || continue
  r=$(matches "$t"); [ -z "$r" ] || break
done < <(chain_transcripts "$f" $(( ($(date +%s) - ref + max_age_h * 3600) / 60 + 1 )) "$names" 2>/dev/null)
[ "$key" = "$fullkey" ] || short=" (short for $fullkey)"
[ -n "$r" ] || [ "$under" = false ] || reject "no recent yes given under $key${short:-}: that is its own pane answer, or a typed or question-box yes to a line \"$key: …?\" (its label, then the question)$stop"
[ -n "$r" ] || reject "no recent message typed by the user, question-box answer or pane click matches the whole quote and names $key${short:-} in it or in the message it answers$stop"
echo "$r"
# A command this session also handed the user for this task (hand_command) is still runnable from the pane: doing the
# approved action and pressing Run would do it twice. Name each, with how to withdraw it.
[ -z "${CLAUDE_CODE_SESSION_ID:-}" ] || for c in "$HOME/.cache/session-status/commands/"*.json; do
  [ -f "$c" ] || continue
  jq -r --arg s "$CLAUDE_CODE_SESSION_ID" --arg k "$fullkey" 'select(.session == $s and .key == $k)
    | "you also handed the user this command for \($k): \(.command)\nif the approved action is the same, withdraw it before you act: hand_command with this key and command and withdraw: true"' "$c" 2>/dev/null
done
exit 0
