#!/usr/bin/env bash
# PostToolUse (every tool), UserPromptSubmit and SessionStart (compact): asks a session to hand off before it
# compacts. ctx = input + cache read + cache write of the last assistant line with usage in the transcript's tail
# (its last 256K, else its last 300 lines).
# - Kind, from the first user prompt: a `Chunk: KEY/N` line (lib.sh chunk_of) is a chunk, `Act as a coordinator` or `You succeed "NAME" (ID8)` a
#   coordinator, `Coordinate KEY` a sub-coordinator (lib.sh sub_key: KEY's own coordinator; handoff.at.coordinator,
#   the self-handover with its handoff in KEY-coordinator.md; never turned coordinator), `Session task: KEY review` a review (no messages), `Session task: retro run, scope S, section group G` a section (key retro-S-G, handoff.at.task, its own
#   mark text: cut the section short, no handover), else a task (its `Session task: KEY` line names
#   it, else a `Work on KEY`, `Task KEY (KIND)` or `Task KEY:` start (lib.sh first_key), or a bare `KEY:` one in a coordinated project (an adapter or
#   key_pattern), else a `Work on NAME`, `Task NAME (KIND)` or `Task NAME:` start naming its own -n name (a tracker-less project: keyed by NAME), else, in a coordinated project, by its given name (lib.sh given_name and
#   name_kind: the app's `Handoff from your predecessor`, a free-text brief; the coordinator's name makes a coordinator,
#   KEY-coordinator a sub, any other a task keyed by the whole name, N `named` in .kind); a session with none isn't coordinated: no messages. Either
#   takes the key of a later `Session task: KEY` line in its tail at its name_session call). A task
#   or review whose tail matches lib.sh's coord_re (swarm's coordinator test; a keyed task or a review:
#   coord_pane_re, its open_pane branch alone) is a coordinator from then on;
#   one without messages tests this call's own stdin instead, so it never reads the transcript.
# - Chunk and task texts end with the self-handover (swarm session handover --self), coordinator or not; they message
#   the coordinator only when it fails or makes no progress. In a coordinator-app session (grants.sh app_hosted) every
#   text names no handover command and none says to stop: the app hands over (interfaces/app.md, Handover), and until
#   it asks the session goes on, with its handoff written and nothing about handovers, successors/predecessors or its
#   context limit in chat (unless a handover failed or needs the user). A
#   coordinator whose app writes its handover note (SO_APP_NOTE=1) gets no text at all.
# - Window: lib.sh compact_window (env, the project's settings, the user's, else the expected one:
#   handoff.models.MODEL.window, else compact.window), each settings file's modelSettings.MODEL.autoCompactWindow
#   before its top-level one.
#   ceiling = window - 33000; hard = min(at + handoff.hard_after, ceiling - handoff.stop_room);
#   at = min(handoff.at.KIND, hard - 10000). handoff.at.KIND = 0: off. A window <= 0 ("auto" too) is unknown (no clamp); one with
#   ceiling - stop_room < 20000 gets at = 60% and hard = 80% of the ceiling (of the window when ceiling <= 0).
# - Per model: handoff.models.MODEL.{KIND,hard_after,window} (lib.sh config) override handoff.at.KIND,
#   handoff.hard_after and compact.window, MODEL the last main-thread reply's model (none yet: the defaults); a firing
#   whose tail names another model (the first reply, a /model switch, a resume on another model) re-marks.
# - Past at: one additionalContext (reach the stop point, write the handoff, hand over by itself (a coordinator: start its successor));
#   past hard: one more (stop now). A window other than compact.window, or one no setting gives (config), adds one
#   line to the first one; so does a handoff.at.KIND lowered by the hard - 10000 cap (both values, the window that lifts it).
# - SessionStart after a compaction, a (sub)coordinator: at each one, re-invoke the skill, re-read the Start context and
#   the plugin docs it had read (below).
# - A coordinator that ran swarm coord successor (.succ, which swarm writes) or was renamed NAME-prev-K: past at or hard,
#   finish that handover and start no second successor; after a compaction, run no Start again (handover_state).
# - SessionStart after a compaction, chunk sessions only: write the handoff from what's on disk and stop. A
#   compaction or resume also clears the stamps (a resume may bring another window: the thresholds too, and the
#   compacted-mid-chunk stamp).
# - The reply card (reply-card.txt, {dir} the skill's folder): how to answer a message without the skill. Once per
#   session, again after a compaction, never a coordinator's. A keyed task, a chunk or a review gets it at its first
#   firing after .kind is written (a first prompt only writes it, detached: below), a first prompt with a
#   `Session task: KEY` line at once (it may end before .kind lands); any other session at its first message (.msg, which the module's session.receive hook writes, mid-turn
#   too). It rides on the firing's other text, if any.
# - A peer message holding relayed approvals: says, before anything else, whether each verifies (below).
# Subagents' tool calls (agent_id set) are skipped: they carry the parent's transcript.
# Stamps: ${XDG_CACHE_HOME:-~/.cache}/session-status/handoff-<sid>.<level>; .kind caches the kind, thresholds and the
# model they are for, .ctx a coordinator's last ctx (reply-due.sh's handover note check; a compaction clears it).
# ponytail: thresholds cached per session and model; a config change reaches the next session or model switch.
# Self-test: bash context-watch.test.sh
here=$(cd "$(dirname "$0")" && pwd); input=$(cat)
{ read -r sid; read -r tp; read -r ev; read -r cwd; read -r src; read -r agent; } < <(jq -r '.session_id // "", .transcript_path // "",
  .hook_event_name // "", .cwd // "", .source // "", .agent_id // ""' <<<"$input" 2>/dev/null)
# a new session's transcript doesn't exist yet at its first prompt (Claude Code writes it after UserPromptSubmit): that
# prompt still classifies, detached, once the file holds it (below)
[[ ${sid:-} =~ ^[A-Za-z0-9_-]+$ ]] && { [ -f "${tp:-}" ] || { [ -n "${tp:-}" ] && [ "$ev" = UserPromptSubmit ]; }; } &&
  [ -z "${agent:-}" ] || exit 0
d=${XDG_CACHE_HOME:-$HOME/.cache}/session-status; s=$d/handoff-$sid
[ -f "$tp" ] || [ -n "${CW_DETACHED:-}" ] || [ ! -f "$s.kind" ] || exit 0
emit() { jq -nc --arg e "$ev" --arg m "$1" '{hookSpecificOutput: {hookEventName: $e, additionalContext: $m}}'; }
# A relayed approval (relaying.md's block) in a peer message: each block checked now (verify-approval.sh; the sender
# is the from-name of the tag it came in). Keys tried in turn, the first that verifies wins: the Action's own, as
# approved-action.sh takes it (its "(<this session's name or task key>, approved under KEY)", else a tracker key, else
# its "(<this session's name>)", else REPO#N),
# then worker.md's manual-check key: the session's task key, then its name. One line each: `relay verified: ACTION`
# (then what the script adds) or `relay rejected: REASON (ACTION)`, the first key's reason.
# Inline: hooks.json gives UserPromptSubmit 60 s; any other prompt pays one string test. The reply card waits for the
# next firing.
if [ -z "${CW_DETACHED:-}" ] && [ "$ev" = UserPromptSubmit ] && [ -f "$tp" ] && [[ $input == *'<cross-session-message from='*'APPROVAL relayed from the user'* ]]; then
  me=$(grep -F '"agent-name"' "$tp" 2>/dev/null | jq -r 'select(.type == "agent-name") | .agentName // empty' 2>/dev/null | tail -1) out=
  # The task key: a task's or chunk's in .kind; else (keyless or `named` there, or no .kind yet) the name a task's first line
  # starts with `Work on X`, `Session task: X` or `Task X (KIND)`, in a tracker-less project too (a `Task X:` one only
  # as its name, which $me tries). Not another kind's (a sub-coordinator's KEY is its big task's, not its own).
  tk= tn=; ck=task; [ ! -f "$s.kind" ] || read -r ck tk tn _ < "$s.kind"
  case $ck in task|chunk) ;; *) tk=- ;; esac
  if [ "$ck" = task ] && { [ -z "$tk" ] || [ "$tk" = - ] || [ "$tn" = named ]; }; then
    fp=$(cd "${cwd:-.}" 2>/dev/null; . "$here/../lib.sh" >/dev/null 2>&1 && first_prompt "$tp" 50); l=$(grep -m1 . <<<"$fp")
    [ "$tn" = named ] || tk=; [[ ! $l =~ ^[[:space:]]*([Ww]ork\ on|Session\ task:)\ +([A-Za-z0-9]([A-Za-z0-9._-]*[A-Za-z0-9_-])?) &&
            ! $l =~ ^[[:space:]]*(Task)\ +([A-Za-z0-9][A-Za-z0-9._-]*)\ +\( ]] || { tk=${BASH_REMATCH[2]}; fp=; }
    # else the one a `Task key: KEY` line of that prompt names (a Desktop start under a readable title, #734)
    [ -z "$fp" ] || { l=$(. "$here/../lib.sh" >/dev/null 2>&1; brief_key "$fp"); tk=${l:-$tk}; }
  fi
  [ "$tk" != - ] || tk=
  while IFS= read -r b; do
    { read -r from; read -r bsid; read -r scwd; read -r a; } < <(jq -r '.from, .sid, .scwd, .action' <<<"$b")
    k=$(grep -oE '[A-Z][A-Z0-9_]+-[0-9]+' <<<"$a" | head -1)
    if [[ $a =~ \(([A-Za-z0-9][^(),]*)(,[[:space:]]*approved[[:space:]]+under[[:space:]]+([A-Za-z0-9][A-Za-z0-9._-]*))?\)[[:space:]]*\.?[[:space:]]*$ ]] &&
       [[ ${BASH_REMATCH[1]} == "$me" || -n ${BASH_REMATCH[3]} && ${BASH_REMATCH[1]} == "$tk" ]] && { [ -z "$k" ] || [ -n "${BASH_REMATCH[3]}" ]; }; then k=${BASH_REMATCH[3]:-$me}; fi
    [ -n "$k" ] || [[ ! $a =~ ([A-Za-z0-9._-]+#[0-9]+) ]] || k=${BASH_REMATCH[1]}
    v= seen=
    for key in "$k" "$tk" "$me"; do
      [ -n "$key" ] && [[ $seen != *$'\n'"$key"$'\n'* ]] || continue; seen+=$'\n'$key$'\n'
      w=$(cd "$cwd" 2>/dev/null && jq -r .quote <<<"$b" |
          bash "$here/../skills/orchestrating-sessions/verify-approval.sh" "$bsid" "$scwd" "$from" "$key" "$a")
      v=${v:-$w}; [[ $w != verified* ]] || { v=$w; break; }
    done
    # what the script adds (answering:, the user's note, a handed command to withdraw) is the worker's to judge
    if [[ $v == verified* ]]; then out+="relay verified: $a${v#verified}"$'\n'
    else v=${v:-verify-approval.sh failed}; out+="relay rejected: ${v#rejected: } ($a)"$'\n'; fi
  done < <(jq -c '.prompt // "" | [scan("<cross-session-message ([^>]*)>([\\s\\S]*?)</cross-session-message>")][]
    | (.[0] | capture("from-name=\"(?<n>[^\"]*)\"").n // "") as $n
    | .[1] | [scan("APPROVAL relayed from the user\\nQuote: ([\\s\\S]*?)\\nAction: ([^\\n]*)\\nSource: ((?:local_)?[0-9a-f-]{36}) ([^\\n]+)")][]
    | {from: $n, quote: .[0], action: .[1], sid: .[2], scwd: .[3]}' <<<"$input" 2>/dev/null)
  [ -z "$out" ] || { emit "${out%$'\n'}"; exit 0; }
fi
# handover_state: a (sub)coordinator's handover in $ho: `over` (renamed NAME-prev-K, or `swarm coord successor done`
# ran), `begun` (`swarm coord successor` started one, or printed the call or command that does), else empty.
# .succ: "NAME begun|done|back", written by swarm; back: it ran swarm coord start since, so it coordinates again, even
# under a -prev-K name.
handover_state() {
  local me; ho=
  [ ! -f "$s.succ" ] || read -r _ ho < "$s.succ"
  case $ho in done) ho=over ;; back) ho=; return ;; esac
  me=$(grep -F '"agent-name"' "$tp" 2>/dev/null | jq -r 'select(.type == "agent-name") | .agentName // empty' 2>/dev/null | tail -1)
  [[ ! $me =~ -prev-[0-9]+$ ]] || ho=over
}
claim() { (set -C; : > "$1") 2>/dev/null; }   # atomic: parallel tool calls fire the hook at once
# Classifying (no .kind yet: a session's first prompt, or a resume) takes ~40 processes: 5-18 s on a loaded machine,
# past the 5 s kill, which left no .kind, so every prompt redid it. A resume and a first prompt classify in a detached
# copy (its own process group, one at a time: .classifying) and return at once; a firing while it runs skips (its
# .kind serves the next one, and a card due now goes out then; a first `Session task:` prompt's goes out at once). Other firings without .kind classify inline.
detach() {
  mkdir -p "$d"; rm -f "$s.classifying"; claim "$s.classifying" || return 0
  (set -m; CW_DETACHED=1 bash "$0" <<<"$input" >/dev/null 2>&1 &)
}
# prompted: the transcript holds a user row that is no meta row and no slash or `!` command row (lib.sh first_prompt's cmd)
prompted() { grep -F '"type":"user"' "$tp" 2>/dev/null | grep -vF '"isMeta":true' |
  grep -vqE '"content":"<(command-(name|message)|local-command-[a-z]+|bash-(input|stdout|stderr))>'; }
# a .kind classified from command rows alone (.cmdfirst: a /model, a skill's tool calls) is redone at the next prompt (#353)
[ -n "${CW_DETACHED:-}" ] || [ "$ev" != UserPromptSubmit ] || [ ! -f "$s.cmdfirst" ] || rm -f "$s.kind" "$s.cmdfirst"
if [ -n "${CW_DETACHED:-}" ]; then trap 'rm -f "$s.classifying"' EXIT
  # a first prompt that came before its transcript, or its row: wait (up to 20 s) for the file to hold it; a /model
  # typed first is in it before this prompt's row
  i=0; while ! prompted && (( i < 40 )); do sleep 0.5; i=$((i + 1)); done
  [ -f "$tp" ] || exit 0
elif [ "$ev" = SessionStart ]; then
  rm -f "$s.soft" "$s.hard" "$s.noted" "$s.ctx" "$s.start"; [ "$src" = compact ] || { rm -f "$s.kind" "$s.compact" "$s.cmdfirst"; detach; exit 0; }
  # (the docs doc-inject.sh and approved-action.sh send once per context go again: .postdoc, .relaydoc, .panedoc, .relayingdoc)
  rm -f "$s.card" "$s.postdoc" "$s.relaydoc" "$s.panedoc" "$s.relayingdoc"; [ -e "$s.compact" ] && exit 0
elif [ ! -f "$s.kind" ]; then
  [ -z "$(find "$s.classifying" -mmin -1 2>/dev/null)" ] || exit 0   # one running (a minute: it died)
  [ "$ev" != UserPromptSubmit ] || { detach
    # a first prompt with a keyed `Session task:` line (no coordinator, no retro section) gets its card now: a session
    # that ends before the detached .kind lands has no later firing to carry it
    p=$(jq -r '.prompt // ""' <<<"$input" 2>/dev/null)
    # (a slash command isn't one: first_prompt skips it)
    if [[ $p != /* ]] && ! prompted && grep -qE '^Session task: [A-Za-z0-9]' <<<"$p" &&
      ! grep -qE '^(([Pp]lease,?[[:space:]]+)?[Aa]ct as a coordinator|You succeed "[A-Za-z0-9._-]+" \([0-9a-f]{8}\)|Session task: retro run, scope [a-z]+, section group [a-z0-9_-]+)' <<<"$p" && claim "$s.card"; then
      card=$(cat "$here/reply-card.txt") && emit "${card//'{dir}'/"${here%/hooks}/skills/orchestrating-sessions"}"
    fi; exit 0; }
fi
# .kind: "KIND KEY N AT HARD MODEL NOTE" (MODEL - when no reply named one yet); a task's has coord_re on a second line,
# so no call sources lib.sh (13 ms). The other readers take only its first words.
cached=1 re= model= chg=
if [ -f "$s.kind" ] && { read -r kind key n at hard model note && case $kind in task|review) read -r re ;; esac; } < "$s.kind"; then :
else
  cd "${cwd:-.}" 2>/dev/null; . "$here/../lib.sh"
  first=$(first_prompt "$tp" 50)
  # no prompt yet: decide later; once past 50 lines, look further once (first_prompt stops at the first) and cache
  # what it finds, keyless when nothing
  [ -n "$first" ] || [ -z "$(sed -n '51{p;q;}' "$tp")" ] || first=$(first_prompt "$tp")
  [ -n "$first" ] || [ -n "$(sed -n '51{p;q;}' "$tp")" ] || exit 0
  cached=
  rm -f "$s.cmdfirst"; [[ ! $first =~ ^\<(command-(name|message)|local-command-[a-z]+|bash-(input|stdout|stderr))\> ]] || { mkdir -p "$d"; : > "$s.cmdfirst"; }
  # ponytail: the adapter at the session's cwd (the project root as a rule); a subfolder session misses its status-names
  a=$(adapter_path . 2>/dev/null)
  classify "$first" "$tp" "$a"   # lib.sh: sets kind, key and n
  # a keyed task or a review runs swarm coord start or status watch only to test or measure it: only open_pane counts
  case "$kind $key" in 'task -') [ -z "$a" ] || names=$("$a" status-names 2>/dev/null); re=$(coord_re "${names:-}") ;;
    task*|review*) re=$(coord_pane_re) ;; esac
fi
thresholds() {   # at, hard and note for $kind and $model, cached
  declare -F config >/dev/null || { cd "${cwd:-.}" 2>/dev/null; . "$here/../lib.sh"; }
  [ -n "$coord_memo" ] || coord_memo=$(coord_json 2>/dev/null)   # one merge for every config read, not one each
  local k=${kind#sub} mk=${model:--} ak ek; [ "$k" != section ] || k=task   # a section marks where a task does
  # the canonical id handoff.models and modelSettings key by: no [1m], no date suffix
  mk=${mk%\[1m\]}; [[ ! $mk =~ ^(.+)-[0-9]{8}$ ]] || mk=${BASH_REMATCH[1]}
  ak=handoff.models.$mk.$k; at=$(config "$ak" 2>/dev/null); [ -n "$at" ] || { ak=handoff.at.$k; at=$(config "$ak" 2>/dev/null); }
  after=$(config "handoff.models.$mk.hard_after" 2>/dev/null); [ -n "$after" ] || after=$(config handoff.hard_after 2>/dev/null)
  ek=handoff.models.$mk.window; expect=$(config "$ek" 2>/dev/null); [ -n "$expect" ] || { ek=compact.window; expect=$(config $ek 2>/dev/null); }
  room=$(config handoff.stop_room 2>/dev/null)
  read -r w from < <(compact_window "${CLAUDE_PROJECT_DIR:-$cwd}" "$mk")   # project settings live at its root, not a subfolder
  [ "$from" != config ] || w=$expect   # nothing set it: the model's expected window, not compact.window's
  hard=$(( at + after )); small= byw=
  # a window <= 0 is unknown: config's at and hard; one too small for the stop room: 60% and 80% of the ceiling (of
  # the window when there's no ceiling: it compacts at once anyway)
  if (( w > 0 && w - 33000 - room < 20000 )); then
    small=$(( w > 33000 ? w - 33000 : w )); hard=$(( small * 8 / 10 )); (( at > 0 )) && at=$(( small * 6 / 10 ))
  elif (( w > 0 && w - 33000 - room < hard )); then hard=$(( w - 33000 - room )) byw=1
  fi
  local want=$at capped=
  local lift="a window (autoCompactWindow) of $(( want + 10000 + room + 33000 )) or more lifts the cap."
  [ "$mk" = - ] || lift="a window of $(( want + 10000 + room + 33000 )) or more (autoCompactWindow, or modelSettings.$mk.autoCompactWindow for this model only) lifts the cap."
  (( at > 0 && hard - 10000 < at && !small )) && at=$(( hard - 10000 )) && [ -n "$byw" ] && (( after >= 10000 )) && capped="$ak $want is lowered to $at here: the hard stop is capped at window - 33000 - handoff.stop_room ($hard), the mark 10000 under it; $lift"
  note=; [ "$w" = "$expect" ] || note="This session's window is $w from $from; expected $expect."
  (( w > 0 )) || [ "$from" = config ] || note="This session's window is unknown (0 or \"auto\" from $from: its model's own): these marks aren't clamped to it."
  # config = nothing set it: the real window is the model's own (1M on a 1M model), so the marks are a guess
  [ "$from" != config ] || note="No autoCompactWindow found in env, project or user settings: these marks assume $ek $w, but this session compacts at its model's own window (a 1M model's is 1M). Set autoCompactWindow in Claude Code settings (setting-up-coordination)."
  [ -z "$small" ] || note="${note:+$note }It is too small for handoff.stop_room: hand off at 60% of the $small before compaction, stop at 80%."
  [ -z "$capped" ] || note="${note:+$note }$capped"
  mkdir -p "$d" && printf '%s %s %s %s %s %s %s\n%s' "$kind" "$key" "${n:--}" "$at" "$hard" "${model:--}" "$note" "${re:+$re
}" > "$s.kind.$$" && mv -f "$s.kind.$$" "$s.kind"   # whole or not at all: a writer may be killed
}
if [ -z "$cached" ]; then
  if [ "$kind" = review ] || { [ "$kind" = task ] && [ "$key" = - ]; }; then
    at=0 hard=0 note=; mkdir -p "$d" && printf '%s - - 0 0 -\n%s\n' "$kind" "$re" > "$s.kind.$$" && mv -f "$s.kind.$$" "$s.kind"
  else thresholds; fi
fi
[ -z "${CW_DETACHED:-}" ] || exit 0   # the detached copy only writes .kind
# The card goes out with this firing's other text (say), else on exit; a prompt that is a message counts as one.
card=
# a retro section sends nothing unasked: like a keyless task, its card waits for a message
if [ "$kind" != coordinator ] && [ ! -e "$s.card" ] && { { [ "$kind $key" != 'task -' ] && [ "$kind" != section ]; } || [ -e "$s.msg" ] ||
  [[ $ev = UserPromptSubmit && $input == *'<cross-session-message from='* ]]; } && claim "$s.card"; then
  card=$(cat "$here/reply-card.txt") && card=${card//'{dir}'/"${here%/hooks}/skills/orchestrating-sessions"}
  trap '[ -z "$card" ] || emit "$card"' EXIT
fi
# shortcut: a coordinator whose first prompt isn't `Act as a coordinator` is a keyless task until its first status
# run, so a message before that gets it the card; tell it by the first prompt if retro.py loads shows coordinator cards.
# A (sub)coordinator's compaction drops its Start context and every doc it read; only the skill stays, cut at 20,000
# chars, and not past a restart: a pointer back to all three, at each compaction (here, so handoff.at.coordinator 0
# gets it too). The docs: its Reads of plugin docs since the last boundary, else before it (this compaction's may be
# written already). grep first: a 50 MB transcript takes ~50 ms.
if [ "$ev" = SessionStart ] && [[ $kind == coordinator || $kind == subcoordinator ]]; then
  docs=$(grep -oE '"subtype":"compact_boundary"|"name":"Read","input":\{"file_path":"[^"]*/(skills/orchestrating-sessions|features)/[^"/]+\.md"' "$tp" 2>/dev/null |
    awk '/compact_boundary/ { p = c; c = ""; delete seen; next }
      { sub(/.*"file_path":"/, ""); sub(/"$/, ""); if ($0 !~ /\/SKILL\.md$/ && !seen[$0]++) c = c (c == "" ? "" : ", ") $0 }
      END { print (c != "" ? c : p) }')
  st="Read $d/start-$sid.md (your Start context)"
  [ -f "$d/start-$sid.md" ] || st="run the status command with \`--start\` as a background Bash command and Read the memory files, as the skill's Start step 1 says (your Start context's file is gone)"
  [ "$kind" != subcoordinator ] || st="Read ${here%/hooks}/skills/orchestrating-sessions/subcoordinator.md whole and the \`## Handoff\` in $key-coordinator.md in the replies folder (the skill's Start isn't yours: no --start)"
  handover_state; hd=${here%/hooks}/skills/orchestrating-sessions/handover.md
  if [ "$ho" = over ]; then
    if [ "$kind" = subcoordinator ]; then fw="act on nothing that still reaches you, and end your turn."
    else fw="Read $hd for what is left of the handover (forwarding to the inbox a message that still reaches you, your \`-prev-K\` rename), do only that and end your turn. Only if your \`coord await started\` said no session took over, do what it said."; fi
    emit "${card:+$card

}You were compacted after handing over: another session is the coordinator now. Don't act as one: run no Start (no \`--start\`), arm no watcher, open no pane; $fw"
    card=; exit 0
  fi
  begun=
  if [ "$ho" = begun ]; then
    begun="You had run \`swarm coord successor\`: unless that handover was called off, run no Start and start no second successor, only Read $hd and finish what is left of its steps. If it was called off: "
    [ "$kind" = subcoordinator ] || st="run \`swarm coord start\` as a background Bash command and Read the memory files, as the skill's Start step 1 says (it also ends that handover)"
  fi
  . "$here/grants.sh"; app=; ! app_hosted || app=" In chat, don't mention the compaction, the handover, a successor or predecessor, or your context limit: say only what is done, blocked or waits on the user (report a handover only if it failed or needs the user)."
  emit "${card:+$card

}${begun}You were compacted: your Start context and the docs you read are gone, and the skill may be cut. Before anything else, in one batch: invoke the session-orchestration:orchestrating-sessions skill again; $st${docs:+; and Read the plugin docs you had read: $docs}.$app"
  card=; exit 0
fi
[ ! -e "$s.hard" ] || exit 0   # past the hard stop: told to stop, nothing more (but a card still due)
# A task or review without messages (no key, a review, handoff.at.task=0) only waits to turn coordinator: its own
# tool call (stdin, coord_re's tool_name branch) decides, without the tail, grep and jq (~39 ms on a 45 MB transcript).
# A keyless or `named` task's name_session call (a session that learned its key mid-run, worker.md) re-reads the tail for
# its last `Session task: KEY` line: found, it's that task from then on. Every other such call costs one regex test more.
rekey() {
  local c k
  [[ $input =~ \"tool_name\":\"mcp__session-orchestration__name_session\" ]] &&
    c=$(tail -c 262144 "$tp" | grep 'Session task: ' | jq -r 'if .type=="assistant" then .message.content[]? | select(.type=="text")
      | .text elif .type=="user" and (.message.content|type)=="string" then .message.content else empty end' 2>/dev/null |
      grep -oE '^Session task: [A-Za-z0-9_.-]+( review([^a-z]|$))?' | tail -1) &&   # its own text and messages, as marks_of
    [[ $c != *' review'* ]] || return 1
  k=${c#*Session task: }; while [[ $k == *. ]]; do k=${k%.}; done; [ -n "$k" ] || return 1
  key=$k n=-; rm -f "$s.cmdfirst"
  declare -F coord_pane_re >/dev/null || { cd "${cwd:-.}" 2>/dev/null; . "$here/../lib.sh"; }; re=$(coord_pane_re)   # keyed now
}
coord_hit() {
  [ -n "$re" ] && [[ $input =~ $re ]] || return 1
  local t cmd a names=
  { IFS= read -r t; cmd=$(cat); } < <(jq -r '(.tool_name // ""), (.tool_input.command // "")' <<<"$input" 2>/dev/null)
  [ "$t" != mcp__session-orchestration__open_pane ] || return 0
  [ "$t" = Bash ] && [ -n "$cmd" ] || return 1
  declare -F coord_cmd >/dev/null || { cd "${cwd:-.}" 2>/dev/null; . "$here/../lib.sh"; }
  a=$(adapter_path . 2>/dev/null); [ -z "$a" ] || names=$("$a" status-names 2>/dev/null)
  coord_cmd "$cmd" "$names"
}
if (( at <= 0 )); then
  case $kind in task|review) ;; *) exit 0 ;; esac
  if coord_hit; then kind=coordinator key=- n= re= card=; rm -f "$s.soft" "$s.cmdfirst"
  elif { [ "$kind $key" = 'task -' ] || [ "$kind $n" = 'task named' ]; } && rekey; then :
  else exit 0
  fi
  thresholds; (( at > 0 )) || exit 0
elif [ "$kind $n" = 'task named' ] && rekey; then thresholds
fi

say() {
  [ -e "$s.noted" ] || { [ -z "$note" ] || set -- "$1 $note"; touch "$s.noted"; }
  emit "${card:+$card

}$1"; card=
}
texts() {   # where the handoff goes, the -prev-K rename, whom to tell, and (chunk and task) the self-handover
  printf -v ss %q "${here%/hooks}/skills/orchestrating-sessions/swarm"
  # The exceptions come first: a coordinator's --escalate is refused once --self has superseded the session.
  local hs=" Then, unless this handoff makes no progress on the one your first prompt's \`Supersedes:\` continued$([ "$kind" != chunk ] || echo " or you are past 2× your brief's est"), hand yourself over: \`$ss session handover --self -- '<next step>'\` (the plugin's own continuation of this task, which a brief's \"start no session\" allows: worker.md, Work a message gives you), and do what it prints (rename yourself, end your turn); the coordinator needs no message. In those cases, or when that command fails, don't hand over: message it \"handoff ready: $key$([ "$kind" != chunk ] || echo " c$n")\" with why (it decides whether to escalate)."
  # A handoff naming only files and lines makes the successor re-read them, up to the mark again with nothing edited.
  # Conditional: the hook can't tell a task that changes nothing (research, a plan awaiting sign-off). Indented: the handoff files are parsed by their `## ` lines.
  edits=; case $kind in chunk|task) edits=" If your task changes files and you have edited none yet, write the edits you decided on into it as text (per file, the text to replace and the new text, indented so no line of it starts with \`## \`): your successor applies them instead of re-reading what you read." ;; esac
  case $kind in
    chunk) where="\`## c$n: handoff ${sid:0:8}\` (your session id's first 8 characters) appended to $key-build.md in the replies folder"
           tell=$hs ;;
    subcoordinator) where="\`## Handoff\` in $key-coordinator.md in the replies folder, with the status report at its top brought up to date"; tell=$hs ;;
    task) where="\`## Handoff\` in your replies file, with the status report at its top brought up to date (older handoffs and drafts move to $key-archive.md: worker.md, Replying)"; tell=$hs ;;
    *) where="coordinator-handover.md in the replies folder, the handover file: overwrite it with the state in no file, as ${here%/hooks}/skills/orchestrating-sessions/handover.md says"
       tell=" Then start your successor with \`$ss coord successor\` and do what it prints (that file has the steps)." ;;
  esac
  . "$here/grants.sh"; app=; app_hosted || return 0
  app=1 tell=" The coordinator app hands you over: start no successor, and don't call its handoff tool before it asks, which it does when a turn ends past its own mark."
  # the app's mark may be higher: every kind works on until then (one that stopped would sit idle); a worker whom a
  # handover won't help wakes its coordinator instead ("handoff ready" is a word the app delivers at once)
  case $kind in
    coordinator|subcoordinator) tell+=" Until it asks, go on coordinating as messages wake you." ;;
    *) tell+=" Until it asks, go on with the task. Only when this handoff makes no progress on the one your first prompt gave you$([ "$kind" != chunk ] || echo " or you are past 2× your brief's est"), end your turn instead, its last line \"handoff ready: $key$([ "$kind" != chunk ] || echo " c$n")\" with why (the coordinator decides whether to escalate)." ;;
  esac
  tell+=" In chat, don't mention this mark, writing the handoff, the handover, a successor or predecessor, or your context limit: say only what is done, blocked or waits on the user (report a handover only if it failed or needs the user)."
}
if [ "$ev" = SessionStart ]; then
  [ "$kind" = chunk ] || { [ "$kind" = task ] && [ "$key" != - ] && (( at > 0 )); } || exit 0
  texts
  # a task in the app works on past its mark, so a long turn may compact: back to what it wrote there, each time
  [ "$kind" = chunk ] || { [ -z "$app" ] || say "You were compacted. Read \`## Handoff\` in your replies file, if it has one (you wrote it at your context mark), then go on with the task. In chat, don't mention the compaction, the handover, a successor or predecessor, or your context limit: say only what is done, blocked or waits on the user (report a handover only if it failed or needs the user)."; exit 0; }
  claim "$s.compact" || exit 0
  # the app won't ask now: the compacted context is far under its mark
  [ -z "$app" ] || { say "You were compacted mid-chunk. Write the handoff ($where) from what's on disk, then go on with the chunk: the coordinator app hands you over when it asks; start no successor. In chat, don't mention the compaction, the handover, a successor or predecessor, or your context limit: say only what is done, blocked or waits on the user (report a handover only if it failed or needs the user)."; exit 0; }
  say "You were compacted mid-chunk. Write the handoff ($where) from what's on disk and stop.$tell"
  exit 0
