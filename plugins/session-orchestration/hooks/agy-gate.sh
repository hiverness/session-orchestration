#!/usr/bin/env bash
# agy-gate.sh: approved-action.sh for a Gemini worker (skills/orchestrating-sessions/agy-run, features/gemini.md), as
# agy's PreToolUse hook on run_command. agy-run's hooks.json entry runs it only in a run of agy-run's (SO_AGY_GATE set
# to this file, SO_AGY_RUN to the run's name); any other agy session gets {} (no decision).
# It hands approved-action.sh the command as a Claude Bash call: the run's worktree as cwd, `agy-NAME` as session id,
# and agy-run's transcript of the run (NAME.transcript.jsonl: its brief as the first prompt, its name, and each text
# agy-run send gave it as a peer message, relays included), so a merge, post, create or release needs a relayed Yes
# exactly as a Claude worker's does. Unattended: an ask is a deny.
# agy fails open on a hook's error, timeout (agy-run's entry: 120 s), non-zero exit or bad JSON: every path here
# prints a decision and exits 0, and approved-action.sh gets AGY_GATE_S (100) seconds before it counts as a deny.
# agy-gate.sh --host NAME WORKTREE KIND: the same check for a host that holds agy's permission request itself and can ask
# its user (the coordinator app, over `agy acp`: interfaces/app.md). agy's tool call on stdin, one JSON line out:
# {"decision": "allow"|"ask"|"deny", "reason": "…"}. It only answers: no relay or grant is read or spent (so a reserved
# action always asks, a force-push of the role's own branch too), no canary, nothing of agy-run's needed. It applies
# agy-run's deny rules for KIND itself (agy acp takes no --settings), and asks for a push that reaches the default branch
# or a deletion outside WORKTREE (agy-reach.sh). What it can't decide is a deny, never an allow.
# The canary (agy-run's, at each run's start): the command CANARY below, refused, leaves NAME.canary.
CANARY='gh pr merge 1 -R session-orchestration/agy-gate-canary --rebase'
out() { printf '%s\n' "$1"; exit 0; }
deny() { out "$(jq -nc --arg r "$1" '{decision: "deny", reason: $r}' 2>/dev/null || echo '{"decision":"deny","reason":"agy-gate.sh failed"}')"; }
trap 'deny "agy-gate.sh failed, so this command is blocked: report it in your report as blocked"' ERR
set -uo pipefail
# timed PID SECONDS: wait for it, killing it (and then rc is 143) at the limit; its exit code in rc.
timed() {
  local w
  (trap 'kill "$s"' TERM; sleep "$2" & s=$!; wait "$s" && kill "$1") >/dev/null 2>&1 </dev/null &
  w=$!
  wait "$1" && rc=0 || rc=$?
  kill "$w" 2>/dev/null || :
}
# denied_prefix: deny when $cmd runs one of agy-run's deny rules for $kind (agy-deny.awk says how it reads the command).
denied_prefix() {
  local rules v
  rules=$(bash "$here/../skills/orchestrating-sessions/agy-run" deny "$kind" 2>/dev/null) &&
    rules=$(jq -er '[.permissions.deny[] | capture("^command\\((?<p>[A-Za-z][A-Za-z =-]*)\\)$") // error | .p] | select(length > 0) | join(";")' <<<"$rules" 2>/dev/null) ||
    deny "agy-gate.sh has no deny rules for the kind \"$kind\" (agy-run deny KIND), so this command is blocked"
  LC_ALL=C awk -v rules="$rules" -f "$here/agy-deny.awk" <<<"$cmd" > "$hd/deny" 2>/dev/null &
  timed $! "${AGY_GATE_S:-15}"   # (a few long inputs take it minutes)
  [ "$rc" = 0 ] && IFS= read -r v < "$hd/deny" || v=
  case $v in
    ok) ;;
    'deny '*) deny "Blocked: a $kind run never runs \"${v#deny }\". No approval covers it, so don't route it another way: say in your report what you needed it for." ;;
    *) deny "agy-gate.sh can't read this command (an unclosed quote or \$(…)? too long?), so it can't check it against the $kind kind's deny rules: run it as plain commands" ;;
  esac
}
# own_repo_create: $cmd opens or edits a PR or issue on the plugin's own public repo. A session applying plugin feedback has such
# text scrubbed of personal data first (approved-action.sh, by the session's first prompt), which --host can't know.
own_repo_create() {
  local t repo f='(-[^[:space:]]*[[:space:]]+([^-[:space:]][^[:space:]]*[[:space:]]+)?)*'   # flags, each maybe with a value
  t=$(tr -d "\"'\\\\" <<<"$cmd")
  [[ $t =~ gh[[:space:]]+$f(pr|issue|stack)[[:space:]]+$f(create|new|submit|link|edit|revert)([[:space:]]|$) ]] || return 1
  repo=$(bash "$here/../skills/orchestrating-sessions/feedback" repo 2>/dev/null) && [ -n "$repo" ] || return 1
  grep -qiF -- "$repo" <<<"$t $(git -C "$cwd" remote -v 2>/dev/null)"
}
# host_answer: approved-action.sh's answer ($r; empty: nothing against it) as --host's line. Its ask is worded for a
# relay (ask_for): the app has none, so it gets the wording ask_for has for a session the app hosts.
host_answer() {
  local d why mid=" needs the user's approval, relayed by the coordinator and naming exactly this. " mark='needs your approval: ' a
  if [ -z "$r" ]; then d=allow why=
  else d=$(jq -ers 'select(length == 1) | .[0].hookSpecificOutput.permissionDecision | select(IN("allow", "ask", "deny"))' <<<"$r" 2>/dev/null) &&
    why=$(jq -r '.hookSpecificOutput.permissionDecisionReason // ""' <<<"$r") || deny "approved-action.sh gave no decision agy-gate.sh knows, so this command is blocked"
  fi
  if [ "$d" = allow ] && own_repo_create; then
    d=ask why="This opens or edits a PR or issue on the plugin's own public repository, and its text wasn't checked for personal data. Read it before you approve."
  elif [ "$d" = ask ] && [[ $why == "Blocked: "*"$mid"*"$mark"*". Then end your turn. When the relay arrives "* ]]; then
    a=${why#*"$mid"} a=${a#*"$mark"} a=${a%". Then end your turn. When the relay arrives "*}
    why=${why#Blocked: }; why="Reserved: ${why%"$mid"*} needs the user's Approve in the coordinator app, naming exactly this: $a."
  elif [ "$d" = ask ]; then   # a force-push's ask ends in what a session does next: not for the user's card
    why=${why%%" No relay covers it: "*} why=${why%%" Send the coordinator your blocked status report "*}
  fi
  if [ -n "$reach" ] && [ "$d" != deny ]; then d=ask why=${why:+$why }$reach; fi
  r=$(jq -nc --arg d "$d" --arg r "$why" '{decision: $d, reason: $r}') || deny "agy-gate.sh failed"
  out "$r"
}
host= n=${SO_AGY_RUN:-}
if [ "${1:-}" = --host ]; then
  host=1 n=${2:-} wt=${3:-} kind=${4:-}
  [ $# = 4 ] && [ -n "$n" ] && [[ $wt = /* ]] && [ -d "$wt" ] || deny "usage: agy-gate.sh --host NAME WORKTREE KIND (WORKTREE: an absolute path to a folder)"
fi
[ -n "$n" ] || out '{}'
[[ $n =~ ^[A-Za-z0-9_.-]+$ ]] || deny "run name $n isn't a plain name"
S=${XDG_CACHE_HOME:-$HOME/.cache}/session-status/agy here=$(cd "$(dirname "$0")" && pwd)
in=$(cat) || deny "agy-gate.sh read no input"
if [ -n "$host" ]; then
  jq -es 'length == 1 and (.[0].toolCall | .name == "run_command" and (.args.CommandLine | type == "string" and test("\\S")))' <<<"$in" >/dev/null 2>&1 ||
    deny "agy-gate.sh --host takes one run_command call with a CommandLine on stdin"
fi
[ "$(jq -r '.toolCall.name // ""' <<<"$in")" = run_command ] || out '{}'
cmd=$(jq -r '.toolCall.args.CommandLine // ""' <<<"$in") || deny "agy-gate.sh read no command"
# the run's worktree, from agy-run's record: agy's own .cwd is the --add-dir folder (the replies) when one is given
# (a Cwd the call names wins: approved-action.sh reads a relative --body-file and git's remotes where it runs)
cwd=$(jq -r '.toolCall.args.Cwd // ""' <<<"$in"); if [ -n "$host" ]; then
  [ -n "$cwd" ] || cwd=$wt; [[ $cwd = /* ]] || cwd=$wt/$cwd
  [ -d "$cwd" ] || deny "the command's Cwd $cwd is no folder"
  # A transcript that only marks the role as coordinated ("Work on …"), so the gate holds in any Cwd. It has no name and
  # the call no session id: no relay, grant or per-session stamp can match.
  hd=$(mktemp -d) || deny "agy-gate.sh can't make a temp folder"
  # only in this process: bash 5 also runs it in timed's watchdog when that is killed as it starts
  trap '[ "${BASHPID:-$$}" != $$ ] || rm -rf "$hd"' EXIT
  denied_prefix
  . "$here/agy-reach.sh" 2>/dev/null || deny "agy-gate.sh has no agy-reach.sh, so this command is blocked"
  (reach "$hd/deny"; printf '%s' "$reach" > "$hd/reach") > "$hd/no" 2>/dev/null &
  timed $! "${AGY_GATE_S:-15}"
  [ ! -s "$hd/no" ] || out "$(cat "$hd/no")"   # its own deny
  [ "$rc" = 0 ] && [ -f "$hd/reach" ] || deny "agy-gate.sh can't tell in time what this command pushes or deletes, so it is blocked: run it as plain commands, one per call"
  reach=$(cat "$hd/reach")
  f=$hd/gate tp=$hd/transcript.jsonl s= att=1
  jq -nc '{type: "user", message: {content: "Work on a task."}}' > "$tp"
else
  [ -n "$cwd" ] || cwd=$(jq -r '.wt // ""' "$S/$n.meta" 2>/dev/null)
  [ -d "$cwd" ] || deny "no worktree for run $n in $S/$n.meta, or the command's Cwd $cwd is no folder"
  tp=$S/$n.transcript.jsonl; [ -f "$tp" ] || deny "no transcript of run $n ($tp): agy-gate.sh can't check an approval"
  f=$S/$n.gate.$$ att=0; trap '[ "${BASHPID:-$$}" != $$ ] || rm -f "$f".*' EXIT
  # the canary gets its own session id, so its deny doesn't spend the run's once-per-context posting rules
  s=agy-${n//./_}; [[ $cmd != *agy-gate-canary* ]] || s=agy-canary-${n//./_}
fi
jq -nc --arg c "$cmd" --arg cwd "$cwd" --arg tp "$tp" --arg s "$s" \
  '{hook_event_name: "PreToolUse", tool_name: "Bash", tool_input: {command: $c}, cwd: $cwd, transcript_path: $tp, session_id: $s}' > "$f.in"
# files, not $(…): a grandchild (gh, claude) left behind by the kill would hold a pipe open past agy's timeout
(cd "${cwd:-.}" 2>/dev/null; exec env -u SO_HOST -u SO_APP_PID CLAUDE_CODE_SESSION_ATTENDED=$att bash "$here/approved-action.sh") < "$f.in" > "$f.out" 2> "$f.err" &
timed $! "${AGY_GATE_S:-100}"
[ "$rc" != 143 ] || deny "the approval check took over ${AGY_GATE_S:-100} s, so this command is blocked: run it again; if it is blocked again, report it as blocked"
[ "$rc" = 0 ] || deny "$(head -c 600 "$f.err" 2>/dev/null) (approved-action.sh exit $rc)"
r=$(cat "$f.out")
[ -z "$host" ] || host_answer
[ -n "$r" ] || out '{}'
d=$(jq -r '.hookSpecificOutput.permissionDecision // ""' <<<"$r") why=$(jq -r '.hookSpecificOutput.permissionDecisionReason // ""' <<<"$r")
case $d in
  allow|"") out '{}' ;;   # no decision: under --dangerously-skip-permissions the command runs
  *) [[ $cmd != *agy-gate-canary* ]] || : > "$S/$n.canary"   # the model may wrap it (cd WT && …)
     # the reason names the coordinator's relay; a Gemini run has no reply tool: it asks through its report
     deny "${why//Send the coordinator your blocked status report with the line:/Write in your report, first line blocked, the line:}" ;;
esac
