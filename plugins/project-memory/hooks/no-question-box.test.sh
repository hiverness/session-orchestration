#!/usr/bin/env bash
# Self-check for no-question-box.sh. Run: bash no-question-box.test.sh  (prints "ok" or the failure).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); unset CLAUDE_PROJECT_DIR SO_HOST   # not in the hivemind app, even when run in one
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT; t=$(cd "$t" && pwd -P)
# A session started in $t/home; another repo with its own worktree in $t/other; a symlink out of home's.
mkdir -p "$t/home/.claude/worktrees/fix-1" "$t/other/.claude/worktrees/x" "$t/app/.worktrees/PROJ-1"
ln -s "$t/other/.claude/worktrees/x" "$t/home/.claude/worktrees/link"
# decision <attended> <mode> <tool_input json>: "deny" or "allow". The hook input's cwd is $t/home.
decision() {
  local env=(env CLAUDE_CODE_SESSION_ATTENDED="$1")
  [ "$1" != unset ] || env=(env -u CLAUDE_CODE_SESSION_ATTENDED)
  out=$( { [ "$3" = garbage ] && echo 'not json' || jq -nc --argjson i "$3" --arg cwd "$t/home" '{cwd: $cwd, tool_input: $i}'; } |
    "${env[@]}" bash "$here/no-question-box.sh" "$2" 2>/dev/null)
  [ -n "$out" ] && jq -r .hookSpecificOutput.permissionDecision <<<"$out" || echo allow
}
check() { got=$(decision "$1" "$2" "$3"); [ "$got" = "$4" ] || { echo "FAIL attended=$1 $2 $3: $got, want $4"; exit 1; }; }
check 0 ask '{}' deny
check 0 plan '{}' deny
check 0 worktree "{\"path\":\"$t/app/.worktrees/PROJ-1\"}" deny
check 0 worktree '{"name":"fix-1"}' allow
check 0 worktree "{\"path\":\"$t/home/.claude/worktrees/fix-1\"}" allow
check 0 worktree '{"path":".claude/worktrees/fix-1"}' allow
check 0 worktree "{\"path\":\"$t/other/.claude/worktrees/x\"}" deny   # another repo's: still prompts
check 0 worktree '{"path":".claude/worktrees/link"}' deny               # symlink out of home's
check 0 worktree "{\"path\":\"$t/home/.claude/worktrees/../../app/.worktrees/PROJ-1\"}" deny
check 0 worktree '{"path":".claude/worktrees/missing"}' deny
check 0 worktree "{\"path\":\"$t/home/.claude/worktrees\"}" deny
check 0 worktree garbage deny
check unset worktree "{\"path\":\"$t/app/.worktrees/PROJ-1\"}" allow
check 1 worktree "{\"path\":\"$t/app/.worktrees/PROJ-1\"}" allow
check 1 ask '{}' allow
check '' plan '{}' allow
# A hivemind app session shows AskUserQuestion as its question card: allowed; plan and worktree stay denied. The hook
# runs as the app runs it: node (the app, setting SO_HOST and SO_APP_PID) → the CLI (python3 here) → the hook. A claude
# a session starts from its Bash (a shell between) inherits both and is denied, so is one a shell starts with
# SO_APP_PID=$$, and SO_HOST=app alone.
cli='import subprocess,sys; sys.exit(subprocess.run(sys.argv[1:]).returncode)'
appjs='process.env.SO_HOST = "app"; process.env.SO_APP_PID = String(process.pid)
const r = require("child_process").spawnSync(process.argv[1], process.argv.slice(2), {stdio: "inherit"}); process.exit(r.status ?? 1)'
app_run() { # $1 app | nested | shell | env, $2 mode
  local hook=(python3 -I -c "$cli" bash "$here/no-question-box.sh" "$2")
  case $1 in
    app) node -e "$appjs" "${hook[@]}" ;;
    nested) node -e "$appjs" bash -c '"$@"; exit $?' _ "${hook[@]}" ;;
    shell) bash -c 'export SO_HOST=app SO_APP_PID=$$; "$@"; exit $?' _ "${hook[@]}" ;;
    env) SO_HOST=app "${hook[@]}" ;;
  esac
}
app_check() { # $1 app | nested | shell | env, $2 mode, $3 want
  local out got
  out=$(jq -nc --arg p "$t/app/.worktrees/PROJ-1" '{tool_input: {path: $p}}' | CLAUDE_CODE_SESSION_ATTENDED=0 app_run "$1" "$2")
  got=$( [ -n "$out" ] && jq -r .hookSpecificOutput.permissionDecision <<<"$out" || echo allow)
  [ "$got" = "$3" ] || { echo "FAIL $1 $2: $got, want $3"; exit 1; }
}
app_check app ask allow
app_check app plan deny
app_check app worktree deny
app_check nested ask deny   # a claude an app session starts from its Bash: no card answers it
app_check shell ask deny    # a shell that sets SO_APP_PID to itself
app_check env ask deny      # SO_HOST=app alone
# No cwd in the input: $PWD is the start dir.
out=$(cd "$t/home" && jq -nc '{tool_input: {path: ".claude/worktrees/fix-1"}}' | CLAUDE_CODE_SESSION_ATTENDED=0 bash "$here/no-question-box.sh" worktree)
[ -z "$out" ] || { echo "FAIL no cwd in input: $out"; exit 1; }
# CLAUDE_PROJECT_DIR wins over a cwd that moved (into a worktree, a subdir): a sibling worktree stays allowed.
mkdir -p "$t/home/.claude/worktrees/b"
out=$(jq -nc --arg cwd "$t/home/.claude/worktrees/fix-1" --arg p "$t/home/.claude/worktrees/b" '{cwd: $cwd, tool_input: {path: $p}}' |
  CLAUDE_PROJECT_DIR=$t/home CLAUDE_CODE_SESSION_ATTENDED=0 bash "$here/no-question-box.sh" worktree)
[ -z "$out" ] || { echo "FAIL moved cwd: $out"; exit 1; }
# The reason names the rules file beside the hook, and it exists.
r=$(echo '{}' | CLAUDE_CODE_SESSION_ATTENDED=0 bash "$here/no-question-box.sh" ask | jq -r .hookSpecificOutput.permissionDecisionReason)
[ -f "$(grep -oE '/[^ ]*/background-sessions\.md' <<<"$r")" ] && [[ $r == *"md, Asking the user." ]] || { echo "FAIL no rules path: $r"; exit 1; }
r=$(jq -nc '{tool_input: {path: "/tmp"}}' | CLAUDE_CODE_SESSION_ATTENDED=0 bash "$here/no-question-box.sh" worktree | jq -r .hookSpecificOutput.permissionDecisionReason)
[[ $r == *"background-sessions.md, Worktrees." ]] || { echo "FAIL worktree rule section: $r"; exit 1; }
echo ok
