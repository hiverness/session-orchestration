# swarm session set ID [--model M] [--effort E] [--mode P] [--up|--down] [--how auto|live|resume|fresh]
#   [--why TEXT] [--dry-run] [-- 'NEXT'], or --set ID --clear [--why TEXT]: changes a session's model, effort or
#   permission mode, its conversation kept (features/agent-settings.md). Sourced by swarm (its find_session
#   read_row stop_session resume_copy supersedes mid_turn transcript_of activity_fields pre_dir acct_mode job_flags cur_mode own_mode, the
#   settings_* helpers, TMP, SELF and TRANSCRIPTS), and exits with --set's code: 0 done; 1 a listing, stop or start failed, or no
#   job state; 2 usage, no such session, a bad value, or superseded; 3 busy, waiting, not idle, locked or interactive;
#   4 too big (to resume, or for the new model's window); 5 needs the user's approval; 6 the caller's cached kind is task, chunk, review or
#   subcoordinator, or inside Claude Code it has no session id (best effort).
# Engine facts (Claude Code 2.1.331-2.1.332, checked 2026-11-27):
#  - `claude --bg --resume ID` with any flag on a stopped background session starts a copy under a new id. The copy
#    holds the whole conversation (the same row uuids) and runs on exactly the flags passed, with an auto name unless
#    -n. The engine records it as a derived-from row with via: fork.
#  - `claude stop` takes the 8-character id.
#  - --permission-mode default is accepted though unlisted, and so is manual.
# It changes from the override file's values, else the job's saved --model and --effort (job_flags), else what its
# transcript's last reply ran on (lib.sh last_model); --up/--down move both one rung (lib.sh escalate_rung,
# deescalate_rung). Only what changes is written (a rung's unchanged half isn't a change): the override file's other
# fields stay. Tiers, by --how (auto: resume for a mode, else live, or resume while LIVE is off):
#  - live: the override file, merged with the change. The agent's turn.step hook applies a model from its next
#    request, an effort from its next turn (the next step that carries input). Running or not, busy, waiting or
#    interactive alike; never a mode. It holds until --clear removes it, or a resume or a handover folds it in.
#  - resume: under --compact's lock, stopped while idle (one that isn't running isn't stopped), then resumed with
#    flags, which starts a copy under a new id: its saved options (job_flags: Claude Code's jobs/ID8/state.json, read,
#    never written) with the change, the override file's fields, its own mode where that carries (lib.sh mode_carries)
#    and its name in place of theirs, and a prompt whose
#    `Supersedes: ID (a settings copy)` line makes the copy its successor (lib.sh copy_of). The override file goes once
#    the copy started. Refused, nothing stopped: mid-turn, on a prompt, otherwise not idle, interactive or locked (3);
#    over SESSION_STATUS_MAX_RESUME (4); no job state (1: the file is undocumented, so a changed shape fails closed).
#  - fresh: --handover to a new session with what changes (it reads the override file itself), NEXT its brief.
# A superseded session (a handover's successor or a settings copy took its place) is refused in every tier (2).
# Who: ACTION names the change (`set ID8 to CHANGES`, `clear the live override of ID8`; fresh: its handover's, `hand
# over ID8 with CHANGES`). A backed pane grant for exactly ACTION to the caller, written by the user's Yes on the ask
# exit 5 says how to queue, makes it the user's (by pane); else a lead may make it within the person's policy (by
# lead); else exit 5, nothing changed (swarm settings_who). A lead's change that would write or remove an
# override file whose by is pane needs that grant too (settings_over_pane; fresh: --handover's check). The grant is taken once nothing else refuses,
# just before the first write or stop, and put back when the change fails after that. --dry-run: `action: ACTION`
# last, exit 0 within the policy and (live or resume) with no pane override, else 5; nothing changed, no grant taken.
# Override file: ${XDG_CACHE_HOME:-~/.cache}/session-status/settings/ID.json, {"model"?, "effort"?, "by", "why", "at"},
# written to a temp file and moved. Log: $(proj_dir)/settings.jsonl, a line per change made (--clear: "new": {}; a
# resume: "new_id", the copy's), with "ctx", its tokens of context, and "idle_s", seconds since its transcript was
# written (0 when unknown). A model change refuses (4) when the context is over the new model's window (1M for a name
# ending [1m], else 200K), before anything is written or stopped. An applied --up logs a usage escalate line.
LIVE=on   # off: --how auto resumes for every change

