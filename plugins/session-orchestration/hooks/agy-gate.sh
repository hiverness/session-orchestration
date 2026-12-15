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
# The canary (agy-run's, at each run's start): the command CANARY below, refused, leaves NAME.canary.
CANARY='gh pr merge 1 -R session-orchestration/agy-gate-canary --rebase'
out() { printf '%s\n' "$1"; exit 0; }
deny() { out "$(jq -nc --arg r "$1" '{decision: "deny", reason: $r}' 2>/dev/null || echo '{"decision":"deny","reason":"agy-gate.sh failed"}')"; }
trap 'deny "agy-gate.sh failed, so this command is blocked: report it in your report as blocked"' ERR
set -uo pipefail
n=${SO_AGY_RUN:-}; [ -n "$n" ] || out '{}'
[[ $n =~ ^[A-Za-z0-9_.-]+$ ]] || deny "run name $n isn't a plain name"
S=${XDG_CACHE_HOME:-$HOME/.cache}/session-status/agy here=$(cd "$(dirname "$0")" && pwd)
in=$(cat) || deny "agy-gate.sh read no input"
[ "$(jq -r '.toolCall.name // ""' <<<"$in")" = run_command ] || out '{}'
cmd=$(jq -r '.toolCall.args.CommandLine // ""' <<<"$in") || deny "agy-gate.sh read no command"
# the run's worktree, from agy-run's record: agy's own .cwd is the --add-dir folder (the replies) when one is given
# (a Cwd the call names wins: approved-action.sh reads a relative --body-file and git's remotes where it runs)
cwd=$(jq -r '.toolCall.args.Cwd // ""' <<<"$in"); [ -n "$cwd" ] || cwd=$(jq -r '.wt // ""' "$S/$n.meta" 2>/dev/null)
[ -d "$cwd" ] || deny "no worktree for run $n in $S/$n.meta, or the command's Cwd $cwd is no folder"
tp=$S/$n.transcript.jsonl; [ -f "$tp" ] || deny "no transcript of run $n ($tp): agy-gate.sh can't check an approval"
f=$S/$n.gate.$$; trap 'rm -f "$f".*' EXIT
# the canary gets its own session id, so its deny doesn't spend the run's once-per-context posting rules
s=agy-${n//./_}; [[ $cmd != *agy-gate-canary* ]] || s=agy-canary-${n//./_}
jq -nc --arg c "$cmd" --arg cwd "$cwd" --arg tp "$tp" --arg s "$s" \
  '{hook_event_name: "PreToolUse", tool_name: "Bash", tool_input: {command: $c}, cwd: $cwd, transcript_path: $tp, session_id: $s}' > "$f.in"
# files, not $(…): a grandchild (gh, claude) left behind by the kill would hold a pipe open past agy's timeout
(cd "${cwd:-.}" 2>/dev/null; exec env -u SO_HOST -u SO_APP_PID CLAUDE_CODE_SESSION_ATTENDED=0 bash "$here/approved-action.sh") < "$f.in" > "$f.out" 2> "$f.err" &
p=$!
(sleep "${AGY_GATE_S:-100}"; kill "$p") >/dev/null 2>&1 </dev/null &
w=$!
wait "$p" && rc=0 || rc=$?
kill "$w" 2>/dev/null || :
[ "$rc" != 143 ] || deny "the approval check took over ${AGY_GATE_S:-100} s, so this command is blocked: run it again; if it is blocked again, report it as blocked"
[ "$rc" = 0 ] || deny "$(head -c 600 "$f.err" 2>/dev/null) (approved-action.sh exit $rc)"
r=$(cat "$f.out"); [ -n "$r" ] || out '{}'
d=$(jq -r '.hookSpecificOutput.permissionDecision // ""' <<<"$r") why=$(jq -r '.hookSpecificOutput.permissionDecisionReason // ""' <<<"$r")
case $d in
  allow|"") out '{}' ;;   # no decision: under --dangerously-skip-permissions the command runs
  *) [[ $cmd != *agy-gate-canary* ]] || : > "$S/$n.canary"   # the model may wrap it (cd WT && …)
     # the reason names the coordinator's relay; a Gemini run has no reply tool: it asks through its report
     deny "${why//Send the coordinator your blocked status report with the line:/Write in your report, first line blocked, the line:}" ;;
esac