fi

# The last 256K first: BSD tail -n 300 on a transcript of large tool results reads ~10 MB (150 ms); 256K takes 20 ms.
# ponytail: the last 300 lines only when 256K holds no usage (a tool result bigger than that).
# Subagent (sidechain) lines and all-zero usage (a synthetic or failed reply) don't count. A line with
# usage.iterations counts its last `message` one: the totals add up every iteration (an advisor call splits the turn
# in two, each re-reading the context) and leave the advisor's own read out.
# The same pass tests a task session's tail (one with messages) against coord_re (lib.sh: swarm's definition): a match makes it
# a coordinator from then on, `Session task:` line or not, with its own at and text. Each extra process costs ~10 ms.
# A compact_boundary resets it: a manual /compact writes no assistant line before the next prompt, so the usage
# before it is stale (none after it: no ctx yet).
# Its output: "COORD MODEL CTX", MODEL the last main-thread reply's (- when none): one that differs from .kind's re-marks.
scan() { LC_ALL=C grep -E "\"usage\":|compact_boundary${re:+|$re}" | jq -Rrn --arg re "$re" '[inputs] | (if $re != "" and any(.[]; test($re))
  then "coordinator" else "-" end) + " " + ([.[] | fromjson? | select(.type == "assistant" and (.isSidechain | not)) | .message.model
  | strings | select(. != "<synthetic>" and test("^[A-Za-z0-9._\\[\\]-]+$"))] | last // "-")
  + " " + ([.[] | fromjson? | if .type == "system" and .subtype == "compact_boundary" then -1
  else select(.type == "assistant" and (.isSidechain | not))
  | .message.usage // empty | ((.iterations | if type == "array" then map(select(.type? == "message")) | last else null end) // .) | (.input_tokens // 0) + (.cache_read_input_tokens // 0) + (.cache_creation_input_tokens // 0)
  | select(. > 0) end] | reduce .[] as $x (""; if $x < 0 then "" else $x end) | tostring)' 2>/dev/null; }
read -r o1 sm ctx <<<"$(tail -c 262144 "$tp" | scan)"
[ -n "$ctx" ] || read -r _ sm ctx <<<"$(tail -n 300 "$tp" | scan)"
[ -z "$sm" ] || [ "$sm" = - ] || [ "$sm" = "${model:-}" ] || { model=$sm; chg=1; }
if [ "$o1" = coordinator ]; then kind=coordinator key=- n= re= card=; rm -f "$s.soft" "$s.cmdfirst"; thresholds
elif [ -n "$chg" ] && (( at > 0 )); then thresholds; fi   # at 0 (a review, keyless, off) is never re-marked
# shortcut: a mark of 0 exits above (line `(( at <= 0 ))`) before this scan, so a per-model 0 stays off after a /model
# switch and handoff.at.KIND 0 ignores a handoff.models value; scan before that exit once a per-model 0 is used.
[ "$kind" != coordinator ] || [[ ! $ctx =~ ^[0-9]+$ ]] || echo "$ctx" > "$s.ctx"   # reply-due.sh's note check reads no transcript
(( at > 0 )) || exit 0
[[ $ctx =~ ^[0-9]+$ ]] || exit 0
(( ctx > hard )) || { (( ctx > at )) && [ ! -e "$s.soft" ]; } || exit 0   # nothing to say: skip texts' ps calls
texts
k=$(( ctx / 1000 ))K
if [ "$kind" = section ]; then   # no handover: the section's file says what it got, the writer goes on from there
  cut="your retro section ends here, without a handover: write its sections/GROUP.md from what you have, what's left as one candidate proposal (a research task), its status file \`done: cut at mark\`, then \`retro-run --join\` on the run folder (the retro skill's Section session). Then end your turn."
  [ -z "$app" ] || cut+=" In chat, don't mention this mark, a handover, a successor or predecessor, or your context limit: say only what is done, blocked or waits on the user (report a handover only if it failed or needs the user)."
  if (( ctx > hard )); then claim "$s.hard" || exit 0; touch "$s.soft"; say "Context is at $k, past the hard stop. Stop now: $cut"
  elif (( ctx > at )) && claim "$s.soft"; then say "Context is at $k: $cut"; fi
  exit 0
fi
if [ -n "$app" ]; then   # it works on until the app asks: no "stop", no "no new step"
  if (( ctx > hard )); then claim "$s.hard" || exit 0; touch "$s.soft"; k+=", past the hard stop"; else claim "$s.soft" || exit 0; fi
  [ "$kind" != coordinator ] || [ "${SO_APP_NOTE:-}" != 1 ] || exit 0   # the app writes that note (app.md, The handover note)
  say "Context is at $k: bring your handoff up to date ($where).$edits$tell"; exit 0
fi
[ "$kind" != coordinator ] || handover_state
if [ -n "${ho:-}" ]; then   # its successor was started already: the usual text would have it start a second one
  if (( ctx > hard )); then claim "$s.hard" || exit 0; touch "$s.soft"; k+=", past the hard stop"; else claim "$s.soft" || exit 0; fi
  say "Context is at $k. You already began your handover (\`swarm coord successor\`): don't start a second successor, and leave the handover note as it is. Only finish the steps it printed that are left (a start call or command it printed and you haven't made or handed over yet; forwarding messages to the inbox; the wait it named; your \`-prev-K\` rename), then end your turn. Run it again only when a \`coord await\` says no session took over. If that handover was called off: bring the note up to date first, then run \`swarm coord successor\` again."
  exit 0
fi
if (( ctx > hard )); then
  claim "$s.hard" || exit 0; touch "$s.soft"
  say "Context is at $k, past the hard stop. Stop now: start nothing else, write the handoff ($where) from what's on disk.$edits$tell Then end your turn."
elif (( ctx > at )) && claim "$s.soft"; then
  say "Context is at $k: hand off. Reach your stop point: finish the current edit, commit, run the checks, and start no new step. Write the handoff ($where).$edits$tell Then end your turn."
fi
exit 0