set_usage() {
  echo "usage: ${O_set:-swarm session set} ID [--model M] [--effort E] [--mode P] [--up|--down] [--how auto|live|resume|fresh] [--why TEXT] [--dry-run] [-- 'NEXT'] | ${o_set:-swarm session set} ID --clear [--why TEXT] (ID: 8+ characters)"
  exit 2
}
want=${1:-}; [ $# = 0 ] || shift
model= effort= mode= step= how=auto why= next= clear= dry= nid=
while [ $# -gt 0 ]; do
  case $1 in
    --model|--effort|--mode|--how|--why) [ $# -ge 2 ] || set_usage
      case $1 in --model) model=$2 ;; --effort) effort=$2 ;; --mode) mode=$2 ;; --how) how=$2 ;; *) why=$2 ;; esac
      shift 2 ;;
    --up|--down) [ -z "$step" ] || set_usage; step=$1; shift ;;
    --clear) clear=1; shift ;;
    --dry-run) dry=1; shift ;;
    --) [ $# = 2 ] && [ -n "$2" ] || set_usage; next=$2; shift 2 ;;
    *) set_usage ;;
  esac
done
[ "${#want}" -ge 8 ] && [[ $want != -* ]] && [ -n "$model$effort$mode$step$clear" ] || set_usage
case $how in auto|live|resume|fresh) ;; *) set_usage ;; esac
[ -z "$clear" ] || { [ -z "$model$effort$mode$step$next$dry" ] && [[ $how == auto || $how == live ]]; } ||
  { echo "--set --clear removes the live override, alone: leave out --model, --effort, --mode, --up, --down, --how, --dry-run and -- 'NEXT'"; exit 2; }
[ -z "$step" ] || [ -z "$model$effort" ] || { echo "${o_set:-session set}: $step moves the model and effort a rung together: leave out --model and --effort"; exit 2; }
fable_msg="not a model name like opus (fable only under an account config fable.accounts lists, and not while its Fable limit is reached)"
[ -z "$model" ] || FABLE_OK=1 model_ok "$model" || { echo "--model $model: $fable_msg"; exit 2; }   # its syntax; fable waits for the target's account
[ -z "$effort" ] || effort_step "$effort" 0 >/dev/null || { echo "--effort $effort: one of low medium high xhigh max"; exit 2; }
[ -z "$mode" ] || mode_ok "$mode" || { echo "--mode $mode: one of default manual acceptEdits auto dontAsk plan bypassPermissions"; exit 2; }
if [ "$how" = auto ]; then if [ -n "$mode" ] || [ "$LIVE" != on ]; then how=resume; else how=live; fi; fi
[ "$how" != live ] || [ -z "$mode" ] || { echo "${o_set:-session set}: a mode changes on a resume (--how resume) or a fresh session (--how fresh), never live"; exit 2; }
if [ "$how" = fresh ]; then [ -n "$next" ] || { echo "--set --how fresh: the fresh session's brief goes last: -- 'WHAT NEXT'"; exit 2; }
elif [ -n "$next" ]; then echo "${o_set:-session set}: -- 'NEXT' is the brief of --how fresh's new session, and this is --how $how"; exit 2; fi

settings_caller --set sub   # a task, chunk, review or sub-coordinator session may not call it: exit 6

row=$(find_session "$want") || { echo "couldn't list the sessions; try again"; exit 1; }
[ -n "$row" ] || { echo "no session $want in any account"; exit 2; }
read_row id name st pre started cwd kind status pid
who="\"$name\" (${id:0:8})"
# A handover's successor or a settings copy took its place (supersedes): that one is the session to change. Successors
# in the root's folder (--handover starts them there) and its own, as --send-when-idle reads them.
f=$(transcript_of "$id")
if [ -n "$f" ]; then
  succ=$(ls "$TRANSCRIPTS"/*.jsonl "$(dirname "$f")"/*.jsonl 2>/dev/null | sort -u | supersedes | awk -v id="$id" '$1 == id {print substr($2, 1, 8)}' | tail -1)
  [ -z "$succ" ] || { echo "$who is superseded by $succ: --set that one"; exit 2; }
fi
# The target runs under its own account: fable is checked there (fable_ok, escalate_rung, policy_allows), not the caller's.
export FABLE_ACCT; FABLE_ACCT=$(pre_dir "$pre")
[[ $model != *fable* ]] || fable_ok || { echo "--model $model: $fable_msg"; exit 2; }
# The mode it is in now, for a mode change's policy check (empty when unknown: that counts as outside policy.modes).
from=; [ -z "$mode" ] || from=$(cur_mode "$pre" "$id" "$f")

# What it runs on now: the override file's fields (a bad one dropped), else its job's last saved --model and --effort
# (what a resume or its next run starts it on), else its transcript's last reply.
sdir=${XDG_CACHE_HOME:-$HOME/.cache}/session-status/settings; ovr=$sdir/$id.json
vm=$(jq -r '.model | strings' "$ovr" 2>/dev/null); FABLE_OK=1 model_ok "$vm" || vm=
ve=$(jq -r '.effort | strings' "$ovr" 2>/dev/null); effort_step "$ve" 0 >/dev/null || ve=
sm= se= prev=
while IFS= read -r -d '' a; do
  case $prev in --model) sm=$a ;; --effort) se=$a ;; esac
  case $a in --model=*) sm=${a#*=} ;; --effort=*) se=${a#*=} ;; esac
  prev=$a
done < <(job_flags "$pre" "$id")
FABLE_OK=1 model_ok "$sm" || sm=; effort_step "$se" 0 >/dev/null || se=
tm= te=; read -r tm te < <(last_model "$f")
om=${vm:-${sm:-$tm}} oe=${ve:-${se:-$te}}

# Its tokens of context and seconds idle, for the window check and the log (0 when it has no transcript).
ctx=0 idle=0
if [ -n "$f" ]; then
  ctx=$(activity_fields "$f" | cut -f4); ctx=${ctx:-0}
  idle=$(( $(date +%s) - $(mtime "$f") )); [ "$idle" -ge 0 ] || idle=0
fi
set_log() {   # TIER [NEW]: NEW, a JSON object, in place of the change's values (--clear: {}); $nid: the copy's id
  local d; d=$(proj_dir)
  mkdir -p "$d" && jq -nc --argjson at "$(date +%s)" --arg id "$id" --arg name "$name" --arg by "$by" --arg why "$why" --arg tier "$1" \
    --arg om "$om" --arg oe "$oe" --arg nm "${nm:-}" --arg ne "${ne:-}" --arg mode "$mode" --argjson nw "${2:-null}" --arg nid "${nid:-}" --argjson ctx "$ctx" --argjson idle "$idle" 'def v: if . == "" then null else . end;
    {at: $at, id: $id, name: $name, by: $by, why: $why, tier: $tier, ctx: $ctx, idle_s: $idle, old: {model: ($om | v), effort: ($oe | v)},
     new: ($nw // {model: ($nm | v), effort: ($ne | v), mode: ($mode | v)})} + if $nid == "" then {} else {new_id: $nid} end' >> "$d/settings.jsonl" ||
    echo "warning: the change isn't in $(tilde "$d")/settings.jsonl" >&2
}

# --up, applied: the coordinator's own escalation, counted as handover's is (a pane Up is the user's choice: it comes
# in as explicit flags, never --up).
usage_up() {
  local k=task base=$name
  [ "$step" = --up ] && [ -n "$ne" ] || return 0
  [ -z "$f" ] || ! chunk_of "$(first_prompt "$f")" >/dev/null || k=chunk
  [[ $name =~ ^(.+)-prev-[0-9]+$ ]] && base=${BASH_REMATCH[1]}
  usage "$k" escalate "${nm%\[1m\]}" "$ne" "$base"
}

# --clear: the override file goes, so the session runs on its own /model and /effort again (no policy: nothing is set;
# the user's when a grant for it is there)
if [ -n "$clear" ]; then
  [ -e "$ovr" ] || { echo "$who: no live override"; exit 0; }
  action="clear the live override of ${id:0:8}"
  settings_who "$action" --set '' '' ''; settings_over_pane "$action" --set; settings_take "$action" --set '' '' ''
  rm -f "$ovr" || { settings_undo; echo "couldn't remove $(tilde "$ovr"): nothing changed"; exit 1; }
  settings_done; why=${why:-cleared}; set_log live '{}'
  echo "$who: live override cleared"; exit 0
fi

if [ -n "$step" ]; then
  [ -n "$om" ] && [ -n "$oe" ] || { echo "$who: the model or effort it runs on is unknown: pass --model and --effort instead of $step"; exit 2; }
  if [ "$step" = --up ]; then r=$(escalate_rung "$om" "$oe"); else r=$(deescalate_rung "$om" "$oe"); fi ||
    { echo "$who runs on $om/$oe, with no rung $([ "$step" = --up ] && echo above || echo below) it: nothing changed"; exit 2; }
  read -r model effort <<<"$r"
fi
# What changes (a rung's unchanged half isn't a change), and the values it ends up on.
cm=$model ce=$effort
[ -z "$step" ] || { [ "$model" != "$om" ] || cm=; [ "$effort" != "$oe" ] || ce=; }
changes=${cm:+model $cm}
[ -z "$ce" ] || changes="${changes:+$changes, }effort $ce"
[ -z "$mode" ] || changes="${changes:+$changes, }mode $mode"
nm=${model:-$om} ne=${effort:-$oe}
if [ "$how" = fresh ]; then app_refuse; action="hand over ${id:0:8} with $changes"; else action="set ${id:0:8} to $changes"; fi

# A new model whose window the context overflows (live or resume, and the dry run that stands for them): refused before
# anything is written, stopped or taken. A fresh session starts empty, so it has no such limit.
if [ -n "$cm" ] && [ "$how" != fresh ]; then
  win=200000; [[ $nm == *'[1m]' ]] && win=1000000
  [ "$ctx" -le "$win" ] ||
    { echo "$who holds $ctx tokens of context, over $nm's $win-token window: not changed"; exit 4; }
fi

# --dry-run: the policy's reason when outside it, then (live or resume) settings_over_pane's when the user's pane
# override is there, then the action; nothing else is checked, written or taken. It takes no grant, so it stands for a
# lead's change.
if [ -n "$dry" ]; then
  for k in models max_effort modes; do config "policy.$k" >/dev/null; done   # a mistyped policy.* value, named
  rc=0; reason=$(policy_allows "$cm" "$ce" "$mode" "$from") || rc=5
  [ -z "$reason" ] || echo "$reason"
  if [ "$how" != fresh ] && [ "$(jq -r '.by // empty' "$ovr" 2>/dev/null)" = pane ]; then echo "the live override is the user's (set on the pane)"; rc=5; fi
  echo "action: $action"; exit "$rc"
fi

# fresh: --handover with what changes, which takes the user's grant for its action itself, else checks the policy (it
# reads the override file itself, and refuses mid-turn, on a prompt or interactive); logged once it started, by pane
# when it used that grant up, and an --up's escalate line with it.
if [ "$how" = fresh ]; then
  settings_grant "$action" || :
  bash "$SELF" ${o_handover:-session handover} "$id" ${cm:+--model "$cm"} ${ce:+--effort "$ce"} ${mode:+--mode "$mode"} -- "$next"; rc=$?
  if [ "$rc" = 0 ]; then by=lead; [ -z "$grant" ] || [ -e "${grant%%$'\t'*}" ] || by=pane; set_log fresh; usage_up; fi
  exit "$rc"
fi

settings_who "$action" --set "$cm" "$ce" "$mode" "$from"   # by pane on the user's grant, by lead within the policy, else exit 5
settings_over_pane "$action" --set   # a change over the user's own: theirs to approve (live and resume fold it in)

set_override() {   # the override file, the change merged over its fields: a temp file beside it, then mv
  local t
  mkdir -p "$sdir" && t=$(mktemp "$sdir/.$id.XXXXXX") || return 1
  jq -n --arg m "${cm:-$vm}" --arg e "${ce:-$ve}" --arg by "$by" --arg why "$why" --argjson at "$(date +%s)" \
    '{model: $m, effort: $e} | with_entries(select(.value != "")) + {by: $by, why: $why, at: $at}' > "$t" && mv -f "$t" "$ovr" ||
    { rm -f "$t"; return 1; }
}

if [ "$how" = live ]; then
  settings_take "$action" --set "$cm" "$ce" "$mode" "$from"
  set_override || { settings_undo; echo "couldn't write $(tilde "$ovr"): nothing changed"; exit 1; }
  settings_done; set_log live; usage_up
  timed=${cm:+model $cm from its next request}
  [ -z "$ce" ] || timed="${timed:+$timed, }effort $ce from its next turn"
  if [ -z "$pid" ]; then echo "$who: $changes when it next runs (live, once it runs a plugin version with live settings)"
  else echo "$who: $timed (live, once it runs a plugin version with live settings)"; fi
  exit 0
fi

if [ "$how" = resume ]; then
  # --compact's lock: the two never stop and resume it at once. ponytail: one left by a killed run expires after 10 minutes.
  lock=~/.cache/session-status/compact-$id; mkdir -p ~/.cache/session-status
  [ -z "$(find "$lock" -maxdepth 0 -mmin +10 2>/dev/null)" ] || rmdir "$lock" 2>/dev/null
  mkdir "$lock" 2>/dev/null || { echo "$who is being compacted or resumed: try again in a minute"; exit 3; }
  trap 'r=$?; rmdir "$lock" 2>/dev/null; rm -rf "$TMP"; exit_fault $r' EXIT
  [ "$kind" = background ] ||
    { echo "$who is interactive, so it isn't resumed: a model or effort changes live (--how live), a mode only in its own terminal"; exit 3; }
  if [ -n "$pid" ]; then   # stopped only while idle, as --compact
    mid_turn && { echo "$who is mid-turn: not stopped; try when its turn ends"; exit 3; }
    [ "$status" != waiting ] || { echo "$who is waiting on a prompt: not stopped; answer it first ($pre attach ${id:0:8})"; exit 3; }
    [ "$status" = idle ] || { echo "$who is ${status:-$st}, not idle: not stopped; try when it is idle"; exit 3; }
  fi
  max=${SESSION_STATUS_MAX_RESUME:-200000}
  [ "$ctx" -le "$max" ] ||
    { echo "$who holds $ctx tokens of context, over $max: not resumed to change its settings. Hand its task to a fresh session: $(app_hosted && echo "$app_fresh" || echo "this --set with --how fresh -- '<what next>'")$([ -n "$mode" ] || echo ', or --how live')"; exit 4; }
  # Resumed with flags, it starts a copy under a new id (engine facts above): the copy gets its saved options, read
  # from its job state (undocumented: a changed shape fails closed before anything stops), each start option kept in
  # order but what the copy gets anew: the model, effort and mode (a skip-permissions flag would outrank the mode), its
  # name, and the resume's own flags.
  job_flags "$pre" "$id" >/dev/null ||
    { echo "$who has no job state to carry its start options to a copy (Claude Code's jobs/${id:0:8}/state.json, read only): try $(app_hosted && echo "$app_fresh" || echo "--how fresh")"; exit 1; }
  flags=() drop=
  while IFS= read -r -d '' a; do
    [ -z "$drop" ] || { drop=; continue; }
    case $a in
      --model|--effort|-n|--name|--resume|-r|--session-id|--permission-mode) drop=1 ;;
      --model=*|--effort=*|--name=*|--resume=*|--session-id=*|--permission-mode=*) ;;
      --fork-session|--bg|--background|--dangerously-skip-permissions|--allow-dangerously-skip-permissions) ;;
      *) flags+=("$a") ;;
    esac
  done < <(job_flags "$pre" "$id")
  # its mode: the new one, else its own recorded one where that carries (lib.sh mode_carries), else none, which starts
  # the copy in the account's default (plan made default, as bg_cmd does), said in a line
  pm=$mode nc=
  if [ -z "$pm" ]; then
    own=$(own_mode "$pre" "$id" "$f"); pm=$(mode_carries "$own")
    [ -n "$pm" ] || ! mode_ok "$own" || nc=$own
    [ -n "$pm" ] || [ "$(acct_mode "$pre")" != plan ] || pm=default
  fi
  flags+=(${nm:+--model "$nm"} ${ne:+--effort "$ne"} ${pm:+--permission-mode "$pm"} ${name:+-n "$name"})
  settings_take "$action" --set "$cm" "$ce" "$mode" "$from"
  text="Settings changed by $([ "$by" = pane ] && echo the user || echo your coordinator): $changes${why:+ ($why)}. You are a copy of \"$name\" (${id:0:8}) with its whole conversation, under a new id. Supersedes: $id (a settings copy). Carry on with your task; if it was finished, end your turn without a message."
  if [ -n "$pid" ]; then
    stop_session "$pre" "$id" || { settings_undo; echo "couldn't stop $who, or confirm it stopped within 30s: no copy started, settings unchanged"; exit 1; }
  fi
  # The old id stays stopped, its job state and transcript kept, superseded by the copy; its override file goes only
  # once the copy started.
  if ! new8=$(resume_copy "$pre" "$cwd" "$id" "$text" ${flags[@]+"${flags[@]}"}); then
    settings_undo
    if [ -n "$pid" ]; then echo "stopped $who, but $new8: settings unchanged; wake it (--send-when-idle ${id:0:8} TEXT) or run this --set again"
    else echo "$who: $new8: settings unchanged"; fi
    exit 1
  fi
  nid=$(find_session "$new8" | cut -f1)
  if [ -z "$nid" ] && [ -n "$f" ]; then nt=("$(dirname "$f")/$new8"*.jsonl); [ ${#nt[@]} != 1 ] || [ ! -e "${nt[0]}" ] || nid=$(basename "${nt[0]}" .jsonl); fi
  nid=${nid:-$new8}
  rm -f "$ovr"; settings_done; set_log resume; usage_up
  [ -z "$nc" ] || echo "mode $nc not carried: it is looser than default and not in policy.modes, so the copy starts in the account's default mode"
  echo "$who: $changes, resumed as a copy $new8 with its whole conversation (resume)"; exit 0
fi
