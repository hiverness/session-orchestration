#!/usr/bin/env bash
# Self-check for session-status without an adapter: a throwaway repo with one worktree, a worker and a coordinator
# transcript, and a stubbed `claude agents`. Also --coordinator, --watch, an adapter's notices in --changes, and
# --changes skipping a session that only started working. Run: bash session-status.test.sh [SECTION…]  (prints "ok: SECTIONS" or
# each failed section's output). Each `if section NAME; then … fi` below runs alone, in its own process on a fresh
# fixture (its own $tmp): the named ones; with no argument, all of them under CI or TEST_ALL=1, else it refuses.
# TEST_JOBS at a time (default the CPU count, 1 = one after another).
set -Eeuo pipefail; unset XDG_CONFIG_HOME XDG_CACHE_HOME   # the person-wide config.json and stamps: never the real ones
unset CLAUDECODE SO_HOST SO_APP_PID   # the same results inside Claude Code or the coordinator app and out (settings_caller, app_hosted)
here=$(cd "$(dirname "$0")" && pwd)
. "$here/../../hooks/grants.sh"
if [ -z "${TEST_SECTION:-}" ]; then
  all=$(sed -n 's/^if section \([^ ;]*\); then$/\1/p' "$0")
  # The whole suite is CI's: locally, name the section your change touches, or TEST_ALL=1.
  [ $# -gt 0 ] || [ -n "${CI:-}${TEST_ALL:-}" ] || { echo "name the section your change touches (.claude/rules/shell-tests.md): bash $0 SECTION, or TEST_ALL=1 for all; sections:" $all; exit 2; }
  [ $# -gt 0 ] || set -- $all
  for s; do grep -qx -- "$s" <<<"$all" || { echo "no section $s; sections:" $all; exit 2; }; done
  . "$here/../../test-slot.sh"
  out=$(mktemp -d); trap 'rm -rf "$out"' EXIT
  printf '%s\n' "$@" | xargs -P "${TEST_JOBS:-$(getconf _NPROCESSORS_ONLN)}" -I{} \
    bash -c 'TEST_SECTION=$2 bash "$0" > "$1/$2" 2>&1 || mv "$1/$2" "$1/$2.failed"; rc=$?; [ -z "${CI:-}" ] || echo "took $SECONDS s: $2"; exit $rc' "$0" "$out" {} ||
    { echo "xargs failed: a section didn't run (killed?)"; exit 1; }   # each wrapper exits 0, failed or not
  failed=$(cd "$out" && ls | sed -n 's/\.failed$//p')
  for s in $failed; do echo "== section $s failed (alone: bash $0 $s)"; cat "$out/$s.failed"; done
  [ -z "$failed" ] || exit 1; echo "ok:" "$@"; exit 0
fi
section() { [ "$1" = "$TEST_SECTION" ]; }
# set -E: a command failing inside a function (`run --changes >/dev/null`) reports here too, with its caller's line.
# A failed section's output can carry earlier lines from expected failures (`out=$(xr …) || rc=$?`): the last stopped it.
# It writes to fd 9, the section's own stderr, so a `$(… 2>&1)` under test never captures it.
exec 9>&2
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT; trap 'echo "failed at line $LINENO (called from ${BASH_LINENO[*]}): $BASH_COMMAND" >&9' ERR
root=$(mkdir -p "$tmp/proj" && cd "$tmp/proj" && pwd -P)
sid=11111111-2222-3333-4444-555555555555 cid=99999999-2222-3333-4444-555555555555

git -C "$root" init -q && git -C "$root" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
git -C "$root" worktree add -q -b feature/ABC-12-fix "$root/wt" && touch "$root/wt/dirty"
proj=$tmp/cfg/projects/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$root"); mkdir -p "$proj" "$tmp/bin"
echo '{"cleanupPeriodDays":400}' > "$tmp/cfg/settings.json"   # transcripts kept: no [m12 ask] unless a section asks for one
echo '{"type":"user","message":{"content":"Work on ABC-12"}}' > "$proj/$sid.jsonl"
echo '{"type":"assistant","input":{"command":"bash x/session-status --coordinator"}}' >> "$proj/$sid.jsonl"  # still a worker
echo '{"type":"assistant","message":{"content":[{"type":"text","text":"Should I use A or B?"}]}}' >> "$proj/$sid.jsonl"  # asks: on you
echo '{"type":"assistant","input":{"command":"session-status --changes"}} ABC-12 ABC-12 ABC-12 ABC-12 ABC-12 ABC-12 ABC-12 ABC-12 ABC-12 ABC-12' > "$proj/$cid.jsonl"
printf '#!/bin/sh\necho %s\n' "'[{\"sessionId\":\"$sid\",\"name\":\"fix it\",\"cwd\":\"$root\",\"state\":\"blocked\"},{\"sessionId\":\"$cid\",\"name\":\"coord\",\"cwd\":\"$root\",\"status\":\"idle\"}]'" > "$tmp/bin/claude"
chmod +x "$tmp/bin/claude"
# The run's day, pinned: `date +%F` in the tools and $runday here agree on a run that crosses midnight
# (migrate-backup/<date>, setup-<date>); while $tmp/clock exists, `date +%s` reads it and steps it a second per call;
# every other date call is the real one.
runday=$(date +%F)
printf '#!/bin/sh\n[ "$*" = +%%F ] && { echo %s; exit 0; }\n[ "$*" = +%%s ] && [ -f "%s/clock" ] && { read t < "%s/clock"; echo $((t + 1)) > "%s/clock"; echo $t; exit 0; }\nexec %s "$@"\n' \
  "$runday" "$tmp" "$tmp" "$tmp" "$(command -v date)" > "$tmp/bin/date"; chmod +x "$tmp/bin/date"

run() { (cd "$root" && HOME=$tmp XDG_STATE_HOME=$tmp/state CLAUDE_CONFIG_DIR=$tmp/cfg PATH=$tmp/bin:$PATH "$here/session-status" "$@"); }
# hosted app|nested ARGS: run ARGS as the coordinator app runs it (node, which sets SO_HOST and SO_APP_PID → the CLI,
# python3 here → session-status), or in a claude an app session started from its Bash (a shell between; inherits both).
cli='import subprocess,sys; sys.exit(subprocess.run(sys.argv[1:]).returncode)'
appjs='process.env.SO_HOST = "app"; process.env.SO_APP_PID = String(process.pid)
const r = require("child_process").spawnSync(process.argv[1], process.argv.slice(2), {stdio: "inherit"}); process.exit(r.status ?? 1)'
hosted() {
  local sh=(); [ "$1" = app ] || sh=(bash -c '"$@"; exit $?' _); shift
  (cd "$root" && HOME=$tmp XDG_STATE_HOME=$tmp/state CLAUDE_CONFIG_DIR=$tmp/cfg PATH=$tmp/bin:$PATH node -e "$appjs" ${sh[@]+"${sh[@]}"} python3 -I -c "$cli" "$here/session-status" "$@")
}
# kind ARGS: run --kind ARGS without its --disallowedTools flag (the plan section checks that flag), its exit kept.
kind() { ( set -o pipefail; run --kind "$@" | sed 's/ --disallowedTools=[^ ]*//' ); }
# Helpers more than one section uses (each section's own setup calls the ones it needs).
mkdir -p "$root/.claude"
# The terminal it runs in: none, unless T_PROG (TERM_PROGRAM) or T_MUX (TMUX) says; the app: the CLI, unless T_EP
# (CLAUDE_CODE_ENTRYPOINT) says; the coordinator app's host: none, unless T_HOST (SO_HOST) says.
init() { (cd "$1" && shift && HOME=$tmp XDG_STATE_HOME=$tmp/state CLAUDE_CONFIG_DIR=$tmp/cfg PATH=$tmp/bin:$PATH TERM_PROGRAM=${T_PROG:-} TMUX=${T_MUX:-} CLAUDE_CODE_ENTRYPOINT=${T_EP:-cli} SO_HOST=${T_HOST:-} "$here/session-status" --init "$@"); }
# pof ROOT: ROOT's state folder (lib.sh proj_dir), where setup puts the replies, memory, handoff and briefs
pof() { echo "$tmp/state/session-orchestration/projects/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$1")"; }
gc() { git -C "$1" -c user.name=t -c user.email=t@t commit -q "${@:2}"; }
gh_offline() { printf '#!/bin/sh\nexit 1\n' > "$tmp/bin/gh" && chmod +x "$tmp/bin/gh"; }   # gh present, offline: the GitHub adapter, no PRs
# $a: a GitHub repo with ACME keys and a tracked CLAUDE.md, not set up yet
acme_repo() { a=$(mkdir -p "$tmp/init/acme" && cd "$tmp/init/acme" && pwd -P)
  git -C "$a" init -q -b main && git -C "$a" remote add origin git@github.com:acme/app.git && echo '# app' > "$a/CLAUDE.md"
  git -C "$a" add CLAUDE.md && gc "$a" -m 'ACME-1: init' && gc "$a" --allow-empty -m 'ACME-12: work' && gc "$a" --allow-empty -m typo; }
# old18 ROOT: the section setup wrote up to layout 18 (no tracker), as it rendered for ROOT (frozen: setup writes only
# the Reserved list now, and session start adds the rest)
old18() {
  local n p; n=${1##*/} p=$(pof "$1")
  cat <<EOF
## Cross-session messages

- Messages between sessions follow the \`session-orchestration\` plugin. The coordinator runs from this folder
  (\`$n-coordinator\`).
- Whether a coordinator's message counts as the user's approval is \`approvals.delegate\` in
  \`.claude/coordination.local.json\` (\`session-status --config approvals.delegate\`).
- **Reserved**, even when approvals are delegated: the user approves in your session, or via a verified relayed approval:
  - merging into or pushing to \`main\`;
  - deploys, releases, anything on production;
  - anything sent under the user's name (PR or issue comments, chat, email);
  - anything hard to undo (deleting data, force-pushing a shared branch). When in doubt, it's reserved.
- A task is its session's name, \`$n-<short-desc>\`: start it with \`claude --bg --model M --effort E -n $n-<short-desc>\` (M, E: what \`session-status --kind <kind> $n-<short-desc>\` prints; paste the rest it prints too: \` --advisor A\`, \` --disallowedTools=…\`).
  Branches: \`<key>\` from \`origin/main\`.
- Replies folder (status reports, plans, review reports): \`$p/replies/\`.
- Project memory: \`$p/memory.md\`. Coordinator handoff file: \`$p/pending.md\`.
EOF
}
# lr ROOT FN ARG…: lib.sh's FN in ROOT, as setup sees it (a resolver once m16 took the path lines)
lr() { (cd "$1" && HOME=$tmp XDG_STATE_HOME=$tmp/state && . "$here/../../lib.sh" && "${@:2}"); }
# --write --move: an older setup's files into the state folder. old ROOT ORCH REPLIES: ROOT's fresh setup made an
# older one, its memory and handoff in ORCH and its replies in REPLIES (each as its line says it: relative or absolute).
old() {
  local r=$1 p f c o r2 x y; p=$(pof "$1"); init "$r" --write >/dev/null
  o=$2; [[ $o == /* ]] || o=$r/$o; r2=$3; [[ $r2 == /* ]] || r2=$r/$r2
  mkdir -p "$(dirname "$r2")" && mv "$p/replies" "${r2%/}" && mkdir -p "$o" && mv "$p/memory.md" "$p/memory" "$p/pending.md" "$o/"
  f=$r/CLAUDE.md; git -C "$r" ls-files --error-unmatch CLAUDE.md >/dev/null 2>&1 && f=$r/CLAUDE.local.md
  old18 "$r" > "$f"
  # bash 3.2 splits ${c//PAT/REP} at a / inside a quoted PAT: both go in variables
  c=$(cat "$f"); x=$p/replies/ y=$3; c=${c//"$x"/$y}; x=$p/ y=$2/; c=${c//"$x"/$y}; printf '%s\n' "$c" > "$f"
  f=$r/.claude/session-status-adapter; c=$(cat "$f"); c=${c//"$x"/$y}; printf '%s\n' "$c" > "$f"   # pending) cat 'ORCH/pending.md'
}
lst() { (cd "$1" && find . -path ./.git -prune -o -type f -print | sort | while read -r f; do echo "$f $(cksum < "$f")"; done); }
hu() { printf '{"type":"user","origin":{"kind":"human"},"timestamp":"%s","message":{"content":"%s"}}\n' "$1" "$2"; }
sess() { printf '{"sessionId":"%s","name":"%s","cwd":"%s","kind":"%s","status":"%s","state":"blocked","pid":%s}' "$1" "$2" "$root" "${5:-background}" "$3" "$4"; }
setacct() { echo "[$2]" > "$tmp/agents-$1.json"; }
calls() { cat "$tmp/calls" 2>/dev/null; : > "$tmp/calls"; }
# lproc [VAR=x…]: the pid of a detached process with that environment, living 5 minutes (python3: macOS's ps -E shows
# no environment for Apple's own /bin/sleep); its pid goes in $tmp/lprocs, the only ones the fake claude agents
# drops once they end (a fixture's made-up pid, 1 or 7, stays listed whatever ps says of it)
lproc() { env "$@" sh -c 'python3 -c "import time; time.sleep(300)" >/dev/null 2>&1 & echo $!' | tee -a "$tmp/lprocs"; }
# Settings grants (--set, --handover): CID, a coordinator that runs them; ptext ACTION, the Yes to ACTION's settings
# ask as the pane submits it (register.tsx answerText; PNAME the session's name, default rev); paneyes CID TEXT
# [ORIGIN [UUID]], that answer as a pane row (ORIGIN: another origin, empty for the pane's; UUID: the row's) in CID's
# transcript; grantf ACTION [AT [SESSION]], the
# grant the Yes writes (register.tsx writeGrant), by CID, to SESSION (default CID); nogrants: none, no stamps, no pane
# answers.
CID=c0c0c0c0-2222-3333-4444-555555555555 gdir=$tmp/.cache/session-status/grants udir=$tmp/.cache/session-status/approved
ptext() {
  [[ $1 =~ [0-9a-f]{8} ]] || return 1
  local i=${BASH_REMATCH[0]} n="\"${PNAME:-rev}\"" a
  a=${1/$i/$n ($i)}
  printf 'Approval pane answer for settings-%s: Yes, %s. Asked: %s%s? Action: %s' "$i" "${1/$i/$n}" "$(printf %s "${a:0:1}" | tr a-z A-Z)" "${a:1}" "$1"
}
paneyes() { local o=${3:-'{"kind":"plugin","name":"session-orchestration"}'}
  jq -nc --arg t "$2" --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --argjson o "$o" --arg u "${4:-}" \
    '{type: "user", origin: $o, timestamp: $ts, message: {content: $t}} + if $u == "" then {} else {uuid: $u} end' >> "$proj/$1.jsonl"; }
grantf() { local at=${2:-$(date +%s)} q; q=$(ptext "$1"); mkdir -p "$gdir"; [[ $1 =~ [0-9a-f]{8} ]]
  jq -n --arg a "$1" --arg q "$q" --arg k "settings-${BASH_REMATCH[0]}" --arg s "${3:-$CID}" --arg by "$CID" --argjson at "$at" \
    '{kind: "action", session: $s, key: $k, action: $a, quote: $q, at: $at, by: $by}' > "$gdir/act-1-$at.json"; }
nogrants() { rm -rf "$gdir" "$udir"; mkdir -p "$gdir" "$udir"; : > "$proj/$CID.jsonl"; }
# Feature grants (feature, approvals): fquote KEY OPTION SLICES COVERS ROOT UNTIL, a feature ask's answer as the pane
# submits it (register.tsx answerText: its Feature tail, SLICES and COVERS comma-separated); featf KEY SLICES COVERS
# [ROOT [AT [DAYS [ROW]]]], the grant its Yes writes (register.tsx writeGrant), by CID, AT now and DAYS 7 by default, and
# (ROW not 0) its pane row in CID's transcript (FBY: another coordinator's).
fquote() { printf 'Approval pane answer for %s: %s. Asked: Approve %s as a feature? Feature: %s of %s in %s until %sZ' "$1" "$2" "$1" \
  "${4//,/, }" "${3//,/, }" "$5" "$(jq -nr --argjson u "$6" '$u | todate | .[:16]')"; }
featf() { local at=${5:-$(date +%s)} r=${4:-$root} u q; u=$(( (at + ${6:-7} * 86400) / 60 * 60 )); q=$(fquote "$1" Yes "$2" "$3" "$r" "$u"); mkdir -p "$gdir"
  jq -n --arg k "$1" --arg s "$2" --arg c "$3" --arg r "$r" --argjson at "$at" --argjson u "$u" --arg q "$q" --arg by "${FBY:-$CID}" \
    '{kind: "feature", key: $k, root: $r, slices: ($s | split(",")), covers: ($c | split(",")), until: $u, quote: $q, at: $at, by: $by}' > "$gdir/feat-1-$at.json"
  [ "${7:-}" = 0 ] || paneyes "${FBY:-$CID}" "$q"; }
# An adapter whose tasks row ($tmp/prs: its PRs) and notices ($tmp/notices, exit $tmp/rc) the test sets; $tmp/fail
# fails tasks, $tmp/stale marks the PRs stale, $tmp/fix adds a fix line.
notices_adapter() { cat > "$root/.claude/session-status-adapter" <<EOF
#!/bin/sh
case \$1 in
  key-pattern) [ -f $tmp/keyre ] && cat $tmp/keyre || exit 2 ;;
  tasks) [ -f $tmp/fail ] && { echo boom; exit 1; }; printf '%s\t-\t\t%s\n' "\$(cat $tmp/key 2>/dev/null || echo ABC-12)" "\$([ -f $tmp/stale ] && { [ -s $tmp/prs ] && echo '(PRs as of 04:13) ' || echo '(PRs as of 04:13) | '; })\$(cat $tmp/prs 2>/dev/null)"; [ ! -f $tmp/fix ] || echo 'fix: Sign in → gh auth login' ;;
  notices) cat $tmp/notices; exit \$(cat $tmp/rc) ;;
  *) exit 2 ;;
esac
EOF
chmod +x "$root/.claude/session-status-adapter"; : > "$tmp/notices"; echo 0 > "$tmp/rc"; }
# A claude that logs its calls and answers per account: this one (cfg) and another sharing its transcript store
# (.claude-work), its sessions set by setacct.
accounts_claude() { mkdir -p "$tmp/.claude-work"; ln -sfn "$tmp/cfg/projects" "$tmp/.claude-work/projects"
cat > "$tmp/bin/claude" <<EOF
#!/bin/sh
acct=\$(basename "\${CLAUDE_CONFIG_DIR:-none}")
echo "\$acct \$*" >> "$tmp/calls"
case "\$1" in
  agents) f="$tmp/agents-\$acct.json"; [ -f "\$f" ] || { echo '[]'; exit 0; }
    # an interactive session whose process ended isn't listed, as in Claude Code (an lproc one only)
    for p in \$(jq -r '.[]? | select(.kind == "interactive") | .pid // empty' "\$f"); do ! grep -qx "\$p" "$tmp/lprocs" 2>/dev/null || ps -p "\$p" >/dev/null 2>&1 ||
      { jq --argjson p "\$p" '[.[] | select(.pid != \$p)]' "\$f" > "\$f.t" && mv "\$f.t" "\$f"; }; done
    # LIST_ENDED: like Claude Code, list a background session whose process ended as blocked (lib.sh drops it)
    if echo "\$*" | grep -q -- --all; then cat "\$f"; else jq --arg e "\${LIST_ENDED:-}" '[.[]? | select(.pid != null or (\$e != "" and .state == "blocked"))]' "\$f"; fi ;;
  stop) f="$tmp/agents-\$acct.json"   # its process ends: no pid from now on
    jq --arg id "\$2" '[.[]? | if (.sessionId | startswith(\$id)) then .pid = null else . end]' "\$f" > "\$f.t" && mv "\$f.t" "\$f"
    echo "stopped \$2" ;;
  --bg) [ "\$acct" != "\${FAIL_BG_IN:-}" ] || { echo "Workspace not trusted"; exit 1; }
    [ "\$2" != --resume ] && echo "backgrounded · abcdef12 · x" || echo "backgrounded · \$(printf %s "\$3" | cut -c1-8) · x" ;;
esac
EOF
chmod +x "$tmp/bin/claude"; : > "$tmp/calls"; }

if section board; then
# --help prints the reference's command rows, never a sweep; a --WORD the sweep doesn't take is refused, not a key
e=$(run --helpme 2>&1) && rc=0 || rc=$?
h=$(run --help --watch) && [[ $h == '| `session-status --watch '* ]] && [ "$(run -h | grep -c .)" -gt 20 ] &&
  ! run --help --nope 2>/dev/null && [ "$rc" = 2 ] && [ "$e" = 'session-status: unknown option --helpme (session-status --help)' ] ||
  { echo "--help: $h / $e"; exit 1; }
[ "$(run --coordinator)" = coord ] && [ -z "$(CLAUDE_CODE_SESSION_ID=$cid run --coordinator)" ] || { echo "--coordinator failed"; exit 1; }
# A keyed task that ran --start to test it is no coordinator (an unaddressed reply would reach it); open_pane makes it one.
tsid=14141414-2222-3333-4444-555555555555; mkdir -p "$tmp/bin5"
printf '%s\n' '{"type":"user","message":{"content":"Work on ABC-13: time the start"}}' '{"type":"assistant","input":{"command":"session-status --start"}}' > "$proj/$tsid.jsonl"
printf '#!/bin/sh\necho %s\n' "'[{\"sessionId\":\"$cid\",\"name\":\"coord\",\"cwd\":\"$root\",\"status\":\"idle\"},{\"sessionId\":\"$tsid\",\"name\":\"ABC-13-time\",\"cwd\":\"$root\",\"status\":\"idle\"}]'" > "$tmp/bin5/claude"; chmod +x "$tmp/bin5/claude"
run5() { (cd "$root" && HOME=$tmp XDG_STATE_HOME=$tmp/state CLAUDE_CONFIG_DIR=$tmp/cfg PATH=$tmp/bin5:$PATH "$here/session-status" "$@"); }
# --coordinator orders by whole-second mtime: age the coordinator's transcript a minute so the task's is strictly newer
touch -r "$proj/$cid.jsonl" "$tmp/cid.mtime"; touch -t "$(date -d "-1 min" +%Y%m%d%H%M 2>/dev/null || date -v-1M +%Y%m%d%H%M)" "$proj/$cid.jsonl"
touch "$proj/$tsid.jsonl"; [ "$(run5 --coordinator)" = coord ] &&
  printf '%s\n' '{"type":"user","message":{"content":"Task ABC-13-time (build). Time the start"}}' '{"type":"assistant","input":{"command":"session-status --start"}}' > "$proj/$tsid.jsonl" &&
  [ "$(run5 --coordinator)" = coord ] &&
  echo '{"type":"assistant","message":{"content":[{"type":"tool_use","name":"mcp__session-orchestration__open_pane"}]}}' >> "$proj/$tsid.jsonl" &&
  [ "$(run5 --coordinator | paste -sd'|' -)" = 'ABC-13-time|coord' ] || { echo "--coordinator, keyed task: $(run5 --coordinator | paste -sd'|' -)"; exit 1; }
# A keyless worker that only mentions swarm coord start in quotes or a heredoc is no coordinator (issue #772).
jq -nc '{"type":"user","message":{"content":"Fix the regex"}}' > "$proj/$tsid.jsonl"
jq -nc '{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Bash","input":{"command":"grep -E '\''foo|swarm coord start'\'' f"}}]}}' >> "$proj/$tsid.jsonl"
jq -nc '{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Bash","input":{"command":"python3 - <<'\''PY'\''\nre = r\"foo|swarm coord start\"\nPY"}}]}}' >> "$proj/$tsid.jsonl"
[ "$(run5 --coordinator)" = coord ] || { echo "--coordinator, quoted/heredoc mention: $(run5 --coordinator)"; exit 1; }
# Many coordinator Bash lines in one transcript must not hit SIGPIPE under pipefail
( set -o pipefail; . "$here/../../lib.sh"
  for _ in $(seq 500); do printf '{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Bash","input":{"command":"swarm status changes # %0200d"}}]}}\n' 0; done > "$tmp/bigcoord.jsonl"
  transcript_is_coord "$tmp/bigcoord.jsonl" ) || { echo "transcript_is_coord failed under pipefail on large transcript"; exit 1; }
rm "$proj/$tsid.jsonl"; touch -r "$tmp/cid.mtime" "$proj/$cid.jsonl"
# Scope-aware: ABC-12's worker gets its sub-coordinator, ABC-12-coordinator, first; no one else sees the sub, the sub
# itself gets the project's coordinator.
bid=12121212-2222-3333-4444-555555555555; mkdir -p "$tmp/bin4"
printf '%s\n' '{"type":"user","message":{"content":"Coordinate ABC-12: run the plan"}}' '{"type":"assistant","input":{"command":"session-status --watch ABC-12"}}' > "$proj/$bid.jsonl"
printf '#!/bin/sh\necho %s\n' "'[{\"sessionId\":\"$sid\",\"name\":\"fix it\",\"cwd\":\"$root\",\"status\":\"idle\"},{\"sessionId\":\"$cid\",\"name\":\"coord\",\"cwd\":\"$root\",\"status\":\"idle\"},{\"sessionId\":\"$bid\",\"name\":\"ABC-12-coordinator\",\"cwd\":\"$root\",\"status\":\"idle\"}]'" > "$tmp/bin4/claude"; chmod +x "$tmp/bin4/claude"
run4() { (cd "$root" && HOME=$tmp XDG_STATE_HOME=$tmp/state CLAUDE_CONFIG_DIR=$tmp/cfg PATH=$tmp/bin4:$PATH "$here/session-status" "$@"); }
[ "$(CLAUDE_CODE_SESSION_ID=$sid run4 --coordinator | paste -sd'|' -)" = 'ABC-12-coordinator|coord' ] &&
  [ "$(run4 --coordinator | paste -sd'|' -)" = coord ] && [ "$(CLAUDE_CODE_SESSION_ID=$bid run4 --coordinator | paste -sd'|' -)" = coord ] ||
  { echo "--coordinator, sub-coordinator: worker $(CLAUDE_CODE_SESSION_ID=$sid run4 --coordinator | paste -sd'|' -), none $(run4 --coordinator | paste -sd'|' -)"; exit 1; }
# Its successor (handing over: both named ABC-12-coordinator) gets the project's coordinator, not the old sub.
b2=13131313-2222-3333-4444-555555555555; printf '%s\n' '{"type":"user","message":{"content":"Coordinate ABC-12: continue from replies/ABC-12-coordinator.md"}}' > "$proj/$b2.jsonl"
printf '#!/bin/sh\necho %s\n' "'[{\"sessionId\":\"$sid\",\"name\":\"fix it\",\"cwd\":\"$root\",\"status\":\"idle\"},{\"sessionId\":\"$cid\",\"name\":\"coord\",\"cwd\":\"$root\",\"status\":\"idle\"},{\"sessionId\":\"$bid\",\"name\":\"ABC-12-coordinator\",\"cwd\":\"$root\",\"status\":\"idle\"},{\"sessionId\":\"$b2\",\"name\":\"ABC-12-coordinator\",\"cwd\":\"$root\",\"status\":\"idle\"}]'" > "$tmp/bin4/claude"
[ "$(CLAUDE_CODE_SESSION_ID=$b2 run4 --coordinator | paste -sd'|' -)" = coord ] && [ "$(CLAUDE_CODE_SESSION_ID=$sid run4 --coordinator | paste -sd'|' -)" = 'ABC-12-coordinator|coord' ] ||
  { echo "--coordinator, sub successor: $(CLAUDE_CODE_SESSION_ID=$b2 run4 --coordinator | paste -sd'|' -); $(cat "$tmp/bin4/claude")"; exit 1; }
rm "$proj/$b2.jsonl"
# Folded: while the sub lives, ABC-12's row carries `sub: STATE; plan …` from its report and plan, and the sessions
# whose first prompt names ABC-12 (the worker asking, the chunk) leave the parent's footer; ABC-12's lookup lists them.
ch=14141414-2222-3333-4444-555555555555; printf '%s\n' '{"type":"user","message":{"content":"Session task: ABC-12\nChunk: ABC-12/1"}}' > "$proj/$ch.jsonl"
sub_ls() { printf '#!/bin/sh\necho %s\n' "'[{\"sessionId\":\"$sid\",\"name\":\"fix it\",\"cwd\":\"$root\",\"state\":\"blocked\"},{\"sessionId\":\"$cid\",\"name\":\"coord\",\"cwd\":\"$root\",\"status\":\"idle\"},$1{\"sessionId\":\"$ch\",\"name\":\"ABC-12-c1\",\"cwd\":\"$root\",\"status\":\"idle\"}]'" > "$tmp/bin4/claude"; }
sub_ls "{\"sessionId\":\"$bid\",\"name\":\"ABC-12-coordinator\",\"cwd\":\"$root\",\"status\":\"idle\"},"
mkdir -p "$tmp/replies"; echo "Replies folder: \`$tmp/replies\`" > "$root/CLAUDE.local.md"
printf 'ABC-12-coordinator · ABC-12 · coding | waves 1-2\nDone: c1\n' > "$tmp/replies/ABC-12-coordinator.md"
printf '# ABC-12\n\n## Plan\n\n| # | Chunk | Kind | Deps | Touches | Est | Model/effort | Done when |\n|---|---|---|---|---|---|---|---|\n| 1 | a | build | – | `a` | 30K | opus/medium | ok |\n| 2 | b | build | – | `b` | 30K | opus/medium | ok |\n| 3 | c | build | 1 | `c` | 30K | opus/medium | ok |\n' > "$tmp/replies/ABC-12.md"
printf '## c2: done\n' > "$tmp/replies/ABC-12-build.md"
row='ABC-12    -              wt dirty:1 unpushed:? | sess:"ABC-12-coordinator" idle | sub: coding / waves 1-2; plan 1/3 landed, c1 running'
out=$(run4) && [ "$out" = "$row" ] && [ "$(run4 ABC-12)" = "$row"$'\n\nUnder ABC-12-coordinator:\n  "ABC-12-c1" idle (claude attach 14141414)\n  "fix it" blocked (claude attach 11111111)' ] ||
  { echo "fold, the parent's sweep: $out"; run4 ABC-12; exit 1; }
# The sub's own sweep keeps them; a prompt (blocked:) reaches the parent's Waiting on you.
grep -qx '  "fix it" (claude attach 11111111)' <<<"$(CLAUDE_CODE_SESSION_ID=$bid run4)" || { echo "fold, the sub's sweep"; CLAUDE_CODE_SESSION_ID=$bid run4; exit 1; }
run4 --changes ABC-12 >/dev/null
mkdir -p "$tmp/.cache/session-status/blocked"; echo "{\"time\":$(date +%s),\"tool\":\"Bash\",\"input\":\"rm x\"}" > "$tmp/.cache/session-status/blocked/$sid.json"
grep -qx '  "fix it" (claude attach 11111111) — blocked: Bash `rm x`' <<<"$(run4)" || { echo "fold, a prompt"; run4; exit 1; }
# events.blocked off: the sub's watcher drops a folded session's prompt line (its STATE word before the parenthesis)
echo '{"events": {"blocked": "off"}}' > "$root/.claude/coordination.local.json"
out=$(SESSION_STATUS_FORWARD=1 run4 --changes ABC-12) && [ "$out" = "no changes" ] || { echo "fold, events.blocked off: $out"; exit 1; }
rm "$tmp/.cache/session-status/blocked/$sid.json" "$root/.claude/coordination.local.json"
# A folded session's state flip with no prompt (idle to blocked: a word --changes keeps) doesn't wake the sub's watcher.
sed -i.bak 's/"state":"blocked"/"status":"idle"/' "$tmp/bin4/claude"; run4 --changes ABC-12 >/dev/null
mv "$tmp/bin4/claude.bak" "$tmp/bin4/claude"
out=$(run4 --changes ABC-12) && [ "$out" = "no changes" ] || { echo "fold, a state flip: $out"; exit 1; }
# --changes: a chunk landing (the plan count) is no change, the report's state is, and so is the sub going: its row
# unfolds (sub gone, ABC-12 unfinished), and its sessions are back in the footer. A restarted sub folds them again.
run4 --changes >/dev/null; printf '## c2: done\n## c1: done\n' > "$tmp/replies/ABC-12-build.md"
[ "$(run4 --changes)" = "no changes" ] || { echo "--changes, a chunk landed: $(run4 --changes)"; exit 1; }
sed -i.bak 's/· coding |/· blocked |/' "$tmp/replies/ABC-12-coordinator.md"
out=$(run4 --changes) && [ "$out" = "$(printf '%s\n' 'was: ABC-12 | sess:"ABC-12-coordinator" | sub: coding / waves 1-2' 'now: ABC-12 | sess:"ABC-12-coordinator" | sub: blocked / waves 1-2')" ] ||
  { echo "--changes, the report's state: $out"; exit 1; }
sub_ls ""; out=$(run4)
grep -q '^ABC-12 .* | sub gone, ABC-12 unfinished: blocked / waves 1-2; plan 2/3 landed$' <<<"$out" && grep -qx '  "fix it" (claude attach 11111111)' <<<"$out" &&
  ! grep -q Under <<<"$(run4 ABC-12)" && grep -q '^now: ABC-12 .*sub gone, ABC-12 unfinished' <<<"$(run4 --changes)" || { echo "sub gone: $out"; exit 1; }
printf '%s\n' '{"type":"user","message":{"content":"Coordinate ABC-12: continue from replies/ABC-12-coordinator.md"}}' > "$proj/$b2.jsonl"
sub_ls "{\"sessionId\":\"$b2\",\"name\":\"ABC-12-coordinator\",\"cwd\":\"$root\",\"status\":\"idle\"},"
out=$(run4) && grep -q '^ABC-12 .* | sub: blocked / waves 1-2; plan 2/3 landed$' <<<"$out" && ! grep -q 'fix it' <<<"$out" || { echo "restarted sub: $out"; exit 1; }
rm -r "$proj/$ch.jsonl" "$proj/$b2.jsonl" "$tmp/replies" "$root/CLAUDE.local.md"
rm "$proj/$bid.jsonl"
# A ready successor (coord-next, handover/coord.ready) goes before the old one still holding the name, though older.
nid=77777777-2222-3333-4444-555555555555; mkdir -p "$tmp/bin3"
echo '{"type":"assistant","input":{"command":"session-status --changes"}}' > "$proj/$nid.jsonl"; touch -t "$(date -d "-1 hours" +%Y%m%d%H%M 2>/dev/null || date -v-1H +%Y%m%d%H%M)" "$proj/$nid.jsonl"
printf '#!/bin/sh\necho %s\n' "'[{\"sessionId\":\"$cid\",\"name\":\"coord\",\"cwd\":\"$root\",\"status\":\"idle\"},{\"sessionId\":\"$nid\",\"name\":\"coord-next\",\"cwd\":\"$root\",\"status\":\"idle\"}]'" > "$tmp/bin3/claude"; chmod +x "$tmp/bin3/claude"
run3() { (cd "$root" && HOME=$tmp XDG_STATE_HOME=$tmp/state CLAUDE_CONFIG_DIR=$tmp/cfg PATH=$tmp/bin3:$PATH "$here/session-status" "$@"); }
[ "$(run3 --coordinator | paste -sd' ' -)" = 'coord coord-next' ] || { echo "--coordinator, successor not ready: $(run3 --coordinator)"; exit 1; }
hod=$tmp/.cache/session-status/handover; mkdir -p "$hod"; echo other > "$hod/coord.ready"
[ "$(run3 --coordinator | paste -sd' ' -)" = 'coord coord-next' ] || { echo "--coordinator, another id ready: $(run3 --coordinator)"; exit 1; }
echo "$nid" > "$hod/coord.ready"
[ "$(run3 --coordinator | paste -sd' ' -)" = 'coord-next coord' ] || { echo "--coordinator, successor ready: $(run3 --coordinator)"; exit 1; }
# A Desktop successor, listed under its start_session title, is found by the id it recorded in coord.next.
printf '#!/bin/sh\necho %s\n' "'[{\"sessionId\":\"$cid\",\"name\":\"coord\",\"cwd\":\"$root\",\"status\":\"idle\"},{\"sessionId\":\"$nid\",\"name\":\"Coordinator handover\",\"cwd\":\"$root\",\"status\":\"idle\"}]'" > "$tmp/bin3/claude"
echo "$nid" > "$hod/coord.next"
[ "$(run3 --coordinator | paste -sd'|' -)" = 'Coordinator handover|coord' ] || { echo "--coordinator, Desktop successor ready: $(run3 --coordinator)"; exit 1; }
rm -f "$proj/$nid.jsonl" "$hod/coord.ready" "$hod/coord.next"
# --coordinator-of: a subproject with its own config has its own coordinator; a plain subfolder is this one's.
mkdir -p "$root/sub/.claude" "$root/plain" "$tmp/bin2"; echo '{}' > "$root/sub/.claude/coordination.local.json"
printf '#!/bin/sh\necho "${AGENTS_JSON:-[]}"\n' > "$tmp/bin2/claude"; chmod +x "$tmp/bin2/claude"
of() { (cd "$root" && HOME=$tmp XDG_STATE_HOME=$tmp/state CLAUDE_CONFIG_DIR=$tmp/cfg PATH=$tmp/bin2:$PATH "$here/session-status" --coordinator-of "$@" 2>&1); }
out=$(AGENTS_JSON="[{\"sessionId\":\"s9\",\"name\":\"sub-coordinator\",\"cwd\":\"$root/sub\",\"status\":\"idle\"}]" of sub) &&
  [ "$out" = sub-coordinator ] || { echo "--coordinator-of, running: $out"; exit 1; }
out=$(of sub) && { echo "--coordinator-of, not running: exit 0"; exit 1; }; [[ $out == *"sub-coordinator ("*") isn't running"* ]] ||
  { echo "--coordinator-of, not running: $out"; exit 1; }
rc=0; out=$(of sub --start) || rc=$?
[ "$rc" = 5 ] && [ "$out" = "no terminal opens it here (config terminal): run in a new terminal: cd $(printf %q "$root/sub") && claude --model opus --effort medium -n sub-coordinator 'Act as a coordinator'" ] ||
  { echo "--coordinator-of --start: $out"; exit 1; }
# coord_start's model: config plan.models.coordinator
echo '{"plan": {"models": {"coordinator": "sonnet/high"}}}' > "$root/sub/.claude/coordination.local.json"
[[ $(of sub --start) == *"claude --model sonnet --effort high -n sub-coordinator"* ]] || { echo "--coordinator-of --start, plan.models.coordinator"; exit 1; }
# features.remote: the coordinator starts with Remote Control, the flag before its -n
echo '{"features": {"remote": true}}' > "$root/sub/.claude/coordination.local.json"
[[ $(of sub --start) == *"claude --model opus --effort medium --remote-control -n sub-coordinator 'Act as a coordinator'" ]] || { echo "--coordinator-of --start, features.remote: $(of sub --start)"; exit 1; }
echo '{}' > "$root/sub/.claude/coordination.local.json"
rc=0; out=$(of plain) || rc=$?
[ "$rc" = 4 ] && [[ $out == *"has no coordinator of its own"* ]] || { echo "--coordinator-of, covered: rc=$rc $out"; exit 1; }
[[ $(of plain --start) == *"claude --model opus --effort medium -n plain-coordinator"* ]] || { echo "--coordinator-of --start, covered"; exit 1; }
out=$(AGENTS_JSON="[{\"sessionId\":\"s8\",\"name\":\"plain-coordinator\",\"cwd\":\"$root/plain\",\"status\":\"idle\"}]" of plain) &&
  [ "$out" = plain-coordinator ] || { echo "--coordinator-of, opened before its setup: $out"; exit 1; }
rc=0; out=$(of .) || rc=$?; [ "$rc" = 2 ] || { echo "--coordinator-of its own root: rc=$rc $out"; exit 1; }
rc=0; out=$(of '') || rc=$?; [ "$rc" = 2 ] || { echo "--coordinator-of '': rc=$rc $out"; exit 1; }
rm -rf "$root/sub" "$root/plain"
# --inbox-add --root DIR: project a's coordinator queues to project b's inbox (another account's, as far as the file
# goes); refused: a DIR that isn't a root, a replies folder git would commit, a relay block, a caller that isn't a's
# coordinator, features.accounts off.
pt=$(cd "$tmp" && pwd -P); pa=$pt/xa/a pb=$pt/xb/b pc=$pt/xc/c; mkdir -p "$pa/.claude" "$pb/.claude" "$pc/.claude" "$tmp/xd/e/.claude"
echo '{}' > "$tmp/xd/e/.claude/coordination.local.json"   # a root not set up: no replies folder
echo '{"features": {"accounts": true}}' > "$pa/.claude/coordination.local.json"
echo '{}' > "$pb/.claude/coordination.local.json"; echo '{}' > "$pc/.claude/coordination.local.json"
echo "Replies folder: \`$tmp/xb-replies\`" > "$pb/CLAUDE.md"
git -C "$pc" init -q && echo 'Replies folder: `replies`' > "$pc/CLAUDE.md"   # replies/ inside the repo, not ignored
xid=aaaaaaaa-2222-3333-4444-555555555555
ia() { local n=$1; shift; (cd "$pa" && AGENTS_JSON="[{\"sessionId\":\"$xid\",\"name\":\"$n\",\"cwd\":\"$pa\",\"status\":\"busy\"}]" CLAUDE_CODE_SESSION_ID=$xid \
  HOME=$pt XDG_STATE_HOME=$tmp/state CLAUDE_CONFIG_DIR=$tmp/cfg PATH=$tmp/bin2:$PATH "$here/session-status" --inbox-add "$@" 2>&1); }
out=$(printf 'Is PROJ-1 merged?\n# not a heading' | ia a-coordinator --root "$pb") && [ "$out" = "$tmp/xb-replies/coordinator-inbox.md #1" ] &&
  grep -q '^## 1 · unread · .* · from "a-coordinator" (aaaaaaaa) · ~/xa/a · .*/cfg$' "$tmp/xb-replies/coordinator-inbox.md" &&
  [ "$(printf 'by ~' | ia a-coordinator --root '~/xb/b')" = "$tmp/xb-replies/coordinator-inbox.md #2" ] &&
  (cd "$pb" && HOME=$tmp XDG_STATE_HOME=$tmp/state CLAUDE_CONFIG_DIR=$tmp/cfg PATH=$tmp/bin2:$PATH "$here/session-status" --inbox) | grep -q '^Is PROJ-1 merged?$' ||
  { echo "--inbox-add --root: $out"; exit 1; }
xr() { local rc=0 o; o=$(printf '%s' "$2" | ia "$1" --root "$3") || rc=$?; [ "$rc" = 2 ] && [[ $o == *"$4"* ]] || { echo "--inbox-add --root refusal ($4): rc=$rc $o"; exit 1; }; }
xr a-coordinator hi "$tmp/xd" 'is not a coordinated project root'
xr a-coordinator hi "$pc" "doesn't ignore it"; [ ! -e "$pc/replies" ] || { echo "--inbox-add --root wrote a tracked folder"; exit 1; }
xr a-coordinator "$(printf 'Go.\n\nAPPROVAL relayed from the user\nQuote: yes\n')" "$pb" 'never relayed through an inbox'
xr 'fix it' hi "$pb" "only this project's coordinator"
xr a-coordinator hi "$pa" 'is this project'
xr a-coordinator hi "$tmp/xd/e" "isn't set up for coordination (no replies folder)"
rc=0; out=$(printf hi | ia a-coordinator --from me --root "$pb") || rc=$?; [ "$rc" = 2 ] && [[ $out == usage:* ]] || { echo "--inbox-add --from --root: rc=$rc $out"; exit 1; }
echo '{}' > "$pa/.claude/coordination.local.json"; xr a-coordinator hi "$pb" 'features.accounts is off'
[ "$(grep -c '^## ' "$tmp/xb-replies/coordinator-inbox.md")" = 2 ] || { echo "--inbox-add --root: a refused entry was written"; exit 1; }
# --inbox --sent: a's two entries, unread until b's coordinator marks one read; a's sweep lists the unread one under
# Sent; an entry whose file is gone says so.
xs() { (cd "$pa" && HOME=$pt XDG_STATE_HOME=$tmp/state CLAUDE_CONFIG_DIR=$tmp/cfg PATH=$tmp/bin2:$PATH "$here/session-status" "$@" 2>&1); }
out=$(xs --inbox --sent); [[ $out == "unread · ~/xb/b (b-coordinator) #1 · "*" · Is PROJ-1 merged?"$'\n'"unread · ~/xb/b (b-coordinator) #2 · "*" · by ~" ]] ||
  { echo "--inbox --sent, unread: $out"; exit 1; }
(cd "$pb" && HOME=$tmp XDG_STATE_HOME=$tmp/state CLAUDE_CONFIG_DIR=$tmp/cfg PATH=$tmp/bin2:$PATH "$here/session-status" --inbox --read 1) >/dev/null
out=$(xs --inbox --sent); [[ $out == "read · ~/xb/b (b-coordinator) #1 · "*$'\n'"unread · ~/xb/b (b-coordinator) #2 · "* ]] || { echo "--inbox --sent, one read: $out"; exit 1; }
out=$(xs); [[ $out == *$'\nSent (session-status --inbox --sent):\n  * queued in b-coordinator'"'s inbox #2 (~/xb/b), "*": by ~"* ]] && [[ $out != *"inbox #1"* ]] ||
  { echo "sweep, Sent footer: $out"; exit 1; }
# the watcher takes no news from it: these are a's own messages
echo '{"features": {"accounts": true}}' > "$pa/.claude/coordination.local.json"
xs --changes >/dev/null; printf 'third' | ia a-coordinator --root "$pb" >/dev/null; [ "$(xs --changes)" = "no changes" ] || { echo "--changes, a sent entry: $(xs --changes)"; exit 1; }
# recreated: b's new #1 (another time) isn't a's
mv "$tmp/xb-replies/coordinator-inbox.md" "$tmp/xb-replies/x"; printf '\n## 1 · unread · 01-01 00:00 · from w\nnot a\n' > "$tmp/xb-replies/coordinator-inbox.md"
[[ $(xs --inbox --sent) == "gone · ~/xb/b (b-coordinator) #1 · "*$'\n'"gone · ~/xb/b (b-coordinator) #2 · "*$'\n'"gone · ~/xb/b (b-coordinator) #3 · "* ]] && [[ $(xs) != *Sent* ]] || { echo "--inbox --sent, gone: $(xs --inbox --sent)"; exit 1; }
# --inbox-add --to NAME (the reply tool's to that took nothing live): another registered project's coordinator (or its
# -next) gets it in its own inbox, under --root's rules (a task session is refused); any other name, this project's.
# $pt/xz/a, registered newest, shares a's name: a's own name still stays in a's inbox.
reg=$tmp/state/session-orchestration/coordinators.tsv; mkdir -p "${reg%/*}" "$pt/xz/a/.claude"; echo '{}' > "$pt/xz/a/.claude/coordination.local.json"
printf '%s\tcfg\t1\n%s\tcfg\t2\n%s\tcfg\t3\n' "$pa" "$pb" "$pt/xz/a" > "$reg"
echo "Replies folder: \`$tmp/xa-replies\`" > "$pa/CLAUDE.md"
ti() { printf '%s' "$2" | ia "$1" --to "$3" "$xid"; }
[ "$(ti a-coordinator to-b b-coordinator)" = "$tmp/xb-replies/coordinator-inbox.md #2" ] &&
  [ "$(ti a-coordinator to-b-next b-coordinator-next)" = "$tmp/xb-replies/coordinator-inbox.md #3" ] &&
  grep -q '^## 2 · unread · .* · from "a-coordinator" (aaaaaaaa) · ~/xa/a · .*/cfg$' "$tmp/xb-replies/coordinator-inbox.md" &&
  [ "$(ti a-coordinator own a-coordinator)" = "$tmp/xa-replies/coordinator-inbox.md #1" ] &&
  [ "$(ti a-coordinator sub ABC-1-coordinator)" = "$tmp/xa-replies/coordinator-inbox.md #2" ] ||
  { echo "--inbox-add --to: $(ti a-coordinator x b-coordinator)"; exit 1; }
rc=0; out=$(ti 'fix it' hi b-coordinator) || rc=$?; [ "$rc" = 2 ] && [[ $out == *"only this project's coordinator"* ]] &&
  [ "$(grep -c '^## ' "$tmp/xb-replies/coordinator-inbox.md")" = 3 ] || { echo "--inbox-add --to, a task session: rc=$rc $out"; exit 1; }
rm -rf "$reg" "$pa/CLAUDE.md" "$tmp/xa-replies" "$pt/xz"
# --coordinators: none until a coordinator's --start registers its root; --start asks for a purpose while it's unset,
# --purpose writes it; a registered root no longer set up is skipped; the live one (or its -next successor) shows running, under any account; one with no replies folder, no inbox.
[[ $(run --coordinators) == "(none registered yet"* ]] || { echo "--coordinators, empty: $(run --coordinators)"; exit 1; }
# --remote add/remove: the person's coordinators on other computers, listed under Remote even with no local one
for a in "add" "add x" "add x --purpose" "add x --porpose y" "add 'a b' --purpose y" "add x --purpose ''" "remove" "remove x y" "list x"; do
  rc=0; eval "run --remote $a" >/dev/null 2>&1 || rc=$?; [ "$rc" = 2 ] || { echo "--remote $a: rc=$rc"; exit 1; }
done
rc=0; run --remote remove nobody 2>/dev/null || rc=$?; [ "$rc" = 2 ] || { echo "--remote remove, absent: rc=$rc"; exit 1; }
[ "$(run --remote add lap-coordinator --purpose "$(printf 'the\tlaptop')")" = "added lap-coordinator · the laptop" ] &&
  run --remote add lap-coordinator --purpose 'the laptop, again' >/dev/null &&
  [ "$(grep -c . "$tmp/state/session-orchestration/remote.tsv")" = 1 ] || { echo "--remote add: $(cat "$tmp/state/session-orchestration/remote.tsv")"; exit 1; }
out=$(run --coordinators) && [[ $out == "(none registered yet"*$'\n\nRemote (coordinators on other computers and accounts):'*$'\n  lap-coordinator · another computer (Remote Control): SendMessage by name while this session is connected to Remote Control · the laptop, again' ]] ||
  { echo "--coordinators, Remote only: $out"; exit 1; }
[ "$(run --remote remove lap-coordinator)" = "removed lap-coordinator" ] && [[ $(run --coordinators) != *Remote* ]] || { echo "--remote remove: $(run --coordinators)"; exit 1; }
out=$(run --start) && [[ $out == *$'\n## Purpose\n(none: '* ]] || { echo "--start, no purpose: $out"; exit 1; }
rc=0; run --purpose '' 2>/dev/null || rc=$?; [ "$rc" = 2 ] || { echo "--purpose '': rc=$rc"; exit 1; }
run --purpose "$(printf 'this machine\x27s\tsetup')" && [ "$(run --config coordinator.purpose)" = "this machine's setup" ] &&
  [[ $(run --start) != *'## Purpose'* ]] || { echo "--purpose: $(run --config coordinator.purpose)"; exit 1; }
# An app-hosted coordinator's --start (hosted app) marks its row `app` (--inbox-add --hold holds for it); one that only inherited the
# variables (a claude an app session started from its Bash) or a terminal one leaves no mark; --coordinators lists
# the four-field row.
reg=$tmp/state/session-orchestration/coordinators.tsv
out=$(hosted app --start) && [ "$(cut -f4 "$reg")" = app ] && [[ $(run --coordinators) == "proj-coordinator · "*" · this machine's setup" ]] &&
  out=$(hosted nested --start) && [ "$(awk -F'\t' '{ print NF }' "$reg")" = 3 ] &&
  out=$(hosted app --start) && out=$(run --start) && [ "$(awk -F'\t' '{ print NF }' "$reg")" = 3 ] || { echo "--start, the app mark: $(cat -t "$reg")"; exit 1; }
printf '%s\t%s\t1\n%s\t/x/.claude-work\t2\n' "$pb" "$tmp/cfg" "$pt/gone" >> "$tmp/state/session-orchestration/coordinators.tsv"
echo '{"coordinator": {"purpose": "requests to the IT team"}}' > "$pb/.claude/coordination.local.json"
out=$(run --coordinators) && [ "$(grep -c . <<<"$out")" = 2 ] &&
  [[ $(head -1 <<<"$out") == "proj-coordinator · "*" · not running, this project, no inbox (not set up for coordination: no replies folder) · this machine's setup" ]] &&
  [[ $(tail -1 <<<"$out") == "b-coordinator · "*"/xb/b · "*"cfg · not running · requests to the IT team" ]] || { echo "--coordinators: $out"; exit 1; }
# --parent: a session name or --clear, written to the person file; --coordinators shows it as `reports to NAME`.
for a in "" "'a b'" "'-x'"; do rc=0; eval "run --parent $a" >/dev/null 2>&1 || rc=$?; [ "$rc" = 2 ] || { echo "--parent $a: rc=$rc"; exit 1; }; done
run --parent org-coordinator && [ "$(run --config coordinator.parent)" = org-coordinator ] &&
  [[ $(run --coordinators | head -1) == *" · not running, this project, no inbox ("*"), reports to org-coordinator · this machine's setup" ]] &&
  run --parent --clear && [ -z "$(run --config coordinator.parent)" ] && [ "$(run --config coordinator.purpose)" = "this machine's setup" ] ||
  { echo "--parent: $(run --config coordinator.parent) $(run --coordinators | head -1)"; exit 1; }
# co NAME [JSON FIELDS [FLAG]]: the last --coordinators row with NAME live in b's root
co() { (cd "$root" && AGENTS_JSON="[{\"sessionId\":\"s7\",\"name\":\"$1\",\"cwd\":\"$pb\",\"status\":\"idle\"${2:-}}]" HOME=$pt XDG_STATE_HOME=$tmp/state \
  CLAUDE_CONFIG_DIR=$tmp/cfg PATH=$tmp/bin2:$PATH "$here/session-status" --coordinators ${3:+"$3"} | tail -1); }
# The host: a live interactive one whose process has SO_HOST=app in its environment runs in the app, another in a
# terminal; --tsv gives the same row in fields, the role's name first and the live session's last (a successor's
# NAME-next: the app starts and resumes the role under the first).
apid=$(lproc SO_HOST=app)
[[ $(co b-coordinator ",\"kind\":\"interactive\",\"pid\":$apid") == "b-coordinator · "*" · running in the app · requests to the IT team" ]] &&
  [[ $(co b-coordinator ',"kind":"interactive","pid":1') == "b-coordinator · "*" · running in a terminal · "* ]] &&
  [ "$(co b-coordinator ",\"kind\":\"interactive\",\"pid\":$apid" --tsv)" = "$(printf 'b-coordinator\t%s\t%s\trunning\tapp\t\t\t1\t\trequests to the IT team\tb-coordinator' "$pb" "$tmp/cfg")" ] &&
  [ "$(co b-coordinator-next ",\"kind\":\"interactive\",\"pid\":$apid" --tsv)" = "$(printf 'b-coordinator\t%s\t%s\trunning\tapp\t\t\t1\t\trequests to the IT team\tb-coordinator-next' "$pb" "$tmp/cfg")" ] &&
  [ "$(co x '' --tsv)" = "$(printf 'b-coordinator\t%s\t%s\tnot-running\t\t\t\t1\t\trequests to the IT team\t' "$pb" "$tmp/cfg")" ] ||
  { echo "--coordinators, host: $(co b-coordinator ",\"kind\":\"interactive\",\"pid\":$apid"; co b-coordinator ",\"kind\":\"interactive\",\"pid\":$apid" --tsv | cat -t)"; exit 1; }
kill "$apid" 2>/dev/null || :
# A successor shows by the name it runs under: NAME-next, or a Desktop app title recorded by id in NAME.next.
[[ $(co b-coordinator-next) == "b-coordinator-next · "*" · running · requests to the IT team" ]] || { echo "--coordinators, -next: $(co b-coordinator-next)"; exit 1; }
mkdir -p "$pt/.cache/session-status/handover"; echo s7 > "$pt/.cache/session-status/handover/b-coordinator.next"
[[ $(co 'App title') == "App title · "*" · running · "* ]] || { echo "--coordinators, Desktop successor: $(co 'App title')"; exit 1; }
rm -rf "$pt/.cache/session-status/handover"
# An empty purpose is no purpose (not jq's `null`).
echo '{"coordinator": {"purpose": ""}}' > "$pb/.claude/coordination.local.json"
[[ $(co x) == *" · not running · (no purpose set"* ]] || { echo "--coordinators, empty purpose: $(co x)"; exit 1; }
# The Remote block follows the local list.
run --remote add lap-coordinator --purpose 'the laptop' >/dev/null
rc=0; out=$(run --remote add b-coordinator --purpose 'the same project, there' 2>&1) || rc=$?
[ "$rc" = 2 ] && [[ $out == "--remote add: b-coordinator is also this computer's coordinator of "*"/xb/b, so "* ]] || { echo "--remote add, a local coordinator's name: rc=$rc $out"; exit 1; }
out=$(run --coordinators) && [[ $out == "proj-coordinator · "*$'\n\nRemote ('*$'\n  lap-coordinator · another computer (Remote Control): SendMessage by name while this session is connected to Remote Control · the laptop' ]] || { echo "--coordinators, with Remote: $out"; exit 1; }
run --remote remove lap-coordinator >/dev/null
rm -rf "$tmp/xa" "$tmp/xb" "$tmp/xc" "$tmp/xd" "$tmp/xb-replies"
run --changes >/dev/null; (sleep 2; touch "$root/wt/dirty2") & toucher=$!; trap 'kill $toucher 2>/dev/null || true; rm -rf "$tmp"' EXIT
[ "$(run --watch --every x)" = "--every needs a positive number of seconds" ] && [ "$(run --watch --every 1)" = "$(printf 'was: %s\nnow: %s' "$(run ABC-12 | sed 's/dirty:2/dirty:1/')" "$(run ABC-12)")" ] ||
  { echo "--watch failed"; exit 1; }
rm "$root/wt/dirty2"
diff <(run) - <<EOF && diff <(run ABC-12) - <<EOF2
ABC-12    -              wt dirty:1 unpushed:? | sess:"fix it" blocked

Waiting on you:
  "fix it" (claude attach 11111111)

Stale:
  * session "fix it" (11111111) ABC-12: decision not on the pane
EOF
ABC-12    -              wt dirty:1 unpushed:? | sess:"fix it" blocked
EOF2
# A last turn that asks only in what it sent the coordinator (a reply's text, a SendMessage summary) asks too.
cp "$proj/$sid.jsonl" "$tmp/t.keep"
sent() { sed '$d' "$tmp/t.keep" > "$proj/$sid.jsonl"; run | grep -c 'Waiting on you'
  echo "{\"type\":\"assistant\",\"message\":{\"content\":[{\"type\":\"tool_use\",\"id\":\"r1\",\"name\":\"$1\",\"input\":$2}]}}" >> "$proj/$sid.jsonl"
  run | grep -c 'Waiting on you'; }
[ "$(sent mcp__session-orchestration__reply '{"text":"ABC-12 · b · blocked\nBlocker: A or B? your call"}')" = "$(printf '0\n1')" ] &&
  [ "$(sent SendMessage '{"to":"c","summary":"A or B?","message":"x"}')" = "$(printf '0\n1')" ] &&
  [ "$(sent mcp__session-orchestration__reply '{"text":"ABC-12 · b · coding"}')" = "$(printf '0\n0')" ] &&
  [ "$(sent mcp__session-orchestration__reply '{"text":"ABC-12 · b · merged; the release is on you"}')" = "$(printf '0\n1')" ] &&
  [ "$(sent mcp__session-orchestration__reply '{"text":"ABC-12 · b · merged; the release is on you","done":true}')" = "$(printf '0\n0')" ] &&
  [ "$(sent mcp__session-orchestration__reply '{"text":"ABC-12 · b · merged. Release now?","done":true}')" = "$(printf '0\n1')" ] &&
  [ "$(sent mcp__session-orchestration__reply '{"text":"ABC-12 · b · done\n! plugin-release b","done":true}')" = "$(printf '0\n1')" ] || { echo "an ask in a reply failed"; exit 1; }
mv "$tmp/t.keep" "$proj/$sid.jsonl"

# Notices: a new one is a change, one going away isn't; a failure keeps the last good ones, and its wording changing
# isn't a change; exit 2 = unsupported.
notices_adapter
run --changes >/dev/null; echo "DM from Ann: hi" > "$tmp/notices"
[ "$(run --changes)" = "now:   * DM from Ann: hi" ] && [ "$(run ABC-12 | grep -c Notices)" = 0 ] &&
  echo "no login" > "$tmp/notices" && echo 1 > "$tmp/rc" && [ "$(run --changes)" = "now:   * (failed) no login" ] && [ "$(run | grep -c 'Ann: hi')" = 1 ] &&
  echo "teams: msgraph server_error error" > "$tmp/notices" && [ "$(run --changes)" = "now:   * (failed) teams" ] &&
  echo "teams: msgraph unknown_error error" > "$tmp/notices" && [ "$(run --changes)" = "no changes" ] &&
  echo "teams: msgraph auth_error error" > "$tmp/notices" && [ "$(run --changes)" = "now:   * (failed) teams: sign-in" ] &&
  : > "$tmp/notices" && echo 0 > "$tmp/rc" && [ "$(run --changes)" = "no changes" ] &&
  echo "mail Lee: Q [PROJ-7] — asks about it" > "$tmp/notices" && run --changes >/dev/null &&
  echo "mail Lee: Q [PROJ-7] — wants an answer" > "$tmp/notices" && [ "$(run --changes)" = "no changes" ] &&
  echo "mail Lee: Q2 [PROJ-7] — wants an answer" > "$tmp/notices" && [ "$(run --changes)" = "now:   * mail Lee: Q2 [PROJ-7] — wants an answer" ] &&
  echo "mail Lee: A — B — why" > "$tmp/notices" && run --changes >/dev/null &&
  echo "mail Lee: A — C — why2" > "$tmp/notices" && [ "$(run --changes)" = "now:   * mail Lee: A — C — why2" ] &&
  echo "deploy prod — failed" > "$tmp/notices" && run --changes >/dev/null &&
  echo "deploy prod — fixed" > "$tmp/notices" && [ "$(run --changes)" = "now:   * deploy prod — fixed" ] &&
  echo junk > "$tmp/notices" && echo 2 > "$tmp/rc" && [ "$(run | grep -c Notices)" = 0 ] || { echo "notices failed"; exit 1; }
# A reader that stops early (`| head -1`) ends the run: the EXIT trap's killtree (a notices source ran) once read the
# unsent output as child pids and recursed for days. Only bash 3.2 (macOS's /bin/bash) shows it, so the run uses
# /bin/bash; the alarm (142, long enough for a loaded machine) turns the hang into a failure and kills the run's whole
# process group, so no stuck child outlives the test. Then killtree still kills a live tree, leaves first.
rc=0; (cd "$root" && HOME=$tmp XDG_STATE_HOME=$tmp/state CLAUDE_CONFIG_DIR=$tmp/cfg PATH=$tmp/bin:$PATH \
  perl -e '$p = fork // die; if (!$p) { setpgrp(0, 0); exec @ARGV } $SIG{ALRM} = sub { kill "KILL", -$p; exit 142 };
    alarm 120; waitpid $p, 0; exit($? & 127 ? 128 + ($? & 127) : $? >> 8)' /bin/bash "$here/session-status") 2>/dev/null | head -1 >/dev/null || rc=${PIPESTATUS[0]}
[ "$rc" != 142 ] || { echo "a closed reader hangs the exit"; exit 1; }
eval "$(sed -n '/^killtree() {/,/^}/p' "$here/swarm")"
bash -c 'sleep 300 & bash -c "sleep 300 & wait" & wait' & tree=$!
below=; for _ in $(seq 100); do below=$(pgrep -P "$tree" | xargs -n1 pgrep -P || true); [ -z "$below" ] || break; sleep 0.1; done   # the inner bash's sleep, once the tree is up
[ -n "$below" ] || { echo "the killtree test's process tree never came up"; exit 1; }
killtree "$tree"; wait "$tree" 2>/dev/null || true
[ -n "$below" ] && ! kill -0 "$tree" 2>/dev/null && ! ps -p "$(echo $below | tr ' ' ,)" >/dev/null ||
  { echo "killtree left part of a live tree"; exit 1; }
# Git Bash/MSYS/Cygwin ps rejects -A and -o, and prints `[status] PID PPID ...` on `ps -e` after a header: killtree
# falls back quietly and still kills the whole tree.
real_ps=$(command -v ps)
mkdir -p "$tmp/msys"
cat > "$tmp/msys/ps" <<EOF
#!/bin/sh
[ "\$1" = -e ] || { echo "ps: unknown option -- \${1#-}" >&2; exit 1; }
echo "      PID    PPID    PGID     WINPID   TTY         UID    STIME COMMAND"
"$real_ps" -A -o pid= -o ppid= | awk 'NR % 2 == 0 { printf "I %7d %7d %7d %10d ? 1000 00:00:00 sh\n", \$1, \$2, \$1, \$1; next }
  { printf "  %7d %7d %7d %10d ? 1000 00:00:00 sh\n", \$1, \$2, \$1, \$1 }'
EOF
chmod +x "$tmp/msys/ps"
bash -c 'sleep 300 & bash -c "sleep 300 & wait" & wait' & tree=$!
below=; for _ in $(seq 100); do below=$(pgrep -P "$tree" | xargs -n1 pgrep -P || true); [ -z "$below" ] || break; sleep 0.1; done
[ -n "$below" ] || { echo "the msys killtree test's process tree never came up"; exit 1; }
err=$(PATH=$tmp/msys:$PATH killtree "$tree" 2>&1); wait "$tree" 2>/dev/null || true
[ -z "$err" ] && ! kill -0 "$tree" 2>/dev/null && ! ps -p "$(echo $below | tr ' ' ,)" >/dev/null ||
  { echo "msys killtree fallback failed: err=$err"; exit 1; }
# The plugin-feedback footer: on a coordinator's board once a day, never a worker's, the --changes child's or the pane's.
mkdir -p "$tmp/state/session-orchestration/feedback/bugfixes"
printf '# t\n- seen: 2026-01-01\n- status: open\n' > "$tmp/state/session-orchestration/feedback/bugfixes/t.md"
export CLAUDE_CODE_SESSION_ID=$cid
run --changes >/dev/null; [ "$(run --changes)" = "no changes" ] && [ "$(SESSION_STATUS_NO_FEEDBACK=1 run | grep -c 'plugin feedback')" = 0 ] &&
  [ "$(CLAUDE_CODE_SESSION_ID=$sid run | grep -c 'plugin feedback')" = 0 ] &&
  [ "$(run | grep -c 'plugin feedback: 1 open')" = 1 ] && [ "$(run | grep -c 'plugin feedback')" = 0 ] && unset CLAUDE_CODE_SESSION_ID &&
  rm -r "$tmp/state" || { echo "feedback footer failed"; exit 1; }
# The plugin coordinator (feedback.repo_dir names this root): each open plugin case is a --changes line, so a new one
# wakes its watcher; one seen again (it moves up the list) or closing doesn't.
fbd=$tmp/state/session-orchestration/feedback/bugfixes; mkdir -p "$tmp/.config/session-orchestration" "$fbd"
echo "{\"feedback\": {\"repo_dir\": \"$root\"}}" > "$tmp/.config/session-orchestration/config.json"
printf '#!/bin/sh\n[ "$1" != issue ] || cat "%s"\n' "$tmp/issues" > "$tmp/bin/gh" && chmod +x "$tmp/bin/gh"; : > "$tmp/issues"   # no issues, offline
run --changes >/dev/null; printf '# B case\n- seen: 2026-01-01, 2026-01-02\n- status: open\n' > "$fbd/b.md"
printf '# A case\n- seen: 2026-01-01\n- status: open\n' > "$fbd/a.md"
[ "$(run --changes)" = "now:   * A case ($fbd/a.md)"$'\n'"now:   * B case ($fbd/b.md)" ] &&
  printf '# A case\n- seen: 2026-01-01, 2026-01-02, 2026-01-03\n- status: open\n' > "$fbd/a.md" && [ "$(run --changes)" = "no changes" ] &&
  printf '# A case\n- seen: 2026-01-01\n- status: dropped\n' > "$fbd/a.md" &&
  [ "$(run --changes)" = "no changes" ] && rm -r "$tmp/state" "$tmp/.config" || { echo "plugin coordinator's Feedback lines failed"; exit 1; }
# Its upstream issues: a new one without a case is a --changes line; a case naming its URL takes it off quietly.
mkdir -p "$tmp/.config/session-orchestration" "$fbd"; echo "{\"feedback\": {\"repo_dir\": \"$root\"}}" > "$tmp/.config/session-orchestration/config.json"
: > "$tmp/issues"
repo=$(bash "$here/feedback" repo); run --changes >/dev/null
printf '5\tsomeone\n' > "$tmp/issues"; rm -f "${fbd%/*}"/.issues-*
[ "$(run --changes)" = "now:   * #5 by someone (https://github.com/$repo/issues/5)" ] || { echo "plugin coordinator's Issues lines failed"; exit 1; }
# --start lists both, so Start runs neither (features/plugin-coordinator.md): no case, then the issue.
o=$(run --start 2>&1)
[[ $o == *$'\n## Feedback (feedback list --plugin)\n(none)\n\n## Issues (feedback issues)\n#5 by someone (https://github.com/'"$repo"$'/issues/5)\n\n## Coordination config\n'* ]] ||
  { echo "--start, plugin coordinator's Feedback and Issues: $o"; exit 1; }
# A long queue: its first 15 lines and a count.
for i in $(seq 17); do printf '# C%s\n- status: open\n' "$i" > "$fbd/c$i.md"; done; o=$(run --start 2>&1); rm "$fbd"/c[0-9]*.md
sed -n '/^## Feedback/,/^## Issues/p' <<<"$o" > "$tmp/o"; [ "$(grep -c . "$tmp/o")" = 18 ] && grep -qx '(and 2 more: feedback list --plugin prints them all)' "$tmp/o" || { echo "--start, 17 cases: $(cat "$tmp/o")"; exit 1; }
# --start runs feedback sync first: a case whose issue closed as completed is listed under Synced, now fixed.
printf '# S\n- status: sent https://github.com/%s/issues/6\n' "$repo" > "$fbd/s.md"; cp "$tmp/bin/gh" "$tmp/gh.issues"
printf '#!/bin/sh\n[ "$1 $2" != "issue view" ] || { echo "CLOSED COMPLETED"; exit 0; }\n[ "$1" != issue ] || cat "%s"\n' "$tmp/issues" > "$tmp/bin/gh"
o=$(run --start 2>&1); mv "$tmp/gh.issues" "$tmp/bin/gh"
[[ $o == *$'\n## Synced (feedback sync)\n'"$fbd/s.md: fixed https://github.com/$repo/issues/6 closed"$'\n\n## Feedback (feedback list --plugin)\n'* ]] ||
  { echo "--start, plugin coordinator's Synced: $o"; exit 1; }
printf '# U\n- status: dropped\nevidence: upstream: https://github.com/%s/issues/5\n' "$repo" > "$fbd/u.md" &&
  [ "$(run --changes)" = "no changes" ] && rm -r "$tmp/state" "$tmp/.config" "$tmp/bin/gh" || { echo "plugin coordinator's Issues lines failed"; exit 1; }
# A messages module (the person's config) runs beside the adapter's notices, its lines first; each source keeps its
# own last good lines. Its NOTICE_MINE defaults to the last sweep's keys.
mkdir -p "$root/.claude/coordination.local/messages"
cat > "$root/.claude/coordination.local/messages/fake.sh" <<EOF
messages_notices() { cat $tmp/msg; cp "\$NOTICE_MINE" $tmp/mine.seen; return \$(cat $tmp/msgrc); }
EOF
echo '{"messages": "fake"}' > "$root/.claude/coordination.local.json"
echo "chat: ping" > "$tmp/msg"; echo 0 > "$tmp/msgrc"; echo "DM from Ann: hi" > "$tmp/notices"; echo 0 > "$tmp/rc"
[ "$(run | sed -n '/^Notices:/,$p')" = "$(printf 'Notices:\n  * chat: ping\n  * DM from Ann: hi')" ] &&
  echo "graph down" > "$tmp/msg" && echo 1 > "$tmp/msgrc" &&
  [ "$(run | sed -n '/^Notices:/,$p')" = "$(printf 'Notices:\n  * chat: ping\n  * (failed) graph down\n  * DM from Ann: hi')" ] &&
  [ "$(cat "$tmp/mine.seen")" = ABC-12 ] && [ "$(run --messages-file)" = "$tmp/.cache/session-status/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$root").messages/notices.jsonl" ] ||
  { echo "messages module failed: $(run | sed -n '/^Notices:/,$p')"; exit 1; }
# --messages-forward LINE: the routing headers (mine, a DM's session name), a blank line, then the forward, one tag id.
nj=$(run --messages-file); mkdir -p "${nj%/*}"; dmh=$(printf c1 | { if command -v sha1sum >/dev/null 2>&1; then sha1sum -b; elif command -v shasum >/dev/null 2>&1; then shasum -b; else openssl dgst -r -sha1; fi; } | cut -c1-6)
printf '%s\n' '{"line":"DM from Ann: hi","chat":"DM","chatId":"c1","from":"Ann","time":"10:00","text":"look?"}' \
  '{"line":"chat: ping","chat":"Team","chatId":"c2","from":"Bo","time":"11:00","text":"ABC-12 broke","mine":["ABC-12"]}' \
  '{"line":"chat:  ping","chat":"Team","chatId":"c2","from":"Cy","time":"11:05","text":"still"}' > "$nj"
# spacing ignored, as --dismiss does; both messages behind one line are forwarded
fdm=$(run --messages-forward '  * DM from Ann: hi'); ftag=$(run --messages-forward '  *  chat:   ping ')
grep -qx 'From Bo in Team, 11:00:' <<<"$ftag" && grep -qx 'still' <<<"$ftag" || { echo "--messages-forward, two on a line: $ftag"; exit 1; }
[ "$(sed -n 1,3p <<<"$fdm")" = "mine: none"$'\n'"dm session: proj-dm-$dmh" ] && [ -z "$(sed -n 3p <<<"$fdm")" ] &&
  [ "$(sed -n 1,2p <<<"$ftag")" = "mine: ABC-12" ] && grep -qx 'Teams messages about ABC-12.*' <<<"$ftag" &&
  [ "$(grep -o 'teams_message id="[0-9a-f]*"' <<<"$ftag" | sort -u | wc -l | tr -d ' ')" = 1 ] &&
  grep -qx 'From Ann in DM, 10:00:' <<<"$fdm" && grep -qx 'look?' <<<"$fdm" &&
  { run --messages-forward 'nope' >/dev/null; [ $? = 1 ]; } && rm "$nj" ||
  { echo "--messages-forward failed: $fdm / $ftag"; exit 1; }
# --dismiss hands the line (the footer's "* " dropped) to the module's messages_dismiss, for every later sweep, and
# takes it out of the last good lines, which a failed run shows. A module without it, or no such line: refused.
[ "$(run --dismiss 'chat: ping')" = "dismiss: the messages module (fake) can't dismiss" ] || { echo "--dismiss without the module's: $(run --dismiss x)"; exit 1; }
cat >> "$root/.claude/coordination.local/messages/fake.sh" <<EOF
messages_dismiss() { [ "\$1" != 'DM from Ann: hi' ] && printf '%s\n' "\$1" > $tmp/dismissed; }
EOF
sed -i.bak 's/^chat: ping$/chat: ping \\t/' "$tmp/.cache/session-status/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$root").notices.messages"
run --dismiss '  * chat:  ping \t' && [ "$(cat "$tmp/dismissed")" = 'chat:  ping \t' ] &&
  [ "$(run | sed -n '/^Notices:/,$p')" = "$(printf 'Notices:\n  * (failed) graph down\n  * DM from Ann: hi')" ] &&
  [ "$(run --dismiss 'DM from Ann: hi')" = "dismiss: no current message notice is that line" ] &&
  [ "$(run --dismiss)" = "usage: session-status --dismiss 'NOTICE LINE'" ] ||
  { echo "--dismiss failed: $(run | sed -n '/^Notices:/,$p')"; exit 1; }
rm -r "$root/.claude/coordination.local.json" "$root/.claude/coordination.local"; : > "$tmp/notices"

# A `fix:` line from tasks follows the rows, not parsed as one; --root names the project root.
touch "$tmp/fix"
[ "$(run ABC-12)" = "$(printf '%s\nfix: Sign in → gh auth login' "$(rm "$tmp/fix"; run ABC-12)")" ] || { echo "fix line failed"; exit 1; }
[ "$(run --root)" = "$root" ] || { echo "--root failed"; exit 1; }
# An adapter with only `pending` (tasks exits 2): the no-adapter rows, and its pending text. A tasks failure with no
# output names the adapter and its exit code.
cp "$root/.claude/session-status-adapter" "$tmp/adapter.keep"
printf '#!/bin/sh\ncase $1 in pending) echo "- carry ABC-12" ;; *) exit 2 ;; esac\n' > "$root/.claude/session-status-adapter"
[ "$(run ABC-12)" = 'ABC-12    -              wt dirty:1 unpushed:? | sess:"fix it" blocked' ] &&
  grep -qx 'ABC-12    -              wt dirty:1 unpushed:? | sess:"fix it" blocked' <<<"$(run)" &&
  [ "$(run --pending)" = "- carry ABC-12" ] && [ "$(run some-arg)" = "Arguments other than task keys need an adapter that answers tasks ($root/.claude/session-status-adapter)" ] ||
  { echo "pending-only adapter failed: $(run)"; exit 1; }
printf '#!/bin/sh\n[ "$1" = tasks ] && exit 3; exit 2\n' > "$root/.claude/session-status-adapter"
out=$(run) && [ "$(head -1 <<<"$out")" = "adapter tasks failed (exit 3); the board below has no tracker columns" ] &&
  grep -q '^ABC-12 ' <<<"$out" || { echo "silent tasks failure: $out"; exit 1; }
out=$(run some-arg) && { echo "tasks failure with an argument exited 0"; exit 1; }
[ "$out" = "adapter tasks failed (exit 3)" ] ||
  { echo "tasks failure with an argument: $out"; exit 1; }
out=$(SESSION_STATUS_STRICT=1 run) && { echo "strict silent tasks failure exited 0"; exit 1; }
[ "$out" = "adapter tasks failed (exit 3)" ] || { echo "strict silent tasks failure: $out"; exit 1; }
# A stuck lookup fails alone, its child (which holds the output pipe) killed too, and the board still shows (issue 617):
# a hung tracker loses the tracker columns, a hung session listing its sessions.
printf '#!/bin/sh\n[ "$1" = tasks ] && { sleep 30; exit 0; }; exit 2\n' > "$root/.claude/session-status-adapter"
cp "$tmp/bin/claude" "$tmp/claude.keep"; printf '#!/bin/sh\nsleep 30\n' > "$tmp/bin/claude"
s=$SECONDS; out=$(SESSION_STATUS_ADAPTER_S=1 SESSION_STATUS_LIST_S=1 run)
[ $(( SECONDS - s )) -lt 20 ] && [ "$(head -1 <<<"$out")" = "adapter tasks failed (exit 124): timed out after 1s; the board below has no tracker columns" ] &&
  grep -qx "an account's session listing failed or timed out; the board below may miss its sessions" <<<"$out" &&
  grep -q '^ABC-12 ' <<<"$out" || { echo "stuck lookups: $(( SECONDS - s ))s: $out"; exit 1; }
printf '#!/bin/sh\nexit 2\n' > "$root/.claude/session-status-adapter"
out=$(SESSION_STATUS_LIST_S=1 SESSION_STATUS_STRICT=1 run) && { echo "strict stuck listing exited 0"; exit 1; }
[ "$out" = "an account's session listing failed or timed out" ] || { echo "strict stuck listing: $out"; exit 1; }
mv "$tmp/claude.keep" "$tmp/bin/claude"
# Not answering the sweep (its fix line kept), the keys found are looked up and its row is used; a key `done`
# reports isn't a row (Leftovers has it).
cat > "$root/.claude/session-status-adapter" <<'EOF'
#!/bin/sh
case "$*" in
  tasks) echo "fix: Sign in → gh auth login"; exit 2 ;;
  "tasks ABC-12") printf 'ABC-12\tIn review\tFix\tapp#3 OPEN | \n' ;;
  "done ABC-12") [ -e "$(dirname "$0")/merged" ] && printf 'ABC-12\tmerged #3\n' ;;
  *) exit 2 ;;
esac
EOF
out=$(run)
[ "$(head -1 <<<"$out")" = 'ABC-12    In review      app#3 OPEN | wt dirty:1 unpushed:? | sess:"fix it" blocked | Fix' ] &&
  grep -qx 'fix: Sign in → gh auth login' <<<"$out" || { echo "lookup of pointed keys: $out"; exit 1; }
touch "$root/.claude/merged"
run | grep -q '^ABC-12 ' && { echo "a done key is still a row: $(run)"; exit 1; }
rm "$root/.claude/merged"
# A name-shaped key_pattern (tracker none) matches the coordinator's names too: never a task row (issue 44).
cp "$root/.claude/session-status-adapter" "$tmp/adapter.keep2"; rm "$root/.claude/session-status-adapter"
cfg=$root/.claude/coordination.local.json; [ ! -e "$cfg" ] || cp "$cfg" "$tmp/cfg.keep"
echo '{"key_pattern": "proj-[a-z0-9]+(-[a-z0-9]+)*"}' > "$cfg"
aj='[{"sessionId":"a1","name":"proj-coordinator","cwd":"'$root'","status":"idle"},{"sessionId":"a2","name":"proj-coordinator-next","cwd":"'$root'","status":"idle"},{"sessionId":"a3","name":"proj-coordinator-prev-2","cwd":"'$root'","status":"idle"},{"sessionId":"a4","name":"proj-fix","cwd":"'$root'","status":"idle"}]'
out=$(cd "$root" && AGENTS_JSON=$aj HOME=$tmp XDG_STATE_HOME=$tmp/state CLAUDE_CONFIG_DIR=$tmp/cfg PATH=$tmp/bin2:$PATH "$here/session-status")
grep -q '^proj-fix ' <<<"$out" && ! grep -q '^proj-coordinator' <<<"$out" || { echo "coordinator name as a task row: $out"; exit 1; }
rm "$cfg"; [ ! -e "$tmp/cfg.keep" ] || mv "$tmp/cfg.keep" "$cfg"; mv "$tmp/adapter.keep2" "$root/.claude/session-status-adapter"
# Exit 2 that says why on stderr (a syntax error) is a failure, not "not answered"; a quiet exit 2 keeps its fix line.
printf '#!/bin/sh\necho "oops: bad" >&2; exit 2\n' > "$root/.claude/session-status-adapter"
out=$(SESSION_STATUS_STRICT=1 run) && { echo "noisy exit 2 exited 0"; exit 1; }
[ "$out" = "$(printf 'adapter tasks failed (exit 2)\n  oops: bad')" ] || { echo "noisy exit 2: $out"; exit 1; }
out=$(run); [ "$(head -1 <<<"$out")" = "adapter tasks failed (exit 2): oops: bad; the board below has no tracker columns" ] || { echo "noisy exit 2 board: $out"; exit 1; }
printf '#!/bin/sh\necho "fix: Sign in → gh auth login"; exit 2\n' > "$root/.claude/session-status-adapter"
[ "$(run ABC-12 | tail -1)" = "fix: Sign in → gh auth login" ] || { echo "exit 2 fix line: $(run ABC-12)"; exit 1; }
mv "$tmp/adapter.keep" "$root/.claude/session-status-adapter"
# Parallel full sweeps never race on shared cache temp files (.rows, .owners, .agents; issue 775).
e=$tmp/.cache/session-status/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$root")
for i in 1 2 3 4 5 6; do
  run >/dev/null 2>"$tmp/par1.$i" & p1=$!
  run >/dev/null 2>"$tmp/par2.$i" & p2=$!
  wait "$p1" && wait "$p2" || { echo "parallel status exit ($i): $(cat "$tmp/par1.$i" "$tmp/par2.$i")"; exit 1; }
  [ ! -s "$tmp/par1.$i" ] && [ ! -s "$tmp/par2.$i" ] || { echo "parallel status stderr ($i): $(cat "$tmp/par1.$i" "$tmp/par2.$i")"; exit 1; }
done
[ -f "$e.rows" ] && [ -f "$e.owners" ] && [ -f "$e.agents" ] && [ -z "$(ls "$e".rows.* "$e".owners.* "$e".agents.* 2>/dev/null)" ] ||
  { echo "parallel status cache files: $(ls "$e".* 2>/dev/null)"; exit 1; }
fi

if section changes; then
notices_adapter
# A worker at rest whose task only waits on a reviewer isn't waiting on you: idle on its row, no Waiting on you.
# Approved (the merge call) or with something to fix, it still is.
cp "$root/.claude/session-status-adapter" "$tmp/adapter.keep"
printf '#!/bin/sh\n[ "$1" = tasks ] || exit 2; printf "ABC-12\\t-\\t\\t%%s  " "$(cat %s)"\n' "$tmp/extra" > "$root/.claude/session-status-adapter"
row() { echo "$1" > "$tmp/extra"; out=$(run); }
row 'r#1 OPEN no-human-approval'; grep -q 'no-human-approval  wt dirty:1 unpushed:? | sess:"fix it" idle$' <<<"$out" && ! grep -q 'Waiting on you' <<<"$out" &&
  row 'r#1 OPEN +Ann' && grep -q 'sess:"fix it" blocked$' <<<"$out" && grep -q '^  "fix it" (claude attach' <<<"$out" &&
  row 'r#1 OPEN no-human-approval CONFLICT' && grep -q 'sess:"fix it" blocked$' <<<"$out" &&
  row 'r#1 OPEN no-human-approval  s#2 OPEN +Ann' && grep -q 'sess:"fix it" blocked$' <<<"$out" &&
  row 'r#1 OPEN no-human-approval  s#2 OPEN approved by 8bob' && grep -q 'sess:"fix it" blocked$' <<<"$out" &&
  row 'r#1 OPEN no-human-approval  s#2 OPEN changes requested by 8bob' && grep -q 'sess:"fix it" blocked$' <<<"$out" ||
  { echo "review-only failed: $out"; exit 1; }
# Status idle (its turn ended) is in review too; status waiting (a prompt or question) is still on you.
cp "$tmp/bin/claude" "$tmp/claude.keep"
for s in idle waiting; do
  printf '#!/bin/sh\necho %s\n' "'[{\"sessionId\":\"$sid\",\"name\":\"fix it\",\"cwd\":\"$root\",\"state\":\"blocked\",\"status\":\"$s\"}]'" > "$tmp/bin/claude"
  row 'r#1 OPEN no-human-approval'; echo "$s $(grep -c 'Waiting on you' <<<"$out")"
done > "$tmp/st"
[ "$(cat "$tmp/st")" = "$(printf 'idle 0\nwaiting 1')" ] || { echo "review-only by status failed: $(cat "$tmp/st")"; exit 1; }
mv "$tmp/claude.keep" "$tmp/bin/claude"
mv "$tmp/adapter.keep" "$root/.claude/session-status-adapter"

# Entering `working` doesn't wake (blocked → working, done → working); entering done does.
echo blocked > "$tmp/sstate"
printf '#!/bin/sh\nprintf %s "$(cat %s/sstate)"\n' "'[{\"sessionId\":\"$sid\",\"name\":\"fix it\",\"cwd\":\"$root\",\"state\":\"%s\"}]'" "$tmp" > "$tmp/bin/claude"
run --changes >/dev/null; echo working > "$tmp/sstate"; [ "$(run --changes)" = "no changes" ] &&
  echo done > "$tmp/sstate" && [ "$(run --changes)" = "$(printf 'was: %s\nnow: %s' "$(run ABC-12 | sed 's/" done/" working/')" "$(run ABC-12)")" ] &&
  echo working > "$tmp/sstate" && [ "$(run --changes)" = "no changes" ] || { echo "working filter failed"; exit 1; }
# While working, the worktree's counts changing doesn't wake; leaving `working` shows the current counts.
touch "$root/wt/dirty3"; [ "$(run --changes)" = "no changes" ] && echo done > "$tmp/sstate" &&
  [ "$(run --changes)" = "$(printf 'was: %s\nnow: %s' "$(run ABC-12 | sed 's/" done/" working/')" "$(run ABC-12)")" ] &&
  run ABC-12 | grep -q 'dirty:2' || { echo "working counts filter failed"; exit 1; }
rm "$root/wt/dirty3"
# A failing run: --changes exits 1 with the error and leaves the saved state alone.
cp "$tmp/.cache/session-status/"*.last "$tmp/before"; touch "$tmp/fail"
out=$(run --changes) && { echo "failure not reported"; exit 1; }
[ "$out" = boom ] && cmp -s "$tmp/before" "$tmp/.cache/session-status/"*.last || { echo "failure branch failed"; exit 1; }
# The plain board still shows, under a one-line warning, and exits 0.
out=$(run) && [ "$(head -1 <<<"$out")" = "adapter tasks failed (exit 1): boom; the board below has no tracker columns" ] &&
  grep -q '^ABC-12 .*sess:"fix it"' <<<"$out" || { echo "failed adapter hid the board: $out"; exit 1; }
rm "$tmp/fail"
# A stale-PR marker appearing or clearing alone doesn't wake --changes, also on a row with no PRs (the GitHub adapter
# then prints the stamp and " | " alone).
run --changes >/dev/null; touch "$tmp/stale"; [ "$(run --changes)" = "no changes" ] && rm "$tmp/stale" &&
  [ "$(run --changes)" = "no changes" ] || { echo "stale marker woke --changes"; exit 1; }
# Two PRs listed the other way round don't wake --changes; one changing state does.
echo 'app#1 OPEN app#2 OPEN | ' > "$tmp/prs"; run --changes >/dev/null; echo 'app#2 OPEN app#1 OPEN | ' > "$tmp/prs"
[ "$(run --changes)" = "no changes" ] && echo 'app#2 OPEN CONFLICT app#1 OPEN | ' > "$tmp/prs" && run --changes >/dev/null &&
  echo 'app#2 OPEN app#1 OPEN CONFLICT | ' > "$tmp/prs" && run --changes | grep -q '^now: .*app#1 OPEN CONFLICT' &&
  echo 'app#2 MERGED app#1 OPEN | ' > "$tmp/prs" && run --changes | grep -q '^now: .*app#2 MERGED' &&
  rm "$tmp/prs" && run --changes >/dev/null || { echo "PR order woke --changes, or a state change didn't"; exit 1; }
# PR events: a new failing CI, conflict or changes requested on an owned open PR is one line for the owner, once per
# PR, event and pushed head SHA (a local commit isn't one); a peek records nothing; changes requested doesn't come
# back on a push while it stays. With no pushed head the SHA is `-`.
pev() { printf '  * app#1 %s @%s (ABC-12) → "fix it" 11111111' "$1" "${2:-$(git -C "$root/wt" rev-parse --short=12 '@{u}')}"; }
commit() { git -C "$root/wt" -c user.name=t -c user.email=t@t commit -q --allow-empty -m x; }
push() { commit && git -C "$root/wt" push -q; }
echo 'app#1 OPEN CI-FAILED | ' > "$tmp/prs"; out=$(run --changes)
grep -qxF "$(pev ci-failed -)" <<<"$out" && git init -q --bare "$tmp/origin.git" && git -C "$root/wt" remote add origin "$tmp/origin.git" &&
  git -C "$root/wt" push -q -u origin feature/ABC-12-fix && out=$(run --changes) && grep -qxF "$(pev ci-failed)" <<<"$out" &&
  [ "$(run --changes)" = "no changes" ] && commit && [ "$(run --changes | grep -c '^  \* ')" = 0 ] && git -C "$root/wt" push -q &&
  [ "$(SESSION_STATUS_PEEK=1 run --changes | sed -n '/^PR events/,$p')" = "$(printf 'PR events (send each owner the nudge under it, sessions.md):\n%s\n    nudge: PR app#1 (ABC-12): ci-failed on %s. Fix it and push (force-push only the branch of your own open PR, as worker.md says); post or merge only with the usual approval. Reply when pushed, or blocked.' "$(pev ci-failed)" "$(git -C "$root/wt" rev-parse --short=12 '@{u}')")" ] &&
  [ "$(run --changes | tail -2 | head -1)" = "$(pev ci-failed)" ] && [ "$(run --changes)" = "no changes" ] &&
  echo 'app#1 OPEN CI-FAILED !bob | ' > "$tmp/prs" && [ "$(run --changes | grep -c '^  \* app#1')" = 1 ] && push &&
  [ "$(run --changes | grep '^  \* app#1')" = "$(pev ci-failed)" ] &&
  echo 'app#1 MERGED CONFLICT | ' > "$tmp/prs" && ! run --changes | grep -q '^  \* app#1 conflict' &&
  rm "$tmp/prs" && run --changes >/dev/null && git -C "$root/wt" reset -q --soft HEAD~2 && git -C "$root/wt" branch -q --unset-upstream &&
  git -C "$root/wt" remote remove origin || { echo "PR events failed: $out"; exit 1; }
# The first run with no record (an upgrade) only records, even as a watcher's peek; the next new event still fires.
rm "$tmp/.cache/session-status/"*.pr-events; echo 'app#1 OPEN CONFLICT | ' > "$tmp/prs"
[ "$(SESSION_STATUS_PEEK=1 run --changes | grep -c '^  \* app#1')" = 0 ] && echo 'app#1 OPEN CONFLICT CI-FAILED | ' > "$tmp/prs" &&
  [ "$(run --changes | grep '^  \* app#1')" = "$(pev ci-failed -)" ] && rm "$tmp/prs" && run --changes >/dev/null ||
  { echo "PR events' first run failed"; exit 1; }
# All of a task's PRs merged while it is on the board is one all-merged event for its owner, once per PR set in any
# order; the first run after an upgrade (no "#all-merged" record) only records them.
echo 'app#1 OPEN app#2 MERGED | ' > "$tmp/prs"; run --changes >/dev/null; echo 'app#2 MERGED app#1 MERGED | ' > "$tmp/prs"
out=$(run --changes); grep -qxF '  * app#1,app#2 all-merged (ABC-12, -) → "fix it" 11111111' <<<"$out" &&
  echo 'app#1 MERGED app#2 MERGED | ' > "$tmp/prs" && ! run --changes | grep -q 'all-merged' &&
  rm "$tmp/prs" && run --changes >/dev/null && sed -i.bak '/^#all-merged$/d' "$tmp/.cache/session-status/"*.pr-events &&
  echo 'app#1 MERGED | ' > "$tmp/prs" && ! run --changes | grep -q 'all-merged' && grep -qx '#all-merged' "$tmp/.cache/session-status/"*.pr-events &&
  rm "$tmp/prs" && run --changes >/dev/null || { echo "all-merged failed: $out"; exit 1; }
# A new comment by someone else (~NAME@TIME, @issueN: on an issue the PR fixes) on an owned open PR is one comment event,
# once per newest comment; none on a merged PR; the first run after an upgrade (no "#comment" record) only records it.
cev() { printf '  * app#1 comment by %s @%s (ABC-12) → "fix it" 11111111' "$1" "$2"; }
echo 'app#1 OPEN ~boss@2026-12-11T08:00:00Z | ' > "$tmp/prs"; out=$(run --changes)
grep -qxF "$(cev boss 2026-12-11T08:00:00Z)" <<<"$out" &&
  grep -qxF '    nudge: PR app#1 (ABC-12): a new comment by boss on PR app#1 (2026-12-11T08:00:00Z). Read it (gh pr view 1 --comments, run in the app repo); act on it if it is within your task, ask the user about anything else, or answer it; post only with the usual approval. Reply when done, or blocked.' <<<"$out" &&
  [ "$(run --changes | grep -c '^  \* app#1')" = 0 ] &&
  echo 'app#1 OPEN ~owner@2026-12-11T09:00:00Z@issue7 | ' > "$tmp/prs" && out=$(run --changes) &&
  grep -qxF "$(cev 'owner on issue #7' 2026-12-11T09:00:00Z)" <<<"$out" && grep -qF 'on issue #7 (2026-12-11T09:00:00Z). Read it (gh issue view 7 --comments, run in the app repo)' <<<"$out" &&
  [ "$(echo 'app#1 OPEN | ' > "$tmp/prs"; run --changes)" = "no changes" ] &&
  [ "$(echo 'app#1 OPEN ~owner@2026-12-11T09:00:00Z@issue7 | ' > "$tmp/prs"; run --changes)" = "no changes" ] &&
  echo 'app#1 MERGED ~x@2026-12-12T00:00:00Z | ' > "$tmp/prs" && ! run --changes | grep -q ' comment by ' &&
  sed -i.bak '/^#comment$/d' "$tmp/.cache/session-status/"*.pr-events && echo 'app#1 OPEN ~y@2026-12-13T00:00:00Z | ' > "$tmp/prs" &&
  ! run --changes | grep -q ' comment by ' && grep -qx '#comment' "$tmp/.cache/session-status/"*.pr-events &&
  echo 'app#1 OPEN ~z@2026-12-14T00:00:00Z | ' > "$tmp/prs" && [ "$(run --changes | grep '^  \* app#1')" = "$(cev z 2026-12-14T00:00:00Z)" ] &&
  rm "$tmp/prs" && run --changes >/dev/null || { echo "comment events failed: $out"; exit 1; }
# An issue's comment is one event per row: two PRs fixing it, or a PR opened later, don't fire it again.
echo 'app#1 OPEN ~e@2026-12-15T00:00:00Z@issue7 app#2 OPEN ~e@2026-12-15T00:00:00Z@issue7 | ' > "$tmp/prs"; out=$(run --changes)
[ "$(grep -c '^  \* app#1 comment by e on issue #7 ' <<<"$out")" = 1 ] && [ "$(grep -c '^  \* ' <<<"$out")" = 1 ] &&
  echo 'app#3 OPEN ~e@2026-12-15T00:00:00Z@issue7 | ' > "$tmp/prs" && out=$(run --changes) && ! grep -q ' comment by ' <<<"$out" &&
  rm "$tmp/prs" && run --changes >/dev/null || { echo "an issue comment per row failed: $out"; exit 1; }
# A #N key's own issue word fires whatever its PRs' state (here the last is merged), and keeps its record through a
# run without the word, a PR-less row too.
cp "$tmp/bin/claude" "$tmp/claude.keep"; nid=13131313-2222-3333-4444-555555555555
echo '{"type":"user","message":{"content":"Work on #11"}}' > "$proj/$nid.jsonl"
printf '#!/bin/sh\necho %s\n' "'[{\"sessionId\":\"$sid\",\"name\":\"fix it\",\"cwd\":\"$root\",\"state\":\"blocked\"},{\"sessionId\":\"$cid\",\"name\":\"coord\",\"cwd\":\"$root\",\"status\":\"idle\"},{\"sessionId\":\"$nid\",\"name\":\"issue\",\"cwd\":\"$root\",\"state\":\"blocked\"}]'" > "$tmp/bin/claude"
echo '#11' > "$tmp/key"; echo '#[0-9]+|[A-Z][A-Z0-9]+-[0-9]+' > "$tmp/keyre"
echo 'app#1 OPEN app#2 MERGED | ' > "$tmp/prs"; run --changes >/dev/null
echo 'app#1 OPEN app#2 MERGED ~o@2026-12-16T00:00:00Z@issue11 | ' > "$tmp/prs"; out=$(run --changes)
grep -qxF '  * #11 comment by o on issue #11 @2026-12-16T00:00:00Z (#11) → "issue" 13131313' <<<"$out" &&
  grep -qxF '    nudge: Issue #11 (#11): a new comment by o on issue #11 (2026-12-16T00:00:00Z). Read it (gh issue view 11 --comments, run in the app repo); act on it if it is within your task, ask the user about anything else, or answer it; post only with the usual approval. Reply when done, or blocked.' <<<"$out" &&
  echo '~o@2026-12-17T00:00:00Z@issue11 | ' > "$tmp/prs" && out=$(run --changes) &&
  grep -qF 'on issue #11 (2026-12-17T00:00:00Z). Read it (gh issue view 11 --comments); act' <<<"$out" &&
  : > "$tmp/prs" && ! run --changes | grep -q ' comment by ' &&
  echo '~o@2026-12-17T00:00:00Z@issue11 | ' > "$tmp/prs" && ! run --changes | grep -q ' comment by ' ||
  { echo "a #N key's issue comment failed: $out"; exit 1; }
mv "$tmp/claude.keep" "$tmp/bin/claude"; rm "$tmp/prs" "$tmp/key" "$tmp/keyre" "$proj/$nid.jsonl"; run --changes >/dev/null
# A key a live sub-coordinator runs: its PR events are the sub's watcher's. The parent's run lists none; the sub's own
# lists it, owned by the sub, and sends nothing (not forwarded: yours): the sub passes it to the chunk whose PR it is.
bid=12121212-2222-3333-4444-555555555555
printf '%s\n' '{"type":"user","message":{"content":"Coordinate ABC-12: run the plan"}}' '{"type":"assistant","input":{"command":"session-status --watch ABC-12"}}' > "$proj/$bid.jsonl"
cp "$tmp/bin/claude" "$tmp/claude.keep"
printf '#!/bin/sh\n[ "$1" = agents ] || { echo "$*" >> %s/sent; exit 0; }\necho %s\n' "$tmp" "'[{\"sessionId\":\"$sid\",\"name\":\"fix it\",\"cwd\":\"$root\",\"state\":\"blocked\"},{\"sessionId\":\"$cid\",\"name\":\"coord\",\"cwd\":\"$root\",\"status\":\"idle\"},{\"sessionId\":\"$bid\",\"name\":\"ABC-12-coordinator\",\"cwd\":\"$root\",\"status\":\"idle\"}]'" > "$tmp/bin/claude"
echo 'app#1 OPEN | ' > "$tmp/prs"; run --changes >/dev/null; echo 'app#1 OPEN CONFLICT | ' > "$tmp/prs"
out=$(CLAUDE_CODE_SESSION_ID=$cid SESSION_STATUS_FORWARD=1 run --changes) && ! grep -q 'app#1 conflict' <<<"$out" &&
  out=$(CLAUDE_CODE_SESSION_ID=$bid SESSION_STATUS_FORWARD=1 run --changes) &&
  grep -qxF '  * app#1 conflict @- (ABC-12) → "ABC-12-coordinator" 12121212 (not forwarded: yours: send it to the session whose PR it is)' <<<"$out" &&
  [ ! -s "$tmp/sent" ] || { echo "a sub's PR events: $out / $(cat "$tmp/sent" 2>/dev/null)"; exit 1; }
# all-merged still reaches the parent, owned by the sub (a sub whose watcher stopped after its done report wakes)
echo 'app#1 MERGED | ' > "$tmp/prs"
out=$(CLAUDE_CODE_SESSION_ID=$cid run --changes) && grep -qxF '  * app#1 all-merged (ABC-12, -) → "ABC-12-coordinator" 12121212' <<<"$out" ||
  { echo "a sub's all-merged: $out"; exit 1; }
mv "$tmp/claude.keep" "$tmp/bin/claude"; rm "$tmp/prs" "$proj/$bid.jsonl"
fi

if section watch; then
# Setup: the adapter, a stub claude whose session state is $tmp/sstate ($tmp/state is XDG_STATE_HOME), and a PR events record (an open PR, recorded).
notices_adapter; echo blocked > "$tmp/sstate"
printf '#!/bin/sh\nprintf %s "$(cat %s/sstate)"\n' "'[{\"sessionId\":\"$sid\",\"name\":\"fix it\",\"cwd\":\"$root\",\"state\":\"%s\"}]'" "$tmp" > "$tmp/bin/claude"
run --changes >/dev/null; echo 'app#1 OPEN | ' > "$tmp/prs"; run --changes >/dev/null; rm "$tmp/prs"; run --changes >/dev/null
# Under --watch (SESSION_STATUS_FORWARD) a committing run sends the nudge itself (here a resume: the stub lists no pid)
# and lists it under Forwarded beside other news, never as news alone; a peek sends nothing.
ss=$tmp/.cache/session-status; e=$(ls "$ss/"*.pr-events); e=${e%.last.pr-events}
cp "$tmp/bin/claude" "$tmp/claude.keep"; { echo '#!/bin/sh'; echo '[ "$1" != --bg ] || { echo "backgrounded · $(echo "$3" | cut -c1-8)"; exit 0; }'
  sed 1d "$tmp/claude.keep"; } > "$tmp/bin/claude"
echo 'app#1 OPEN CONFLICT | ' > "$tmp/prs"
out=$(SESSION_STATUS_PEEK=1 SESSION_STATUS_FORWARD=1 run --changes) && grep -q '^  \* app#1 conflict' <<<"$out" && [ ! -s "$e.forwarded" ] &&
  echo '{"type":"assistant","message":{"usage":{"input_tokens":150000}}}' >> "$proj/$sid.jsonl" &&   # cold and big: a nudge isn't new work
  out=$(SESSION_STATUS_FRESH_IDLE_S=-1 SESSION_STATUS_FORWARD=1 run --changes) && ! grep -q '^PR events' <<<"$out" &&
  grep -q '^Forwarded (PR events sent to their owners; nothing to do):$' <<<"$out" &&
  grep -q '^  \* app#1 conflict @- (ABC-12) → "fix it" 11111111 (woke "fix it"' <<<"$out" && [ ! -s "$e.forwarded" ] ||
  { echo "forwarding failed: $out"; exit 1; }
mv "$tmp/claude.keep" "$tmp/bin/claude"
# A forward alone wakes no one and waits for the next news; a failed one is news (the pane's --outbox-done).
printf 'ok\tapp#7 conflict @- (ABC-12) → "fix it" 11111111\tsent\n' | run --outbox-done
[ "$(run --changes)" = "no changes" ] && grep -q '^ok' "$e.forwarded" &&
  printf 'failed\tapp#8 conflict @- (ABC-12) → "fix it" 11111111\tno such session\n' | run --outbox-done && out=$(run --changes) &&
  grep -qxF '  * app#8 conflict @- (ABC-12) → "fix it" 11111111 (not forwarded: no such session)' <<<"$out" &&
  grep -q '^  \* app#7 conflict .* (sent)$' <<<"$out" && [ ! -s "$e.forwarded" ] || { echo "forwarded alone or failed: $out"; exit 1; }
# The outbox: --outbox lists its entries for the pane, and only --outbox-done drops them; one no pane took in OUTBOX_S
# is a PR event.
printf '%s\tid\tfix it\tapp#9 ci-failed @- (ABC-12) → "fix it" 11111111\tText\n' "$(date +%s)" > "$e.outbox"
ov=$tmp/.cache/session-status/handover; mkdir -p "$ov"; echo p > "$ov/$cid.over"   # a coordinator that handed over sends none
[ -z "$(CLAUDE_CODE_SESSION_ID=$cid run --outbox)" ] && [ -s "$e.outbox" ] && rm "$ov/$cid.over" || { echo "--outbox after the handover"; exit 1; }
[ "$(run --outbox | cut -f3,5)" = "$(printf 'fix it\tText')" ] && [ -s "$e.outbox" ] &&
  printf 'ok\tapp#9 ci-failed @- (ABC-12) → "fix it" 11111111\tsent\n' | run --outbox-done && [ ! -s "$e.outbox" ] && : > "$e.forwarded" &&
  printf '1\tid\tfix it\tapp#9 ci-failed @- (ABC-12) → "fix it" 11111111\tText\n' > "$e.outbox" && out=$(run --changes) &&
  grep -qxF '  * app#9 ci-failed @- (ABC-12) → "fix it" 11111111 (not forwarded: no coordinator pane sent it)' <<<"$out" && grep -qxF '    nudge: Text' <<<"$out" && [ ! -s "$e.outbox" ] ||
  { echo "outbox failed: $out"; exit 1; }
# one the pane failed to send keeps its entry's nudge
printf '%s\tid\tfix it\tapp#10 conflict @- (ABC-12) → "fix it" 11111111\tNudge 10\n' "$(date +%s)" > "$e.outbox"
printf 'failed\tapp#10 conflict @- (ABC-12) → "fix it" 11111111\tno such session\n' | run --outbox-done && [ ! -s "$e.outbox" ] && out=$(run --changes) &&
  [ "$(grep -A1 -F 'app#10 conflict' <<<"$out")" = "$(printf '  * app#10 conflict @- (ABC-12) → "fix it" 11111111 (not forwarded: no such session)\n    nudge: Nudge 10')" ] &&
  rm "$tmp/prs" && run --changes >/dev/null || { echo "a failed send's nudge: $out"; exit 1; }
# A working <-> idle flip doesn't wake: working -> blocked (its turn is over) and back.
echo working > "$tmp/sstate"; run --changes >/dev/null; echo blocked > "$tmp/sstate"
[ "$(run --changes)" = "no changes" ] && echo working > "$tmp/sstate" && [ "$(run --changes)" = "no changes" ] || { echo "idle flip woke --changes"; exit 1; }
# A blocked session hooks/blocked.sh saw on a prompt: Waiting on you says on what, and that wakes --changes. Gone
# once its transcript is newer (the prompt was answered).
echo blocked > "$tmp/sstate"; run --changes >/dev/null; mkdir -p "$tmp/.cache/session-status/blocked"; sleep 1
echo '{"type":"permission_prompt","tool":"Bash","input":"rm -rf build"}' > "$tmp/.cache/session-status/blocked/$sid.json"
out=$(run --changes); [ "$out" = 'now:   "fix it" (claude attach 11111111) — blocked: Bash `rm -rf build`' ] || { echo "blocked line failed: $out"; exit 1; }
sleep 1; touch "$proj/$sid.jsonl"; [ "$(run --changes)" = "no changes" ] && ! run | grep -q 'blocked: Bash' || { echo "answered prompt still shown"; exit 1; }
# --watch: a flicker (a title changed for one poll) and a failed poll (Jira not responding) wake no one; a change
# that lasts two polls does.
cp "$root/.claude/session-status-adapter" "$tmp/adapter.keep"; echo 0 > "$tmp/n"
cat > "$root/.claude/session-status-adapter" <<EOF
#!/bin/sh
[ "\$1" = tasks ] || exit 2
n=\$((\$(cat $tmp/n) + 1)); echo \$n > $tmp/n
case \$n in 2) printf 'ABC-12\t-\tflicker\t\n' ;; 3) echo 'Jira did not respond'; exit 1 ;; 1|4) printf 'ABC-12\t-\t\t\n' ;; *) printf 'ABC-12\t-\tlasting\t\n' ;; esac
EOF
run --changes >/dev/null; out=$(SESSION_STATUS_CONFIRM_S=1 run --watch --every 1 2>/dev/null)
[ "$out" = "$(printf 'was: %s\nnow: %s' "$(echo 0 > "$tmp/n"; run ABC-12)" "$(echo 9 > "$tmp/n"; run ABC-12)")" ] || { echo "--watch debounce failed: $out"; exit 1; }
echo 2 > "$tmp/n"; out=$(SESSION_STATUS_CONFIRM_S=1 SESSION_STATUS_WATCH_TRIES=1 run --watch --every 1) && { echo "--watch hid a lasting failure"; exit 1; }
[ "$out" = "$(printf 'session-status --watch: gave up after 1 failed polls in a row; last error:\nJira did not respond')" ] || { echo "--watch failure output: $out"; exit 1; }
# One failed poll logs a line to stderr and the watch carries on (default 3 tries).
echo 0 > "$tmp/n"; run --changes >/dev/null   # state back to poll 1's rows: poll 3 fails, 4 matches, 5-6 change
echo 2 > "$tmp/n"; out=$(SESSION_STATUS_CONFIRM_S=1 run --watch --every 1 2>"$tmp/err") &&
  [ "$out" = "$(printf 'was: %s\nnow: %s' "$(echo 0 > "$tmp/n"; run ABC-12)" "$(echo 9 > "$tmp/n"; run ABC-12)")" ] &&
  [ "$(cat "$tmp/err")" = "session-status --watch: poll failed (1/3), retrying in 1s: Jira did not respond" ] ||
  { echo "--watch retry failed: $out / $(cat "$tmp/err")"; exit 1; }
# ended PID: waits up to 2 min for it, so a watcher that never wakes fails its check instead of hanging the suite.
ended() { local _; for _ in $(seq 120); do kill -0 "$1" 2>/dev/null || break; sleep 1; done; kill "$1" 2>/dev/null || :; wait "$1"; }
# After its successor started (.over) the watcher neither wakes nor polls; with the stamp gone it goes on.
echo p > "$ov/$cid.over"; rm -f "$e.watching"; s=$SECONDS
echo 0 > "$tmp/n"; CLAUDE_CODE_SESSION_ID=$cid run --changes >/dev/null; echo 4 > "$tmp/n"   # its own baseline: another session's is only replaced
CLAUDE_CODE_SESSION_ID=$cid SESSION_STATUS_TICK_S=1 SESSION_STATUS_CONFIRM_S=1 run --watch --every 1 > "$tmp/held" 2>/dev/null & w=$!
# Up (its .watching stamp), then three times what the poll above took: on a loaded machine a fixed wait ends before any poll.
s=$(( (SECONDS - s) * 3 + 6 )); for _ in $(seq 120); do [ ! -e "$e.watching" ] || break; sleep 1; done
[ -e "$e.watching" ] && sleep "$s" && [ ! -s "$tmp/held" ] && [ "$(cat "$tmp/n")" = 4 ] && kill -0 "$w" && rm "$ov/$cid.over" && ended "$w" && grep -q '^now:' "$tmp/held" ||
  { echo "--watch after the handover: n $(cat "$tmp/n"), $(cat "$tmp/held")"; exit 1; }
# No successor came up: it wakes the old one to say so, and keeps the lock.
echo p > "$ov/$cid.over"; CLAUDE_CODE_SESSION_ID=$cid SESSION_STATUS_TICK_S=1 SESSION_STATUS_HEIR_S=1 run --watch --every 1 > "$tmp/held" 2>/dev/null & w=$!
ended "$w" || :; out=$(cat "$tmp/held")
[[ $out == "Your successor hasn't come up: no live session holds \"p\""* ]] && [ -e "$ov/$cid.over" ] && rm "$ov/$cid.over" || { echo "--watch, no successor: $out"; exit 1; }
mv "$tmp/adapter.keep" "$root/.claude/session-status-adapter"
# A session with no row (no task) going busy and idle doesn't wake ("Waiting on you" churn); one that ends does.
printf '#!/bin/sh\nprintf %s "$(cat %s/sstate)"\n' "'[{\"sessionId\":\"$sid\",\"name\":\"fix it\",\"cwd\":\"$root\",\"state\":\"working\"},{\"sessionId\":\"$cid\",\"name\":\"docs\",\"cwd\":\"$root\",\"state\":\"%s\"}]'" "$tmp" > "$tmp/bin/claude"
echo '{"type":"assistant","message":{"content":[{"type":"text","text":"Your call: keep it?"}]}}' >> "$proj/$cid.jsonl"
echo blocked > "$tmp/sstate"; run --changes >/dev/null
echo working > "$tmp/sstate"; [ "$(run --changes)" = "no changes" ] && echo blocked > "$tmp/sstate" &&
  [ "$(run --changes)" = "no changes" ] || { echo "row-less busy/idle filter failed"; exit 1; }
echo done > "$tmp/sstate"
[ "$(run --changes)" = 'was:   "docs" (claude attach 99999999)' ] || { echo "row-less session filter failed"; exit 1; }
# One that vanishes from the session list (closed) counts too.
echo blocked > "$tmp/sstate"; run --changes >/dev/null
printf '#!/bin/sh\nprintf %s\n' "'[{\"sessionId\":\"$sid\",\"name\":\"fix it\",\"cwd\":\"$root\",\"state\":\"working\"}]'" > "$tmp/bin/claude"
[ "$(run --changes)" = 'was:   "docs" (claude attach 99999999)' ] || { echo "gone session filter failed"; exit 1; }
# A finished task's clean, merged worktree is a leftover; idle past the resolve age it moves to Resolved, and
# that move wakes no one.
git -C "$root" update-ref refs/remotes/origin/main HEAD && git -C "$root" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
git -C "$root" worktree add -q -b feature/ABC-34-old "$root/wt2" && touch -t 202001010000 "$root/wt2"
sed -i.bak 's/^  \*) exit 2 ;;/  done) shift; for k; do [ "$k" = ABC-34 ] \&\& printf "ABC-34\\tDone\\n"; done ;;\n  *) exit 2 ;;/' "$root/.claude/session-status-adapter"
rm -f "$root/.claude/session-status-adapter.bak"
left='  ABC-34 Done — worktree clean+merged: '"$here"'/session-status --remove-worktree wt2'
run --changes >/dev/null
[ "$(run | sed -n '/^Leftovers/,$p')" = "$(printf 'Leftovers (task finished):\n%s' "$left")" ] &&
  [ "$(SESSION_STATUS_RESOLVE_DAYS=0 run | sed -n '/^Resolved/,$p')" = "$(printf 'Resolved (idle a week):\n%s' "$left")" ] &&
  [ "$(SESSION_STATUS_RESOLVE_DAYS=0 run | grep -c Leftovers)" = 0 ] &&
  [ "$(SESSION_STATUS_RESOLVE_DAYS=0 run --changes)" = "no changes" ] || { echo "resolved failed"; exit 1; }
# --start's Leftovers header carries the note that the watcher clears them (uncounted), then the lines.
l=$(run --start 2>&1 | grep -A2 -x 'Leftovers (task finished):')
[[ $(sed -n 2p <<<"$l") == '  (the watcher stops the finished background sessions '*"are the user's call)" ]] && [ "$(sed -n 3p <<<"$l")" = "$left" ] &&
  [ "$(run | grep -c 'the watcher stops')" = 0 ] || { echo "--start, Leftovers note: $l"; exit 1; }
# A worktree on branch ABC-34-2 (the task's next PR) that `done` doesn't call finished keeps ABC-34 open: no leftover.
git -C "$root" worktree add -q -b ABC-34-2 "$root/wt3" && echo 2 > "$root/wt3/part2" && git -C "$root/wt3" add part2 && gc "$root/wt3" -m 'ABC-34: part 2'
out=$(run); ! grep -q 'ABC-34 Done' <<<"$out" || { echo "ABC-34 finished while ABC-34-2 runs: $out"; exit 1; }
git -C "$root" worktree remove "$root/wt3" && git -C "$root" branch -q -D ABC-34-2
run | grep -qF "$left" || { echo "ABC-34 not finished again once ABC-34-2 is gone"; exit 1; }
# `merged #7` (acme/app, branch feature/ABC-34-old): its worktree at that PR's head (squash-merged, so not landed) is a
# leftover; the branch restarted from the base with a new commit is a new task under the reused name: ABC-34 stays
# open. Not when PR #7's head is another branch, or a commit this clone lacks (unread): finished, as before.
[ ! -e "$tmp/bin/gh" ] || mv "$tmp/bin/gh" "$tmp/gh.saved"
printf '#!/bin/sh\n[ "$1 $2 $3 $4 $5" = "pr view 7 -R acme/app" ] && cat %s\n' "$tmp/oid" > "$tmp/bin/gh" && chmod +x "$tmp/bin/gh"
git -C "$root" config remote.origin.url git@github.com:acme/app.git   # not `remote add`: `remote remove` drops origin/main
sed -i.bak 's/tDone/tmerged #7/' "$root/.claude/session-status-adapter"; h0=$(git -C "$root/wt2" rev-parse HEAD)
echo 1 > "$root/wt2/sq" && git -C "$root/wt2" add sq && gc "$root/wt2" -m 'ABC-34: squashed' && s=$(git -C "$root/wt2" rev-parse HEAD)
echo "feature/ABC-34-old $s" > "$tmp/oid"
run | grep -q '^  ABC-34 merged #7 — worktree' || { echo "ABC-34 at its merged PR's head not finished: $(run)"; exit 1; }
git -C "$root/wt2" reset -q --hard "$h0" && echo 2 > "$root/wt2/new" && git -C "$root/wt2" add new && gc "$root/wt2" -m 'ABC-34: new task'
! run | grep -q 'ABC-34 merged #7' || { echo "ABC-34 finished on a branch reused for a new task: $(run)"; exit 1; }
echo "ABC-34-x $s" > "$tmp/oid"
run | grep -q '^  ABC-34 merged #7 — worktree' || { echo "ABC-34 held by a branch PR #7 isn't on: $(run)"; exit 1; }
echo "feature/ABC-34-old 0123456789012345678901234567890123456789" > "$tmp/oid"
run | grep -q '^  ABC-34 merged #7 — worktree' || { echo "ABC-34 held by a PR head this clone lacks: $(run)"; exit 1; }
git -C "$root/wt2" reset -q --hard "$h0" && touch -t 202001010000 "$root/wt2" && rm "$tmp/bin/gh" "$tmp/oid"
git -C "$root" config --unset remote.origin.url
mv "$root/.claude/session-status-adapter.bak" "$root/.claude/session-status-adapter"; [ ! -e "$tmp/gh.saved" ] || mv "$tmp/gh.saved" "$tmp/bin/gh"
run | grep -qF "$left" || { echo "ABC-34 not finished again after the reused-branch checks"; exit 1; }
# Under --watch a committing run stops a finished task's background session at rest and lists it under Stopped, once;
# a peek stops nothing but names it (so the watcher confirms). Left alone: one on a prompt (status waiting: it stays a
# leftover), an interactive one, and an open task's session. STOP_AFTER_S 0: no transcripts here to age.
export SESSION_STATUS_STOP_AFTER_S=0
cp "$tmp/bin/claude" "$tmp/claude.keep"
fs() { printf '{"sessionId":"%s","name":"%s","cwd":"%s","kind":"%s","state":"%s","status":"%s","pid":1}' "$1" "$2" "$root" "${5:-background}" "$3" "$4"; }
echo "[$(fs aaaaaaaa-0000-0000-0000-000000000001 'ABC-34 old' done idle),$(fs bbbbbbbb-0000-0000-0000-000000000002 'ABC-34 asks' done waiting),$(fs cccccccc-0000-0000-0000-000000000003 'ABC-34 tab' idle idle interactive),$(fs "$sid" 'fix it' done idle)]" > "$tmp/agents.json"
cat > "$tmp/bin/claude" <<EOF
#!/bin/sh
case "\$1" in
  agents) [ ! -f "$tmp/agents.fail" ] || { echo boom; exit 1; }; if echo "\$*" | grep -q -- --all; then cat "$tmp/agents.json"; else jq '[.[] | select(.pid != null)]' "$tmp/agents.json"; fi ;;
  stop) echo "\$2" >> "$tmp/stops"
    jq --arg id "\$2" '[.[] | if (.sessionId | startswith(\$id)) then .pid = null else . end]' "$tmp/agents.json" > "$tmp/agents.t" && mv "$tmp/agents.t" "$tmp/agents.json" ;;
esac
EOF
# A done session with a live process (agent view's finished turn) is at rest, not retired: a handoff entry naming it
# with its transcript on disk isn't flagged gone.
echo '{"pending": {"file": "pend.md"}}' > "$root/.claude/coordination.local.json"
printf '# Pending\n\n- 2026-11-01 ABC-34: waits on aaaaaaaa\n' > "$root/pend.md"
echo '{"type":"user","message":{"content":"Work on ABC-34"}}' > "$proj/aaaaaaaa-0000-0000-0000-000000000001.jsonl"
out=$(run --stale); rm "$root/pend.md" "$root/.claude/coordination.local.json" "$proj/aaaaaaaa-0000-0000-0000-000000000001.jsonl"
! grep -q 'aaaaaaaa, gone' <<<"$out" || { echo "a live done session read as gone: $out"; exit 1; }
run --changes >/dev/null; : > "$tmp/stops"
out=$(SESSION_STATUS_PEEK=1 SESSION_STATUS_FORWARD=1 run --changes) && [ ! -s "$tmp/stops" ] &&
  [ "$(grep -c 'would stop' <<<"$out")" = 1 ] && grep -qxF '  * would stop: ABC-34 Done — "ABC-34 old" (aaaaaaaa)' <<<"$out" &&
  out=$(SESSION_STATUS_FORWARD=1 run --changes) && [ "$(cat "$tmp/stops")" = aaaaaaaa ] &&
  [ "$(sed -n '/^Stopped/,$p' <<<"$out")" = "$(printf '%s\n%s' "Stopped (finished tasks' sessions and worktrees, by the watcher; tell the user in one line):" '  * ABC-34 Done — "ABC-34 old" (aaaaaaaa)')" ] &&
  ! grep -q 'aaaaaaaa$' <<<"$out" && l=$(run) && grep -q '"ABC-34 asks": claude stop bbbbbbbb$' <<<"$l" && grep -q '"ABC-34 tab": claude stop cccccccc$' <<<"$l" &&
  [ "$(SESSION_STATUS_FORWARD=1 run --changes)" = "no changes" ] && [ "$(cat "$tmp/stops")" = aaaaaaaa ] &&
  [ "$(grep -c '"k":"auto","what":"stop"}$' "$tmp/state/session-orchestration/usage.jsonl")" = 1 ] &&
  [ -d "$root/wt2" ] || { echo "watcher's stop failed (or removed a worktree a live session holds): $out / $(cat "$tmp/stops")"; exit 1; }
# A sub-coordinator of the finished key (first prompt `Coordinate ABC-34`, running its own `--watch ABC-34`) at rest is
# stopped like a worker, though it runs a watcher; a live one of an open key (ABC-12) stays.
s34=eeeeeeee-0000-0000-0000-000000000005 s12=ffffffff-0000-0000-0000-000000000006
printf '%s\n' '{"type":"user","message":{"content":"Coordinate ABC-34: run the plan"}}' '{"type":"assistant","input":{"command":"session-status --watch ABC-34"}}' > "$proj/$s34.jsonl"
printf '%s\n' '{"type":"user","message":{"content":"Coordinate ABC-12: run the plan"}}' '{"type":"assistant","input":{"command":"session-status --watch ABC-12"}}' > "$proj/$s12.jsonl"
cp "$tmp/agents.json" "$tmp/agents.keep"
jq --argjson a "[$(fs $s34 ABC-34-coordinator done idle),$(fs $s12 ABC-12-coordinator idle idle)]" '. + $a' "$tmp/agents.keep" > "$tmp/agents.json"
run --changes >/dev/null; : > "$tmp/stops"
out=$(SESSION_STATUS_FORWARD=1 run --changes) && [ "$(cat "$tmp/stops")" = eeeeeeee ] &&
  grep -qxF '  * ABC-34 Done — "ABC-34-coordinator" (eeeeeeee)' <<<"$out" ||
  { echo "a finished sub not stopped, or a live one stopped: $out / $(cat "$tmp/stops")"; exit 1; }
mv "$tmp/agents.keep" "$tmp/agents.json"; rm "$proj/$s34.jsonl" "$proj/$s12.jsonl"
# A prompt the blocked hook didn't record: Waiting on you names what it waits for when the engine says (waitingFor).
cp "$tmp/agents.json" "$tmp/agents.keep"
grep -qxF '  "ABC-34 asks" (claude attach bbbbbbbb) — blocked: a prompt' <<<"$l" &&
  jq '[.[] | if (.sessionId | startswith("bbbbbbbb")) then .waitingFor = "dialog\topen" else . end]' "$tmp/agents.keep" > "$tmp/agents.json" &&
  grep -qxF '  "ABC-34 asks" (claude attach bbbbbbbb) — blocked: dialog open' <<<"$(run)" || { echo "waitingFor not shown: $(run)"; exit 1; }
mv "$tmp/agents.keep" "$tmp/agents.json"
# With no live session left on the key, the watcher also removes a finished task's worktree and local branch that lose
# nothing: wt2's commit landed rebased (a copy on origin/main, another SHA: `branch -d` would refuse). It keeps one with
# an untracked file (wt4), a commit not on main (wt5), a merge commit (wt6), an ignored file the main checkout lacks
# (wt7: `worktree remove` would delete it), a live session working in it with no key in its name (wt8), an ignored
# folder holding a file the main checkout's lacks (wt9) or an untracked file status.showUntrackedFiles=no hides (wt10),
# each still a Leftovers line. An ignored folder the main checkout has too, same files (cache/: build output), doesn't
# keep wt2, nor does a node_modules/ only wt2 has, nor an ignored symlink at a path the main checkout has too, wherever it points (tasks: removal drops
# only the link), but one only the worktree has (wt12) does. Nor is anything removable while a listing of the sessions fails: a live one could be missing from it.
jq '[.[] | if (.name | startswith("ABC-34")) then .pid = null else . end]' "$tmp/agents.json" > "$tmp/agents.t" && mv "$tmp/agents.t" "$tmp/agents.json"
gc() { git -C "$1" -c user.name=t -c user.email=t@t commit -qm "$2"; }
echo x > "$root/wt2/x" && mkdir "$root/wt2/pkg" && touch "$root/wt2/pkg/a" && git -C "$root/wt2" add x pkg && gc "$root/wt2" x
git -C "$root" update-ref refs/remotes/origin/main "$(git -C "$root" -c user.name=u -c user.email=u@u commit-tree -p origin/main -m 'x (rebased)' 'feature/ABC-34-old^{tree}')"
git -C "$root" worktree add -q -b feature/ABC-34-dirty "$root/wt4" origin/main && touch "$root/wt4/notes"
git -C "$root" worktree add -q -b feature/ABC-34-extra "$root/wt5" origin/main && echo y > "$root/wt5/y" && git -C "$root/wt5" add y && gc "$root/wt5" y
git -C "$root" worktree add -q -b feature/ABC-34-merge "$root/wt6" origin/main~1 && git -C "$root/wt6" -c user.name=t -c user.email=t@t merge -q --no-ff -m m origin/main
printf 'cache/\n*.env\n' >> "$root/.git/info/exclude" && mkdir -p "$root/cache" "$root/wt2/cache" && touch "$root/cache/a" "$root/cache/b" "$root/wt2/cache/a"
# a dependency folder only wt2 has (node_modules/, nested too: an install makes it again) doesn't keep it either, and
# isn't read; a dist/ that isn't ignored itself, holding only an ignored .env (git lists it `!! dist/`), keeps wt16
printf 'node_modules/\n' >> "$root/.git/info/exclude" && mkdir -p "$root/wt2/node_modules/p" "$root/wt2/pkg/node_modules" &&
  echo x > "$root/wt2/node_modules/p/index.js" && echo x > "$root/wt2/pkg/node_modules/index.js"
git -C "$root" worktree add -q -b feature/ABC-34-dist "$root/wt16" origin/main && mkdir "$root/wt16/dist" && echo k=v > "$root/wt16/dist/local.env"
printf 'tasks\n' >> "$root/.git/info/exclude" && ln -s cache "$root/tasks" && ln -s /nonexistent "$root/wt2/tasks"
git -C "$root" worktree add -q -b feature/ABC-34-env "$root/wt7" origin/main && echo k=v > "$root/wt7/local.env"
git -C "$root" worktree add -q -b feature/ABC-34-used "$root/wt8" origin/main
jq --arg c "$root/wt8/sub" '. + [{sessionId: "dddddddd-0000-0000-0000-000000000004", name: "side work", cwd: $c, kind: "background", state: "idle", status: "idle", pid: 1}]' "$tmp/agents.json" > "$tmp/agents.t" && mv "$tmp/agents.t" "$tmp/agents.json"
git -C "$root" worktree add -q -b feature/ABC-34-cache "$root/wt9" origin/main && mkdir "$root/wt9/cache" && touch "$root/wt9/cache/a" && echo n > "$root/wt9/cache/notes"
git -C "$root" config extensions.worktreeConfig true && git -C "$root" worktree add -q -b feature/ABC-34-hidden "$root/wt10" origin/main &&
  git -C "$root/wt10" config --worktree status.showUntrackedFiles no && touch "$root/wt10/notes"
git -C "$root" worktree add -q -b feature/ABC-34-ABC-12 "$root/wt11" origin/main   # its branch names an open row too
git -C "$root" worktree add -q -b feature/ABC-34-link "$root/wt12" origin/main && printf 'link\n' >> "$root/.git/info/exclude" && ln -s ../cache "$root/wt12/link"
touch "$tmp/agents.fail"; SESSION_STATUS_FINISHED_OUT=$tmp/fo run >/dev/null; rm "$tmp/agents.fail"
[ -f "$tmp/fo.wt" ] && [ ! -s "$tmp/fo.wt" ] || { echo "a failed session listing left a worktree removable: $(cat "$tmp/fo.wt")"; exit 1; }
SESSION_STATUS_FINISHED_OUT=$tmp/fo run >/dev/null; [ "$(cut -f3 "$tmp/fo.wt")" = feature/ABC-34-old ] || { echo "removable: $(cat "$tmp/fo.wt")"; exit 1; }
# wt2's cache/, found the same, is remembered and not diffed again; a file written into it since keeps wt2 after all
[ "$(ls "$tmp/.cache/session-status/same" | grep -c .)" = 1 ] && echo n > "$root/wt2/cache/notes" &&
  SESSION_STATUS_FINISHED_OUT=$tmp/fo run >/dev/null && [ ! -s "$tmp/fo.wt" ] && rm "$root/wt2/cache/notes" &&
  SESSION_STATUS_FINISHED_OUT=$tmp/fo run >/dev/null && [ "$(cut -f3 "$tmp/fo.wt")" = feature/ABC-34-old ] ||
  { echo "the same-folder stamp: $(ls "$tmp/.cache/session-status/same") / $(cat "$tmp/fo.wt")"; exit 1; }
# its Leftovers line says it landed, not "unmerged commit(s) all on origin"
[[ $(cut -f7 "$tmp/fo.wt") == 'ABC-34 Done — worktree clean+merged (rebased): '"$here"'/session-status --remove-worktree wt2' ]] || { echo "rebased line: $(cut -f7 "$tmp/fo.wt")"; exit 1; }
run --changes >/dev/null
out=$(SESSION_STATUS_PEEK=1 SESSION_STATUS_FORWARD=1 run --changes) && [ -d "$root/wt2" ] &&
  [ "$(grep -c 'would remove' <<<"$out")" = 1 ] && grep -qxF '  * would remove: ABC-34 Done — worktree wt2, branch feature/ABC-34-old' <<<"$out" &&
  out=$(SESSION_STATUS_FORWARD=1 run --changes) && [ ! -e "$root/wt2" ] && ! git -C "$root" rev-parse -q --verify feature/ABC-34-old >/dev/null &&
  [ "$(sed -n '/^Stopped/,$p' <<<"$out")" = "$(printf '%s\n%s' "Stopped (finished tasks' sessions and worktrees, by the watcher; tell the user in one line):" '  * ABC-34 Done — removed worktree wt2 and branch feature/ABC-34-old')" ] &&
  [ "$(grep -c '"k":"auto","what":"remove"}$' "$tmp/state/session-orchestration/usage.jsonl")" = 1 ] &&
  [ "$(grep -c wt2 <<<"$out")" = 1 ] && b=$(run | sed -n '/^Leftovers/,/^$/p') &&
  grep -qF 'worktree wt4 has 1 uncommitted file(s)' <<<"$b" && grep -qF 'worktree wt5 has 1 commit(s) not pushed' <<<"$b" &&
  grep -qF 'worktree wt6 has 1 commit(s) not pushed' <<<"$b" && grep -qF -- '--remove-worktree wt8' <<<"$b" && grep -qF -- '--remove-worktree wt11' <<<"$b" &&
  [ "$(grep -cE 'worktree wt(7|9|10|12|16) has ignored or hidden files the main checkout lacks — check before removing' <<<"$b")" = 5 ] &&
  [ -d "$root/wt11" ] &&
  [ -d "$root/wt4" ] && [ -d "$root/wt5" ] && [ -d "$root/wt6" ] && [ -f "$root/wt7/local.env" ] && [ -d "$root/wt8" ] &&
  [ -f "$root/wt9/cache/notes" ] && [ -f "$root/wt10/notes" ] && [ -f "$root/wt16/dist/local.env" ] &&
  [ "$(SESSION_STATUS_FORWARD=1 run --changes)" = "no changes" ] || { echo "watcher's worktree removal failed: $out / ${b:-}"; exit 1; }
for w in wt4 wt5 wt6 wt7 wt8 wt9 wt10 wt11 wt12 wt16; do git -C "$root" worktree remove --force "$root/$w"; done; rm -rf "$root/cache" "$root/tasks"
git -C "$root" config --unset extensions.worktreeConfig
# An untracked symlink to the main checkout's same path loses nothing (a dir-only rule, nm/, never matches a link, so
# git lists it untracked): the watcher removes that worktree (--force), dropping only the link. A worktree whose branch
# names no key (side-*) counts only once idle RESOLVE_S: an old clean landed one goes too, a fresh one stays off the board.
printf 'nm/\n' >> "$root/.git/info/exclude" && mkdir "$root/nm" && touch "$root/nm/keep"
git -C "$root" worktree add -q -b feature/ABC-34-nm "$root/wt13" origin/main && ln -s "$root/nm" "$root/wt13/nm"
c=$(GIT_COMMITTER_DATE=2020-01-01T00:00:00 git -C "$root" -c user.name=u -c user.email=u@u commit-tree -p origin/main -m old 'origin/main^{tree}')
git -C "$root" update-ref refs/remotes/origin/main "$c"
git -C "$root" worktree add -q -b side-old "$root/wt15" "$c" && touch -t 202001010000 "$root/wt15"
git -C "$root" worktree add -q -b side-fresh "$root/wt14" "$c"
out=$(run); grep -qF 'ABC-34 Done — worktree clean+merged: '"$here"'/session-status --remove-worktree wt13' <<<"$out" ||
  { echo "a waived link's Leftovers line doesn't remove the link first: $(grep wt13 <<<"$out")"; exit 1; }
run --changes >/dev/null
out=$(SESSION_STATUS_FORWARD=1 run --changes) && [ ! -e "$root/wt13" ] && [ ! -e "$root/wt15" ] && [ -d "$root/wt14" ] && [ -f "$root/nm/keep" ] &&
  grep -qxF '  * ABC-34 Done — removed worktree wt13 and branch feature/ABC-34-nm' <<<"$out" &&
  grep -qxF '  * no task — removed worktree wt15 and branch side-old' <<<"$out" && ! run | grep -q wt14 ||
  { echo "symlink / no-task worktree removal failed: $out"; exit 1; }
git -C "$root" worktree remove --force "$root/wt14" && git -C "$root" branch -qD side-fresh && rm -rf "$root/nm"
# Three leftovers a committing --watch run clears with a Stopped line and no ask: (1) a finished task's worktree whose
# commits never landed but are all on its own remote branch (wt17), after a --prune fetch; (2) a Resolved worktree on
# no task, clean+merged (wt20); (3) a finished key's session at rest whose last turn only reads as asking ("waits on
# your approval", no prompt), listed under Waiting on you. Kept, still Leftovers lines: a pushed branch with one more
# local commit (wt18), one with an uncommitted file (wt19), one whose remote branch was deleted since (wt21: the prune
# drops origin/BR), and a no-task branch pushed but not merged (wt22: its PR may be under review).
git init -q --bare "$tmp/o.git" && git -C "$root" push -q "$tmp/o.git" refs/remotes/origin/main:refs/heads/main && git -C "$root" remote add origin "$tmp/o.git"
nw() { git -C "$root" worktree add -q -b "$2" "$root/$1" origin/main && echo "$1" > "$root/$1/$1" && git -C "$root/$1" add "$1" && gc "$root/$1" -m "$1" && git -C "$root/$1" push -q origin "$2"; }
nw wt17 feature/ABC-34-pushed && nw wt18 feature/ABC-34-more && echo m > "$root/wt18/m" && git -C "$root/wt18" add m && gc "$root/wt18" -m m &&
  nw wt19 feature/ABC-34-wip && touch "$root/wt19/notes" && nw wt21 feature/ABC-34-gone && git -C "$root" push -q origin :feature/ABC-34-gone &&
  GIT_COMMITTER_DATE=2020-01-01T00:00:00 nw wt22 side-pushed && touch -t 202001010000 "$root/wt22"
git -C "$root" worktree add -q -b side-done "$root/wt20" origin/main && touch -t 202001010000 "$root/wt20"
s3=12121212-0000-0000-0000-000000000007
printf '%s\n' '{"type":"user","message":{"content":"Work on ABC-34"}}' '{"type":"assistant","message":{"content":[{"type":"text","text":"The design task is still finished, and stage 1 waits on your approval."}]}}' > "$proj/$s3.jsonl"
cp "$tmp/agents.json" "$tmp/agents.keep"; jq --argjson a "[$(fs $s3 'ABC-34 design' blocked idle)]" '. + $a' "$tmp/agents.keep" > "$tmp/agents.json"
b=$(run); grep -qxF '  "ABC-34 design" (claude attach 12121212)' <<<"$b" && grep -qF 'no task — worktree clean+merged: '"$here"'/session-status --remove-worktree wt20' <<<"$(sed -n '/^Resolved/,/^$/p' <<<"$b")" ||
  { echo "the three leftovers' setup: $b"; exit 1; }
run --changes >/dev/null; : > "$tmp/stops"
out=$(SESSION_STATUS_FORWARD=1 run --changes) && [ "$(cat "$tmp/stops")" = 12121212 ] && [ ! -e "$root/wt17" ] && [ ! -e "$root/wt20" ] &&
  ! git -C "$root" rev-parse -q --verify feature/ABC-34-pushed >/dev/null &&
  grep -qxF '  * ABC-34 Done — "ABC-34 design" (12121212)' <<<"$out" && grep -qxF '  * ABC-34 Done — removed worktree wt17 and branch feature/ABC-34-pushed' <<<"$out" &&
  grep -qxF '  * no task — removed worktree wt20 and branch side-done' <<<"$out" && ! grep -q 'attach 12121212\|^Waiting on you' <<<"$out" &&
  b=$(run | sed -n '/^Leftovers/,/^$/p') && grep -qF 'worktree wt18 has 1 commit(s) not pushed' <<<"$b" && grep -qF 'worktree wt19 has 1 uncommitted file(s)' <<<"$b" &&
  grep -qF 'worktree wt21 has 1 commit(s) not pushed' <<<"$b" && grep -qF 'no task — worktree clean, 1 unmerged commit(s) all on origin/side-pushed' <<<"$b" &&
  [ -d "$root/wt18" ] && [ -f "$root/wt19/notes" ] && [ -d "$root/wt21" ] && [ -d "$root/wt22" ] &&
  [ "$(SESSION_STATUS_FORWARD=1 run --changes)" = "no changes" ] || { echo "the three leftovers not cleared, or work lost: $out / ${b:-}"; exit 1; }
# --remove-worktree, the Leftovers line's one command, checks again: it keeps a local-only commit (wt18), an
# uncommitted file (wt19), a folder inside a worktree, the main checkout and a no-task branch pushed but not landed
# (wt22: its PR may be under review), and removes a task's branch whose commits are all on origin (wt23).
nw wt23 feature/ABC-34-again
rc=0; out=$(run --remove-worktree wt18) || rc=$?; [ $rc = 3 ] || { echo "--remove-worktree wt18: not exit 3: $out"; exit 1; }
nl='commits not landed on origin/main (or, for a task'"'"'s branch, on no origin branch)'
[ "$out" = "kept wt18: $nl" ] && [ -d "$root/wt18" ] &&
  [ "$(run --remove-worktree wt19)" = 'kept wt19: uncommitted, untracked, hidden, or ignored files the main checkout lacks' ] && [ -f "$root/wt19/notes" ] &&
  [ "$(run --remove-worktree .)" = 'kept .: the main checkout' ] && mkdir "$root/wt23/sub" &&
  [ "$(run --remove-worktree wt23/sub)" = "kept wt23/sub: not a git worktree's top folder" ] && rmdir "$root/wt23/sub" &&
  [ "$(run --remove-worktree wt22)" = "kept wt22: $nl" ] && [ -d "$root/wt22" ] &&
  [ "$(run --remove-worktree wt23)" = 'removed wt23 and branch feature/ABC-34-again' ] && [ ! -e "$root/wt23" ] &&
  ! git -C "$root" rev-parse -q --verify feature/ABC-34-again >/dev/null || { echo "--remove-worktree: $out"; exit 1; }
# A task's branch whose commit landed only as a rebased copy (its conflict resolution changed the patch, so cherry finds
# no match) and whose remote branch is gone: --remove-worktree keeps it while gh names no merged PR head at or past its
# HEAD (an amend after the merge, say); once one is, the watcher removes it.
nw wt24 feature/ABC-34-rb && git -C "$root/wt24" -c user.name=t -c user.email=t@t commit -q --amend -m wt24 && git -C "$root" push -q origin :feature/ABC-34-rb && echo resolved > "$tmp/f" &&
  GIT_INDEX_FILE=$tmp/ix git -C "$root" read-tree origin/main &&
  GIT_INDEX_FILE=$tmp/ix git -C "$root" update-index --add --cacheinfo "100644,$(git -C "$root" hash-object -w "$tmp/f"),wt24" &&
  m=$(git -C "$root" commit-tree -p origin/main -m wt24 "$(GIT_INDEX_FILE=$tmp/ix git -C "$root" write-tree)") &&
  git -C "$root" push -q origin "$m:refs/heads/main" && rm "$tmp/ix" "$tmp/f"
[ ! -e "$tmp/bin/gh" ] || mv "$tmp/bin/gh" "$tmp/gh.saved"
printf '#!/bin/sh\n[ "$1 $2 $3 $4" = "pr list --head feature/ABC-34-rb" ] && cat %s\n' "$tmp/merged" > "$tmp/bin/gh" && chmod +x "$tmp/bin/gh"
echo "$m" > "$tmp/merged"; out=$(run --remove-worktree wt24) || true
[ "$out" = "kept wt24: $nl" ] && [ -d "$root/wt24" ] && git -C "$root/wt24" rev-parse HEAD > "$tmp/merged" &&
  run --changes >/dev/null && out=$(SESSION_STATUS_FORWARD=1 run --changes) && [ ! -e "$root/wt24" ] &&
  grep -qxF '  * ABC-34 Done — removed worktree wt24 and branch feature/ABC-34-rb' <<<"$out" || { echo "a rebased copy's removal: $out"; exit 1; }
rm "$tmp/bin/gh" "$tmp/merged"; [ ! -e "$tmp/gh.saved" ] || mv "$tmp/gh.saved" "$tmp/bin/gh"
for w in wt18 wt19 wt21 wt22; do git -C "$root" worktree remove --force "$root/$w"; done
git -C "$root" remote remove origin   # it takes origin/main and origin/HEAD with it: put them back
git -C "$root" update-ref refs/remotes/origin/main "$c" && git -C "$root" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
mv "$tmp/agents.keep" "$tmp/agents.json"; rm "$proj/$s3.jsonl"
mv "$tmp/claude.keep" "$tmp/bin/claude"; unset SESSION_STATUS_STOP_AFTER_S
fi

if section events; then
# The watcher's reaction per event type (config events.<type>): wake by default, forward only on a PR event's type (a
# bad value warns and wakes), events.batch_s 900 by default.
cl=$root/.claude/coordination.local.json bh='Batched events (config events.<type> batch, held up to events.batch_s):'
[ "$(run --config events.idle):$(run --config events.batch_s)" = wake:900 ] || { echo "events defaults: $(run --config events.idle 2>&1)"; exit 1; }
echo '{"events": {"ci_failed": "forward", "idle": "forward", "batch_s": 60}}' > "$cl"
[ "$(run --config events.ci_failed):$(run --config events.batch_s)" = forward:60 ] &&
  [ "$(run --config events.idle 2>&1)" = "$(printf 'warning: config events.idle=forward is not valid: using the default\nwake')" ] ||
  { echo "events config: $(run --config events.ci_failed 2>&1) / $(run --config events.idle 2>&1)"; exit 1; }
# Setup as watch's: the adapter, a claude whose session state is $tmp/sstate and that logs a --bg call (a resume: it
# lists no pid), and a PR events record.
notices_adapter; echo blocked > "$tmp/sstate"; rm "$cl"
printf '#!/bin/sh\nprintf %s "$(cat %s/sstate)"\n' "'[{\"sessionId\":\"$sid\",\"name\":\"fix it\",\"cwd\":\"$root\",\"state\":\"%s\"}]'" "$tmp" > "$tmp/claude.s"
{ echo '#!/bin/sh'; echo "[ \"\$1\" != --bg ] || { echo \"\$*\" >> $tmp/calls; echo \"backgrounded · \$(echo \"\$3\" | cut -c1-8)\"; exit 0; }"
  sed 1d "$tmp/claude.s"; } > "$tmp/bin/claude"
run --changes >/dev/null; echo 'app#1 OPEN | ' > "$tmp/prs"; run --changes >/dev/null; rm "$tmp/prs"; run --changes >/dev/null
ss=$tmp/.cache/session-status; e=$(ls "$ss/"*.pr-events); e=${e%.last.pr-events}
# blocked batch: a committing --watch run holds a blocked line in the watcher's batch file, and nothing is left to wake on
echo '{"events": {"blocked": "batch"}}' > "$cl"; run --changes >/dev/null; mkdir -p "$ss/blocked"; sleep 1
echo '{"type":"permission_prompt","tool":"Bash","input":"rm -rf build"}' > "$ss/blocked/$sid.json"
bl='now:   "fix it" (claude attach 11111111) — blocked: Bash `rm -rf build`'
out=$(SESSION_STATUS_FORWARD=1 run --changes) && [ "$out" = "no changes" ] && [ "$(cut -f2- "$e.batch")" = "$(printf '\t%s' "$bl")" ] ||
  { echo "events.blocked batch: $out / $(cat "$e.batch" 2>&1)"; exit 1; }
# The watcher's next wake brings the held lines along under Batched events and empties the file.
echo 'app#3 OPEN | ' > "$tmp/prs"; out=$(SESSION_STATUS_CONFIRM_S=1 run --watch --every 1) &&
  grep -q '^now: ABC-12 .* app#3 OPEN |' <<<"$out" && [ "$(tail -2 <<<"$out")" = "$(printf '%s\n%s' "$bh" "$bl")" ] &&
  [ ! -e "$e.batch" ] || { echo "a wake without the batch: $out"; exit 1; }
# conflict off: a new conflict is neither sent to its owner nor listed (the PR's row change is still news)
echo '{"events": {"conflict": "off"}}' > "$cl"; echo 'app#1 OPEN CONFLICT | ' > "$tmp/prs"; : > "$tmp/calls"
out=$(SESSION_STATUS_FORWARD=1 run --changes) && [ "$out" != "no changes" ] && ! grep -qe '^PR events' -e '^Forwarded' -e 'conflict @' <<<"$out" &&
  [ -z "$(calls)" ] && [ ! -s "$e.forwarded" ] && [ ! -s "$e.outbox" ] || { echo "events.conflict off: $out / $(cat "$tmp/calls")"; exit 1; }
# conflict forward: one its owner wasn't sent (a failed send) wakes no one and isn't listed again; the caller's own
# (yours: it passes it on) still wakes.
echo '{"events": {"conflict": "forward"}}' > "$cl"
printf 'failed\tapp#8 conflict @- (ABC-12) → "fix it" 11111111\tno such session\n' | run --outbox-done
[ "$(SESSION_STATUS_FORWARD=1 run --changes)" = "no changes" ] && [ ! -s "$e.forwarded" ] && [ "$(run --changes)" = "no changes" ] ||
  { echo "events.conflict forward, a failed send: $(cat "$e.forwarded")"; exit 1; }
echo 'app#4 OPEN CONFLICT | ' > "$tmp/prs"; out=$(CLAUDE_CODE_SESSION_ID=$sid SESSION_STATUS_FORWARD=1 run --changes) &&
  grep -qxF '  * app#4 conflict @- (ABC-12) → "fix it" 11111111 (not forwarded: yours: send it to the session whose PR it is)' <<<"$out" &&
  grep -q '^PR events' <<<"$out" && [ -z "$(calls)" ] || { echo "events.conflict forward, yours: $out"; exit 1; }
run --changes >/dev/null   # the baseline this caller's runs diff against again
# conflict forward: a sent one isn't listed under Forwarded beside other news either; a wake type's still is.
printf 'ok\tapp#9 conflict @- (ABC-12) → "fix it" 11111111\tsent\nok\tapp#9 ci-failed @- (ABC-12) → "fix it" 11111111\tsent\n' | run --outbox-done
echo 'app#5 OPEN | ' > "$tmp/prs"; out=$(SESSION_STATUS_FORWARD=1 run --changes) &&
  [ "$(sed -n '/^Forwarded/,$p' <<<"$out")" = "$(printf '%s\n%s' 'Forwarded (PR events sent to their owners; nothing to do):' '  * app#9 ci-failed @- (ABC-12) → "fix it" 11111111 (sent)')" ] &&
  [ ! -s "$e.forwarded" ] || { echo "events.conflict forward, a sent one: $out"; exit 1; }
run --changes >/dev/null
# Alone, held lines wake the watcher once the oldest is events.batch_s old.
echo '{"events": {"batch_s": 1}}' > "$cl"; printf '1\t\tIdle: x (abc): hi\n' > "$e.batch"
out=$(SESSION_STATUS_TICK_S=1 run --watch --every 5) && [ "$out" = "$(printf '%s\n%s' "$bh" 'Idle: x (abc): hi')" ] && [ ! -e "$e.batch" ] ||
  { echo "batch_s wake: $out"; exit 1; }
fi

if section red-main; then
# --watch's check of the default branch's CI (red_main): the stubbed gh logs its calls, lists $tmp/runs, gives run ID's
# failed jobs from $tmp/jobs.ID and the failed log from $tmp/log; $tmp/ghmode fail or hang breaks it.
notices_adapter; git -C "$root" remote add origin git@github.com:acme/app.git; br=$(. "$here/../../lib.sh"; git_default_branch "$root")
cat > "$tmp/bin/gh" <<EOF
#!/bin/sh
echo "\$*" >> $tmp/ghcalls
case "\$(cat $tmp/ghmode 2>/dev/null)" in fail) exit 1 ;; hang) sleep 600; exit 1 ;; esac
case "\$*" in
  "run list -R acme/app -b $br "*) cat $tmp/runs ;;
  *--log-failed) cat $tmp/log ;;
  "run view "*) cat $tmp/jobs.\$3 ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$tmp/bin/gh"; : > "$tmp/ghcalls"
# runs ID:CONCLUSION[:WORKFLOW[:EVENT]]…: what gh lists; a red one's failed job is a unless $tmp/jobs.ID says
runs() { local r id c w e; for r; do IFS=: read -r id c w e <<<"$r"; [ -f "$tmp/jobs.$id" ] || printf 'failure\tshell (a)\nsuccess\tshell (b)\n' > "$tmp/jobs.$id"
  jq -nc --argjson i "$id" --arg c "$c" --arg w "${w:-test}" --arg e "${e:-push}" \
    '{databaseId: $i, workflowDatabaseId: ($w | length), workflowName: $w, event: $e, conclusion: $c, url: "https://ci/\($i)"}'; done | jq -s . > "$tmp/runs"; }
n=0
# watch: one watch, its output in $o, ended by a PR change if nothing else wakes it
watch() { n=$((n + 1)); echo "app#$n OPEN | " > "$tmp/prs"; o=$(SESSION_STATUS_CONFIRM_S=1 run --watch --every 1 2>/dev/null); }
quiet() { watch && [[ $o == *"app#$n OPEN"* && $o != *"Red main"* ]] || { echo "red-main, $1: $o"; exit 1; }; }
wakes() { watch && [ "$(head -1 <<<"$o")" = "Red main: test / shell (a) failed in the last two finished runs on $br: https://ci/$2 https://ci/$3. Unless a session is on it, start its fix now, ahead of the feedback batch." ] &&
  [ "$(grep -c '^Red main' <<<"$o")" = 1 ] || { echo "red-main, $1: $o"; exit 1; }; }
run --changes >/dev/null
fb=$tmp/state/session-orchestration/feedback/bugfixes; mkdir -p "$fb"
fcase() { printf '# %s\n- where: %s\n- evidence: %s\n- seen: 2026-12-01\n- status: open\n' "$2" "$3" "$4" > "$fb/$1.md"; }
fcase 2026-12-01-bad 'bad flakes' x/bad.test.sh -; fcase 2026-12-01-good 'good.test.sh flakes' x/good.test.sh -
fcase 2026-12-01-said 'another thing' x/y 'seen beside bad.test.sh'; fcase 2026-12-01-bun 'phone.test.ts times out' - -
l() { printf '%s\tUNKNOWN STEP\t2026-12-17T21:56:53.3897520Z %s\n' "$@"; }
{ l 'shell (b)' '== x/good.test.sh'; l 'shell (b)' 'broken'
  l 'shell (a)' '== x/good.test.sh'; l 'shell (a)' 'ok   good-case'; l 'shell (a)' '== x/bad.test.sh'; l 'shell (a)' 'the row is missing'
  l 'shell (a)' '== x/last.test.sh'; l 'shell (a)' ok; l 'shell (a)' '##[error]Process completed with exit code 1.'; l 'shell (a)' 'Post job cleanup.'; } > "$tmp/log"

# Nothing to report: a green main (one list call per unconfirmed poll, no view), one red run, two red in different jobs,
# a run in progress, a red PR run from a branch of the same name.
runs 11:success 10:success; quiet 'green main'
[ "$(grep -c '^run list' "$tmp/ghcalls")" = 1 ] && ! grep -q '^run view' "$tmp/ghcalls" || { echo "red-main, calls on a green main: $(cat "$tmp/ghcalls")"; exit 1; }
runs 12:failure 11:success; quiet 'one red run'
other() { printf 'success\tshell (a)\nfailure\tshell (b)\n' > "$tmp/jobs.$1"; }
other 13; runs 13:failure 12:failure 11:success; quiet 'different jobs'
runs 14: 12:failure 11:success; quiet 'a run in progress'
runs 14:failure:test:pull_request 12:failure 11:success; quiet 'a pull_request run'
runs 14:failure:bot:issue_comment 13:failure:bot:issue_comment; quiet 'runs a comment started'
# gh failing, hung (capped) or missing: the watcher goes on, and the streak is still reported afterwards.
runs 15:failure 12:failure 11:success
echo fail > "$tmp/ghmode"; quiet 'gh failing'
echo hang > "$tmp/ghmode"; t0=$SECONDS; quiet 'gh hung'; [ $((SECONDS - t0)) -lt 300 ] || { echo "red-main: a hung gh held the watch $((SECONDS - t0))s"; exit 1; }
rm "$tmp/ghmode"
# Two red in one job: a wake with both links and the open case about the failed suite only; once per streak.
wakes 'two red runs' 15 12; [ "$(sed 1d <<<"$o")" = "  open case: bad flakes ($fb/2026-12-01-bad.md)" ] || { echo "red-main, the open case: $o"; exit 1; }
quiet 'the same streak'
runs 16:failure 15:failure 12:failure 11:success; quiet 'a third red run'
# a sub's watcher never asks gh
: > "$tmp/ghcalls"; rm "$tmp/.cache/session-status/"*.red-main; run --changes ABC-12 >/dev/null; n=$((n + 1)); echo "app#$n OPEN | " > "$tmp/prs"
out=$(SESSION_STATUS_CONFIRM_S=1 run --watch --every 1 ABC-12 2>/dev/null) && [[ $out != *"Red main"* ]] && ! grep -q '^run ' "$tmp/ghcalls" || { echo "red-main, a sub's watcher: $out"; exit 1; }
wakes 'the streak again, unrecorded' 16 15
# A green run ends the streak, one never seen by a poll and a rerun turned green too. Green runs of another workflow,
# and a cancelled one, don't part two red ones.
runs 19:failure 18:failure 17:success 16:failure; wakes 'after a green run' 19 18
runs 21:failure 20:failure 19:success 18:failure; wakes 'after a rerun turned green' 21 20
runs 26:success:release 25:failure 24:cancelled 23:success:release 22:failure 21:success; wakes 'other workflows and cancelled runs' 25 22
# The job passing while another keeps the workflow red ends its streak too.
other 26; runs 26:failure 25:failure; quiet 'the job passes, another fails'
runs 28:failure 27:failure 26:failure 25:failure; wakes 'the job red again in a red workflow' 28 27
# A numbered matrix is one job: its suite fails in another shard each time, and one shard green doesn't end the streak.
cp "$tmp/log" "$tmp/log.was"; { l 'macos (1)' '== x/bad.test.sh'; l 'macos (1)' broken; l 'macos (1)' '== failed in shard 1 of 2: x/bad.test.sh'; } > "$tmp/log"
printf 'success\tmacos (1)\nfailure\tmacos (2)\n' > "$tmp/jobs.29"; printf 'failure\tmacos (1)\nsuccess\tmacos (2)\n' > "$tmp/jobs.30"; cp "$tmp/jobs.29" "$tmp/jobs.31"
runs 30:failure 29:failure 28:success; watch; [ "$(grep -c '^Red main: test / macos failed' <<<"$o")" = 1 ] && grep -q 'open case: bad flakes' <<<"$o" || { echo "red-main, shards: $o"; exit 1; }
runs 31:failure 30:failure 29:failure 28:success; quiet 'the same streak in another shard'; mv "$tmp/log.was" "$tmp/log"; rm "$tmp"/jobs.{29,30,31}
# The branch is config default_branch's.
cl=$root/.claude/coordination.local.json; echo '{"default_branch": "trunk"}' > "$cl"; : > "$tmp/ghcalls"; quiet 'another default branch'
grep -q '^run list -R acme/app -b trunk ' "$tmp/ghcalls" || { echo "red-main, config default_branch: $(cat "$tmp/ghcalls")"; exit 1; }; rm "$cl"
# A bun suite: its file is the header above the (fail) line, and a (pass) title that says fail is none.
{ l 'shell (a)' 'hooks/good.test.ts:'; l 'shell (a)' '(pass) a FAIL is shown'; l 'shell (a)' 'hooks/phone.test.ts:'; l 'shell (a)' '(fail) no request [590.18ms]'
  l 'shell (a)' 'hooks/z.test.ts:'; l 'shell (a)' '(pass) z'; l 'shell (a)' ' 1 fail'; } > "$tmp/log"
fcase 2026-12-01-good 'good.test.ts flakes' - -; runs 31:failure 30:failure 29:success
wakes 'a bun suite' 31 30; [ "$(sed 1d <<<"$o")" = "  open case: phone.test.ts times out ($fb/2026-12-01-bun.md)" ] || { echo "red-main, a bun suite's case: $o"; exit 1; }
# gh not installed: a PATH of links to everything on it but gh
runs 34:failure 33:failure 32:success; rm "$tmp/bin/gh"; mkdir "$tmp/nogh"
(IFS=:; for d in $PATH; do ln -s "$d"/* "$tmp/nogh" 2>/dev/null || :; done); rm -f "$tmp/nogh/gh"
path=$PATH; PATH=$tmp/nogh; quiet 'no gh'; PATH=$path
fi

if section triage; then
# Under --watch a ci-failed or changes-requested event is first read by a read-only fork of its owner (claude -p
# --fork-session; its last line's first word): real is sent with the reason, noise isn't (a Forwarded row says why), a
# CI flake has the failed runs it can rerun rerun once and isn't sent. A failure on that head again is held while those
# runs run or once they passed, then sent as failed again (at once when gh can't tell), with no second fork or rerun.
# No verdict: the plain nudge. No fork over the resume limit, from a cwd of another repo, or with features.pr_triage false.
# The stubs: claude lists the owner, logs each fork ($tmp/forks) and resume ($tmp/sent); gh logs its calls ($tmp/gh),
# lists failed runs 41 and 42 and refuses to rerun 41.
notices_adapter
cat > "$tmp/bin/claude" <<EOF
#!/bin/sh
case "\$1" in
  agents) echo '[{"sessionId":"$sid","name":"fix it","cwd":"$root","state":"blocked"}]' ;;
  -p) echo "\$*" >> "$tmp/forks"; printf 'Read the log.\n\n%s\n' "\$(cat "$tmp/verdict")" ;;
  --bg) echo "\$*" >> "$tmp/sent"; echo "backgrounded · \$(echo "\$3" | cut -c1-8)" ;;
esac
EOF
cat > "$tmp/bin/gh" <<EOF
#!/bin/sh
echo "\$*" >> "$tmp/gh"
case "\$1 \$2" in "run list") printf '41\n42\n' ;; "run rerun") [ "\$3" != 41 ] ;; "run view") cat "$tmp/runstatus" ;; *) exit 1 ;; esac
EOF
chmod +x "$tmp/bin/claude" "$tmp/bin/gh"; touch "$tmp/forks" "$tmp/sent" "$tmp/gh"
# named as the PR's repo (app#1): the owner's cwd ($root) must have the PR's repo as its origin
git init -q --bare "$tmp/app.git" && git -C "$root/wt" remote add origin "$tmp/app.git" && git -C "$root/wt" push -q -u origin feature/ABC-12-fix
push() { gc "$root/wt" --allow-empty -m x && git -C "$root/wt" push -q; sha=$(git -C "$root/wt" rev-parse --short=12 '@{u}'); }
ev() { printf 'app#1 %s @%s (ABC-12) → "fix it" 11111111' "$1" "$sha"; }
fwd() { SESSION_STATUS_FORWARD=1 run --changes; }
n() { grep -c -- "$1" "$tmp/$2" || :; }
ss=$tmp/.cache/session-status; sha=$(git -C "$root/wt" rev-parse --short=12 '@{u}')
echo 'app#1 OPEN | ' > "$tmp/prs"; run --changes >/dev/null; run --changes >/dev/null; e=$(ls "$ss/"*.pr-events); e=${e%.last.pr-events}
[ "$(run --config features.pr_triage)" = true ] || { echo "features.pr_triage isn't on by default"; exit 1; }
# (a) real: sent, the reason appended; the fork is read-only, on haiku, named with no key
echo 'Real: test_foo fails on an assert this PR changed.' > "$tmp/verdict"; echo 'app#1 OPEN CI-FAILED | ' > "$tmp/prs"
out=$(SESSION_STATUS_FORWARD=1 run --changes) && grep -qF "$(ev ci-failed) (woke \"fix it\"" <<<"$out" &&
  grep -qF 'ci-failed on '"$sha"'. Fix it and push' "$tmp/sent" && grep -qF 'A read-only triage copy of you read it first: real: test_foo fails on an assert this PR changed.' "$tmp/sent" &&
  [ "$(n . forks)" = 1 ] && grep -qF -- "-p --resume $sid --fork-session --no-session-persistence --model haiku -n pr-triage 11111111 --settings {\"disableAllHooks\":true} --tools Bash,Read,Grep,Glob --allowedTools" "$tmp/forks" &&
  grep -qF -- '--disallowedTools Bash(git:*) --permission-mode dontAsk PR event triage, before this event reaches you: PR app#1 (ABC-12): ci-failed on '"$sha"'.' "$tmp/forks" &&
  [ "$(cut -f2- "$e.triage")" = "$(printf '%s\treal\ttest_foo fails on an assert this PR changed' "$(ev ci-failed)")" ] ||
  { echo "triage real: $out / $(cat "$tmp/sent" "$tmp/forks" "$e.triage")"; exit 1; }
# (b) noise: not sent; a Forwarded row says why, beside the next news
: > "$tmp/sent"; echo '**Noise**: a bot comment that asks nothing' > "$tmp/verdict"; echo 'app#1 OPEN CI-FAILED !bob | ' > "$tmp/prs"
out=$(fwd) && [ ! -s "$tmp/sent" ] && [ "$(n . forks)" = 2 ] &&
  grep -qxF "  * $(ev changes-requested) (triage: noise, not sent: a bot comment that asks nothing)" <<<"$out" &&
  [ "$(tail -1 "$e.triage" | cut -f3)" = noise ] || { echo "triage noise: $out / $(cat "$e.triage")"; exit 1; }
# (c) a CI flake on a new head: the failed runs that rerun do so once (42; 41 refuses), not sent, the event key dropped
echo 'flake: the runner lost its network' > "$tmp/verdict"; push; full=$(git -C "$root/wt" rev-parse HEAD)
out=$(fwd) && [ ! -s "$tmp/sent" ] && [ "$(n . forks)" = 3 ] &&
  grep -qxF "run list --commit $full --status failure --json databaseId --jq .[].databaseId" "$tmp/gh" && [ "$(n 'run rerun 4[12] --failed' gh)" = 2 ] &&
  ! grep -qxF "app#1 ci-failed $sha" "$e.last.pr-events" &&
  { echo "$out"; cat "$e.forwarded" 2>/dev/null; } | grep -qF "$(ev ci-failed)"$'\t''triage: flake, reran run(s) 42 once, not sent: the runner lost its network' &&
  [ "$(tail -1 "$e.triage" | cut -f3-)" = "$(printf 'rerun\tthe runner lost its network\t42\t%s' "$root")" ] ||
  { echo "triage flake: $out / $(cat "$tmp/gh" "$e.forwarded" "$e.triage")"; exit 1; }
# the board still reads the failure: held while the rerun runs and once it passed (no fork, no send, the key dropped
# again; 41, not rerun, not asked), then sent as failed again once it failed, with no second fork or rerun; then recorded
echo in_progress > "$tmp/runstatus"; fwd >/dev/null
[ ! -s "$tmp/sent" ] && [ "$(n . forks)" = 3 ] && ! grep -qxF "app#1 ci-failed $sha" "$e.last.pr-events" &&
  grep -qxF 'run view 42 --json status,conclusion --jq .status + " " + .conclusion' "$tmp/gh" && ! grep -q 'run view 41' "$tmp/gh" &&
  echo 'completed success' > "$tmp/runstatus" && fwd >/dev/null && [ ! -s "$tmp/sent" ] && ! grep -qxF "app#1 ci-failed $sha" "$e.last.pr-events" &&
  echo 'completed failure' > "$tmp/runstatus" && fwd >/dev/null && [ "$(n . forks)" = 3 ] && [ "$(n 'run rerun' gh)" = 2 ] &&
  grep -qF 'It failed again after one rerun (a triage had read it as a flake: the runner lost its network).' "$tmp/sent" &&
  grep -qxF "app#1 ci-failed $sha" "$e.last.pr-events" && [ "$(tail -1 "$e.triage" | cut -f3)" = again ] &&
  : > "$tmp/sent" && fwd >/dev/null && [ ! -s "$tmp/sent" ] || { echo "triage after a rerun: $(cat "$tmp/sent" "$tmp/gh" "$e.triage")"; exit 1; }
# gh can't tell how a rerun went (an error, its answer empty): sent as failed again at once, not held
push; fwd >/dev/null; [ ! -s "$tmp/sent" ] && : > "$tmp/runstatus" && fwd >/dev/null &&
  [ "$(n . forks)" = 4 ] && [ "$(n 'run rerun' gh)" = 4 ] && grep -qF 'It failed again after one rerun' "$tmp/sent" ||
  { echo "triage, rerun unreadable: $(cat "$tmp/sent" "$tmp/gh" "$e.triage")"; exit 1; }
# no verdict (another first word): the plain nudge
: > "$tmp/sent"; echo 'Looks like a test bug.' > "$tmp/verdict"; push; fwd >/dev/null
[ "$(n . forks)" = 5 ] && grep -q "ci-failed on $sha\. .* Reply when pushed, or blocked\." "$tmp/sent" && ! grep -q 'triage copy' "$tmp/sent" &&
  [ "$(tail -1 "$e.triage" | cut -f3)" = none ] ||
  { echo "triage, no verdict: $(cat "$tmp/sent" "$e.triage")"; exit 1; }
# (d) no fork: the owner holds more context than a resume takes (nor is it resumed, --send-when-idle's own limit)
cp "$proj/$sid.jsonl" "$tmp/tri.keep"; echo '{"type":"assistant","message":{"usage":{"input_tokens":250000}}}' >> "$proj/$sid.jsonl"
: > "$tmp/sent"; push; out=$(fwd); mv "$tmp/tri.keep" "$proj/$sid.jsonl"
[ "$(n . forks)" = 5 ] && [ ! -s "$tmp/sent" ] && grep -qF "$(ev ci-failed) (not forwarded: " <<<"$out" && grep -q 'holds 250000 tokens' <<<"$out" ||
  { echo "triage over the resume limit: $out / $(cat "$tmp/sent")"; exit 1; }
# nor when its cwd's origin is another repo than the PR's (gh would read that one): the plain nudge
push; git -C "$root" remote set-url origin "$tmp/lib.git"; fwd >/dev/null; git -C "$root" remote set-url origin "$tmp/app.git"
[ "$(n . forks)" = 5 ] && grep -q "ci-failed on $sha\. .* Reply when pushed, or blocked\." "$tmp/sent" && ! grep -q 'triage copy' "$tmp/sent" ||
  { echo "triage from another repo: $(cat "$tmp/sent" "$tmp/forks")"; exit 1; }
# (e) off: no fork, the plain nudge
: > "$tmp/sent"; echo '{"features":{"pr_triage":false}}' > "$root/.claude/coordination.local.json"; push; fwd >/dev/null
[ "$(run --config features.pr_triage)" = false ] && [ "$(n . forks)" = 5 ] && grep -q "ci-failed on $sha\. .* Reply when pushed, or blocked\." "$tmp/sent" &&
  ! grep -q 'triage copy' "$tmp/sent" ||
  { echo "triage off: $(cat "$tmp/sent" "$tmp/forks")"; exit 1; }
rm "$root/.claude/coordination.local.json"; git -C "$root/wt" remote remove origin
fi

if section pr-watch; then
# The shared PR poll (--pr-poll, the watcher's pr_watch): one `gh pr list` covers every session's PR, its owner hears of a
# red check (named), a conflict, the merge and a close once each, of pending and green never. The stubs: claude lists "fix
# it" (no process: a send resumes it, logged in $tmp/woke) and feat-b (live: a send goes to the outbox), and fails while
# $tmp/lsfail exists; gh runs --jq over $tmp/open.json, $tmp/closed.json and $tmp/view.N, logs its calls, and fails while $tmp/ghfail exists.
notices_adapter; echo '{"features":{"pr_triage":false}}' > "$root/.claude/coordination.local.json"
git -C "$root" remote add origin git@github.com:acme/app.git
sid2=22222222-3333-4444-5555-666666666666; echo '{"type":"user","message":{"content":"hello"}}' > "$proj/$sid2.jsonl"
live=$(lproc A=1) appp=; trap 'kill $live $appp 2>/dev/null || :; rm -rf "$tmp"' EXIT   # lproc lives 300 s: each part starts its own
cat > "$tmp/bin/claude" <<EOF
#!/bin/sh
case "\$1" in
  agents) [ ! -e "$tmp/lsfail" ] || exit 1; cat "$tmp/agents.json" ;;
  --bg) echo "\$*" >> "$tmp/woke"; echo "backgrounded · \$(echo "\$3" | cut -c1-8)" ;;
esac
EOF
cat > "$tmp/bin/gh" <<EOF
#!/bin/sh
echo "\$*" >> "$tmp/ghcalls"; [ ! -e "$tmp/ghfail" ] || exit 1
case "\$1 \$2 \$*" in "pr list "*" --state closed "*) f=$tmp/closed.json ;; "pr list "*) f=$tmp/open.json ;; "pr view "*) f=$tmp/view.\$3 ;; *) exit 1 ;; esac
while [ \$# -gt 0 ] && [ "\$1" != --jq ]; do shift; done
jq -r "\$2" "\$f"
EOF
chmod +x "$tmp/bin/claude" "$tmp/bin/gh"; : > "$tmp/woke"; : > "$tmp/ghcalls"; echo '[]' > "$tmp/closed.json"
echo "[{\"sessionId\":\"$sid\",\"name\":\"fix it\",\"cwd\":\"$root\",\"state\":\"blocked\"},$(sess $sid2 feat-b idle "$live")]" > "$tmp/agents.json"
# pr N BRANCH SHA MERGEABLE [WORKFLOW:NAME:RESULT[:HOUR[:RUN]]…]: an open PR as gh gives it; RESULT a conclusion, or run (in progress)
pr() { local c w n r s u; for c in "${@:5}"; do IFS=: read -r w n r s u <<<"$c"
    jq -nc --arg w "$w" --arg n "$n" --arg r "$r" --arg s "2026-12-25T0${s:-1}:00:00Z" --arg u "https://github.com/acme/app/actions/runs/${u:-7}/job/$RANDOM" '{workflowName: $w, name: $n, startedAt: $s, detailsUrl: $u} +
      if $r == "run" then {status: "IN_PROGRESS", conclusion: ""} else {status: "COMPLETED", conclusion: $r} end'; done |
  jq -sc --argjson n "$1" --arg b "$2" --arg s "${3}0000" --arg m "$4" '{number: $n, headRefName: $b, headRefOid: $s, mergeable: $m, statusCheckRollup: .}'; }
opened() { jq -s . > "$tmp/open.json"; }
poll() { o=$(run --pr-poll 2>"$tmp/poll.err") || { echo "pr-watch, $1: exit $?: $o $(cat "$tmp/poll.err")"; exit 1; }; }
nw() { grep -c . "$tmp/woke" || :; }
nob() { cat "$e.outbox" 2>/dev/null | grep -c . || :; }
trk() { awk -F'\t' '$2 != 0' "$e.pr-open" | grep -c . || :; }   # the PRs tracked, without the newest number's line
bad() { echo "pr-watch, $1: out=$o woke=$(cat "$tmp/woke") outbox=$(cat "$e.outbox" 2>/dev/null) open=$(cat "$e.pr-open" 2>/dev/null) sent=$(cat "$e.pr-sent" 2>/dev/null) err=$(cat "$tmp/poll.err")"; exit 1; }
A=feature/ABC-12-fix a1=aaaaaaaa1111 a2=aaaaaaaa2222 b1=bbbbbbbb1111
run >/dev/null; e=$tmp/.cache/session-status/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$root")   # the full sweep: $e.owners
grep -q "^ABC-12[[:space:]]*$sid" "$e.owners" || { echo "pr-watch, the sweep's owners: $(cat "$e.owners")"; exit 1; }
# pending and green: no one, and one list call for both sessions' PRs
{ pr 1 $A $a1 MERGEABLE 'test:mac (1):run' 'test:lint:SUCCESS'; pr 2 feat-b $b1 MERGEABLE 'test:lint:SUCCESS' 'test:mac (1):SKIPPED'; } | opened
: > "$tmp/ghcalls"; poll 'pending and green'
[ -z "$o" ] && [ "$(nw)" = 0 ] && [ "$(nob)" = 0 ] && [ "$(grep -c "^pr .*--state open" "$tmp/ghcalls")" = 1 ] && [ "$(grep -c "^pr " "$tmp/ghcalls")" = 2 ] && [ "$(trk)" = 2 ] || bad 'pending and green'
# red with another check still running: its owner, once, the check named; the other session's conflict in the same call
{ pr 1 $A $a1 MERGEABLE 'test:mac (1):FAILURE' 'test:lint:run'; pr 2 feat-b $b1 CONFLICTING 'test:lint:SUCCESS'; } | opened
poll red; [ -z "$o" ] && [ "$(nw)" = 1 ] && grep -qF -- "--bg --resume $sid" "$tmp/woke" && grep -qF "PR app#1 (ABC-12): ci-failed (mac (1)) on $a1. Fix it and push" "$tmp/woke" &&
  [ "$(nob)" = 1 ] && grep -qF "PR app#2 (feat-b): conflict on $b1." "$e.outbox" && cut -f2 "$e.outbox" | grep -qx $sid2 || bad red
poll 'the same red'; [ "$(nw)" = 1 ] && [ "$(nob)" = 1 ] || bad 'the same red, sent twice'
# a new head: a check's rerun that is running or passed hides its older failure, another workflow's job of that name doesn't
pr 1 $A $a2 MERGEABLE 'test:lint:FAILURE:1' 'test:lint:run:0' | opened; poll 'a rerun running'; [ "$(nw)" = 1 ] || bad 'a rerun running'
pr 1 $A $a2 MERGEABLE 'test:lint:FAILURE:1' 'test:lint:SUCCESS:2' | opened; poll 'a rerun passed'; [ "$(nw)" = 1 ] || bad 'a rerun passed'
pr 1 $A $a2 MERGEABLE 'docs:lint:FAILURE:1' 'test:lint:SUCCESS:2' | opened; poll 'two workflows'
[ "$(nw)" = 2 ] && grep -qF "ci-failed (lint) on $a2." "$tmp/woke" || bad 'two workflows with one job name'
# rerun on the same head, then red again: news
pr 1 $A $a2 MERGEABLE 'docs:lint:run:3' | opened; poll 'rerun of a sent red'; [ "$(nw)" = 2 ] || bad 'rerun of a sent red'
pr 1 $A $a2 MERGEABLE 'docs:lint:FAILURE:3' | opened; poll 'red again'; [ "$(nw)" = 3 ] || bad 'red again after a rerun'
# gh failing: nothing lost, nothing sent
rm "$e.outbox"; { pr 1 $A $a2 MERGEABLE; pr 2 feat-b $b1 MERGEABLE; } | opened; poll 'both open'; touch "$tmp/ghfail"; poll 'gh failing'; rm "$tmp/ghfail"
[ "$(nw)" = 3 ] && [ "$(trk)" = 2 ] || bad 'gh failing'
# merged and closed, while the sessions can't be listed: kept for the next poll, then sent once each
opened </dev/null; echo '{"state":"MERGED","mergeCommit":{"oid":"cafecafe12349999"}}' > "$tmp/view.1"; echo '{"state":"CLOSED","mergeCommit":null}' > "$tmp/view.2"
touch "$tmp/lsfail"; poll 'no session list'; rm "$tmp/lsfail"; [ "$(nw)" = 3 ] && [ "$(nob)" = 0 ] && [ "$(trk)" = 2 ] || bad 'no session list'
poll 'merged and closed'; [ "$(nw)" = 4 ] && grep -qF 'PR app#1 (ABC-12): merged as cafecafe1234.' "$tmp/woke" &&
  [ "$(nob)" = 1 ] && grep -qF 'PR app#2 (feat-b): closed without merging.' "$e.outbox" && [ "$(trk)" = 0 ] || bad 'merged and closed'
: > "$tmp/ghcalls"; poll 'after the merge'; [ "$(nw)" = 4 ] && [ "$(nob)" = 1 ] && ! grep -q '^pr view' "$tmp/ghcalls" || bad 'merged and closed, sent twice'
# --changes sends none of it again: the merge, nor a red the poll sent
echo 'app#1 OPEN | ' > "$tmp/prs"; run --changes >/dev/null; echo 'app#1 MERGED | ' > "$tmp/prs"; o=$(SESSION_STATUS_FORWARD=1 run --changes)
[ "$(nw)" = 4 ] && [[ $o != *all-merged* ]] || bad '--changes after a merge'
git init -q --bare "$tmp/app.git"; git -C "$root" remote set-url origin "$tmp/app.git"; git -C "$root/wt" push -q -u origin $A; git -C "$root" remote set-url origin git@github.com:acme/app.git
sha=$(git -C "$root/wt" rev-parse --short=12 '@{u}'); pr 4 $A "$sha" MERGEABLE 'test:lint:FAILURE' | opened; poll 'red at the upstream'; [ "$(nw)" = 5 ] || bad 'red at the upstream'
echo 'app#4 OPEN | ' > "$tmp/prs"; run --changes >/dev/null; echo 'app#4 OPEN CI-FAILED | ' > "$tmp/prs"; o=$(SESSION_STATUS_FORWARD=1 run --changes)
[ "$(nw)" = 5 ] && [[ $o != *"app#4 ci-failed"* ]] || bad '--changes after a red'
# nor the poll what --changes sent
rm "$e.pr-sent" "$e.last.pr-events"; echo 'app#4 OPEN | ' > "$tmp/prs"; run --changes >/dev/null; echo 'app#4 OPEN CI-FAILED | ' > "$tmp/prs"
SESSION_STATUS_FORWARD=1 run --changes >/dev/null; [ "$(nw)" = 6 ] && poll 'after --changes' && [ "$(nw)" = 6 ] || bad 'after --changes'
# events.closed is a setting; off sends nothing
[ "$(run --config events.closed)" = wake ] || { echo 'pr-watch: events.closed'; exit 1; }
echo '{"features":{"pr_triage":false},"events":{"closed":"off"}}' > "$root/.claude/coordination.local.json"
echo '{"state":"CLOSED","mergeCommit":null}' > "$tmp/view.4"; opened </dev/null; poll 'closed, off'; [ "$(nw)" = 6 ] && [ -z "$o" ] && [ "$(trk)" = 0 ] || bad 'closed, off'
# a sub's watcher never polls; the project's does at its start. An app session isn't resumed: the poll wakes the
# coordinator with the nudge
appp=$(lproc SO_HOST=app); echo "[$(sess $sid 'fix it' idle "$appp" interactive)]" > "$tmp/agents.json"
pr 5 $A $a1 MERGEABLE 'test:lint:FAILURE' | opened; run --changes >/dev/null; run --changes ABC-12 >/dev/null; : > "$tmp/ghcalls"
echo 'app#9 OPEN | ' > "$tmp/prs"; o=$(SESSION_STATUS_CONFIRM_S=1 run --watch --every 1 ABC-12 2>/dev/null); ! grep -q '^pr list' "$tmp/ghcalls" || bad "a sub's watcher"
o=$(run --watch --every 1 2>/dev/null); grep -qF "app#5 ci-failed @$a1 (ABC-12): lint → \"fix it\" 11111111 (not forwarded: an app session" <<<"$o" &&
  grep -qF "    nudge: PR app#5 (ABC-12): ci-failed (lint) on $a1." <<<"$o" && [ "$(nw)" = 6 ] || bad 'an app session, under --watch'
# the checks of one head, on a fresh one each: sent N TEXT: the poll woke N more, the last with TEXT
echo '{"features":{"pr_triage":false}}' > "$root/.claude/coordination.local.json"; : > "$tmp/woke"; rm -f "$e.outbox"; kill $live 2>/dev/null || :; live=$(lproc A=1)
echo "[{\"sessionId\":\"$sid\",\"name\":\"fix it\",\"cwd\":\"$root\",\"state\":\"blocked\"},$(sess $sid2 ABC-12-review-docs idle "$live")]" > "$tmp/agents.json"
sent() { : > "$tmp/woke"; poll "$3"; [ "$(nw)" = "$1" ] && grep -qF -- "$2" "$tmp/woke" || { [ "$1$(nw)" = 00 ] || bad "$3"; }; }
c1=cccccccc1111 c2=cccccccc2222 c3=cccccccc3333
pr 6 $A $c1 MERGEABLE 'test:lint:FAILURE:1:10' 'test:lint:SUCCESS:2:11' | opened; sent 1 "ci-failed (lint) on $c1." "a push run's pass over a pull_request run's failure"
pr 6 $A $c2 MERGEABLE 'test:lint:CANCELLED:1:10' 'test:lint:SUCCESS:2:11' | opened; sent 0 '' 'a cancelled run a later one replaced'
pr 6 $A $c3 MERGEABLE 'test:lint:FAILURE' 'test:mac:run' 'test:win:run' | opened; sent 1 "ci-failed (lint) on $c3." 'the first of three red'
pr 6 $A $c3 MERGEABLE 'test:lint:FAILURE' 'test:mac:FAILURE' 'test:win:run' | opened; sent 0 '' 'a second red while one runs'
pr 6 $A $c3 MERGEABLE 'test:lint:SUCCESS:2' 'test:mac:FAILURE' 'test:win:FAILURE' | opened; sent 1 "ci-failed (mac, win) on $c3." 'the other reds, all run'
sent 0 '' 'the other reds, twice'
pr 6 $A $c3 MERGEABLE 'test:lint:SUCCESS:2' 'test:mac:FAILURE:3' 'test:win:FAILURE' | opened; sent 1 "ci-failed (mac, win) on $c3." 'a rerun that failed between two polls'
# a fork's PR on a session's branch name is a stranger's
pr 7 $A $c1 CONFLICTING 'test:lint:FAILURE' | jq -c '. + {isCrossRepository: true}' | opened; echo '{"state":"OPEN"}' > "$tmp/view.6"; sent 0 '' "a fork's PR"
# opened and merged between two polls; a repo not polled this time keeps its line
printf 'acme/lib\t3\tx\ty\n' >> "$e.pr-open"; echo '{"state":"MERGED","mergeCommit":{"oid":"beefbeef12349999"}}' | tee "$tmp/view.6" > "$tmp/view.8"
opened </dev/null; jq -n --arg b $A '[{number: 8, headRefName: $b, headRefOid: "dddddddd1111"}, {number: 2, headRefName: $b, headRefOid: "eeeeeeee1111"}]' > "$tmp/closed.json"
sent 2 'PR app#8 (ABC-12): merged as beefbeef1234.' 'merged between two polls'; sent 0 '' 'merged between two polls, twice'
grep -q '^acme/lib' "$e.pr-open" || bad 'a repo not polled'
# the session named as the branch, though named -review- and not the owner of its key; ABC-12's owner didn't get that
# merge, so --changes still tells it that all are merged
pr 9 ABC-12-review-docs $c1 MERGEABLE | opened; poll 'its own PR'; opened </dev/null; echo '{"state":"MERGED","mergeCommit":null}' > "$tmp/view.9"
sent 0 '' "a branch's own session"; [ "$(nob)" = 1 ] && grep -qF 'PR app#9 (ABC-12): merged.' "$e.outbox" && cut -f2 "$e.outbox" | grep -qx $sid2 || bad "a branch's own session"
echo 'app#9 OPEN | ' > "$tmp/prs"; run --changes >/dev/null; echo 'app#9 MERGED | ' > "$tmp/prs"; SESSION_STATUS_FORWARD=1 run --changes >/dev/null
[ "$(nw)" = 1 ] && grep -qF 'all merged, and the task is still' "$tmp/woke" || bad 'all-merged after another session got the merge'
fi

if section owners; then
# Owners: a review session (newest, `Session task: ABC-12 review`) doesn't take ABC-12 from its worker; a brief sent
# through a tool (`Session task: ABC-77` in a SendMessage) names no owner, nor does the ~ guess count a session whose
# first prompt names another key (ABC-56), however often it mentions ABC-77. No adapter: rows are the keys asked.
rm -f "$root/.claude/session-status-adapter"
rid=22222222-2222-3333-4444-555555555555 bid=33333333-2222-3333-4444-555555555555
printf '%s\n' '{"type":"user","message":{"content":"Session task: ABC-12 review. Review the PR"}}' \
  '{"type":"assistant","timestamp":"2026-10-13T10:00:00.000Z","message":{"content":[{"type":"tool_use","id":"t1","name":"Bash","input":{"command":"git diff","description":"Read the diff"}},{"type":"text","text":"Reading.\nLooks fine so far"}]}}' > "$proj/$rid.jsonl"
many=$(printf 'ABC-77 %.0s' {1..12})
printf '%s\n' '{"type":"user","message":{"content":"Work on ABC-56"}}' \
  "{\"type\":\"assistant\",\"message\":{\"content\":[{\"type\":\"tool_use\",\"id\":\"t2\",\"name\":\"SendMessage\",\"input\":{\"to\":\"w\",\"message\":\"Session task: ABC-77. $many\"}}]}}" > "$proj/$bid.jsonl"
printf '#!/bin/sh\necho %s\n' "'[{\"sessionId\":\"$sid\",\"name\":\"fix it\",\"cwd\":\"$root\",\"state\":\"idle\"},{\"sessionId\":\"$rid\",\"name\":\"ABC-12 review\",\"cwd\":\"$root\",\"state\":\"working\"}]'" > "$tmp/bin/claude"
run ABC-12 | grep -q 'sess:"fix it" idle' || { echo "review session took the owner"; exit 1; }
run ABC-77 | grep -q 'sess:—' || { echo "a brief or a first prompt for another key gave an owner"; exit 1; }
# It shows under Other sessions instead, linked to its task, with its last line; --changes doesn't compare it.
[ "$(run | sed -n '/^Other sessions:/,$p')" = "$(printf 'Other sessions:\n  "ABC-12 review" working 0m · reviews ABC-12 — Looks fine so far (claude attach 22222222)')" ] ||
  { echo "other sessions failed"; run; exit 1; }
run --changes >/dev/null; echo '{"type":"assistant","message":{"content":[{"type":"text","text":"Now this"}]}}' >> "$proj/$rid.jsonl"
[ "$(run --changes)" = "no changes" ] || { echo "other sessions woke --changes"; exit 1; }
# --activity: what it's doing (its latest call's description) since when, and its last text line.
since=1791885600   # 2026-10-13T10:00:00Z
[ "$(run --activity | awk -F'\t' -v id="$rid" '$1 == id {print $2 "|" $3 "|" $5 "|" $6 "|" $7}')" = "ABC-12 review|working|Read the diff|$since|Now this" ] ||
  { echo "activity failed"; run --activity; exit 1; }
# An in_progress todo outranks a later call; a TaskUpdate takes its TaskCreate's activeForm.
act() { printf '%s\n' "$@" | jq -rRn -f "$here/session-activity.jq" | cut -f1; }
tw='{"type":"assistant","message":{"content":[{"type":"tool_use","id":"a","name":"TodoWrite","input":{"todos":[{"content":"Fix","activeForm":"Fixing the bug","status":"in_progress"}]}}]}}'
rd='{"type":"assistant","message":{"content":[{"type":"tool_use","id":"b","name":"Read","input":{"file_path":"/x/y/z.ts"}}]}}'
tc='{"type":"assistant","message":{"content":[{"type":"tool_use","id":"c","name":"TaskCreate","input":{"subject":"Ship","activeForm":"Shipping it"}}]}}'
tr='{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"c","content":"Task #4 created successfully: Ship"}]}}'
tu='{"type":"assistant","message":{"content":[{"type":"tool_use","id":"d","name":"TaskUpdate","input":{"taskId":"4","status":"in_progress"}}]}}'
[ "$(act "$tw" "$rd")" = "Fixing the bug" ] && [ "$(act "$rd")" = "Read z.ts" ] && [ "$(act "$tc" "$tr" "$tu" "$rd")" = "Shipping it" ] ||
  { echo "activity sources failed"; exit 1; }
# "review" counts only as the marker's last word ("review fixes" is the worker's own task); a marker in a message
# the session received (a SendMessage brief) counts.
wid=44444444-2222-3333-4444-555555555555 xid=55555555-2222-3333-4444-555555555555
printf '%s\n' '{"type":"user","message":{"content":"Work on ABC-90"}}' \
  '{"type":"assistant","message":{"content":[{"type":"text","text":"Session task: ABC-90 review fixes"}]}}' > "$proj/$wid.jsonl"
printf '%s\n' '{"type":"user","message":{"content":"hello"}}' '{"type":"user","message":{"content":"Session task: ABC-91. Take it"}}' > "$proj/$xid.jsonl"
run ABC-90 | grep -q 'sess:44444444 closed' && run ABC-91 | grep -q 'sess:55555555 closed' || { echo "marker rules failed"; run ABC-90 ABC-91; exit 1; }
# The scan cache: a run with no transcript changed rescans nothing; a marker appended to one gets rescanned; one
# naming no key is cached too.
nid=88888888-2222-3333-4444-555555555555; echo '{"type":"user","message":{"content":"Act as a coordinator"}}' > "$proj/$nid.jsonl"
run >/dev/null; [ -s "$(echo "$tmp"/.cache/session-status/*.scan/*/"$nid")" ] || { echo "scan cache: a keyless transcript wasn't cached"; exit 1; }
rm "$proj/$nid.jsonl"
sc=$(echo "$tmp"/.cache/session-status/*.scan/*/"$xid"); i1=$(ls -i "$sc")
run ABC-91 >/dev/null; [ "$(ls -i "$sc")" = "$i1" ] || { echo "scan cache: an unchanged transcript was rescanned"; exit 1; }
echo '{"type":"user","message":{"content":"Session task: ABC-93. Also this"}}' >> "$proj/$xid.jsonl"
run ABC-93 | grep -q 'sess:55555555 closed' && [ "$(ls -i "$sc")" != "$i1" ] || { echo "scan cache: an appended marker was missed"; run ABC-93; exit 1; }
# The five wrong rows of 2026-10-21 (PROJ-4177, 4850, 4849, 4157, 5227 → ABC-101…105). A worker that ran the status
# command for its own task still owns it (only --changes/--watch make a coordinator). A first prompt names a key
# only at its start, and beats a newer misrouted session's marker. The guess counts only a session's own text and
# prompts, and prints as `sess:— (maybe …)`, never as an owner.
tj() { printf '%s\n' "$@" > "$proj/$tid.jsonl"; touch -t "$(date -d "-$ago hours" +%Y%m%d%H%M 2>/dev/null || date -v-"$ago"H +%Y%m%d%H%M)" "$proj/$tid.jsonl"; }
up() { printf '{"type":"user","message":{"content":"%s"}}' "$1"; }
said() { printf '{"type":"assistant","message":{"content":[{"type":"text","text":"%s"}]}}' "$1"; }
ran() { printf '{"type":"assistant","message":{"content":[{"type":"tool_use","id":"r","name":"Bash","input":{"command":"%s"}}]}}' "$1"; }
res() { printf '{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"r","content":"%s"}]}}' "$1"; }
tid=f1000001-2222-3333-4444-555555555555 ago=360; tj "$(up 'Work on ABC-101: it is In Development')" "$(ran 'cat proj-status.md')" "$(ran 'session-status ABC-101')"
tid=f1000002-2222-3333-4444-555555555555 ago=1; tj "$(up 'Session task: rnd-skills (no ticket). Study skills')" "$(ran 'bash x/session-status --coordinator')" \
  "$(res "$(printf 'ABC-101-x %.0s' {1..12})")" "$(up 'Work on ABC-101: reply to Ann')" "$(said 'Session task: ABC-101')"
tid=f1000003-2222-3333-4444-555555555555 ago=150; tj "$(up 'Work on ABC-102')" "$(ran 'session-status ABC-102')"
tid=f1000004-2222-3333-4444-555555555555 ago=140; tj "$(up 'Work on pr-review')" "$(res "$(printf 'ABC-102 %.0s' {1..17})")"
tid=f1000005-2222-3333-4444-555555555555 ago=360; tj "$(up 'work on ABC-103')"
tid=f1000006-2222-3333-4444-555555555555 ago=140; tj "$(up 'Work on bg-no-enterworktree. History: 2026-10-06 ABC-103/104 worked')"
tid=f1000007-2222-3333-4444-555555555555 ago=340; tj "$(up 'Work on ABC-104')" "$(ran 'session-status ABC-104')"
tid=f1000008-2222-3333-4444-555555555555 ago=48; tj "$(up 'Task: traders-support')" "$(said 'Session task: ABC-105')" "$(ran 'session-status ABC-105')"
tid=f1000009-2222-3333-4444-555555555555 ago=72; tj "$(up 'Look into the automap')" "$(said "$(printf 'ABC-106 %.0s' {1..11})")"
# A coordinator that only opened the pane (no watcher) quoting a marker owns nothing.
tid=f100000a-2222-3333-4444-555555555555 ago=1
tj '{"type":"assistant","message":{"content":[{"type":"tool_use","id":"p","name":"mcp__session-orchestration__open_pane","input":{}}]}}' "$(said 'it wrote Session task: ABC-105')"
want=$'ABC-101 f1000001\nABC-102 f1000003\nABC-103 f1000005\nABC-104 f1000007\nABC-105 f1000008\nABC-106 — (maybe f1000009: 11 mentions)'
got=$(run ABC-101 ABC-102 ABC-103 ABC-104 ABC-105 ABC-106 | sed -E 's/^(ABC-[0-9]+).*sess:([0-9a-f]{8}|—.*)( closed.*)?$/\1 \2/; s/ closed [0-9]+h$//')
[ "$got" = "$want" ] || { echo "misroute owners failed:"; diff <(echo "$want") <(echo "$got"); exit 1; }
# --owner: the row, then each candidate with its rule, state, first prompt line and markers, the owner first.
out=$(run --owner ABC-101)
[ "$(head -1 <<<"$out" | sed 's/ closed [0-9]*h$//')" = 'ABC-101: sess:f1000001' ] &&
  grep -q '^  f1000001 first-prompt · closed [0-9]*h · first: Work on ABC-101: it is In Development · marks: —$' <<<"$out" &&
  grep -q '^  f1000002 marker · closed [0-9]*h · first: Session task: rnd-skills (no ticket). Study skills · marks: ABC-101$' <<<"$out" &&
  [ "$(sed -n 2p <<<"$out" | cut -c3-10)" = f1000001 ] && [ "$(run --owner x; echo $?)" = "$(printf 'usage: session-status --owner KEY [KEY…]\n2')" ] ||
  { echo "--owner failed: $out"; exit 1; }
# A worker that mentions swarm coord start inside quotes/heredoc still owns its key (scan_one must not tag it w, #772).
tid=f100000c-2222-3333-4444-555555555555 ago=2
tj "$(up 'Work on ABC-108: fix regex')" "$(ran "grep -E 'foo|swarm coord start' f")" "$(ran 'python3 - <<EOF\nswarm coord start\nEOF')"
[ "$(run --owner ABC-108 | head -1 | sed 's/ closed [0-9]*h$//')" = 'ABC-108: sess:f100000c' ] ||
  { echo "--owner, quoted/heredoc swarm coord start mention: $(run --owner ABC-108)"; exit 1; }
# A sub-coordinator (`Coordinate KEY`) owns KEY though it runs --watch, before its newer chunk sessions.
tid=f100000b-2222-3333-4444-555555555555 ago=300; tj "$(up 'Coordinate ABC-107: run the plan')" "$(ran 'session-status --watch ABC-107')"
tid=f100000c-2222-3333-4444-555555555555 ago=1; tj "$(up 'Session task: ABC-107\nChunk: ABC-107/1\nRead the brief.')"
out=$(run --owner ABC-107)
[ "$(head -1 <<<"$out" | sed 's/ closed [0-9]*h$//')" = 'ABC-107: sess:f100000b' ] && grep -q '^  f100000b subcoordinator · ' <<<"$out" &&
  grep -q '^  f100000c first-prompt · ' <<<"$out" || { echo "--owner, sub-coordinator: $out"; exit 1; }
# owners: a settings copy owns its task (--set's resume tier: Claude Code's derived-from row naming its original and the
# resume prompt's `Supersedes: ID (a settings copy)`; its first prompt is the original's), and the original reads as
# superseded
ca=a7000000-2222-3333-4444-555555555555 cb=b7000000-2222-3333-4444-555555555555
tid=$ca ago=5; tj "$(up 'Work on ABC-70')"
tid=$cb ago=1; tj "$(jq -nc --arg c "$cb" --arg o "$ca" '{type: "derived-from", v: 1, sessionId: $c, sessions: [{type: "claude_code_session", id: $o, via: "fork"}]}')" \
  "$(up 'Work on ABC-70')" "$(jq -nc --arg o "$ca" '{type: "user", message: {content: "Settings changed by your coordinator: mode acceptEdits. You are a copy of \"w\" (a7000000) with its whole conversation, under a new id. Supersedes: \($o) (a settings copy). Carry on with your task; if it was finished, end your turn without a message."}}')"
out=$(run --owner ABC-70)
[ "$(head -1 <<<"$out" | sed 's/ closed [0-9]*h$//')" = 'ABC-70: sess:b7000000' ] && grep -q '^  a7000000 first-prompt,superseded · ' <<<"$out" ||
  { echo "owners: a settings copy owns its task: $out"; exit 1; }
rm "$proj/$ca.jsonl" "$proj/$cb.jsonl"
# lib.sh copy_of: a copy of a copy names its parent, the first copy, whatever order the engine lists sessions in (the
# copy's own resume prompt holds the last `Supersedes: … (a settings copy)` line); a fork row with no such line is a
# user's own fork: nothing
co=c0000001-2222-3333-4444-555555555555 c1=c0000002-2222-3333-4444-555555555555 c2=c0000003-2222-3333-4444-555555555555
uf=c0000004-2222-3333-4444-555555555555 cpd=$tmp/copies; mkdir -p "$cpd"
dfrom() { jq -nc --arg c "$1" '{type: "derived-from", v: 1, sessionId: $c, sessions: [$ARGS.positional[] | {type: "claude_code_session", id: ., via: "fork"}]}' --args "${@:2}"; }
cprompt() { jq -nc --arg o "$1" '{type: "user", message: {content: "Settings changed by your coordinator: mode auto. You are a copy of \"w\" (\($o[:8])) with its whole conversation, under a new id. Supersedes: \($o) (a settings copy). Carry on with your task; if it was finished, end your turn without a message."}}'; }
cof() { (trap - ERR; . "$here/../../lib.sh" && copy_of "$1"); }
printf '%s\n' "$(up 'Work on ABC-71')" > "$cpd/$co.jsonl"
{ dfrom "$c1" "$co"; cat "$cpd/$co.jsonl"; cprompt "$co"; } > "$cpd/$c1.jsonl"
{ dfrom "$c2" "$c1" "$co"; cat "$cpd/$c1.jsonl"; cprompt "$c1"; } > "$cpd/$c2.jsonl"
{ dfrom "$uf" "$co"; cat "$cpd/$co.jsonl"; } > "$cpd/$uf.jsonl"
[ "$(cof "$cpd/$c1.jsonl")" = "$co" ] && [ "$(cof "$cpd/$c2.jsonl")" = "$c1" ] ||
  { echo "copy_of: a copy of a copy names its parent: $(cof "$cpd/$c1.jsonl") / $(cof "$cpd/$c2.jsonl")"; exit 1; }
rc=0; out=$(cof "$cpd/$uf.jsonl") || rc=$?
[ $rc = 1 ] && [ -z "$out" ] || { echo "copy_of: a fork row with no settings-copy line: $rc $out"; exit 1; }
# A chunked task: the live chunk (c4) owns it, not a done one (c3) whose transcript was touched since.
tid=f100000d-2222-3333-4444-555555555555 ago=3; tj "$(up 'Session task: ABC-108\nChunk: ABC-108/4\nRead the brief.')"
tid=f100000e-2222-3333-4444-555555555555 ago=1; tj "$(up 'Session task: ABC-108\nChunk: ABC-108/3\nRead the brief.')"
cp "$tmp/bin/claude" "$tmp/claude.keep"
printf '#!/bin/sh\necho %s\n' "'[{\"sessionId\":\"f100000d-2222-3333-4444-555555555555\",\"name\":\"ABC-108-c4\",\"cwd\":\"$root\",\"state\":\"idle\"},{\"sessionId\":\"f100000e-2222-3333-4444-555555555555\",\"name\":\"ABC-108-c3\",\"cwd\":\"$root\",\"state\":\"done\"}]'" > "$tmp/bin/claude"
run ABC-108 | grep -q 'sess:"ABC-108-c4" idle' || { echo "a done chunk took the owner from the live one: $(run ABC-108)"; exit 1; }
mv "$tmp/claude.keep" "$tmp/bin/claude"
rm "$proj"/f100000*.jsonl
# A session in one of the adapter's session-dirs shows under Other sessions and never owns a task.
mkdir -p "$tmp/tools"; tools=$(cd "$tmp/tools" && pwd -P)
printf '#!/bin/sh\ncase $1 in tasks) shift; for k; do printf "%%s\\t-\\t\\t\\n" "$k"; done ;; session-dirs) echo %s ;; *) exit 2 ;; esac\n' "$tools" > "$root/.claude/session-status-adapter"
chmod +x "$root/.claude/session-status-adapter"
printf '#!/bin/sh\necho %s\n' "'[{\"sessionId\":\"66666666-2222-3333-4444-555555555555\",\"name\":\"ABC-90 tooling\",\"cwd\":\"$tools\",\"state\":\"idle\"}]'" > "$tmp/bin/claude"
run | grep -q '^  "ABC-90 tooling" idle 0m (claude attach 66666666)$' && run ABC-90 | grep -q 'sess:44444444 closed' ||
  { echo "session-dirs failed"; run; exit 1; }

# Context fill: the last reply's input + cache tokens, then a /compact's postTokens; the window from the model id.
u='{"type":"assistant","message":{"usage":{"input_tokens":2,"cache_read_input_tokens":600000,"cache_creation_input_tokens":20000},"content":[{"type":"text","text":"hi"}]}}'
cb='{"type":"system","subtype":"compact_boundary","compactMetadata":{"postTokens":4286}}'
ctx() { printf '%s\n' "$@" | jq -rRn -f "$here/session-activity.jq" | cut -f4; }
[ "$(ctx "$u")" = 620002 ] && [ "$(ctx "$u" "$cb")" = 4286 ] || { echo "ctx failed"; exit 1; }
printf '%s\n' '{"type":"attachment","attachment":{"type":"model","identity":{"modelId":"claude-opus-5-5[1m]"}}}' "$u" >> "$proj/$rid.jsonl"
printf '#!/bin/sh\necho %s\n' "'[{\"sessionId\":\"$rid\",\"name\":\"ABC-12 review\",\"cwd\":\"$root\",\"state\":\"blocked\",\"status\":\"idle\",\"kind\":\"background\",\"pid\":1}]'" > "$tmp/bin/claude"
[ "$(run --activity | awk -F'\t' -v id="$rid" '$1 == id {print $8 "|" $9 "|" $10 "|" $11}')" = "620002|1000000|idle|background" ] ||
  { echo "activity ctx failed"; run --activity; exit 1; }
fi

if section accounts; then
# --compact and --send-when-idle, against accounts_claude. Retired sessions (pid null) show only with --all.
# The other account is asked only with features.accounts on (the person file); off, it isn't. rid: a review session
# whose last reply holds 620k tokens.
accounts_claude
rid=22222222-2222-3333-4444-555555555555
u='{"type":"assistant","message":{"usage":{"input_tokens":2,"cache_read_input_tokens":600000,"cache_creation_input_tokens":20000},"content":[{"type":"text","text":"hi"}]}}'
printf '%s\n' '{"type":"user","message":{"content":"Session task: ABC-12 review. Review the PR"}}' "$u" > "$proj/$rid.jsonl"
# Compact: idle → stopped, then resumed under its id with /compact. Busy, waiting or interactive: refused, untouched.
setacct cfg "$(sess "$rid" rev idle 1)"
run --compact "${rid:0:8}" | grep -q 'is compacting' && [ "$(calls | grep -v ' agents ')" = "$(printf 'cfg stop 22222222\ncfg --bg --resume %s /compact' "$rid")" ] ||
  { echo "compact idle failed"; exit 1; }
# A --compact already running for the session (any caller) holds its lock: a second one is refused, untouched.
setacct cfg "$(sess "$rid" rev idle 1)"; mkdir -p "$tmp/.cache/session-status/compact-$rid"
[ "$(run --compact "$rid"; echo $?)" = "$(printf '"rev" is already being compacted\n3')" ] && ! calls | grep -q 'stop\|--bg' ||
  { echo "compact lock failed"; exit 1; }
rmdir "$tmp/.cache/session-status/compact-$rid"
# --activity: no [1m] model but over 200k tokens means a 1M window; an unreadable transcript keeps all 14 fields.
xid2=77777777-2222-3333-4444-555555555555
echo "$u" > "$proj/$xid2.jsonl"; echo 'not json' > "$proj/$sid.jsonl.bad"
setacct cfg "$(sess "$xid2" big idle 1),$(sess "$rid" rev idle 1)"
[ "$(run --activity | awk -F'\t' -v id="$xid2" '$1 == id {print $8 "|" $9}')" = "620002|1000000" ] || { echo "window guess failed"; exit 1; }
cp "$proj/$rid.jsonl" "$tmp/rid.keep"; echo 'not json' > "$proj/$rid.jsonl"
[ "$(run --activity | awk -F'\t' -v id="$rid" '$1 == id {print NF "|" $6 "|" $8 "|" $9}')" = "14|0|0|200000" ] || { echo "placeholder fields failed"; run --activity; exit 1; }
mv "$tmp/rid.keep" "$proj/$rid.jsonl"; rm -f "$proj/$xid2.jsonl" "$proj/$sid.jsonl.bad"
for st in busy waiting; do setacct cfg "$(sess "$rid" rev $st 1)"
  rc=0; out=$(run --compact "$rid") || rc=$?; [ $rc = 3 ] && ! calls | grep -q 'stop\|--bg' || { echo "compact $st not refused: $out"; exit 1; }; done
setacct cfg "$(sess "$rid" rev idle 1 interactive)"
[ "$(run --compact "$rid"; echo $?)" = "$(printf '"rev" is interactive: run /compact in its terminal\n3')" ] || { echo "compact interactive failed"; exit 1; }
# --stop (the pane's Stop): a live session is stopped, even on a prompt; a stopped one is left; unlisted: exit 2.
setacct cfg "$(sess "$rid" rev waiting 1)"; calls >/dev/null
[ "$(run --stop "${rid:0:8}")" = 'stopped "rev" (22222222)' ] && [ "$(calls | grep -v ' agents ')" = 'cfg stop 22222222' ] &&
  [ "$(run --stop "$rid")" = '"rev" (22222222) isn'\''t running' ] && ! calls | grep -q ' stop ' &&
  [ "$(run --stop 99999999 >/dev/null; echo $?)" = 2 ] || { echo "--stop failed"; calls; exit 1; }
# Mid-turn, or while a --compact holds its lock (it would resume it): refused (exit 3), untouched.
setacct cfg "$(sess "$rid" rev busy 1)"
[ "$(run --stop "$rid" >/dev/null; echo $?)" = 3 ] && ! calls | grep -q ' stop ' || { echo "--stop busy not refused"; exit 1; }
# Busy, its transcript a minute quiet past its turn's end (the stuck flag of a /rename queued at turn end, issue 505):
# stopped; its turn ended just now, with no /rename after it (a background task it waits on), or a quiet tool call last: refused.
cp "$proj/$rid.jsonl" "$tmp/rid.keep"; ago2=$(date -d "-2 min" +%Y%m%d%H%M.%S 2>/dev/null || date -v-2M +%Y%m%d%H%M.%S)
printf '%s\n' '{"type":"assistant","message":{"stop_reason":"end_turn"}}' '{"type":"system","subtype":"local_command","content":"<command-name>/rename</command-name>\n  <command-args>rev-prev-1</command-args>"}' \
  '{"type":"user","isMeta":true,"origin":{"kind":"plugin","name":"session-orchestration"},"message":{"content":"renamed"}}' > "$proj/$rid.jsonl"
[ "$(run --stop "$rid" >/dev/null; echo $?)" = 3 ] && ! calls | grep -q ' stop ' || { echo "--stop busy, turn ended just now, not refused"; exit 1; }
touch -t "$ago2" "$proj/$rid.jsonl"
[ "$(run --stop "$rid")" = 'stopped "rev" (22222222)' ] && calls | grep -q 'cfg stop 22222222' || { echo "--stop busy, turn ended a minute ago"; exit 1; }
setacct cfg "$(sess "$rid" rev busy 1)"
echo '{"type":"assistant","message":{"stop_reason":"end_turn"}}' > "$proj/$rid.jsonl"; touch -t "$ago2" "$proj/$rid.jsonl"
[ "$(run --stop "$rid" >/dev/null; echo $?)" = 3 ] && ! calls | grep -q ' stop ' || { echo "--stop busy, turn ended with no /rename after it, not refused"; exit 1; }
echo '{"type":"assistant","message":{"stop_reason":"tool_use"}}' >> "$proj/$rid.jsonl"; touch -t "$ago2" "$proj/$rid.jsonl"
[ "$(run --stop "$rid" >/dev/null; echo $?)" = 3 ] && ! calls | grep -q ' stop ' || { echo "--stop busy, quiet tool call, not refused"; exit 1; }
mv "$tmp/rid.keep" "$proj/$rid.jsonl"
setacct cfg "$(sess "$rid" rev idle 1)"; mkdir -p "$tmp/.cache/session-status/compact-$rid"
[ "$(run --stop "$rid" >/dev/null; echo $?)" = 3 ] && ! calls | grep -q ' stop ' || { echo "--stop compacting not refused"; exit 1; }
rmdir "$tmp/.cache/session-status/compact-$rid"
# Interactive sessions (a terminal's, the app's): --activity and --agents name the host (app: SO_HOST=app in its
# process's environment). claude stop knows only background jobs, so --stop --interactive ends one with a SIGTERM at
# its pid and waits until the listing drops it.
apid=$(lproc SO_HOST=app); tpid=$(lproc)
echo "$u" > "$proj/$xid2.jsonl"
setacct cfg "$(sess "$rid" rev idle "$apid" interactive),$(sess "$xid2" term idle "$tpid" interactive),$(sess 33333333-2222-3333-4444-555555555555 bg idle 1)"
echo "$u" > "$proj/33333333-2222-3333-4444-555555555555.jsonl"
out=$(run --activity | awk -F'\t' '{print $2 "|" NF "|" $14}' | sort | tr '\n' ' ')
[ "$out" = "bg|14|background rev|14|app term|14|terminal " ] || { echo "--activity host: $out"; exit 1; }
run >/dev/null; out=$(run --agents | awk -F'\t' '{print $2 "|" $11}' | sort | tr '\n' ' ')
[ "$out" = "bg|background rev|app term|terminal " ] || { echo "--agents host: $out"; exit 1; }
calls >/dev/null
# without --interactive (the pane's Archive, the watcher) it is refused: the user's own session is never killed by a click
[ "$(run --stop "${rid:0:8}" >/dev/null; echo $?)" = 2 ] && ps -p "$apid" >/dev/null || { echo "--stop interactive without the flag not refused"; exit 1; }
[ "$(run --stop "${rid:0:8}" --interactive)" = 'stopped "rev" (22222222)' ] && ! calls | grep -q ' stop ' && ! ps -p "$apid" >/dev/null &&
  ps -p "$tpid" >/dev/null && [ "$(run --activity | cut -f2)" = "$(printf 'term\nbg')" ] || { echo "--stop interactive: $(ps -p "$apid")"; exit 1; }
kill "$tpid"; rm -f "$proj/$xid2.jsonl" "$proj/33333333-2222-3333-4444-555555555555.jsonl"
# Send when idle: busy → waits; then live here → SendMessage (nothing run); live in the other account → stop and
# resume with the text; retired → woken by a resume; unlisted → resumed from its transcript.
setacct cfg "$(sess "$rid" rev busy 1)"; calls >/dev/null
(sleep 2; setacct cfg "$(sess "$rid" rev idle 1)") &
out=$(SESSION_STATUS_POLL_S=1 run --send-when-idle "$rid" "Follow up: X"); wait
[ "$out" = 'send: SendMessage to "rev" now (idle, live in this account); the text is yours to send' ] && ! calls | grep -q 'stop\|--bg' ||
  { echo "send live failed: $out"; exit 1; }
# A relay block to a live session: SendMessage delivers it as a peer message, which its hook reads: not refused.
out=$(run --send-when-idle "$rid" $'APPROVAL relayed from the user\nQuote: x') && [[ $out == 'send: SendMessage to "rev" now'* ]] ||
  { echo "send of a relay to a live session refused: $out"; exit 1; }
# --hold: nothing sent, kept in its held list; a relay is never held (exit 6). The next send to it prints them above
# its `send:` line (marked read, so only once), but never beside a relay, nor for the watcher's forwards (KEEP_HELD).
mkdir -p "$tmp/replies"; echo "Replies folder: \`$tmp/replies\`" > "$root/CLAUDE.local.md"
out=$(run --send-when-idle --hold "$rid" $'Note A\n# two') && [[ $out == 'held for "rev" (22222222): it goes with your next --send-when-idle to it, never on its own ('*'/held/22222222.md #1)' ]] &&
  ! calls | grep -q 'stop\|--bg' || { echo "send --hold: $out"; exit 1; }
hf=${out##*(}; hf=${hf% #1)}
rc=0; out=$(run --send-when-idle --hold "$rid" $'APPROVAL relayed from the user\nQuote: x') || rc=$?
[ "$rc" = 6 ] && grep -q '^a relay is never held' <<<"$out" && [ "$(grep -c '^## ' "$hf")" = 1 ] ||
  { echo "send --hold of a relay: $rc $out"; exit 1; }
[[ $(run --send-when-idle "$rid" $'APPROVAL relayed from the user\nQuote: x') == 'send: SendMessage to "rev" now'*'yours to send' ]] &&
  [[ $(SESSION_STATUS_KEEP_HELD=1 run --send-when-idle "$rid" x) == 'send: '*'yours to send' ]] || { echo "held shown beside a relay, or for a forward"; exit 1; }
out=$(run --send-when-idle "$rid" "Follow up: Y")
[[ $out == 'Held messages (1, oldest first; none needs an action or a reply):'$'\n''['[0-9][0-9]-[0-9][0-9]' '[0-9][0-9]:[0-9][0-9]' unknown] Note A'$'\n''  # two'$'\n''send: SendMessage to "rev" now (idle, live in this account); the text is yours to send, with the held messages above after it (off its held list now: a failed send resends them)' ]] &&
  [ "$(run --send-when-idle "$rid" "Again")" = 'send: SendMessage to "rev" now (idle, live in this account); the text is yours to send' ] ||
  { echo "held not delivered with the next send: $out"; exit 1; }
# Idle over an hour with over 100K of context (620k): new work is refused (exit 4), naming the handover that starts a
# fresh session; a relay, a --note, a session under the line and one idle under an hour still go. A --note is one line.
touch -t 202001010000 "$proj/$rid.jsonl"
rc=0; out=$(run --send-when-idle "$rid" "New work: Z") || rc=$?
[ "$rc" = 4 ] && grep -q 'with 620002 tokens of context, over 100000' <<<"$out" && grep -qF -- "--handover $rid -- '<what next>' (where that refuses: do what it says, or session-status --launch under a new name, the brief opening 'You replace session ${rid:0:8}')" <<<"$out" ||
  { echo "cold big send not refused: $rc $out"; exit 1; }
rc=0; out=$(hosted app --send-when-idle "$rid" "New work: Z") || rc=$?
[ "$rc" = 4 ] && grep -qF "the app's stop, then its start_session" <<<"$out" || { echo "cold big send in the app: $rc $out"; exit 1; }
[[ $(run --send-when-idle "$rid" $'APPROVAL relayed from the user\nQuote: x') == 'send: SendMessage to "rev" now'* ]] || { echo "cold big relay refused"; exit 1; }
[[ $(run --send-when-idle --note "$rid" "CI is green") == 'send: SendMessage to "rev" now'* ]] || { echo "cold big note refused"; exit 1; }
rc=0; run --send-when-idle --note "$rid" $'two\nlines' >/dev/null || rc=$?; [ "$rc" = 2 ] || { echo "--note of two lines: $rc"; exit 1; }
[[ $(SESSION_STATUS_COLD_FRESH=700000 run --send-when-idle "$rid" "New work") == 'send: SendMessage to "rev" now'* ]] || { echo "cold small send refused"; exit 1; }
# not idle (on a prompt), or its idle time (no transcript) or size (none in it) unknown: it goes
setacct cfg "$(sess "$rid" rev waiting 1)"
[[ $(run --send-when-idle "$rid" "New work") == 'send: SendMessage to "rev" now'* ]] || { echo "big send to a waiting session refused"; exit 1; }
setacct cfg "$(sess "$rid" rev idle 1)"; mv "$proj/$rid.jsonl" "$tmp/rid.keep"
out=$(run --send-when-idle "$rid" "New work" 2>&1) && [[ $out == 'send: SendMessage to "rev" now'* ]] || { echo "send, idle time unknown: $out"; exit 1; }
echo '{}' > "$proj/$rid.jsonl"; touch -t 202001010000 "$proj/$rid.jsonl"
out=$(run --send-when-idle "$rid" "New work" 2>&1) && [[ $out == 'send: SendMessage to "rev" now'* ]] || { echo "send, size unknown: $out"; exit 1; }
mv "$tmp/rid.keep" "$proj/$rid.jsonl"
# retired: new work wakes nothing, a note does
setacct cfg "$(sess "$rid" rev '' null)"; calls >/dev/null
rc=0; out=$(SESSION_STATUS_MAX_RESUME=700000 run --send-when-idle "$rid" "New work") || rc=$?
[ "$rc" = 4 ] && [[ $out == *'its prompt cache is gone'* ]] && ! calls | grep -q -- '--bg' || { echo "cold big retired send: $rc $out"; exit 1; }
SESSION_STATUS_MAX_RESUME=700000 run --send-when-idle --note "$rid" "Wake up" | grep -q '^woke "rev"' || { echo "cold big note to a retired session refused"; exit 1; }
setacct cfg "$(sess "$rid" rev idle 1)"; calls >/dev/null
touch "$proj/$rid.jsonl"
[[ $(run --send-when-idle "$rid" "New work") == 'send: SendMessage to "rev" now'* ]] || { echo "warm big send refused"; exit 1; }
# a handed-over predecessor (NAME-prev-K) gets no more sends: refused (exit 5), nothing held
setacct cfg "$(sess "$rid" rev-prev-1 idle 1)"
rc=0; out=$(run --send-when-idle --hold "$rid" "Note") || rc=$?
[ "$rc" = 5 ] && [ "$(grep -c '^## ' "$hf")" = 1 ] || { echo "send --hold to a -prev-K: $rc $out"; exit 1; }
setacct cfg ""; setacct .claude-work "$(sess "$rid" rev idle 1)"
run --activity | grep -q "$rid" && { echo "accounts off still asked the other account"; exit 1; }
echo '{"features":{"accounts":true}}' > "$root/.claude/coordination.local.json"
# Its 620k context is over the resume limit: refused (exit 4), nothing stopped. The rest lift the limit.
out=$(run --send-when-idle "$rid" x) && rc=0 || rc=$?
[ "$rc" = 4 ] && grep -q 'holds 620002 tokens' <<<"$out" && grep -qF -- "--handover $rid -- '<what next>'" <<<"$out" && ! calls | grep -q 'stop\|--bg' || { echo "send over the resume limit failed: $out"; exit 1; }
rc=0; out=$(hosted app --send-when-idle "$rid" x) || rc=$?
[ "$rc" = 4 ] && grep -qF "the app's stop, then its start_session" <<<"$out" && ! grep -q -- '--handover' <<<"$out" || { echo "send over the resume limit in the app: $rc $out"; exit 1; }
export SESSION_STATUS_MAX_RESUME=1000000
# A relay block in TEXT: refused (exit 6), nothing stopped or resumed: a woken session reads it as its user's prompt.
out=$(run --send-when-idle "$rid" $'APPROVAL relayed from the user\nQuote: x') && rc=0 || rc=$?
[ "$rc" = 6 ] && grep -q "a relay can't go in TEXT" <<<"$out" && ! calls | grep -q 'stop\|--bg' || { echo "send of a relay not refused: $out"; exit 1; }
run --send-when-idle "$rid" "Follow up: X" | grep -q '^delivered to "rev"' &&
  [ "$(calls | grep -v ' agents ')" = "$(printf '.claude-work stop 22222222\n.claude-work --bg --resume %s Follow up: X' "$rid")" ] || { echo "send other account failed"; exit 1; }
# Retired here but live in the other account: the owning account's row wins, so it is sent there, not woken here.
setacct cfg "$(sess "$rid" rev '' null)"; setacct .claude-work "$(sess "$rid" rev idle 1)"
run --send-when-idle "$rid" "Owner" | grep -q '^delivered to "rev"' &&
  [ "$(calls | grep -v ' agents ')" = "$(printf '.claude-work stop 22222222\n.claude-work --bg --resume %s Owner' "$rid")" ] || { echo "send, retired here, live there failed"; calls; exit 1; }
setacct cfg ""
setacct .claude-work "$(sess "$rid" rev idle 1)"
run --send-when-idle --here "$rid" "Moved" | grep -q '^moved "rev" (22222222) to this account' &&
  [ "$(calls | grep -v ' agents ')" = "$(printf '.claude-work stop 22222222\ncfg --bg --resume %s Moved --name rev' "$rid")" ] || { echo "send --here failed"; exit 1; }
# A move that fails here (an untrusted folder) puts it back in its own account, exit 1.
setacct .claude-work "$(sess "$rid" rev idle 1)"
out=$(FAIL_BG_IN=cfg run --send-when-idle --here "$rid" "Moved") && rc=0 || rc=$?
[ $rc = 1 ] && grep -q "^couldn't move \"rev\".*resumed it with the text in its own account" <<<"$out" &&
  [ "$(calls | grep -v ' agents ')" = "$(printf '.claude-work stop 22222222\ncfg --bg --resume %s Moved --name rev\n.claude-work --bg --resume %s Moved' "$rid" "$rid")" ] || { echo "send --here fallback failed: $out"; exit 1; }
setacct .claude-work "$(sess "$rid" rev '' null)"
run --send-when-idle --here "$rid" "Moved" | grep -q '^woke "rev" .*, moved to this account$' &&
  [ "$(calls | grep -v ' agents ')" = "cfg --bg --resume $rid Moved --name rev" ] || { echo "send --here retired failed"; exit 1; }
setacct .claude-work "$(sess "$rid" rev waiting 1)"
[ "$(run --send-when-idle "$rid" x >/dev/null; echo $?)" = 3 ] && ! calls | grep -q 'stop\|--bg' || { echo "send waiting other account failed"; exit 1; }
setacct .claude-work "$(sess "$rid" rev '' null)"
run --send-when-idle "$rid" "Wake up" | grep -q '^woke "rev"' && [ "$(calls | grep -v ' agents ')" = ".claude-work --bg --resume $rid Wake up" ] ||
  { echo "send retired failed"; exit 1; }
# A held note rides in a resume's text; a resume that fails keeps it held for the next send.
run --send-when-idle --hold "$rid" "Note B" >/dev/null
rc=0; FAIL_BG_IN=.claude-work run --send-when-idle "$rid" "Wake up" >/dev/null || rc=$?
calls >/dev/null; run --send-when-idle "$rid" "Wake up" | grep -q '^woke "rev"' && [ "$rc" = 1 ] &&
  [[ $(calls | grep -v ' agents ') == ".claude-work --bg --resume $rid Wake up"$'\n\n''Held messages (1, oldest first; none needs an action or a reply):'$'\n''['*' unknown] Note B' ]] ||
  { echo "held not in the resume's text, or lost on a failed resume: $rc"; exit 1; }
rm -r "$tmp/replies" "$root/CLAUDE.local.md"
setacct .claude-work ""
run --send-when-idle "${rid:0:8}" "Back" | grep -q '^resumed 22222222' && [ "$(calls | grep -v ' agents ')" = "cfg --bg --resume $rid Back" ] ||
  { echo "send unlisted failed"; exit 1; }
# Superseded (rid → s1 → s2, two handovers): refused (exit 5), nothing run, naming the newest successor.
s1=5e000001-0000-0000-0000-000000000000 s2=5e000002-0000-0000-0000-000000000000
echo "{\"type\":\"user\",\"message\":{\"content\":\"Work on ABC-1. Supersedes: $rid\"}}" > "$proj/$s1.jsonl"
echo "{\"type\":\"user\",\"message\":{\"content\":\"Work on ABC-1. Supersedes: ${s1:0:8}\"}}" > "$proj/$s2.jsonl"
setacct cfg "$(sess "$rid" rev idle 1)"
out=$(run --send-when-idle "${rid:0:8}" "Fix CI") && rc=0 || rc=$?
[ "$rc" = 5 ] && grep -q '^22222222 is superseded by 5e000002, which owns its task now' <<<"$out" && ! calls | grep -v ' agents ' | grep -q . ||
  { echo "send to a superseded session not refused: $rc $out"; exit 1; }
rm "$proj/$s1.jsonl" "$proj/$s2.jsonl"
# A coordinator's handover only renames the old one NAME-prev-K: refused too, naming the live NAME.
setacct cfg "$(sess "$rid" coord-prev-2 idle 1),$(sess "$s1" coord idle 1)"
out=$(run --send-when-idle "${rid:0:8}" "Fix CI") && rc=0 || rc=$?
[ "$rc" = 5 ] && grep -q '^"coord-prev-2" (22222222) handed over: "coord" (5e000001) owns its work now' <<<"$out" && ! calls | grep -v ' agents ' | grep -q . ||
  { echo "send to a renamed predecessor not refused: $rc $out"; exit 1; }
# A retired NAME (stopped, no process) still owns it: refused, never the predecessor woken.
setacct cfg "$(sess "$rid" coord-prev-2 idle null),$(sess "$s1" coord idle null | sed 's/"state":"blocked"/"state":"stopped"/')"
out=$(run --send-when-idle "${rid:0:8}" "Fix CI") && rc=0 || rc=$?
[ "$rc" = 5 ] && grep -q '"coord" (5e000001) owns its work now' <<<"$out" && ! calls | grep -v ' agents ' | grep -q . ||
  { echo "send to a predecessor of a retired NAME not refused: $rc $out"; exit 1; }
# NAME failed, or another project's (a sibling folder): owns nothing, so the send goes ahead.
for other in "$(sess "$s1" coord idle null | sed 's/"state":"blocked"/"state":"failed"/')""$(sess "$s1" coord idle 1 | sed "s|\"cwd\":\"$root\"|\"cwd\":\"$root-two\"|")"; do
  setacct cfg "$(sess "$rid" coord-prev-2 idle null),$other"
  out=$(SESSION_STATUS_WAIT_S=0 run --send-when-idle "${rid:0:8}" "Fix CI") && rc=0 || rc=$?
  [ "$rc" != 5 ] || { echo "send refused for a NAME that owns nothing ($other): $out"; exit 1; }
  calls >/dev/null
done
setacct cfg ""
# accounts off with a second account sharing the transcripts: an unlisted session may be live there, so no resume
rm "$root/.claude/coordination.local.json"
[ "$(run --send-when-idle "${rid:0:8}" "Back" >/dev/null; echo $?)" = 2 ] && ! calls | grep -q -- '--bg' || { echo "send unlisted, accounts off, resumed"; exit 1; }
# A live socket (pid $$, alive; the sessions above have pid 1 and none): --address prints it, and --send-when-idle
# sends to it at once, busy or on a prompt too, nothing stopped or resumed; --here still moves it.
echo '{"features":{"accounts":true}}' > "$root/.claude/coordination.local.json"
export SESSION_STATUS_SOCK_DIR=$tmp/socks; mkdir -p "$tmp/socks"; addr=uds:$tmp/socks/$$.sock
(cd "$tmp/socks" && python3 -c 'import socket; socket.socket(socket.AF_UNIX).bind("'$$'.sock")')
setacct .claude-work "$(sess "$rid" rev idle $$)"; calls >/dev/null
[ "$(run --address rev)" = "$addr" ] && [ "$(run --address "${rid:0:8}")" = "$addr" ] &&
  [ "$(run --address nobody 2>/dev/null; echo $?)" = 2 ] && [ "$(run --address "${rid:0:4}" 2>/dev/null; echo $?)" = 2 ] || { echo "--address failed: $(run --address rev 2>&1)"; exit 1; }
# --other (SendMessage by name): the other account's socket; exit 4 once this account carries the name live too (the
# engine reaches that one itself), and 3 when a listing failed, never a guess.
xid=33333333-2222-3333-4444-555555555555
[ "$(run --address rev --other)" = "$addr" ] && [ "$(run --address rev --x 2>/dev/null; echo $?)" = 2 ] &&
  [ "$(run --address "${rid:0:8}" --other 2>/dev/null; echo $?)" = 2 ] || { echo "--address --other failed: $(run --address rev --other 2>&1)"; exit 1; }
setacct cfg "$(sess "$xid" rev idle $$)"
[ "$(run --address rev --other 2>&1; echo $?)" = "$(printf 'rev is live under this account: SendMessage reaches it by name\n4')" ] || { echo "--address --other, here too: $(run --address rev --other 2>&1)"; exit 1; }
setacct cfg "$(sess "$xid" rev '' null)"
[ "$(run --address rev --other)" = "$addr" ] || { echo "--address --other, retired here: $(run --address rev --other 2>&1)"; exit 1; }
echo 'not json' > "$tmp/agents-cfg.json"
[ "$(run --address rev --other 2>/dev/null; echo $?)" = 3 ] || { echo "--address --other, a failed listing: not exit 3"; exit 1; }
setacct cfg ""
for st in idle busy waiting; do setacct .claude-work "$(sess "$rid" rev $st $$)"
  out=$(run --send-when-idle "$rid" x)
  [ "$out" = "send: SendMessage to \"$addr\" now (\"rev\", $st, live under another account); the text is yours to send" ] &&
    ! calls | grep -q 'stop\|--bg' || { echo "send to the socket, $st: $out"; exit 1; }; done
# cold and big: new work is refused there too, but not mid-turn (a long tool call) or on a prompt
for st in idle busy waiting; do setacct .claude-work "$(sess "$rid" rev $st $$)"
  rc=0; SESSION_STATUS_FRESH_IDLE_S=-1 run --send-when-idle "$rid" x >/dev/null || rc=$?
  [ "$rc" = "$([ $st = idle ] && echo 4 || echo 0)" ] || { echo "cold big send to the socket, $st: $rc"; exit 1; }; done
setacct .claude-work "$(sess "$rid" rev idle $$)"
run --send-when-idle --here "$rid" "Moved" | grep -q '^moved "rev" (22222222) to this account' || { echo "send --here with a socket didn't move"; exit 1; }
setacct .claude-work "$(sess "$rid" rev idle 1)"
[ "$(run --address rev 2>/dev/null; echo $?)" = 1 ] || { echo "--address with no socket: not exit 1"; exit 1; }
# Done (reported, waiting on its landing approval) but still running: addressed all the same.
setacct .claude-work "$(sess "$rid" rev idle $$ | sed 's/"state":"blocked"/"state":"done"/')"
[ "$(run --address rev)" = "$addr" ] || { echo "--address, a running done session: $(run --address rev 2>&1)"; exit 1; }
# The outbox keeps the id; --outbox prints the socket's address for one under another account, looked up as it
# prints (its pid now), and the id when it has no live socket.
ob=$tmp/.cache/session-status/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$root").outbox; mkdir -p "${ob%/*}"
printf '1\t%s\trev\tapp#9 ci-failed @- (ABC-12) → "rev" 22222222\tText\n' "$rid" > "$ob"
[ "$(run --outbox | cut -f2,3,5)" = "$(printf '%s\trev\tText' "$addr")" ] || { echo "--outbox, socket: $(run --outbox)"; exit 1; }
setacct .claude-work "$(sess "$rid" rev idle 1)"
[ "$(run --outbox | cut -f2)" = "$rid" ] || { echo "--outbox, no socket: $(run --outbox)"; exit 1; }
fi

if section set; then
# --set (features/agent-settings.md), against accounts_claude; rid last ran on opus/max (its transcript's last reply).
# Live: the override file, merged, and a log line, nothing stopped. A mode: stopped while idle and resumed with flags,
# which starts a copy under a new id (copyclaude): its job's saved options (J: Claude Code's jobs/ID8/state.json
# respawnFlags, never written) with the change, and its name; the copy supersedes it, the override file gone. Refused,
# nothing stopped: busy, waiting, interactive or locked (exit 3), over the resume limit (4), outside policy (5), a bad
# value, no change or superseded (2), no job state (1).
accounts_claude
rid=22222222-2222-3333-4444-555555555555
printf '%s\n' '{"type":"user","message":{"content":"Review the PR"}}' \
  '{"type":"assistant","requestedModel":"opus","effort":"max","message":{"model":"claude-opus-5-5","content":[{"type":"text","text":"hi"}]}}' > "$proj/$rid.jsonl"
J=$tmp/cfg/jobs/22222222/state.json; mkdir -p "${J%/*}"
jq -n --arg id "$rid" '{sessionId: $id, name: "rev", state: "running", respawnFlags: ["-n", "rev", "--model", "opus", "--effort", "max"]}' > "$J"
cp "$J" "$tmp/J.orig"
# copyclaude: the stub claude answers `--bg --resume ID OPTION… PROMPT` as Claude Code does for a stopped background
# session: a copy, cc (cccccccc), whose transcript holds a derived-from row naming ID, ID's rows and the prompt, whose
# job state's respawnFlags are the options passed (CJ), and which cfg lists. With no options, the same-id answer as
# before. uncopy: the copy gone again (its transcript, job state, override file and listing).
cc=cccccccc-2222-3333-4444-555555555555 CJ=$tmp/cfg/jobs/cccccccc/state.json
copyclaude() { mv "$tmp/bin/claude" "$tmp/bin/claude.real"
  { printf '#!/usr/bin/env bash\nreal=%q proj=%q cc=%q cj=%q agents=%q root=%q\n' "$tmp/bin/claude.real" "$proj" "$cc" "$CJ" "$tmp/agents-cfg.json" "$root"
    cat <<'EOF'
out=$("$real" "$@") || { echo "$out"; exit 1; }
[ "$1 $2" = '--bg --resume' ] && [ $# -gt 4 ] && [[ $4 == -* ]] || { echo "$out"; exit 0; }
id=$3; shift 3; text=${!#}; set -- "${@:1:$#-1}"; n= p=
for a; do [ "$p" != -n ] || n=$a; p=$a; done
{ jq -nc --arg id "$id" --arg cc "$cc" '{type: "derived-from", v: 1, sessionId: $cc, sessions: [{type: "claude_code_session", id: $id, via: "fork"}]}'
  cat "$proj/$id.jsonl" 2>/dev/null; jq -nc --arg t "$text" '{type: "user", message: {content: $t}}'; } > "$proj/$cc.jsonl"
mkdir -p "${cj%/*}"; for a; do jq -n --arg a "$a" '$a'; done | jq -s --arg cc "$cc" '{sessionId: $cc, respawnFlags: .}' > "$cj"
jq --arg cc "$cc" --arg n "$n" --arg cwd "$root" '. + [{sessionId: $cc, name: $n, cwd: $cwd, kind: "background", status: "idle", state: "blocked", pid: 2}]' \
  "$agents" > "$agents.t" && mv "$agents.t" "$agents"
echo "note: background session ${id:0:8} keeps its own saved options, so the flags you passed started a copy as cccccccc."
echo "backgrounded · cccccccc · x"
EOF
  } > "$tmp/bin/claude"; chmod +x "$tmp/bin/claude"; }
uncopy() { rm -rf "$proj/$cc.jsonl" "${CJ%/*}" "$tmp/.cache/session-status/settings/$cc.json"
  jq --arg cc "$cc" '[.[]? | select(.sessionId != $cc)]' "$tmp/agents-cfg.json" > "$tmp/agents-cfg.t" && mv "$tmp/agents-cfg.t" "$tmp/agents-cfg.json"; calls >/dev/null; }
copyclaude
O() { cat "$tmp/.cache/session-status/settings/$rid.json"; }
LOG() { tail -1 "$(pof "$root")/settings.jsonl"; }
# a lead may loosen a mode only where the person's policy.modes says so (the default is default and manual)
wide() { echo '{"policy":{"modes":["default","manual","acceptEdits","auto"]}}' > "$root/.claude/coordination.local.json"; }
wide
# 1. live: a model for its next request, an effort for its next turn; logged, nothing stopped or resumed
setacct cfg "$(sess "$rid" rev idle 1)"
out=$(run --set "$rid" --model sonnet --effort low --why cheap) &&
  [ "$out" = '"rev" (22222222): model sonnet from its next request, effort low from its next turn (live, once it runs a plugin version with live settings)' ] &&
  [ "$(O | jq -r '"\(.model) \(.effort) \(.by) \(.why)"')" = 'sonnet low lead cheap' ] &&
  [ "$(LOG | jq -r '"\(.tier) \(.old.model) \(.new.model)"')" = 'live opus sonnet' ] && ! calls | grep -q 'stop\|--bg' ||
  { echo "set live failed: $out / $(O) / $(LOG)"; exit 1; }
# 2. merged into the override file
out=$(run --set "$rid" --effort high) && [ "$out" = '"rev" (22222222): effort high from its next turn (live, once it runs a plugin version with live settings)' ] &&
  [ "$(O | jq -r '.model+" "+.effort')" = 'sonnet high' ] || { echo "set live merge failed: $out / $(O)"; exit 1; }
# 3. a rung up from the override file's values; a rung down from the transcript's (opus/max) once it's gone
run --set "$rid" --up >/dev/null && [ "$(O | jq -r '.model+" "+.effort')" = 'sonnet xhigh' ] || { echo "set --up failed: $(O)"; exit 1; }
rm "$tmp/.cache/session-status/settings/$rid.json"
# only the half a rung changes is written: a model nobody changed isn't pinned
run --set "$rid" --down >/dev/null && [ "$(O | jq -c '[.model, .effort]')" = '[null,"xhigh"]' ] || { echo "set --down failed: $(O)"; exit 1; }
run --set "$rid" --up >/dev/null && [ "$(O | jq -c '[.model, .effort]')" = '[null,"max"]' ] || { echo "set --up, effort only: $(O)"; exit 1; }
# --clear: the override file goes, logged with "new": {} (why: cleared); with none, it says so; alone or a usage error
out=$(run --set "$rid" --clear) && [ "$out" = '"rev" (22222222): live override cleared' ] &&
  [ ! -e "$tmp/.cache/session-status/settings/$rid.json" ] && [ "$(LOG | jq -c '[.tier, .by, .why, .new]')" = '["live","lead","cleared",{}]' ] &&
  ! calls | grep -q 'stop\|--bg' || { echo "set --clear: $out / $(LOG)"; exit 1; }
out=$(run --set "$rid" --clear) && [ "$out" = '"rev" (22222222): no live override' ] || { echo "set --clear with none: $out"; exit 1; }
# the user's Yes to a clear (its action: clear the live override of ID8) is taken, and logged by pane
echo '{"effort":"low","by":"lead","why":"","at":1}' > "$tmp/.cache/session-status/settings/$rid.json"
nogrants; paneyes "$CID" "$(ptext 'clear the live override of 22222222')"; grantf 'clear the live override of 22222222'
out=$(CLAUDE_CODE_SESSION_ID=$CID run --set "$rid" --clear) && [ ! -e "$tmp/.cache/session-status/settings/$rid.json" ] &&
  [ "$(LOG | jq -c '[.by, .new]')" = '["pane",{}]' ] && [ -z "$(ls -A "$gdir")" ] || { echo "set --clear with a grant: $out / $(LOG)"; exit 1; }
for bad in '--model sonnet' '--up' '--mode default' '--how resume' '--dry-run'; do
  rc=0; out=$(run --set "$rid" --clear $bad) || rc=$?; [ $rc = 2 ] || { echo "set --clear $bad: $rc $out"; exit 1; }; done
# live while it isn't running: from when it next runs
setacct cfg "$(sess "$rid" rev '' null)"
out=$(run --set "$rid" --effort xhigh) && [ "$out" = '"rev" (22222222): effort xhigh when it next runs (live, once it runs a plugin version with live settings)' ] &&
  ! calls | grep -q 'stop\|--bg' || { echo "set live, not running: $out"; exit 1; }
# 4. set: a copy keeps every saved option. A mode: stopped while idle, then resumed with flags, which starts a copy
# under a new id: every saved option in order, each value one argument (one with spaces, --settings JSON: the copy's
# job state lists the arguments it got), but the model, effort and mode (the change, else the override file's, else the
# saved ones) and its name, which go last; the job state never written; the override file and the lock gone, logged
# with the copy's id
setacct cfg "$(sess "$rid" rev idle 1)"; echo '{"effort":"max","by":"lead","why":"","at":1}' > "$tmp/.cache/session-status/settings/$rid.json"
jq '.respawnFlags = ["--plugin-dir", "/p", "--disallowedTools=Agent,AskUserQuestion", "--add-dir", "/a b", "--settings", "{\"a\": 1}", "-n", "rev", "--model", "opus", "--effort", "max", "--allowedTools", "Bash(ls:*)"]' \
  "$tmp/J.orig" > "$J"; cp "$J" "$tmp/state.before"
text="Settings changed by your coordinator: mode acceptEdits (trust). You are a copy of \"rev\" (22222222) with its whole conversation, under a new id. Supersedes: $rid (a settings copy). Carry on with your task; if it was finished, end your turn without a message."
out=$(run --set "$rid" --mode acceptEdits --why trust) && c=$(calls | grep -v ' agents ') &&
  [ "$out" = '"rev" (22222222): mode acceptEdits, resumed as a copy cccccccc with its whole conversation (resume)' ] &&
  [ "$c" = "$(printf 'cfg stop 22222222\ncfg --bg --resume %s --plugin-dir /p --disallowedTools=Agent,AskUserQuestion --add-dir /a b --settings {"a": 1} --allowedTools Bash(ls:*) --model opus --effort max --permission-mode acceptEdits -n rev %s' "$rid" "$text")" ] &&
  [ "$(jq -c .respawnFlags "$CJ")" = '["--plugin-dir","/p","--disallowedTools=Agent,AskUserQuestion","--add-dir","/a b","--settings","{\"a\": 1}","--allowedTools","Bash(ls:*)","--model","opus","--effort","max","--permission-mode","acceptEdits","-n","rev"]' ] &&
  cmp -s "$J" "$tmp/state.before" && [ "$(LOG | jq -r '"\(.tier) \(.new_id)"')" = "resume $cc" ] &&
  [ ! -e "$tmp/.cache/session-status/settings/$rid.json" ] && [ ! -e "$tmp/.cache/session-status/compact-$rid" ] ||
  { echo "set: a copy keeps every saved option: $out / ${c:-} / $(jq -c .respawnFlags "$CJ" 2>&1) / $(LOG)"; exit 1; }
# set: the old id is superseded by its copy: --set refuses it (exit 2), naming the copy, before anything else;
# --send-when-idle points to the copy (exit 5)
setacct cfg "$(sess "$rid" rev '' null),$(sess "$cc" rev idle 2)"
rc=0; out=$(run --set "$rid" --effort low) || rc=$?
[ $rc = 2 ] && [ "$out" = '"rev" (22222222) is superseded by cccccccc: --set that one' ] &&
  [ ! -e "$tmp/.cache/session-status/settings/$rid.json" ] && ! calls | grep -q 'stop\|--bg' || { echo "set: the old id is superseded by its copy: $rc $out"; exit 1; }
rc=0; out=$(run --send-when-idle 22222222 hi) || rc=$?
[ $rc = 5 ] && grep -qF 'superseded by cccccccc' <<<"$out" && ! calls | grep -q 'stop\|--bg' || { echo "set: --send-when-idle to the superseded old id: $rc $out"; exit 1; }
# set: --up after a copy starts from the copy's saved flags (sonnet/low), not its transcript's last reply (the
# original's opus/max, copied)
jq '.respawnFlags = ["-n", "rev", "--model", "sonnet", "--effort", "low"]' "$CJ" > "$CJ.t" && mv "$CJ.t" "$CJ"
out=$(run --set cccccccc --up) && [ "$(jq -c '[.model, .effort]' "$tmp/.cache/session-status/settings/$cc.json")" = '[null,"medium"]' ] ||
  { echo "set: --up after a copy: $out / $(cat "$tmp/.cache/session-status/settings/$cc.json" 2>&1)"; exit 1; }
uncopy; cp "$tmp/J.orig" "$J"
# set: a handover's successor supersedes a worktree session too: --handover starts the successor from the project root,
# so its transcript is in the root's folder while the old one's is in the worktree's; --set refuses the old id (exit 2)
wo=5a5a5a5a-2222-3333-4444-555555555555 ws=5b5b5b5b-2222-3333-4444-555555555555
wproj=$tmp/cfg/projects/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$root/wt"); mkdir -p "$wproj"
printf '%s\n' '{"type":"user","message":{"content":"Work on ABC-60"}}' > "$wproj/$wo.jsonl"
jq -nc --arg o "$wo" --arg t "$wproj/$wo.jsonl" \
  '{type: "user", message: {content: "Work on ABC-60: continue from replies/ABC-60.md. Supersedes: \($o) (transcript \($t); read only the parts you need, never whole)."}}' > "$proj/$ws.jsonl"
setacct cfg "$(sess "$wo" ABC-60 '' null),$(sess "$ws" ABC-60 idle 2)"; calls >/dev/null
rc=0; out=$(run --set "$wo" --effort low) || rc=$?
[ $rc = 2 ] && [ "$out" = '"ABC-60" (5a5a5a5a) is superseded by 5b5b5b5b: --set that one' ] &&
  [ ! -e "$tmp/.cache/session-status/settings/$wo.json" ] && ! calls | grep -q 'stop\|--bg' ||
  { echo "set: a handover's successor supersedes a worktree session: $rc $out"; exit 1; }
rm -f "$wproj/$wo.jsonl" "$proj/$ws.jsonl" "$tmp/.cache/session-status/settings/$wo.json"
# set: a copy that doesn't start changes nothing: exit 1, saying it was stopped; the job state as it was, the override
# file kept, the lock gone
setacct cfg "$(sess "$rid" rev idle 1)"; echo '{"effort":"low","by":"lead","why":"","at":1}' > "$tmp/.cache/session-status/settings/$rid.json"
cp "$J" "$tmp/state.before"
rc=0; out=$(FAIL_BG_IN=cfg run --set "$rid" --mode auto) || rc=$?
[ $rc = 1 ] && [ "$out" = "stopped \"rev\" (22222222), but its copy didn't start (Workspace not trusted): settings unchanged; wake it (--send-when-idle --note 22222222 TEXT) or run this --set again" ] &&
  cmp -s "$J" "$tmp/state.before" && [ "$(O | jq -r .effort)" = low ] && [ ! -e "$proj/$cc.jsonl" ] &&
  [ "$(ls -A "$tmp/.cache/session-status/settings")" = "$rid.json" ] && [ ! -e "$tmp/.cache/session-status/compact-$rid" ] ||
  { echo "set: a copy that doesn't start changes nothing: $rc $out"; exit 1; }
rm "$tmp/.cache/session-status/settings/$rid.json"; calls >/dev/null
# 5. a mode mid-turn, on a prompt or otherwise not idle (as --compact): refused, nothing stopped
for st in busy waiting; do setacct cfg "$(sess "$rid" rev $st 1)"
  rc=0; out=$(run --set "$rid" --mode auto) || rc=$?; [ $rc = 3 ] && ! calls | grep -q 'stop\|--bg' || { echo "set $st not refused: $rc $out"; exit 1; }; done
setacct cfg "$(sess "$rid" rev '' 1)"
rc=0; out=$(run --set "$rid" --mode auto) || rc=$?
[ $rc = 3 ] && [ "$out" = '"rev" (22222222) is blocked, not idle: not stopped; try when it is idle' ] && ! calls | grep -q 'stop\|--bg' ||
  { echo "set while not idle: $rc $out"; exit 1; }
# 6. interactive: a mode is refused (no resume); a model still changes live
setacct cfg "$(sess "$rid" rev idle 1 interactive)"
rc=0; out=$(run --set "$rid" --mode auto) || rc=$?
[ $rc = 3 ] && grep -q interactive <<<"$out" && ! calls | grep -q 'stop\|--bg' || { echo "set interactive mode not refused: $rc $out"; exit 1; }
out=$(run --set "$rid" --model sonnet) && [ "$out" = '"rev" (22222222): model sonnet from its next request (live, once it runs a plugin version with live settings)' ] &&
  ! calls | grep -q 'stop\|--bg' || { echo "set interactive model failed: $out"; exit 1; }
# 7. outside policy: exit 5, nothing stopped; how to queue the ask (key settings-ID8, the action, the caller's session),
# then the approval line. bypassPermissions is never a lead's. The user's Yes on that ask writes upstream's grant
# (register.tsx writeGrant), which --set takes itself: once, for that exact action, to the caller, within a day, when
# its coordinator's transcript holds the pane answer it quotes. --by is gone: a caller's claim proves nothing.
setacct cfg "$(sess "$rid" rev idle 1)"
echo '{"policy":{"modes":["manual"]}}' > "$root/.claude/coordination.local.json"
nogrants; a='set 22222222 to mode auto'
rc=0; out=$(CLAUDE_CODE_SESSION_ID=$CID run --set "$rid" --mode auto) || rc=$?
[ $rc = 5 ] && [ "$(tail -1 <<<"$out")" = "needs your approval: $a" ] &&
  [ "$(tail -2 <<<"$out" | head -1)" = "queue it: ask_approval with key settings-22222222, action \"$a\" and session $CID; on the user's Yes, run this --set again" ] &&
  ! calls | grep -q 'stop\|--bg' || { echo "set: outside policy, no grant: $rc $out"; exit 1; }
rc=0; out=$(CLAUDE_CODE_SESSION_ID='' run --set "$rid" --mode auto) || rc=$?
[ $rc = 5 ] && grep -qF "action \"$a\" and session <your session id>; on" <<<"$out" || { echo "set: outside policy, no session id: $rc $out"; exit 1; }
rc=0; out=$(run --set "$rid" --by pane --mode auto) || rc=$?
[ $rc = 2 ] && grep -q '^usage:' <<<"$out" && ! calls | grep -q 'stop\|--bg' || { echo "set: --by is a usage error: $rc $out"; exit 1; }
rc=0; out=$(CLAUDE_CODE_SESSION_ID=$CID run --set "$rid" --mode bypassPermissions) || rc=$?
[ $rc = 5 ] && [ "$(tail -1 <<<"$out")" = 'needs your approval: set 22222222 to mode bypassPermissions' ] && ! calls | grep -q 'stop\|--bg' ||
  { echo "set: bypassPermissions needs a grant (none): $rc $out"; exit 1; }
# exit 5 is an answer, not a fault: telemetry logs the failed copy's exit 1 above, never these. --set's flag goes alone
# (it runs in set.sh, another file); an exit in session-status itself adds its line (issue 390):
# --send-when-idle's usage error. Its exit 5 to the superseded id above is an answer too (issue 432).
U=$tmp/state/session-orchestration/usage.jsonl
run --send-when-idle x >/dev/null || true
l=$(sed -nE 's/.*"n":2,"at":"--send-when-idle:([0-9]+)".*/\1/p' "$U" | head -1)
grep -q '"n":1,"at":"--set"' "$U" && ! grep -qE '"n":5,"at":"--(set|send-when-idle)' "$U" &&
  [ -n "$l" ] && sed -n "${l}p" "$here/swarm" | grep -q 'usage: ${O_send_when_idle:-' || { echo "set telemetry: $(cat "$U" 2>&1)"; exit 1; }
paneyes "$CID" "$(ptext 'set 22222222 to mode bypassPermissions')"; grantf 'set 22222222 to mode bypassPermissions'
out=$(CLAUDE_CODE_SESSION_ID=$CID run --set "$rid" --mode bypassPermissions) && c=$(calls | grep -v ' agents ') &&
  [[ $c == *"cfg --bg --resume $rid "*" --permission-mode bypassPermissions -n rev Settings changed by the user: mode bypassPermissions. You are a copy of "* ]] &&
  [ "$(grep -o -- --permission-mode <<<"$c" | wc -l | tr -d ' ')" = 1 ] &&
  [ "$(LOG | jq -r '"\(.tier) \(.by)"')" = 'resume pane' ] && [ -z "$(ls -A "$gdir")" ] ||
  { echo "set: bypassPermissions needs a grant (given): $out / ${c:-}"; exit 1; }
uncopy
# A live change outside a narrowed policy.max_effort: the grant applies once (its file gone, its stamp kept), by pane
echo '{"policy":{"modes":["manual"],"max_effort":"high"}}' > "$root/.claude/coordination.local.json"
nogrants; paneyes "$CID" "$(ptext 'set 22222222 to effort max')"; grantf 'set 22222222 to effort max'; cp "$gdir"/act-*.json "$tmp/grant.copy"
out=$(CLAUDE_CODE_SESSION_ID=$CID run --set "$rid" --effort max) && [ "$(LOG | jq -r '"\(.tier) \(.by)"')" = 'live pane' ] &&
  [ "$(O | jq -r '"\(.effort) \(.by)"')" = 'max pane' ] && [ -z "$(ls -A "$gdir")" ] && [ -n "$(ls -A "$udir")" ] &&
  ! calls | grep -q 'stop\|--bg' || { echo "set: a backed grant applies once: $out / $(LOG)"; exit 1; }
rc=0; out=$(CLAUDE_CODE_SESSION_ID=$CID run --set "$rid" --effort max) || rc=$?
[ $rc = 5 ] && [ "$(tail -1 <<<"$out")" = 'needs your approval: set 22222222 to effort max' ] || { echo "set: a backed grant applies once, again: $rc $out"; exit 1; }
# a copy of the used grant's file is the same grant (the same pane row backs it, and its stamp keys on that row): it
# counts as none
cp "$tmp/grant.copy" "$gdir/act-2-1.json"; n=$(wc -l < "$(pof "$root")/settings.jsonl")
rc=0; out=$(CLAUDE_CODE_SESSION_ID=$CID run --set "$rid" --effort max) || rc=$?
[ $rc = 5 ] && [ "$(tail -1 <<<"$out")" = 'needs your approval: set 22222222 to effort max' ] && [ "$(wc -l < "$(pof "$root")/settings.jsonl")" = "$n" ] ||
  { echo "set: a copy of a used grant: $rc $out"; exit 1; }
rm "$tmp/.cache/session-status/settings/$rid.json"
# A second Yes in the same words (a rung ask's text is fixed: register.tsx rungAsk) is a new pane row: each Yes applies
# once, by pane both times, the second over the first's pane override; a copy of either grant file then counts as none
nogrants; e='set 22222222 to effort max'
for u in row-1 row-2; do
  paneyes "$CID" "$(ptext "$e")" '' "$u"; grantf "$e"; cp "$gdir"/act-*.json "$tmp/grant.copy"
  out=$(CLAUDE_CODE_SESSION_ID=$CID run --set "$rid" --effort max) && [ "$(LOG | jq -r '"\(.tier) \(.by)"')" = 'live pane' ] &&
    [ "$(O | jq -r .by)" = pane ] && [ -z "$(ls -A "$gdir")" ] || { echo "set: the same words' Yes again ($u): $out / $(LOG)"; exit 1; }
done
[ "$(ls "$udir" | wc -l | tr -d ' ')" = 2 ] || { echo "set: two Yeses, two stamps: $(ls "$udir")"; exit 1; }
cp "$tmp/grant.copy" "$gdir/act-2-1.json"
rc=0; out=$(CLAUDE_CODE_SESSION_ID=$CID run --set "$rid" --effort max) || rc=$?
[ $rc = 5 ] && [ "$(tail -1 <<<"$out")" = "needs your approval: $e" ] || { echo "set: a copy after the second Yes: $rc $out"; exit 1; }
rm "$tmp/.cache/session-status/settings/$rid.json"
# What takes nothing (exit 5, the grant file left): a grant for another action, one no pane answer backs (a session
# can write a grant file; only the pane writes a row of this plugin's origin), one older than a day, one for another
# session (a successor coordinator's, say)
for g in 'another action' 'no pane answer' 'older than a day' 'another session'; do
  nogrants; at=$(date +%s) s=$CID o= ga=$a
  case $g in 'another action') ga='set 22222222 to mode default' ;; 'no pane answer') o='{"kind":"human"}' ;;
    'older than a day') at=$(( at - 86401 )) ;; *) s=99999999 ;; esac
  paneyes "$CID" "$(ptext "$ga")" "$o"; grantf "$ga" "$at" "$s"
  rc=0; out=$(CLAUDE_CODE_SESSION_ID=$CID run --set "$rid" --mode auto) || rc=$?
  [ $rc = 5 ] && [ "$(tail -1 <<<"$out")" = "needs your approval: $a" ] && [ -n "$(ls -A "$gdir")" ] && [ -z "$(ls -A "$udir")" ] &&
    ! calls | grep -q 'stop\|--bg' || { echo "set: a grant for $g takes nothing: $rc $out"; exit 1; }
done
# A refusal after the grant is found (busy: 3) doesn't use it up: no stamp, the grant file left for the next try
nogrants; paneyes "$CID" "$(ptext "$a")"; grantf "$a"; setacct cfg "$(sess "$rid" rev busy 1)"
rc=0; out=$(CLAUDE_CODE_SESSION_ID=$CID run --set "$rid" --mode auto) || rc=$?
[ $rc = 3 ] && [ -z "$(ls -A "$udir")" ] && [ -n "$(ls -A "$gdir")" ] && ! calls | grep -q 'stop\|--bg' ||
  { echo "set: a busy target keeps the grant: $rc $out"; exit 1; }
# A change that fails after the grant was taken puts it back: the stamp gone, the grant file still there
setacct cfg "$(sess "$rid" rev idle 1)"; cp "$J" "$tmp/state.granted"
rc=0; out=$(FAIL_BG_IN=cfg CLAUDE_CODE_SESSION_ID=$CID run --set "$rid" --mode auto) || rc=$?
[ $rc = 1 ] && grep -qF "stopped \"rev\" (22222222), but its copy didn't start" <<<"$out" && cmp -s "$J" "$tmp/state.granted" &&
  [ -z "$(ls -A "$udir")" ] && [ -n "$(ls -A "$gdir")" ] || { echo "set: a failed change puts the grant back: $rc $out"; exit 1; }
calls >/dev/null
# --dry-run changes nothing and takes no grant: the action its last line, exit 0 within the policy, else 5 (a grant
# for it or not); no override file, log line or call
nogrants; paneyes "$CID" "$(ptext 'set 22222222 to mode bypassPermissions')"; grantf 'set 22222222 to mode bypassPermissions'
n=$(wc -l < "$(pof "$root")/settings.jsonl")
out=$(CLAUDE_CODE_SESSION_ID=$CID run --set "$rid" --model sonnet --dry-run) && [ "$(tail -1 <<<"$out")" = 'action: set 22222222 to model sonnet' ] ||
  { echo "set: --dry-run within the policy: $out"; exit 1; }
rc=0; out=$(CLAUDE_CODE_SESSION_ID=$CID run --set "$rid" --mode bypassPermissions --dry-run) || rc=$?
[ $rc = 5 ] && [ "$(tail -1 <<<"$out")" = 'action: set 22222222 to mode bypassPermissions' ] &&
  [ ! -e "$tmp/.cache/session-status/settings/$rid.json" ] && [ "$(wc -l < "$(pof "$root")/settings.jsonl")" = "$n" ] &&
  [ -n "$(ls -A "$gdir")" ] && [ -z "$(ls -A "$udir")" ] && ! calls | grep -q 'stop\|--bg' ||
  { echo "set: --dry-run changes nothing: $rc $out"; exit 1; }
nogrants; echo '{"policy":{"modes":["manual"]}}' > "$root/.claude/coordination.local.json"
# a copy that leaves the mode carries the session's own (its saved --permission-mode here) only when it is no looser
# than default or policy.modes lists it (lib.sh mode_carries): a saved bypassPermissions isn't carried, so the copy
# starts in the account's default, and a line says so; a replaced --model=… or --effort=… entry goes; the rest stays in
# order
ncl="mode bypassPermissions not carried: it is looser than default and not in policy.modes, so the copy starts in the account's default mode"
jq '.respawnFlags = ["-n", "rev", "--model=opus", "--plugin-dir", "/p", "--effort=max", "--permission-mode", "bypassPermissions"]' "$J" > "$J.t" && mv "$J.t" "$J"
out=$(run --set "$rid" --model sonnet --effort high --how resume) && c=$(calls | grep -v ' agents ') &&
  [[ $c == *"cfg --bg --resume $rid --plugin-dir /p --model sonnet --effort high -n rev Settings changed by your coordinator: model sonnet, effort high. "* ]] &&
  ! grep -q -- '--permission-mode' <<<"$c" && grep -qxF "$ncl" <<<"$out" ||
  { echo "set: a copy without a mode: $out / ${c:-}"; exit 1; }
uncopy
# a saved acceptEdits that policy.modes lists is carried, with no such line
wide; jq '.respawnFlags = ["-n", "rev", "--permission-mode", "acceptEdits"]' "$J" > "$J.t" && mv "$J.t" "$J"
out=$(run --set "$rid" --effort high --how resume) && c=$(calls | grep -v ' agents ') &&
  [[ $c == *"cfg --bg --resume $rid --model opus --effort high --permission-mode acceptEdits -n rev Settings changed by your coordinator: effort high. "* ]] &&
  ! grep -q 'not carried' <<<"$out" || { echo "set: a copy carries a mode the policy lists: $out / ${c:-}"; exit 1; }
uncopy
# no recorded mode (no permissionMode row, no mode in the job flags) on an account whose settings default to plan: the
# copy gets --permission-mode default, as bg_cmd's starts do, never the account's plan
echo '{"permissions":{"defaultMode":"plan"}}' > "$tmp/cfg/settings.json"; jq '.respawnFlags = ["-n", "rev"]' "$J" > "$J.t" && mv "$J.t" "$J"
out=$(run --set "$rid" --effort high --how resume) && c=$(calls | grep -v ' agents ') &&
  [[ $c == *"cfg --bg --resume $rid --model opus --effort high --permission-mode default -n rev Settings changed by "* ]] &&
  ! grep -q 'not carried' <<<"$out" || { echo "set: a copy on an account that defaults to plan: $out / ${c:-}"; exit 1; }
rm "$tmp/cfg/settings.json"; uncopy; cp "$tmp/J.orig" "$J"; echo '{"policy":{"modes":["manual"]}}' > "$root/.claude/coordination.local.json"
# mid: last ran on claude-opus-5-5/high (no requestedModel), started with --model opus and the skip-permissions flags
mid=33333333-2222-3333-4444-555555555555 MJ=$tmp/cfg/jobs/33333333/state.json; mkdir -p "${MJ%/*}"
printf '%s\n' '{"type":"user","message":{"content":"Tidy up"}}' \
  '{"type":"assistant","effort":"high","message":{"model":"claude-opus-5-5","content":[{"type":"text","text":"hi"}]}}' > "$proj/$mid.jsonl"
jq -n --arg id "$mid" '{sessionId: $id, respawnFlags: ["-n", "m", "--dangerously-skip-permissions", "--model", "opus", "--effort", "high", "--allow-dangerously-skip-permissions"]}' > "$MJ"
# set: the skip-permissions flags give way to the mode. A mode-only copy keeps the saved --model opus (an alias, never
# the transcript's full id) and --effort, and leaves out both skip-permissions flags, which would outrank the mode
setacct cfg "$(sess "$mid" m idle 1)"; PNAME=m; paneyes "$CID" "$(ptext 'set 33333333 to mode default')"; grantf 'set 33333333 to mode default'; PNAME=
out=$(CLAUDE_CODE_SESSION_ID=$CID run --set "$mid" --mode default) && c=$(calls | grep -v ' agents ') &&
  [[ $c == *"cfg --bg --resume $mid --model opus --effort high --permission-mode default -n m Settings changed by the user: mode default. "* ]] &&
  ! grep -q -- 'skip-permissions' <<<"$c" || { echo "set: the skip-permissions flags give way to the mode: $out / ${c:-}"; exit 1; }
uncopy
# set: a stopped session's copy starts now: nothing to stop; the copy gets the change (and the override file's fields),
# the override file goes, logged as resume
setacct cfg "$(sess "$rid" rev '' null)"; calls >/dev/null; wide
echo '{"effort":"low","by":"lead","why":"","at":1}' > "$tmp/.cache/session-status/settings/$rid.json"
out=$(run --set "$rid" --mode auto) && c=$(calls | grep -v ' agents ') &&
  [ "$out" = '"rev" (22222222): mode auto, resumed as a copy cccccccc with its whole conversation (resume)' ] &&
  ! grep -q stop <<<"$c" && [ "$(grep -c -- '--bg --resume' <<<"$c")" = 1 ] &&
  [[ $c == "cfg --bg --resume $rid "*" --effort low --permission-mode auto -n rev Settings changed by "* ]] &&
  [ ! -e "$tmp/.cache/session-status/settings/$rid.json" ] && [ "$(LOG | jq -r '"\(.tier) \(.id) \(.new_id)"')" = "resume $rid $cc" ] &&
  [ ! -e "$tmp/.cache/session-status/compact-$rid" ] || { echo "set: a stopped session's copy starts now: $out / ${c:-}"; exit 1; }
uncopy; cp "$tmp/J.orig" "$J"
# a policy.* value that isn't valid says so, and refuses a lead's change (exit 5): a mistyped limit still limits
setacct cfg "$(sess "$rid" rev idle 1)"; calls >/dev/null
echo '{"policy":{"max_effort":"extreme"}}' > "$root/.claude/coordination.local.json"
rc=0; out=$(run --set "$rid" --model sonnet 2>&1) || rc=$?
[ $rc = 5 ] && grep -qxF 'warning: config policy.max_effort=extreme is not valid: using the default' <<<"$out" &&
  grep -qxF 'policy.max_effort is not valid: fix it in your personal config' <<<"$out" &&
  [ "$(tail -1 <<<"$out")" = 'needs your approval: set 22222222 to model sonnet' ] && ! calls | grep -q 'stop\|--bg' ||
  { echo "set with an invalid policy value: $rc $out"; exit 1; }
wide; calls >/dev/null
# set: no job state refuses before stopping: none, one of another session (a short-id clash), or one whose
# respawnFlags isn't a list of strings (Claude Code's file is undocumented): exit 1, nothing stopped, pointing to --how fresh
setacct cfg "$(sess "$rid" rev idle 1)"; mv "$J" "$tmp/state.keep"
printf '%s\n' '{"type":"user","permissionMode":"default","message":{"content":"x"}}' >> "$proj/$rid.jsonl"   # its mode known: only the job state is missing
for bad in none '.sessionId = "22222222-0000-0000-0000-000000000000"' '.respawnFlags = "-n rev"' '.respawnFlags = ["-n", 1]'; do
  [ "$bad" = none ] || jq "$bad" "$tmp/state.keep" > "$J"
  rc=0; out=$(run --set "$rid" --mode auto) || rc=$?
  [ $rc = 1 ] && [ "$out" = "\"rev\" (22222222) has no job state to carry its start options to a copy (Claude Code's jobs/22222222/state.json, read only): try --how fresh" ] &&
    ! calls | grep -q 'stop\|--bg' || { echo "set: no job state refuses before stopping ($bad): $rc $out"; exit 1; }
done
mv "$tmp/state.keep" "$J"
# 8. over the resume limit: exit 4, nothing stopped, naming --how fresh
xid=77777777-2222-3333-4444-555555555555
printf '%s\n' '{"type":"user","permissionMode":"default","message":{"content":"Big task"}}' \
  '{"type":"assistant","message":{"usage":{"input_tokens":2,"cache_read_input_tokens":600000,"cache_creation_input_tokens":20000},"content":[{"type":"text","text":"hi"}]}}' > "$proj/$xid.jsonl"
setacct cfg "$(sess "$xid" big idle 1)"
rc=0; out=$(run --set "$xid" --mode auto) || rc=$?
[ $rc = 4 ] && grep -qF -- '--how fresh' <<<"$out" && ! calls | grep -q 'stop\|--bg' || { echo "set over the resume limit: $rc $out"; exit 1; }
rc=0; out=$(hosted app --set "$xid" --mode auto) || rc=$?
[ $rc = 4 ] && grep -qF "the app's stop, then its start_session" <<<"$out" && ! grep -qF -- '--how fresh' <<<"$out" || { echo "set over the resume limit in the app: $rc $out"; exit 1; }
# a model whose window the context overflows is refused (4) before anything is written, stopped or taken; a [1m] model's
# window is 1M, so the same context fits there
printf '%s\n' '{"type":"user","permissionMode":"default","message":{"content":"Big task"}}' \
  '{"type":"assistant","message":{"usage":{"input_tokens":2,"cache_read_input_tokens":280000,"cache_creation_input_tokens":19998},"content":[{"type":"text","text":"hi"}]}}' > "$proj/$xid.jsonl"
rc=0; out=$(run --set "$xid" --model sonnet) || rc=$?
[ $rc = 4 ] && [ "$out" = '"big" (77777777) holds 300000 tokens of context, over sonnet'"'"'s 200000-token window: not changed' ] &&
  [ ! -e "$tmp/.cache/session-status/settings/$xid.json" ] && ! calls | grep -q 'stop\|--bg' ||
  { echo "set: a model whose window the context overflows is refused: $rc $out"; exit 1; }
rc=0; out=$(run --set "$xid" --model sonnet --dry-run) || rc=$?
[ $rc = 4 ] && grep -qF 'over sonnet'"'"'s 200000-token window' <<<"$out" || { echo "set: --dry-run runs the window check: $rc $out"; exit 1; }
out=$(run --set "$xid" --model 'sonnet[1m]') && [ "$(jq -r .model "$tmp/.cache/session-status/settings/$xid.json")" = 'sonnet[1m]' ] ||
  { echo "set: a [1m] model takes the same context: $out"; exit 1; }
rm -f "$tmp/.cache/session-status/settings/$xid.json"
# 9. a value the CLI wouldn't take, no change, a short id, an unknown one, a mode live: exit 2, nothing run
setacct cfg "$(sess "$rid" rev idle 1)"
rc=0; out=$(run --set "$rid" --effort extreme) || rc=$?; [ $rc = 2 ] || { echo "set --effort extreme: $rc $out"; exit 1; }
rc=0; out=$(run --set "$rid") || rc=$?; [ $rc = 2 ] && grep -q '^usage:' <<<"$out" || { echo "set with no change: $rc $out"; exit 1; }
rc=0; out=$(run --set 1234) || rc=$?; [ $rc = 2 ] || { echo "set 1234: $rc $out"; exit 1; }
rc=0; out=$(run --set 99999999 --mode auto) || rc=$?; [ $rc = 2 ] || { echo "set unknown id: $rc $out"; exit 1; }
rc=0; out=$(run --set "$rid" --mode auto --how live) || rc=$?; [ $rc = 2 ] || { echo "set a mode live: $rc $out"; exit 1; }
! calls | grep -q 'stop\|--bg' || { echo "set usage errors ran something"; exit 1; }
# 10. a --compact (or another --set) holds its lock: exit 3, nothing stopped, the lock left
mkdir -p "$tmp/.cache/session-status/compact-$rid"
rc=0; out=$(run --set "$rid" --mode auto) || rc=$?
[ $rc = 3 ] && grep -q 'being compacted' <<<"$out" && [ -d "$tmp/.cache/session-status/compact-$rid" ] && ! calls | grep -q 'stop\|--bg' ||
  { echo "set while locked: $rc $out"; exit 1; }
# 11. fresh: --handover with only what changes (it reads the override file itself): another model doesn't take the
# old one's effort along (opus/max here)
fid=44444444-2222-3333-4444-555555555555
printf '%s\n' '{"type":"user","message":{"content":"Work on ABC-50"}}' \
  '{"type":"assistant","requestedModel":"opus","effort":"max","message":{"model":"claude-opus-5-5","content":[{"type":"text","text":"hi"}]}}' > "$proj/$fid.jsonl"
printf -- '- Replies folder (for reports): `replies/`.\n' > "$root/CLAUDE.md"; mkdir -p "$root/replies"; echo state > "$root/replies/ABC-50.md"
setacct cfg "$(sess "$fid" ABC-50 idle 1)"; calls >/dev/null
# its --dry-run: the handover's action, checked against the policy as --handover would; nothing run
out=$(run --set "$fid" --model haiku --how fresh --dry-run -- 'Then land it.') && [ "$(tail -1 <<<"$out")" = 'action: hand over 44444444 with model haiku' ] &&
  ! calls | grep -q 'stop\|--bg' || { echo "set fresh --dry-run: $out"; exit 1; }
for a in '' --dry-run; do
  calls >/dev/null; rc=0; out=$(hosted app --set "$fid" --model haiku --how fresh $a -- 'Then land it.') || rc=$?
  [ $rc = 2 ] && [[ $out == *'the coordinator app hands sessions over'* && $out != *'action: '* ]] && ! calls | grep -q ' stop \|--bg' || { echo "set fresh $a in the app: $rc $out"; exit 1; }
done
out=$(run --set "$fid" --model haiku --how fresh -- 'Then land it.') && c=$(calls | grep -v ' agents ') &&
  grep -q '^cfg --bg --model haiku -n ABC-50 Work on ABC-50: continue from replies/ABC-50.md. Then land it.' <<<"$c" &&
  [ "$(LOG | jq -r '"\(.tier) \(.id) \(.by)"')" = "fresh $fid lead" ] || { echo "set fresh: $out / ${c:-}"; exit 1; }
# outside the policy, --handover takes the grant for its own action (hand over …); logged by pane
nogrants; PNAME=ABC-50; paneyes "$CID" "$(ptext 'hand over 44444444 with mode bypassPermissions')"; grantf 'hand over 44444444 with mode bypassPermissions'; PNAME=
out=$(CLAUDE_CODE_SESSION_ID=$CID run --set "$fid" --mode bypassPermissions --how fresh -- 'Then land it.') &&
  grep -q '^cfg --bg --permission-mode bypassPermissions .* -n ABC-50 ' <<<"$(calls)" && [ "$(LOG | jq -r '"\(.tier) \(.by)"')" = 'fresh pane' ] &&
  [ -z "$(ls -A "$gdir")" ] || { echo "set fresh with a grant: $out / $(LOG)"; exit 1; }
# Who may call --set (best effort, by the caller's cached kind): a task, chunk or review session asks its coordinator, a
# sub-coordinator its parent; the project coordinator, or no kind file, carries on. Exit 6, nothing written or called,
# --dry-run too.
WID=99999999-2222-3333-4444-555555555555 kf=$tmp/.cache/session-status/handoff-$WID.kind
setacct cfg "$(sess "$rid" rev idle 1)"; nogrants; rm -f "$tmp/.cache/session-status/settings/$rid.json"; calls >/dev/null; n=$(wc -l < "$(pof "$root")/settings.jsonl")
for k in 'task ABC-1' 'chunk ABC-1 3' 'review ABC-1' 'subcoordinator ABC-1'; do
  printf '%s - 0 0\n' "$k" > "$kf"
  want="--set is a coordinator's: a task, chunk or review session asks its coordinator"
  [ "${k%% *}" != subcoordinator ] || want="--set is the project coordinator's: report it to your parent coordinator"
  for extra in '' '--dry-run'; do
    rc=0; out=$(CLAUDE_CODE_SESSION_ID=$WID run --set "$rid" --effort low $extra) || rc=$?
    [ $rc = 6 ] && [ "$out" = "$want" ] && [ ! -e "$tmp/.cache/session-status/settings/$rid.json" ] && ! calls | grep -q 'stop\|--bg' &&
      [ "$(wc -l < "$(pof "$root")/settings.jsonl")" = "$n" ] || { echo "set from a $k session $extra: $rc $out"; exit 1; }
  done
done
rc=0; out=$(CLAUDE_CODE_SESSION_ID=$WID run --set "$rid" --clear) || rc=$?; [ $rc = 6 ] || { echo "set --clear from a sub: $rc $out"; exit 1; }
printf 'coordinator - - 0 0\n' > "$kf"
out=$(CLAUDE_CODE_SESSION_ID=$WID run --set "$rid" --effort low) && [ -e "$tmp/.cache/session-status/settings/$rid.json" ] || { echo "set from a coordinator: $out"; exit 1; }
rm -f "$kf" "$tmp/.cache/session-status/settings/$rid.json"
out=$(CLAUDE_CODE_SESSION_ID=$WID run --set "$rid" --effort low) || { echo "set with no kind file: $out"; exit 1; }
# Inside Claude Code (CLAUDECODE set) a caller with no valid session id can't be checked: exit 6 before the session is
# read, nothing written or called, for --set and for --handover with a change flag alike. In a person's own terminal
# (CLAUDECODE unset) it passes that check.
rm -f "$tmp/.cache/session-status/settings/$rid.json"; calls >/dev/null; n=$(wc -l < "$(pof "$root")/settings.jsonl")
for bad in '' 'bad id'; do
  rc=0; out=$(CLAUDECODE=1 CLAUDE_CODE_SESSION_ID=$bad run --set "$rid" --model opus) || rc=$?
  [ $rc = 6 ] && [ "$out" = "--set needs CLAUDE_CODE_SESSION_ID inside Claude Code: without it the caller can't be checked" ] &&
    [ ! -e "$tmp/.cache/session-status/settings/$rid.json" ] && [ -z "$(calls)" ] && [ "$(wc -l < "$(pof "$root")/settings.jsonl")" = "$n" ] ||
    { echo "set inside Claude Code, the session id '$bad': $rc $out"; exit 1; }
done
rc=0; out=$(CLAUDECODE=1 CLAUDE_CODE_SESSION_ID= run --handover "$fid" --model opus -- 'Then land it.') || rc=$?
[ $rc = 6 ] && [ "$out" = "--handover with --model, --effort, --mode or --escalate needs CLAUDE_CODE_SESSION_ID inside Claude Code: without it the caller can't be checked" ] &&
  [ -z "$(calls)" ] || { echo "handover --model inside Claude Code, no session id: $rc $out"; exit 1; }
rc=0; out=$(CLAUDE_CODE_SESSION_ID= run --set "$rid" --model opus) || rc=$?
[ $rc != 6 ] && ! grep -q 'needs CLAUDE_CODE_SESSION_ID' <<<"$out" || { echo "set outside Claude Code, no session id: $rc $out"; exit 1; }
rm -f "$tmp/.cache/session-status/settings/$rid.json"
# --handover's --model, --effort, --mode and --escalate are settings changes too: from a task, chunk or review
# session, of another session or itself (--self), the same check, exit 6, nothing stopped or started. A plain
# --handover --self (the context-watch hook's) isn't checked. Exit 6 is an answer, not a fault: no error line for it,
# from either flag.
setacct cfg "$(sess "$fid" ABC-50 idle 1)"; calls >/dev/null; fk=$tmp/.cache/session-status/handoff-$fid.kind
for kc in 'task ABC-1|--model opus' 'chunk ABC-1 3|--effort max' 'review ABC-1|--mode auto' 'task ABC-1|--escalate'; do
  k=${kc%|*} fl=${kc#*|}; printf '%s - 0 0\n' "$k" > "$kf"; printf '%s - 0 0\n' "$k" > "$fk"
  want="--handover with --model, --effort, --mode or --escalate is a coordinator's: a task, chunk or review session asks its coordinator"
  for who in "$WID $fid" "$fid --self"; do
    rc=0; out=$(CLAUDE_CODE_SESSION_ID=${who%% *} HANDOVER_STOP_TRIES=0 run --handover ${who#* } $fl -- 'Then land it.') || rc=$?
    [ $rc = 6 ] && [ "$out" = "$want" ] && ! calls | grep -q 'stop\|--bg' || { echo "handover ${who#* } $fl from a $k session: $rc $out"; exit 1; }
  done
done
grep -q '"n":1,"at":"--set"' "$U" && ! grep -qE '"n":6,"at":"--(set|handover)' "$U" || { echo "exit 6 telemetry: $(cat "$U" 2>&1)"; exit 1; }
printf 'task ABC-50 - 0 0\n' > "$fk"
out=$(CLAUDE_CODE_SESSION_ID=$fid HANDOVER_STOP_TRIES=0 run --handover --self -- 'Then land it.') && grep -q '^cfg --bg .*-n ABC-50 ' <<<"$(calls)" ||
  { echo "a plain handover --self from a task session: $out"; exit 1; }
# A sub-coordinator escalates its own sessions (subcoordinator.md, plans.md's handoff ready): its --handover --escalate
# isn't refused with exit 6. The lead policy still applies: over policy.max_effort it waits for the user (5), nothing
# stopped; within it, handed over one rung up.
printf 'subcoordinator ABC-1 - 0 0\n' > "$kf"; cp "$root/.claude/coordination.local.json" "$tmp/policy.keep"
echo '{"policy":{"max_effort":"high"}}' > "$root/.claude/coordination.local.json"
rc=0; out=$(CLAUDE_CODE_SESSION_ID=$WID run --handover "$fid" --model sonnet --effort high --escalate -- 'Then land it.') || rc=$?
[ $rc = 5 ] && [ "$(tail -1 <<<"$out")" = 'needs your approval: hand over 44444444 with model sonnet, effort xhigh' ] && ! calls | grep -q 'stop\|--bg' ||
  { echo "a sub-coordinator's handover --escalate over the policy: $rc $out"; exit 1; }
mv "$tmp/policy.keep" "$root/.claude/coordination.local.json"
out=$(CLAUDE_CODE_SESSION_ID=$WID run --handover "$fid" --model sonnet --effort high --escalate -- 'Then land it.') &&
  grep -q '^cfg --bg --model sonnet --effort xhigh -n ABC-50 ' <<<"$(calls)" || { echo "a sub-coordinator's handover --escalate: $out"; exit 1; }
rm -f "$kf" "$fk"; setacct cfg "$(sess "$rid" rev idle 1)"; calls >/dev/null
# A change the user made on the pane (the override's by: pane) isn't a lead's to change or clear: exit 5 with the reason
# and the approval line, the file as it was; the user's Yes for that very change goes through, and the by stays pane.
pf=$tmp/.cache/session-status/settings/$rid.json; pov='{"effort":"low","by":"pane","why":"","at":1}'
reason="the live override is the user's (set on the pane)"
echo "$pov" > "$pf"; nogrants; calls >/dev/null
rc=0; out=$(run --set "$rid" --clear) || rc=$?
[ $rc = 5 ] && [ "$(head -1 <<<"$out")" = "$reason" ] && [ "$(tail -1 <<<"$out")" = 'needs your approval: clear the live override of 22222222' ] &&
  [ "$(cat "$pf")" = "$pov" ] && ! calls | grep -q 'stop\|--bg' || { echo "set: a lead's --clear of a pane override: $rc $out"; exit 1; }
rc=0; out=$(run --set "$rid" --model sonnet) || rc=$?
[ $rc = 5 ] && [ "$(head -1 <<<"$out")" = "$reason" ] && [ "$(tail -1 <<<"$out")" = 'needs your approval: set 22222222 to model sonnet' ] &&
  [ "$(cat "$pf")" = "$pov" ] || { echo "set: a lead's change over a pane override: $rc $out"; exit 1; }
rc=0; out=$(run --set "$rid" --mode auto) || rc=$?   # a resume folds the override in too
[ $rc = 5 ] && [ "$(tail -1 <<<"$out")" = 'needs your approval: set 22222222 to mode auto' ] && [ "$(cat "$pf")" = "$pov" ] && ! calls | grep -q 'stop\|--bg' ||
  { echo "set: a lead's resume over a pane override: $rc $out"; exit 1; }
# its --dry-run (the pane's j and v) takes no grant, so it is a lead's too: exit 5, the reason, then the action last;
# outside the policy, the policy's reason first
rc=0; out=$(run --set "$rid" --down --dry-run) || rc=$?
[ $rc = 5 ] && [ "$(head -1 <<<"$out")" = "$reason" ] && [[ $(tail -1 <<<"$out") == 'action: set 22222222 to '* ]] && [ "$(grep -c . <<<"$out")" = 2 ] &&
  [ "$(cat "$pf")" = "$pov" ] && ! calls | grep -q 'stop\|--bg' || { echo "set: a --dry-run over a pane override: $rc $out"; exit 1; }
rc=0; out=$(run --set "$rid" --mode bypassPermissions --dry-run) || rc=$?
[ $rc = 5 ] && [ "$out" = "$(printf '%s\n' 'mode bypassPermissions is not in policy.modes' "$reason" 'action: set 22222222 to mode bypassPermissions')" ] ||
  { echo "set: a --dry-run outside the policy over a pane override: $rc $out"; exit 1; }
paneyes "$CID" "$(ptext 'set 22222222 to model sonnet')"; grantf 'set 22222222 to model sonnet'
out=$(CLAUDE_CODE_SESSION_ID=$CID run --set "$rid" --model sonnet) && [ "$(jq -r '"\(.model) \(.effort) \(.by)"' "$pf")" = 'sonnet low pane' ] ||
  { echo "set: a granted change over a pane override: $out / $(cat "$pf")"; exit 1; }
# A grant whose take fails (a copy of a used grant's file: the same pane row backs it, and its stamp is there) leaves the
# change a lead's, so the pane override still needs the user's Yes: a --clear exits 5 with the reason, the file left.
echo "$pov" > "$pf"; nogrants; ca='clear the live override of 22222222'
paneyes "$CID" "$(ptext "$ca")"; grantf "$ca"; cp "$gdir"/act-*.json "$tmp/grant.copy"
out=$(CLAUDE_CODE_SESSION_ID=$CID run --set "$rid" --clear) && [ ! -e "$pf" ] || { echo "set: a granted --clear of a pane override: $out"; exit 1; }
echo "$pov" > "$pf"; cp "$tmp/grant.copy" "$gdir/act-2-1.json"
rc=0; out=$(CLAUDE_CODE_SESSION_ID=$CID run --set "$rid" --clear) || rc=$?
[ $rc = 5 ] && [ "$(head -1 <<<"$out")" = "$reason" ] && [ "$(tail -1 <<<"$out")" = "needs your approval: $ca" ] && [ "$(cat "$pf")" = "$pov" ] ||
  { echo "set: a --clear of a pane override whose grant take fails: $rc $out"; exit 1; }
# a lead's own override isn't the user's: no approval
echo '{"effort":"low","by":"lead","why":"","at":1}' > "$pf"; nogrants
out=$(run --set "$rid" --clear) && [ ! -e "$pf" ] || { echo "set: a lead's clear of a lead's override: $out"; exit 1; }
# A lead never takes a session out of a mode policy.modes doesn't list (plan, dontAsk) by itself: its mode is the
# transcript's last main-thread permissionMode (a sidechain row and a tool_result row without one don't count), else
# its saved options'; one that isn't known counts as outside the policy.
echo '{"features":{"accounts":true},"policy":{"modes":["default","manual"]}}' > "$root/.claude/coordination.local.json"
setacct cfg "$(sess "$rid" rev idle 1)"; setacct .claude-work ""; nogrants; calls >/dev/null
printf '%s\n' '{"type":"user","permissionMode":"plan","message":{"content":"x"}}' \
  '{"type":"user","isSidechain":true,"permissionMode":"default","message":{"content":"side"}}' \
  '{"type":"user","timestamp":"2026-01-01T10:00:03Z","message":{"content":[{"type":"tool_result","content":"ok"}]}}' >> "$proj/$rid.jsonl"
a='set 22222222 to mode default'
for extra in '' '--dry-run'; do
  rc=0; out=$(run --set "$rid" --mode default $extra) || rc=$?
  want="needs your approval: $a"; [ -z "$extra" ] || want="action: $a"
  [ $rc = 5 ] && [ "$(tail -1 <<<"$out")" = "$want" ] && grep -qxF 'leaving mode plan for default loosens it' <<<"$out" &&
    ! calls | grep -q 'stop\|--bg' || { echo "set: a lead can't take a session out of plan $extra: $rc $out"; exit 1; }
done
rc=0; out=$(run --set "$rid" --mode default --how resume) || rc=$?
[ $rc = 5 ] && [ "$(tail -1 <<<"$out")" = "needs your approval: $a" ] || { echo "set: out of plan, resume: $rc $out"; exit 1; }
# the saved options say plan, the transcript nothing: the same
pv=66666666-2222-3333-4444-555555555555 PJ=$tmp/cfg/jobs/66666666/state.json; mkdir -p "${PJ%/*}"
printf '%s\n' '{"type":"user","message":{"content":"Tidy"}}' > "$proj/$pv.jsonl"
jq -n --arg id "$pv" '{sessionId: $id, respawnFlags: ["-n", "p", "--permission-mode", "plan"]}' > "$PJ"
setacct cfg "$(sess "$pv" p idle 1)"
rc=0; out=$(run --set "$pv" --mode default) || rc=$?
[ $rc = 5 ] && [ "$(tail -1 <<<"$out")" = 'needs your approval: set 66666666 to mode default' ] && ! calls | grep -q 'stop\|--bg' ||
  { echo "set: out of a saved plan: $rc $out"; exit 1; }
# no permissionMode and no job state (an interactive session): unknown, so it needs approval, never read as default
rm -r "${PJ%/*}"; setacct cfg "$(sess "$pv" p idle 1 interactive)"
rc=0; out=$(run --set "$pv" --mode default) || rc=$?
[ $rc = 5 ] && grep -qxF 'leaving an unknown mode for default loosens it' <<<"$out" && ! calls | grep -q 'stop\|--bg' ||
  { echo "set: an unknown current mode needs approval: $rc $out"; exit 1; }
# a mode the policy lists is the session's own to keep: tightening from it, or moving within the list, passes the dry run
printf '%s\n' '{"type":"user","permissionMode":"acceptEdits","message":{"content":"x"}}' >> "$proj/$rid.jsonl"
setacct cfg "$(sess "$rid" rev idle 1)"
echo '{"features":{"accounts":true},"policy":{"modes":["default","manual","acceptEdits"]}}' > "$root/.claude/coordination.local.json"
out=$(run --set "$rid" --mode default --dry-run) && [ "$(tail -1 <<<"$out")" = "action: $a" ] || { echo "set: out of a listed mode: $out"; exit 1; }
# Fable is checked against the target's account, not the caller's (cfg has fable here; .claude-work doesn't)
cf=$tmp/.config/session-orchestration/config.json; mkdir -p "${cf%/*}"; rm -f "$cf.bak"; [ ! -f "$cf" ] || mv "$cf" "$cf.bak"
echo '{"fable": {"accounts": ["~/cfg"]}}' > "$cf"
echo '{"features":{"accounts":true}}' > "$root/.claude/coordination.local.json"
rm -f "$tmp/.cache/session-status/settings/$rid.json"
setacct cfg ""; setacct .claude-work "$(sess "$rid" rev idle 1)"; calls >/dev/null
rc=0; out=$(run --set "$rid" --model fable) || rc=$?
[ $rc = 2 ] && grep -q '^--model fable: ' <<<"$out" && [ ! -e "$tmp/.cache/session-status/settings/$rid.json" ] || { echo "set: fable for another account's target: $rc $out"; exit 1; }
printf '%s\n' '{"type":"assistant","requestedModel":"opus","effort":"max","message":{"model":"claude-opus-5-5","content":[{"type":"text","text":"hi"}]}}' >> "$proj/$rid.jsonl"
rc=0; out=$(run --set "$rid" --up) || rc=$?
[ $rc = 2 ] && [[ $out == *'with no rung above it'* ]] && [ ! -e "$tmp/.cache/session-status/settings/$rid.json" ] || { echo "set: --up to fable for another account's target: $rc $out"; exit 1; }
setacct .claude-work ""; setacct cfg "$(sess "$rid" rev idle 1)"
out=$(run --set "$rid" --model fable) && [ "$(O | jq -r .model)" = fable ] || { echo "set: fable for the target's own account: $out"; exit 1; }
rm "$tmp/.cache/session-status/settings/$rid.json"
out=$(run --set "$rid" --up) && [ "$(O | jq -r .model)" = fable ] || { echo "set: --up to fable for the target's own account: $out"; exit 1; }
rm "$cf"; [ ! -f "$cf.bak" ] || mv "$cf.bak" "$cf"
# --up logs a usage escalate line (the model without [1m], its effort and the session's name, hashed), as handover does;
# every settings.jsonl line has ctx and idle_s
rm -f "$tmp/.cache/session-status/settings/$rid.json"
mkdir -p "$tmp/.config/session-orchestration"; echo '{"telemetry": "local"}' > "$tmp/.config/session-orchestration/config.json"
run --set "$rid" --model sonnet --effort low >/dev/null && out=$(run --set "$rid" --up) &&
  [ "$(tail -1 "$U" | jq -r '"\(.k) \(.what) \(.model) \(.effort)"')" = 'escalate task sonnet medium' ] ||
  { echo "set: --up logs a usage escalate line: $out / $(tail -1 "$U" 2>&1)"; exit 1; }
n=$(grep -c . "$U"); run --set "$rid" --effort high >/dev/null && [ "$(grep -c . "$U")" = "$n" ] || { echo "set: only --up logs escalate"; exit 1; }
# a fresh --up logs it once too (its --handover gets the rung as plain --model and --effort, so it logs none itself);
# a fresh change without --up logs none
setacct cfg "$(sess "$rid" rev idle 1),$(sess "$fid" ABC-50 idle 1)"; calls >/dev/null
echo '{"model":"sonnet","effort":"low","by":"lead","why":"","at":1}' > "$tmp/.cache/session-status/settings/$fid.json"
esc() { grep -c '"k":"escalate"' "$U" || :; }
n=$(esc); out=$(run --set "$fid" --up --how fresh -- 'Then land it.') && [ "$(esc)" = $(( n + 1 )) ] &&
  [ "$(grep '"k":"escalate"' "$U" | tail -1 | jq -r '"\(.what) \(.model) \(.effort)"')" = 'task sonnet medium' ] &&
  grep -q '^cfg --bg --model sonnet --effort medium -n ABC-50 ' <<<"$(calls)" ||
  { echo "set: a fresh --up logs one escalate line: $out / $(tail -2 "$U" 2>&1)"; exit 1; }
n=$(esc); run --set "$fid" --effort high --how fresh -- 'Then land it.' >/dev/null && [ "$(esc)" = "$n" ] ||
  { echo "set: a fresh change without --up logs no escalate line"; exit 1; }
rm -f "$tmp/.config/session-orchestration/config.json"
LOG | jq -e '(.ctx | type == "number") and (.idle_s | type == "number")' >/dev/null || { echo "set: the log line has ctx and idle_s: $(LOG)"; exit 1; }
fi

if section handover; then
accounts_claude   # and an adapter, so --init --check is configured:
printf '#!/bin/sh\nexit 2\n' > "$root/.claude/session-status-adapter"; chmod +x "$root/.claude/session-status-adapter"
# --handover: refused with no replies/KEY.md, mid-turn, or on a prompt; else stopped, and a fresh session named
# KEY-<old name> started with a brief that supersedes the old one.
hid=88888888-2222-3333-4444-555555555555 nid=aaaaaaaa-2222-3333-4444-555555555555
echo '{"type":"user","message":{"content":"Work on ABC-40"}}' > "$proj/$hid.jsonl"
printf -- '- Replies folder (for reports): `replies/`.\n' > "$root/CLAUDE.md"; mkdir -p "$root/replies"
# Accounts on: a report written to the replies folder wakes --changes (a worker on another account can't message).
echo '{"features":{"accounts":true}}' > "$root/.claude/coordination.local.json"; run --changes >/dev/null
echo brief > "$root/replies/ABC-41-c1.md"; [ "$(run --changes)" = "no changes" ] || { echo "a coordinator's brief woke --changes"; exit 1; }
echo report > "$root/replies/ABC-41.md"; echo report > "$root/replies/ABC-41-c1-report.md"; run --changes ABC-45 >/dev/null; out=$(run --changes)
# a sub's watcher (`--changes KEY`): only KEY's reports, the sub's own live session no reason to skip one
setacct cfg "$(sess "$hid" ABC-45-coordinator idle 1)"
echo report > "$root/replies/ABC-45.md"; o45=$(run --changes ABC-45); rm "$root/replies/ABC-45.md"; setacct cfg ""
grep -q '^now:   \* report written: ABC-45.md (' <<<"$o45" && ! grep -q 'ABC-41' <<<"$o45" || { echo "--changes ABC-45 reports: $o45"; exit 1; }
rm "$root/replies/ABC-41.md" "$root/replies/ABC-41-c1.md" "$root/replies/ABC-41-c1-report.md" "$root/.claude/coordination.local.json"; run --changes >/dev/null
grep -q '^now:   \* report written: ABC-41.md (' <<<"$out" && grep -q '^now:   \* report written: ABC-41-c1-report.md (' <<<"$out" ||
  { echo "a report didn't wake --changes: $out"; exit 1; }
# A report its (messaging) session wrote earlier isn't news once that session ends: only one written since the last run is.
echo '{"features":{"accounts":true}}' > "$root/.claude/coordination.local.json"; setacct cfg "$(sess "$hid" ABC-45 idle 1)"; run --changes >/dev/null
echo report > "$root/replies/ABC-45.md"; [ "$(run --changes)" = "no changes" ] && setacct cfg "" && ! run --changes | grep -q 'report written' &&
  touch "$root/replies/ABC-45.md" && grep -q '^now:   \* report written: ABC-45.md (' <<<"$(run --changes)" ||
  { echo "an old report of an ended session woke --changes"; exit 1; }
rm "$root/replies/ABC-45.md" "$root/.claude/coordination.local.json"; run --changes >/dev/null
# Logins restored: a file action whose `when` held and no longer does wakes --changes once, naming the blocked
# reports whose Blocker line is a sign-in; a peek keeps it for the committing run; the first run only records.
printf '[{"label":"Sign in","hotkey":"g","command":"gh auth login","when":"[ -f %s/signed-out ]"}]' "$tmp" > "$root/.claude/coordinator-actions.json"
printf 'ABC-42 · b · blocked\nBlocker: the gh login expired, the user signs in\n' > "$root/replies/ABC-42.md"
printf 'ABC-43 · b · blocked\nBlocker: the PR author, on the catalog index\n' > "$root/replies/ABC-43.md"
printf 'ABC-44 · blocked-x · coding\nBlocker: gh auth login\n' > "$root/replies/ABC-44.md"
touch "$tmp/signed-out"; run --changes >/dev/null; [ "$(run --changes)" = "no changes" ] && rm "$tmp/signed-out" &&
  [ "$(SESSION_STATUS_PEEK=1 run --changes)" = "$(printf 'Logins restored (no ask: tell each session blocked on it to retry its Blocker step, session-status --send-when-idle --note ID TEXT):\n  * Sign in — blocked on it: ABC-42')" ] &&
  [ "$(run --changes | head -2 | tail -1)" = "  * Sign in — blocked on it: ABC-42" ] && [ "$(run --changes)" = "no changes" ] ||
  { echo "login restored failed: $(run --changes)"; exit 1; }
# A `when` that hangs (a gh, ignoring SIGALRM) is stopped at its 10 s cap and keeps the last state.
jq -nc --arg w "[ ! -f $tmp/hung ] || exec perl -e '\$SIG{ALRM} = q(IGNORE); sleep 40; exit 1'" '[{label: "Sign in", hotkey: "g", command: "gh auth login", when: $w}]' > "$root/.claude/coordinator-actions.json"
run --changes >/dev/null; touch "$tmp/hung"; out=$(run --changes); rm "$tmp/hung"
[ "$out" = "no changes" ] || { echo "a hung when lost its state: $out"; exit 1; }
rm "$root/.claude/coordinator-actions.json" "$root/replies/ABC-4"[234].md; run --changes >/dev/null
# Weekly limit (accounts and accounts_weekly_switch on): this account ahead of pace while the other has room wakes
# --changes once, and goes quietly; --init --check (so --start) names each account's use. Pace, not a 90% cut: 92% an
# hour from its reset has room, 50% with 6.5 days to go is ahead. A reading whose window has reset is none. With the
# switch off (the default) the use is shown and nothing wakes.
echo '{"features":{"accounts":true}}' > "$root/.claude/coordination.local.json"; run --changes >/dev/null
u=$tmp/.cache/session-status/usage; mkdir -p "$u"; later=$(( $(date +%s) + 86400 ))
printf '92.5\t%s\n' "$later" > "$u/cfg"; printf '40\t%s\n' "$later" > "$u/.claude-work"
c=$(run --init --check)
[ "$(run --changes)" = "no changes" ] && grep -q '^  accounts weekly use: ~/cfg 92% ' <<<"$c" && ! grep -q 'accounts weekly limit' <<<"$c" ||
  { echo "weekly limit, switch off: $c"; exit 1; }
echo '{"features":{"accounts":true,"accounts_weekly_switch":true}}' > "$root/.claude/coordination.local.json"
out=$(run --changes); c=$(run --init --check)
grep -q '^now:   \* ~/cfg is ahead of pace on its weekly limit (resets [0-9-]* [0-9:]*), ~/.claude-work has room: hand over to a coordinator under ~/.claude-work ' <<<"$out" &&
  [ "$(run --changes)" = "no changes" ] && grep -q '^  accounts weekly use: ~/cfg 92% (resets [0-9-]* [0-9:]*), ~/.claude-work 40% (resets ' <<<"$c" &&
  grep -q '^  accounts weekly limit: ~/cfg is ahead of pace' <<<"$c" || { echo "weekly limit: $out / $c"; exit 1; }
# in the coordinator app, whose handover keeps the account, the line names no --successor; nested in it, as outside
c=$(hosted app --init --check | grep 'accounts weekly limit'); out=$(hosted nested --init --check | grep 'accounts weekly limit')
[[ $c == *"~/.claude-work has room: ask the user whether new tasks go there (start_session's account;"* && $c != *--successor* && $out == *'--successor --account ~/.claude-work;'* ]] ||
  { echo "weekly limit in the app: $c / $out"; exit 1; }
printf '92\t%s\n' "$(( $(date +%s) + 3600 ))" > "$u/cfg"; c=$(run --init --check)
[ "$(run --changes)" = "no changes" ] && ! grep -q 'accounts weekly limit' <<<"$c" || { echo "weekly limit, 92% an hour from its reset: $c"; exit 1; }
far=$(( $(date +%s) + 561600 )); printf '50\t%s\n' "$far" > "$u/cfg"; printf '10\t%s\n' "$far" > "$u/.claude-work"
out=$(run --changes); c=$(run --init --check)
grep -q '^now:   \* ~/cfg is ahead of pace on its weekly limit (resets ' <<<"$out" && grep -q '^  accounts weekly limit: ~/cfg is ahead of pace' <<<"$c" ||
  { echo "weekly limit, 50% with 6.5 days to go: $out / $c"; exit 1; }
printf '40\t1\n' > "$u/.claude-work"; c=$(run --init --check)
[ "$(run --changes)" = "no changes" ] && grep -q ', ~/.claude-work no reading$' <<<"$c" && ! grep -q 'accounts weekly limit' <<<"$c" ||
  { echo "weekly limit, a reset reading: $c"; exit 1; }
rm -r "$u" "$root/.claude/coordination.local.json"; run --changes >/dev/null
# --start: the status, the handoff file, the last handover note, the replies written since it with their first
# lines, and the config, under ## headers; the status's exit code, args passed on (the adapter here lists only the
# keys given). An old handover still marks what the last coordinator saw; with none, the last day's replies.
# Stamped current, so --start's migration (the move section's) leaves this fixture's replies/ where it is.
p=$(pof "$(cd "$root" && pwd -P)"); mkdir -p "$p"; echo "{\"layout\": $(sed -n 's/^LAYOUT=//p' "$here/../../lib.sh")}" > "$p/setup.json"
echo old > "$root/replies/ABC-48.md"; echo 'Live: none.' > "$root/replies/coordinator-handover.md"
touch -t 202601010000 "$root/replies/ABC-48.md"; sleep 1; printf 'ABC-49 · proj · done\nmore\n' > "$root/replies/ABC-49.md"
out=$(run --start ABC-12) && [ "$(grep '^## ' <<<"$out" | sed 's/ (.*//')" = "$(printf '## Handover\n## Handoff file\n## Purpose\n## Replies written since the handover\n## Coordination config\n## Status')" ] &&
  grep -q '^ABC-12 ' <<<"$out" && grep -qx '(none: the adapter gives no pending text)' <<<"$out" && [ "$(grep -cx 'Live: none.' <<<"$out")" = 1 ] &&
  [ "$(grep -A9 '^## Replies' <<<"$out" | grep -c '\.md: ')" = 1 ] && grep -qx '[0-9-]* [0-9:]*  ABC-49.md: ABC-49 · proj · done' <<<"$out" &&
  grep -A1 '^## Coordination config' <<<"$out" | grep -q '^active: ' || { echo "--start: $out"; exit 1; }
touch -t 202601010000 "$root/replies/coordinator-handover.md"; touch -t 202601020000 "$root/replies/ABC-48.md"; out=$(run --start)
grep -qx "## Replies written since the handover ($root/replies), newest first" <<<"$out" && grep -q 'ABC-49.md: ' <<<"$out" && grep -q 'ABC-48.md: ' <<<"$out" ||
  { echo "--start, an old handover: $out"; exit 1; }
# In the app the handoff text is the first prompt (start-inject.sh sets the variable): the note is named, not printed.
out=$(SS_HANDOFF_IN_PROMPT=1 run --start); ! grep -q 'Live: none' <<<"$out" && grep -A1 "^## Handover ($root/replies/coordinator-handover.md, " <<<"$out" | grep -q '^(not printed, 12 bytes: ' ||
  { echo "--start after the app's handoff: $out"; exit 1; }
# The note's file:line spots: their text under it, so the successor reads none of them.
echo 'Read ABC-49.md:1 first.' >> "$root/replies/coordinator-handover.md"; touch -t 202601010000 "$root/replies/coordinator-handover.md"; out=$(run --start)
grep -A3 '^## Handover lines' <<<"$out" | grep -qx '1: ABC-49 · proj · done' || { echo "--start, the note's spots: $out"; exit 1; }
rm "$root/replies/coordinator-handover.md"; printf '## Handoff\nx\n## Log 11-03: merged\n' >> "$root/replies/ABC-49.md"; out=$(run --start)
grep -qx "## Replies written in the last day ($root/replies), newest first" <<<"$out" && ! grep -q 'ABC-48' <<<"$out" &&
  grep -qx '[0-9-]* [0-9:]*  ABC-49.md: ABC-49 · proj · done · last section: Log 11-03: merged' <<<"$out" ||
  { echo "--start, no handover: $out"; exit 1; }
# cut by characters, not bytes (GNU cut -c counts bytes and would split the ·)
a76=$(printf 'a%.0s' $(seq 76)); printf '## %s·x\n' "$a76" >> "$root/replies/ABC-49.md"; out=$(run --start)
grep -qx "[0-9-]* [0-9:]*  ABC-49.md: ABC-49 · proj · done · last section: ${a76}·" <<<"$out" || { echo "--start, a multibyte heading: $out"; exit 1; }
# --start keeps 5 lines of Other sessions and counts the rest; the plain status lists all 7.
setacct cfg "$(for i in 1 2 3 4 5 6 7; do printf '%s,' "$(sess "c$i$i$i$i$i$i$i-2222-3333-4444-555555555555" "ABC-9$i-review" '' 1)"; done | sed 's/,$//')"
out=$(run --start); o=$(sed -n '/^Other sessions:/,/^$/p' <<<"$out")
[ "$(grep -c '^  "ABC-9' <<<"$o")" = 5 ] && grep -qxF "  (and 2 more: $here/session-status prints them all)" <<<"$o" &&
  [ "$(run | grep -c '^  "ABC-9')" = 7 ] || { echo "--start, bounded Other sessions: $out"; exit 1; }
setacct cfg ""
rm "$root/replies/ABC-48.md" "$root/replies/ABC-49.md"
# --start lists the failed sessions (ended while the background service was off) that still have an open task: the
# owner of a status row (e1), or named by key in the handoff file (e2). Not one with no open task (e3), nor one a
# later session supersedes (e4). --resume-ended resumes them one at a time, skipping one that isn't failed now or
# whose name a live session has.
e1=e1e1e1e1-2222-3333-4444-555555555555 e2=e2e2e2e2-2222-3333-4444-555555555555 e3=e3e3e3e3-2222-3333-4444-555555555555
e4=e4e4e4e4-2222-3333-4444-555555555555 e5=e5e5e5e5-2222-3333-4444-555555555555
for p in "1 60" "2 62" "3 63" "4 61"; do set -- $p; e=e$1; echo "{\"type\":\"user\",\"message\":{\"content\":\"Work on ABC-$2\"}}" > "$proj/${!e}.jsonl"; done
touch -t 202601010000 "$proj/$e4.jsonl"; echo "{\"type\":\"user\",\"message\":{\"content\":\"Work on ABC-61. Supersedes: $e4\"}}" > "$proj/$e5.jsonl"
# A later transcript naming e1's id past its first prompt (an --owner listing) doesn't supersede it; a failed session
# of a sibling folder ($root-two) isn't this project's.
e6=e6e6e6e6-2222-3333-4444-555555555555 e7=e7e7e7e7-2222-3333-4444-555555555555
printf '%s\n' '{"type":"user","message":{"content":"Look around"}}' "{\"type\":\"user\",\"message\":{\"content\":\"first: Work on ABC-60 Supersedes: $e1\"}}" > "$proj/$e6.jsonl"
failed() { printf '{"sessionId":"%s","name":"%s","cwd":"%s","kind":"background","state":"failed","pid":null}' "$1" "$2" "${3:-$root}"; }
setacct cfg "$(failed "$e1" one),$(failed "$e2" ABC-62-x),$(failed "$e3" three),$(failed "$e4" four),$(failed "$e7" ABC-62-y "$root-two")"
cp "$root/.claude/session-status-adapter" "$tmp/adapter.keep"
printf '#!/bin/sh\ncase $1 in tasks) printf "ABC-60\\t-\\t\\t\\nABC-61\\t-\\t\\t\\n" ;; pending) echo "- ABC-62: waiting on its PR; ABC-61 too" ;; *) exit 2 ;; esac\n' > "$root/.claude/session-status-adapter"
out=$(run --start)
[ "$(sed -n '/^## Ended while/,/^## /p' <<<"$out" | grep -v '^## \|^$')" = "$(printf '  "one" (e1e1e1e1) · status row ABC-60\n  "ABC-62-x" (e2e2e2e2) · handoff file (ABC-62)\nOne ask for them all, key resume-after-restart (resuming.md, After a restart); on its yes: session-status --resume-ended e1e1e1e1 e2e2e2e2')" ] ||
  { echo "--start, ended sessions: $out"; exit 1; }
setacct cfg "$(failed "$e3" three)"; [ -z "$(run --start | grep '^## Ended')" ] || { echo "--start listed an ended session with no open task row"; exit 1; }
# --start flags a handoff entry marked done (any case), over 300 characters or run onto an indented line. These pass: a
# short one, 200 Cyrillic letters (>400 bytes, <=300 characters), "not done yet", an indented line after a plain one (it ends the entry), one under a heading after them.
long=$(printf 'x%.0s' $(seq 310)); cyr=$(printf 'щ%.0s' $(seq 200))
printf '#!/bin/sh\ncase $1 in pending) printf "%%s\\n" "- 2026-12-01 ABC-63 (abc): merged. Done." "- ABC-68: merged, done" "- ABC-64: waits on you" "- ABC-70: not done yet" "- ABC-72: %s" "- ABC-65: log" "  step two" "- ABC-71: waits" "Notes:" "  detail" "- ABC-66: %s" "## Rules" "- ABC-67: Done" ;; *) exit 2 ;; esac\n' "$cyr" "$long" > "$root/.claude/session-status-adapter"
out=$(run --start)
[ "$(sed -n '/^Handoff entries past one short line/,/^$/p' <<<"$out" | grep '^  \* ')" = "$(printf '  * "ABC-63": says done\n  * "ABC-68": says done\n  * "ABC-65": 2 lines\n  * "ABC-66": 320 characters')" ] &&
  grep -qF -- "- ABC-72: $cyr" <<<"$out" &&
  grep -q '^Handoff entries past one short line (delete a finished one; ' <<<"$out" || { echo "--start, long handoff entries: $out"; exit 1; }
# (The log is under a heading with no entry above it: no entries, so nothing is flagged.)
keep=$out; printf '#!/bin/sh\ncase $1 in pending) printf "%%s\\n" "## Log" "- ABC-1: Done." ;; *) exit 2 ;; esac\n' > "$root/.claude/session-status-adapter"
out=$(run --start); grep -q 'no entry, under "Log"' <<<"$out" && ! grep -q '^Handoff entries past one short line' <<<"$out" || { echo "--start flagged a log line: $out"; exit 1; }; out=$keep
# Each entry prints once, cut at 300 characters; past 10 flagged ones, a count.
[ "$(grep -c '^- ABC-64: waits on you' <<<"$out")" = 1 ] && [ "$(grep -c 'x\{200\}' <<<"$out")" = 1 ] && [[ $out != *"${long:0:301}"* ]] || { echo "--start, an entry twice or whole: $out"; exit 1; }
printf '#!/bin/sh\ncase $1 in pending) for i in $(seq 12); do echo "- 2026-12-01 E-$i: x. Done."; done ;; *) exit 2 ;; esac\n' > "$root/.claude/session-status-adapter"
out=$(run --start); [ "$(grep -c '^  \* "E-.*": says done$' <<<"$out")" = 10 ] && grep -qx '  (and 2 more)' <<<"$out" || { echo "--start, 12 flagged entries: $out"; exit 1; }
# With pending.file set, the fix names --pending-done.
echo '{"pending": {"file": "pend.md"}}' > "$root/.claude/coordination.local.json"; : > "$root/pend.md"
grep -q '^Handoff entries past one short line (archive a finished one: session-status --pending-done LABEL -- REASON; ' <<<"$(run --start)" ||
  { echo "--start, long handoff entries with pending.file: $(run --start)"; exit 1; }
rm "$root/.claude/coordination.local.json" "$root/pend.md"
# --start prints cheap sections and the last saved rows before a slow sweep finishes, and reports cold-scan progress (issue 774).
e=$tmp/.cache/session-status/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$root")
mkdir -p "${e%/*}"; echo 'ABC-99    Open           no-wt | sess:— | Saved task' > "$e.rows"
echo 'Carry on.' > "$root/replies/coordinator-handover.md"
rm -f "$tmp/start.go"
printf '#!/bin/sh\ncase $1 in tasks) n=0; while [ ! -e "%s/start.go" ] && [ "$n" -lt 150 ]; do sleep 0.1; n=$((n+1)); done; printf "ABC-12\\tOpen\\tFresh\\t\\n" ;; pending) echo "- ABC-12: waits" ;; *) exit 2 ;; esac\n' "$tmp" > "$root/.claude/session-status-adapter"
run --start > "$tmp/start.live" 2>&1 & spid=$!
for _ in $(seq 1 100); do grep -q '^## Status$' "$tmp/start.live" 2>/dev/null && break; sleep 0.1; done
mid=$(cat "$tmp/start.live"); still=0; kill -0 "$spid" 2>/dev/null && still=1
: > "$tmp/start.go"
wait "$spid"; fin=$(cat "$tmp/start.live")
[ "$still" = 1 ] && grep -q '^## Handover (' <<<"$mid" && grep -q 'Carry on\.' <<<"$mid" && grep -q '^## Handoff file$' <<<"$mid" &&
  grep -q '^## Saved status (as of ' <<<"$mid" && grep -q '^ABC-99 ' <<<"$mid" && ! grep -q '^ABC-12 ' <<<"$mid" &&
  grep -q '^ABC-12 ' <<<"$fin" || { echo "--start streaming before sweep (still=$still): $mid"; exit 1; }
rm -f "$root/replies/coordinator-handover.md" "$tmp/start.live" "$tmp/start.go"
# Cold transcript scan prints scanning N/M to stderr; warm rerun and SESSION_STATUS_PROGRESS=0 print none.
for i in 1 2 3 4 5 6 7 8 9; do echo "{\"type\":\"user\",\"message\":{\"content\":\"Work on ABC-8$i\"}}" > "$proj/aa00000$i-1111-2222-3333-444444444444.jsonl"; done
rm -rf "$e.scan"
printf '#!/bin/sh\ncase $1 in tasks) printf "ABC-12\\tOpen\\tFresh\\t\\n" ;; *) exit 2 ;; esac\n' > "$root/.claude/session-status-adapter"
SESSION_STATUS_PROGRESS=0 SESSION_STATUS_PROGRESS_S=0 run --start >/dev/null 2>"$tmp/prog0"
rm -rf "$e.scan"
SESSION_STATUS_PROGRESS_S=0 run --start >/dev/null 2>"$tmp/prog1"
SESSION_STATUS_PROGRESS_S=0 run --start >/dev/null 2>"$tmp/prog2"
! grep -q '^scanning ' "$tmp/prog0" && grep -qE '^scanning 8/[0-9]+$' "$tmp/prog1" && ! grep -q '^scanning ' "$tmp/prog2" ||
  { echo "--start scan progress: off=$(cat "$tmp/prog0") cold=$(cat "$tmp/prog1") warm=$(cat "$tmp/prog2")"; exit 1; }
rm -f "$proj"/aa00000[1-9]-1111-2222-3333-444444444444.jsonl "$tmp/prog0" "$tmp/prog1" "$tmp/prog2"
mv "$tmp/adapter.keep" "$root/.claude/session-status-adapter"
# e2's name is taken by a copy resumed by hand that has retired since (no process): still a duplicate.
setacct cfg "$(failed "$e1" one),$(failed "$e2" ABC-62-x),$(sess "$e5" ABC-62-x '' null),$(sess "$e3" three idle 1)"; calls >/dev/null
# (e1 is cold and over 100K: this resume goes on with its own work, so it isn't refused as new work is)
echo '{"type":"assistant","message":{"usage":{"input_tokens":150000}}}' >> "$proj/$e1.jsonl"
out=$(SESSION_STATUS_FRESH_IDLE_S=-1 run --resume-ended --pause 0 "${e1:0:8}" "${e2:0:8}" "${e3:0:8}" ffffffff) && rc=0 || rc=$?
[ "$rc" = 2 ] && [ "$(calls | grep -v ' agents ')" = "cfg --bg --resume $e1 $(sed -n 's/^  text=.\(The background service stopped.*\).$/\1/p' "$here/swarm")" ] &&
  grep -q '^woke "one" (e1e1e1e1, was failed)' <<<"$out" && grep -qx '"ABC-62-x" (e2e2e2e2): another session has that name or supersedes it: not resumed' <<<"$out" &&
  grep -qx '"three" (e3e3e3e3) is blocked now, not ended: not resumed' <<<"$out" && grep -qx 'ffffffff: not listed in any account: not resumed' <<<"$out" ||
  { echo "--resume-ended: $rc $out"; exit 1; }
# A coordinator's predecessor (NAME-prev-K) whose NAME this project has: not resumed; another folder's NAME: resumed.
setacct cfg "$(failed "$e1" c-prev-1),$(sess "$e3" c idle 1)"; calls >/dev/null
out=$(run --resume-ended --pause 0 "${e1:0:8}") || :
grep -qx '"c-prev-1" (e1e1e1e1): another session has that name or supersedes it: not resumed' <<<"$out" &&
  ! calls | grep -q -- '--bg' || { echo "--resume-ended resumed a predecessor whose NAME lives: $out"; exit 1; }
setacct cfg "$(failed "$e1" c-prev-1),$(sess "$e3" c idle 1 | sed "s|\"cwd\":\"$root\"|\"cwd\":\"$root-two\"|")"
run --resume-ended --pause 0 "${e1:0:8}" | grep -q '^woke "c-prev-1"' && calls >/dev/null || { echo "--resume-ended skipped for another project's NAME"; exit 1; }
[ "$(run --resume-ended --pause x "${e1:0:8}"; echo $?)" = "$(printf 'usage: session-status --resume-ended [--pause SECS] ID… (ID: 8+ characters)\n2')" ] || { echo "--resume-ended usage"; exit 1; }
rm "$proj/$e1.jsonl" "$proj/$e2.jsonl" "$proj/$e3.jsonl" "$proj/$e4.jsonl" "$proj/$e5.jsonl" "$proj/$e6.jsonl"
setacct cfg "$(sess "$hid" "fix it" idle 1)"; calls >/dev/null
out=$(run --handover "$hid" -- 'Do X.') && rc=0 || rc=$?
[ "$rc" = 2 ] && [ "$out" = 'no replies/ABC-40.md: ask "fix it" for a status report first, or write one' ] && ! calls | grep -q 'stop\|--bg' ||
  { echo "handover without a report failed: $out"; exit 1; }
echo report > "$root/replies/ABC-40.md"
for st in busy waiting; do setacct cfg "$(sess "$hid" "fix it" $st 1)"
  out=$(run --handover "$hid" 'Do X.') && rc=0 || rc=$?
  [ "$rc" = 3 ] && grep -q "$( [ $st = busy ] && echo mid-turn || echo 'waiting on a prompt')" <<<"$out" && ! calls | grep -q 'stop\|--bg' ||
    { echo "handover $st not refused: $out"; exit 1; }; done
# Busy with state done: mid-turn while its transcript was written in the last minute, or its last message didn't
# end the turn (a long tool call); a stale flag once both are past (the other account's handover below).
touch "$proj/$hid.jsonl"   # fresh whatever the suite's pace: on a loaded machine it was over a minute old by here
setacct cfg "$(sess "$hid" "fix it" busy 1 | sed 's/"state":"blocked"/"state":"done"/')"
touch "$proj/$hid.jsonl"  # fresh now: the suite since line 471 can take over a minute on a loaded machine
out=$(run --handover "$hid" 'Do X.') && rc=0 || rc=$?
[ "$rc" = 3 ] && grep -q mid-turn <<<"$out" || { echo "busy, done, fresh transcript not refused: $out"; exit 1; }
echo '{"type":"assistant","message":{"stop_reason":"tool_use"}}' >> "$proj/$hid.jsonl"
touch -t 202001010000 "$proj/$hid.jsonl"; out=$(run --handover "$hid" 'Do X.') && rc=0 || rc=$?
[ "$rc" = 3 ] && grep -q mid-turn <<<"$out" && ! calls | grep -q 'stop\|--bg' || { echo "busy, done, a turn not ended not refused: $out"; exit 1; }
# A last message that ended the turn: handed over at once, though a /rename's reminder or a message wrote there since.
printf '%s\n' '{"type":"user","message":{"content":"x"}}' '{"type":"assistant","message":{"stop_reason":"end_turn"}}' \
  '{"type":"system","subtype":"local_command"}' '{"type":"user","isMeta":true,"message":{"content":"renamed"}}' '{"type":"queue-operation"}' >> "$proj/$hid.jsonl"
# (Its newest report kept off a plan, ABC-40-report.md, is the one continued from.)
touch -t 202001010000 "$root/replies/ABC-40.md"; echo report > "$root/replies/ABC-40-report.md"
# (Its held list, --send-when-idle --hold, goes to the successor.)
mkdir -p "$root/replies/held"; printf '\n## 1 · unread · 12-17 03:00 · from x · held\nNote\n' > "$root/replies/held/88888888.md"
[ "$(run --handover "${hid:0:8}" -- 'Do X.')" = 'handed ABC-40 over: "fix it" (88888888) stopped, superseded by "ABC-40-fix-it" (abcdef12)' ] &&
  [ ! -e "$root/replies/held/88888888.md" ] && grep -q '^Note$' "$root/replies/held/abcdef12.md" && rm -r "$root/replies/held" &&
  [ "$(calls | grep -v ' agents ')" = "$(printf 'cfg stop 88888888\ncfg --bg -n ABC-40-fix-it Work on ABC-40: continue from replies/ABC-40-report.md. Do X. Supersedes: %s (transcript %s; read only the parts you need, never whole).' "$hid" "$proj/$hid.jsonl")" ] ||
  { echo "handover failed"; calls; exit 1; }
rm "$root/replies/ABC-40-report.md"
# bypassPermissions waits for the user's grant: exit 5, nothing stopped or started, how to queue the ask, the action
# last; with the grant its Yes wrote, the successor starts in that mode (one --permission-mode), the grant used up
a='hand over 88888888 with mode bypassPermissions'; calls >/dev/null
out=$(CLAUDE_CODE_SESSION_ID=$CID run --handover "$hid" --mode bypassPermissions -- 'Do X.') && rc=0 || rc=$?
[ "$rc" = 5 ] && [ "$(tail -1 <<<"$out")" = "needs your approval: $a" ] &&
  [ "$(tail -2 <<<"$out" | head -1)" = "queue it: ask_approval with key settings-88888888, action \"$a\" and session $CID; on the user's Yes, run this --handover again" ] &&
  ! calls | grep -q 'stop\|--bg' || { echo "handover: bypassPermissions waits for a grant: $rc $out"; exit 1; }
nogrants; PNAME='fix it'; paneyes "$CID" "$(ptext "$a")"; grantf "$a"; PNAME=
out=$(CLAUDE_CODE_SESSION_ID=$CID run --handover "$hid" --mode bypassPermissions -- 'Do X.') && c=$(calls) &&
  [ "$(grep -o -- '--permission-mode' <<<"$c" | wc -l | tr -d ' ')" = 1 ] && grep -qF -- '--permission-mode bypassPermissions' <<<"$c" &&
  [ -z "$(ls -A "$gdir")" ] && [ -n "$(ls -A "$udir")" ] || { echo "handover: bypassPermissions with a grant: $out / ${c:-}"; exit 1; }
rm -rf "$gdir" "$udir" "$proj/$CID.jsonl"
# One under the other account is stopped there, and its successor starts under this one (that one may be at its
# weekly limit, and only this account's sessions can message the coordinator).
oid=bbbbbbbb-2222-3333-4444-555555555555
printf '%s\n' '{"type":"user","message":{"content":"Work on ABC-43"}}' '{"type":"assistant","message":{"stop_reason":"stop_sequence"}}' > "$proj/$oid.jsonl"
touch -t 202001010000 "$proj/$oid.jsonl"; echo report > "$root/replies/ABC-43.md"
echo '{"features":{"accounts":true}}' > "$root/.claude/coordination.local.json"
setacct cfg ""; setacct .claude-work "$(sess "$oid" "ABC-43-x" busy 1 | sed 's/"state":"blocked"/"state":"done"/')"; calls >/dev/null
out=$(run --handover "$oid" -- 'Do Y.') && [ "$(calls | grep -v ' agents ' | cut -d' ' -f1-4)" = "$(printf '.claude-work stop bbbbbbbb\ncfg --bg -n ABC-43-x')" ] ||
  { echo "handover from the other account: $out"; calls; exit 1; }
# Unless this account is ahead of pace on its weekly limit, the old one's isn't and accounts_weekly_switch is on:
# the successor stays there. With the switch off it still starts here; at 92% an hour from its reset, too.
oid2=cccccccc-2222-3333-4444-555555555555; u=$tmp/.cache/session-status/usage; mkdir -p "$u"; later=$(( $(date +%s) + 86400 ))
printf '95\t%s\n' "$later" > "$u/cfg"; printf '40\t%s\n' "$later" > "$u/.claude-work"
echo '{"type":"user","message":{"content":"Work on ABC-44"}}' > "$proj/$oid2.jsonl"; echo report > "$root/replies/ABC-44.md"
setacct .claude-work "$(sess "$oid2" "ABC-44-x" idle 1)"; calls >/dev/null
out=$(run --handover "$oid2" -- 'Do Z.') && [ "$(calls | grep -v ' agents ' | cut -d' ' -f1-4)" = "$(printf '.claude-work stop cccccccc\ncfg --bg -n ABC-44-x')" ] ||
  { echo "handover, this account full, switch off: $out"; calls; exit 1; }
echo '{"features":{"accounts":true,"accounts_weekly_switch":true}}' > "$root/.claude/coordination.local.json"
echo '{"type":"user","message":{"content":"Work on ABC-44"}}' > "$proj/$oid2.jsonl"
setacct cfg ""; setacct .claude-work "$(sess "$oid2" "ABC-44-x" idle 1)"; calls >/dev/null
out=$(run --handover "$oid2" -- 'Do Z.') && [ "$(calls | grep -v ' agents ' | cut -d' ' -f1-4)" = "$(printf '.claude-work stop cccccccc\n.claude-work --bg -n ABC-44-x')" ] ||
  { echo "handover, this account full: $out"; calls; exit 1; }
printf '92\t%s\n' "$(( $(date +%s) + 3600 ))" > "$u/cfg"; echo '{"type":"user","message":{"content":"Work on ABC-44"}}' > "$proj/$oid2.jsonl"
setacct cfg ""; setacct .claude-work "$(sess "$oid2" "ABC-44-x" idle 1)"; calls >/dev/null
out=$(run --handover "$oid2" -- 'Do Z.') && [ "$(calls | grep -v ' agents ' | cut -d' ' -f1-4)" = "$(printf '.claude-work stop cccccccc\ncfg --bg -n ABC-44-x')" ] ||
  { echo "handover, this account 92% an hour from its reset: $out"; calls; exit 1; }
rm -r "$u" "$proj/$oid2.jsonl" "$root/replies/ABC-44.md"
setacct .claude-work ""; rm "$proj/$oid.jsonl" "$root/replies/ABC-43.md" "$root/.claude/coordination.local.json"
# The new session owns ABC-40, even after the old one is resumed (its transcript newest); the old one shows under
# Other sessions as superseded, not as a leftover or an owner.
echo '{"type":"user","message":{"content":"Work on ABC-40: continue from replies/ABC-40.md. Do X. Supersedes: '"$hid"' (transcript x)"}}' > "$proj/$nid.jsonl"
sleep 1; touch "$proj/$hid.jsonl"
setacct cfg "$(sess "$hid" "fix it" idle 1)"
run ABC-40 | grep -q 'sess:aaaaaaaa closed' && run | grep -q '^  "fix it" idle 0m · superseded by aaaaaaaa (claude attach 88888888)$' ||
  { echo "superseded mapping failed"; run; exit 1; }
# A retry is refused: it would start a second successor. A successor that ran a status command still supersedes.
out=$(run --handover "$hid" 'Do X.') && rc=0 || rc=$?
[ "$rc" = 2 ] && grep -q 'superseded by aaaaaaaa already' <<<"$out" && ! calls | grep -q 'stop\|--bg' || { echo "handover retry not refused: $out"; exit 1; }
echo '{"type":"assistant","input":{"command":"session-status ABC-40"}}' >> "$proj/$nid.jsonl"
run | grep -q '· superseded by aaaaaaaa' || { echo "successor running a status command lost the superseded mark"; run; exit 1; }
# A task with no key: refused without replies/NAME.md, else NAME stands for the key and the successor keeps the name.
qid=77777777-2222-3333-4444-555555555555
echo '{"type":"user","message":{"content":"Tidy the plugin docs"}}' > "$proj/$qid.jsonl"
setacct cfg "$(sess "$qid" "plugin-docs" idle 1)"; calls >/dev/null
out=$(run --handover "$qid" 'Do X.') && rc=0 || rc=$?
[ "$rc" = 2 ] && grep -q 'names no task key .* replies has no plugin-docs.md' <<<"$out" || { echo "keyless handover not refused: $out"; exit 1; }
echo report > "$root/replies/plugin-docs.md"
out=$(run --handover "$qid" 'Do X.') && rc=0 || rc=$?
[ "$rc" = 0 ] && calls | grep -q -- '--bg -n plugin-docs Work on plugin-docs: continue from replies/plugin-docs.md. Do X.' ||
  { echo "keyless handover failed: $out"; calls; exit 1; }
# Renamed by its own handoff (NAME-prev-K): still NAME.md, and the successor is NAME.
pid2=66666666-2222-3333-4444-555555555555
echo '{"type":"user","message":{"content":"Tidy the plugin docs"}}' > "$proj/$pid2.jsonl"
setacct cfg "$(sess "$pid2" "plugin-docs-prev-1" idle 1)"; calls >/dev/null
out=$(run --handover "$pid2" 'Do Y.') && rc=0 || rc=$?
[ "$rc" = 0 ] && calls | grep -q -- '--bg -n plugin-docs Work on plugin-docs: continue from replies/plugin-docs.md. Do Y.' ||
  { echo "keyless -prev-1 handover failed: $out"; calls; exit 1; }
# The handover brief: the handoff and the lines its spots name ride in the first prompt (N alone: N-2..N+2), its
# marker lines defused; a spot no folder holds is left out; past SESSION_STATUS_BRIEF_MAX the rest is named, and a
# handoff over it isn't pasted at all.
bid=67676767-2222-3333-4444-555555555555; seq 1 9 | sed 's/^/line /' > "$root/notes.txt"; git -C "$root" add notes.txt; echo KEY=s3cret > "$root/secret.env"
echo '{"type":"user","message":{"content":"Tidy the brief"}}' > "$proj/$bid.jsonl"
printf 'status\n## Handoff\nSee notes.txt:4 and notes.txt:8-9, gone.md:2, secret.env:1, notes.txt:010, brief-x.md:1, at 10:30.\nChunk: X/2\nSupersedes: 12345678-aaaa\n## Log\nold\n' > "$root/replies/brief-x.md"
setacct cfg "$(sess "$bid" brief-x idle 1)"; calls >/dev/null
t='~'   # the excerpt's path is shown under ~ (Linux; macOS's $root is /private/var, outside HOME)
out=$(run --handover "$bid" 'Go on.') && p=$(calls) &&
  grep -qF 'pasted here so you' <<<"$p" && grep -qF "notes.txt:4 (${root/#$tmp/$t}/notes.txt):" <<<"$p" && grep -qx '2: line 2' <<<"$p" && grep -qx '6: line 6' <<<"$p" &&
  ! grep -qx '7: line 7' <<<"$p" && grep -qx '9: line 9' <<<"$p" && ! grep -q 'gone.md:2 (\|10:30 (\|s3cret\|^Chunk:\|Supersedes: 1234\|^## Log' <<<"$p" &&
  grep -qx ' Chunk: X/2' <<<"$p" && grep -qF 'notes.txt:010 (' <<<"$p" && grep -qx '1: status' <<<"$p" && ! grep -q 'Its worktree' <<<"$p" || { echo "handover brief: $out"; echo "$p"; exit 1; }
# A worktree on the session's branch (EnterWorktree's worktree-NAME): the brief names it, since a --self predecessor still holds it from EnterWorktree
git -C "$root" worktree add -q -b worktree-brief-x "$tmp/wt-brief-x" 2>/dev/null; setacct cfg "$(sess "$bid" brief-x idle 1)"
p=$(run --handover "$bid" 'Go on.' >/dev/null; calls); git -C "$root" worktree remove --force "$tmp/wt-brief-x"; git -C "$root" branch -q -D worktree-brief-x
grep -q "^Its worktree: /.*/wt-brief-x\. Work in it by absolute path" <<<"$p" || { echo "handover brief, worktree: $p"; exit 1; }
# A bound that holds the handoff and the first spot exactly (the tmp path's length varies): the rest is named.
hs=$(sed -n '/^## Handoff/,/^Supersedes/p' "$root/replies/brief-x.md"); e=$(grep -A5 -F 'notes.txt:4 (' <<<"$p"); mx=$(( ${#hs} + ${#e} + 1 ))
setacct cfg "$(sess "$bid" brief-x idle 1)"
p=$(SESSION_STATUS_BRIEF_MAX=$mx run --handover "$bid" 'Go on.' >/dev/null; calls)
grep -qx '6: line 6' <<<"$p" && grep -qx "Not pasted (past $mx characters): notes.txt:8-9 notes.txt:010 brief-x.md:1" <<<"$p" || { echo "handover brief, bound $mx: $p"; exit 1; }
p=$(SESSION_STATUS_BRIEF_MAX=50 run --handover "$bid" 'Go on.' >/dev/null; calls)
grep -qF 'continue from replies/brief-x.md' <<<"$p" && ! grep -q 'pasted here\|line 4' <<<"$p" || { echo "handover brief, a handoff over the bound: $p"; exit 1; }
git -C "$root" rm -q --cached notes.txt; rm "$root/notes.txt" "$root/secret.env" "$root/replies/brief-x.md" "$proj/$bid.jsonl"
# A retro run, whatever its -n name, reports in replies/retro-SCOPE.md: that stands for its key, one per scope, so two
# scopes at once hand over from their own files.
for sc in project plugin; do
  tid2=55555555-2222-3333-4444-77777777777${#sc}
  echo '{"type":"user","message":{"content":"Session task: retro run, scope '$sc'. Use the retro skill."}}' > "$proj/$tid2.jsonl"
  setacct cfg "$(sess "$tid2" "retro-$sc-2026-01-05" idle 1)"; calls >/dev/null; echo report > "$root/replies/retro-$sc.md"
  out=$(run --handover "$tid2" 'Do Z.') && rc=0 || rc=$?
  c=$(calls); [ "$rc" = 0 ] && grep -q -- "--bg -n retro-$sc-2026-01-05 Work on retro-$sc: continue from replies/retro-$sc.md. Do Z." <<<"$c" &&
    grep -qx "Session task: retro-$sc" <<<"$c" || { echo "retro $sc handover failed: $out"; echo "$c"; exit 1; }
done
# A retro-…-followups task isn't a retro run: no NAME.md, so not handed over from retro.md.
tid3=55555555-2222-3333-4444-555555555556
echo '{"type":"user","message":{"content":"Fix the retro followups."}}' > "$proj/$tid3.jsonl"
setacct cfg "$(sess "$tid3" "retro-project-3-followups" idle 1)"; calls >/dev/null
out=$(run --handover "$tid3" 'Do Z.') && rc=0 || rc=$?
[ "$rc" = 2 ] && [[ $out == *"has no retro-project-3-followups.md"* ]] || { echo "followups handover not refused: $rc $out"; calls; exit 1; }
rm -f "$proj/$tid3.jsonl"
# The old session ran a status command itself (a worker checking its PR): its key still comes from its first
# prompt. A name starting with the key in another case is kept; an account defaulting to plan gets
# --permission-mode default.
gid=bbbbbbbb-2222-3333-4444-555555555555
printf '%s\n' '{"type":"user","message":{"content":"Work on ABC-41"}}' '{"type":"assistant","input":{"command":"session-status ABC-41"}}' > "$proj/$gid.jsonl"
echo report > "$root/replies/ABC-41.md"; echo '{"permissions":{"defaultMode":"plan"}}' > "$tmp/cfg/settings.json"
setacct cfg "$(sess "$gid" "abc-41 thing" idle 1)"; calls >/dev/null
out=$(run --handover "$gid" 'Go on'); grep -q 'superseded by "abc-41 thing" (abcdef12)' <<<"$out" &&
  calls | grep -qF "cfg --bg --permission-mode default -n abc-41 thing Work on ABC-41: continue from replies/ABC-41.md. Go on. Supersedes: $gid" ||
  { echo "handover of a status-running worker failed"; calls; exit 1; }
rm "$tmp/cfg/settings.json"
# A sub-coordinator hands over from its KEY-coordinator.md (KEY.md is its plan), keeps its name and stays a sub.
sbid=b5b5b5b5-2222-3333-4444-555555555555
printf '%s\n' '{"type":"user","message":{"content":"Coordinate ABC-45: run the plan"}}' '{"type":"assistant","input":{"command":"session-status --watch ABC-45"}}' > "$proj/$sbid.jsonl"
echo plan > "$root/replies/ABC-45.md"; setacct cfg "$(sess "$sbid" ABC-45-coordinator idle 1)"; calls >/dev/null
out=$(run --handover "$sbid" 'Go on') && rc=0 || rc=$?
[ "$rc" = 2 ] && [ "$out" = 'no replies/ABC-45-coordinator.md: ask "ABC-45-coordinator" for a status report first, or write one' ] ||
  { echo "sub-coordinator handover without its report: $rc $out"; exit 1; }
echo report > "$root/replies/ABC-45-coordinator.md"
out=$(run --handover "$sbid" 'Go on'); grep -q 'superseded by "ABC-45-coordinator" (abcdef12)' <<<"$out" &&
  calls | grep -qF "cfg --bg -n ABC-45-coordinator Coordinate ABC-45: continue from replies/ABC-45-coordinator.md. Go on. Supersedes: $sbid" ||
  { echo "sub-coordinator handover: $out"; calls; exit 1; }
rm "$proj/$sbid.jsonl"
# A chunk session: no KEY.md needed; --model/--effort and the four chunk lines reach `claude --bg`, named KEY-cN.
kid=dddddddd-2222-3333-4444-555555555555
jq -nc '{type: "user", message: {content: "Session task: PROJ-9\nChunk: PROJ-9/3b\nRead the brief."}}' > "$proj/$kid.jsonl"
setacct cfg "$(sess "$kid" "PROJ-9-c3b" idle 1)"; calls >/dev/null
out=$(run --handover "$kid" -- 'x') && rc=0 || rc=$?
[ "$rc" = 2 ] && [[ $out == *'no `## c3b: handoff` in replies/PROJ-9-build.md'* ]] && [ -z "$(calls | grep -v ' agents ')" ] ||
  { echo "chunk handover without its handoff not refused: $rc $out"; exit 1; }
printf '## c3b: handoff\nstate\n' > "$root/replies/PROJ-9-build.md"
# It kept its name (no -prev-K rename): started anyway, with a line saying so.
[ "$(run --handover "$kid" --model opus --effort high -- 'Then land it.')" = 'handed PROJ-9 c3b over: "PROJ-9-c3b" (dddddddd) stopped, superseded by "PROJ-9-c3b" (abcdef12)
"PROJ-9-c3b" (old) wasn'"'"'t renamed: two sessions share PROJ-9-c3b until it is' ] &&
  [ "$(calls | grep -v ' agents ')" = "$(printf 'cfg stop dddddddd\ncfg --bg --model opus --effort high -n PROJ-9-c3b Session task: PROJ-9\nChunk: PROJ-9/3b\nSupersedes: %s\nContinue from the last "## c3b: handoff" in %s/replies/PROJ-9-build.md, then follow %s/replies/PROJ-9-c3b.md.\nThen land it.\n\nIts handoff, pasted here so you needn'"'"'t read it (the file has the rest):\n## c3b: handoff\nstate' "$kid" "$root" "$root")" ] ||
  { echo "chunk handover failed"; calls; exit 1; }
for bad in '--model fable' '--model claude-fable-5-1' '--effort ultra' '--model'; do
  out=$(run --handover "$kid" $bad -- 'x') && rc=0 || rc=$?
  [ "$rc" = 2 ] && ! calls | grep -q 'stop\|--bg' || { echo "handover $bad not refused: $out"; exit 1; }; done
# The override file of the old id (skills/orchestrating-sessions/set.sh) stands in for flags left out; it goes after success.
ovd=$tmp/.cache/session-status/settings; mkdir -p "$ovd"; echo '{"model":"sonnet","effort":"low","by":"lead","why":"x","at":1}' > "$ovd/$kid.json"
calls >/dev/null; run --handover "$kid" -- 'x' >/dev/null; c=$(calls)
grep -q '^cfg --bg --model sonnet --effort low -n PROJ-9-c3b ' <<<"$c" && [ ! -e "$ovd/$kid.json" ] || { echo "handover ignored the override file: $c"; exit 1; }
# --mode: one --permission-mode on the line, though the account's settings default to plan.
echo '{"permissions":{"defaultMode":"plan"}}' > "$tmp/cfg/settings.json"
echo '{"policy":{"modes":["default","manual","acceptEdits","auto"]}}' > "$root/.claude/coordination.local.json"   # a lead may loosen to acceptEdits
KJ=$tmp/cfg/jobs/dddddddd/state.json; mkdir -p "${KJ%/*}"   # its mode known (default): a lead's loosening is checked from it
jq -n --arg id "$kid" '{sessionId: $id, respawnFlags: ["--permission-mode", "default"]}' > "$KJ"
calls >/dev/null; run --handover "$kid" --mode acceptEdits -- 'x' >/dev/null; c=$(calls)
[ "$(grep -o -- '--permission-mode' <<<"$c" | wc -l | tr -d ' ')" = 1 ] && grep -qF -- '--permission-mode acceptEdits' <<<"$c" || { echo "handover --mode: $c"; exit 1; }
rm "$root/.claude/coordination.local.json" "$KJ"
calls >/dev/null; run --handover "$kid" -- 'x' >/dev/null; c=$(calls)
grep -qF -- '--permission-mode default' <<<"$c" || { echo "handover kept no plan-default override: $c"; exit 1; }
rm "$tmp/cfg/settings.json"
out=$(run --handover "$kid" --mode yolo -- 'x') && rc=0 || rc=$?
[ "$rc" = 2 ] && ! calls | grep -q 'stop\|--bg' || { echo "handover --mode yolo not refused: $rc $out"; exit 1; }
# A handover carries the session's own mode where lib.sh mode_carries passes it: with no --mode the successor starts in
# it (its saved options' here, hp's transcript having no permissionMode), unchecked; a lead's --mode default out of plan
# needs the user's Yes.
hp=87878787-2222-3333-4444-555555555555 HJ=$tmp/cfg/jobs/87878787/state.json; mkdir -p "${HJ%/*}"
echo '{"type":"user","message":{"content":"Work on ABC-40"}}' > "$proj/$hp.jsonl"   # as hid's was, not superseded
jq -n --arg id "$hp" '{sessionId: $id, respawnFlags: ["-n", "fix it", "--permission-mode", "plan"]}' > "$HJ"
setacct cfg "$(sess "$hp" "fix it" idle 1)"; calls >/dev/null
out=$(run --handover "$hp" -- 'x') && c=$(calls) &&
  [ "$(grep -o -- '--permission-mode' <<<"$c" | wc -l | tr -d ' ')" = 1 ] && grep -qF -- 'cfg --bg --permission-mode plan -n ABC-40-fix-it ' <<<"$c" ||
  { echo "handover: a session in plan hands over to one started in plan: $out / ${c:-}"; exit 1; }
# the transcript's last main-thread permissionMode (a user row or a permission-mode row; a tool_result row has none, a
# sidechain row doesn't count) comes before the saved options. acceptEdits carries only while policy.modes lists it;
# outside it the successor starts in the account's default, and a line before the success line says so.
cp "$proj/$hp.jsonl" "$tmp/hp.jsonl"
printf '%s\n' '{"type":"user","permissionMode":"acceptEdits","message":{"content":"x"}}' \
  '{"type":"user","isSidechain":true,"permissionMode":"auto","message":{"content":"side"}}' \
  '{"type":"user","timestamp":"2026-01-01T10:00:03Z","message":{"content":[{"type":"tool_result","content":"ok"}]}}' >> "$proj/$hp.jsonl"
echo '{"policy":{"modes":["default","manual","acceptEdits"]}}' > "$root/.claude/coordination.local.json"
calls >/dev/null; out=$(run --handover "$hp" -- 'x'); c=$(calls)
grep -qF -- 'cfg --bg --permission-mode acceptEdits -n ABC-40-fix-it ' <<<"$c" && ! grep -q 'not carried' <<<"$out" ||
  { echo "handover: the transcript's mode comes first, carried as policy.modes lists it: $out / $c"; exit 1; }
rm "$root/.claude/coordination.local.json"
ncl() { echo "mode $1 not carried: it is looser than default and not in policy.modes, so the successor starts in the account's default mode"; }
calls >/dev/null; out=$(run --handover "$hp" -- 'x'); c=$(calls)
grep -q '^cfg --bg -n ABC-40-fix-it ' <<<"$c" && ! grep -q -- '--permission-mode' <<<"$c" && [ "$(tail -2 <<<"$out" | head -1)" = "$(ncl acceptEdits)" ] ||
  { echo "handover: acceptEdits outside policy.modes isn't carried: $out / $c"; exit 1; }
# dontAsk is no looser than default: carried with no policy
printf '%s\n' '{"type":"permission-mode","permissionMode":"dontAsk"}' >> "$proj/$hp.jsonl"
calls >/dev/null; out=$(run --handover "$hp" -- 'x'); c=$(calls)
grep -qF -- 'cfg --bg --permission-mode dontAsk -n ABC-40-fix-it ' <<<"$c" && ! grep -q 'not carried' <<<"$out" ||
  { echo "handover: dontAsk is carried: $out / $c"; exit 1; }
# A transcript ending in a bypassPermissions row (a session can append one itself): never carried, by a coordinator's
# --handover or by a task session's own --handover --self (its kind cached as task)
printf '%s\n' '{"type":"permission-mode","permissionMode":"bypassPermissions"}' >> "$proj/$hp.jsonl"
calls >/dev/null; out=$(CLAUDE_CODE_SESSION_ID=$CID run --handover "$hp" -- 'go on'); c=$(calls)
grep -q '^cfg --bg -n ABC-40-fix-it ' <<<"$c" && ! grep -q -- '--permission-mode bypassPermissions' <<<"$c" && grep -qxF "$(ncl bypassPermissions)" <<<"$out" ||
  { echo "handover: a bypassPermissions row isn't carried: $out / $c"; exit 1; }
hk=$tmp/.cache/session-status/handoff-$hp.kind; mkdir -p "${hk%/*}"; printf 'task ABC-40 - 0 0\n' > "$hk"
calls >/dev/null; out=$(CLAUDE_CODE_SESSION_ID=$hp HANDOVER_STOP_TRIES=0 run --handover --self -- 'go on'); c=$(calls)
grep -q '^cfg --bg -n ABC-40-fix-it ' <<<"$c" && ! grep -q -- '--permission-mode bypassPermissions' <<<"$c" && grep -qxF "$(ncl bypassPermissions)" <<<"$out" &&
  [[ $(tail -1 <<<"$out") == 'handed over; rename yourself'* ]] || { echo "handover --self: a task session's own bypassPermissions row isn't carried: $out / $c"; exit 1; }
rm "$hk"
mv "$tmp/hp.jsonl" "$proj/$hp.jsonl"   # those rows gone: in plan again, by its saved options (not head -n -3: macOS's head takes no negative count)
calls >/dev/null; rc=0; out=$(run --handover "$hp" --mode default -- 'x') || rc=$?
[ $rc = 5 ] && [ "$(tail -1 <<<"$out")" = 'needs your approval: hand over 87878787 with mode default' ] &&
  grep -qxF 'leaving mode plan for default loosens it' <<<"$out" && ! calls | grep -q 'stop\|--bg' ||
  { echo "handover: a lead's --mode default from plan needs approval: $rc $out"; exit 1; }
# No recorded mode (no permissionMode row, job flags with no mode) on an account whose settings default to plan: that
# default isn't the session's own, so bg_cmd's fix-up starts the successor in default, never plan
jq -n --arg id "$hp" '{sessionId: $id, respawnFlags: ["-n", "fix it"]}' > "$HJ"; echo '{"permissions":{"defaultMode":"plan"}}' > "$tmp/cfg/settings.json"
calls >/dev/null; out=$(run --handover "$hp" -- 'x'); c=$(calls)
grep -qF -- 'cfg --bg --permission-mode default -n ABC-40-fix-it ' <<<"$c" && ! grep -q -- '--permission-mode plan' <<<"$c" && ! grep -q 'not carried' <<<"$out" ||
  { echo "handover: no recorded mode, an account that defaults to plan: $out / $c"; exit 1; }
rm "$tmp/cfg/settings.json"
rm -r "${HJ%/*}"; rm "$proj/$hp.jsonl"; setacct cfg "$(sess "$kid" "PROJ-9-c3b" idle 1)"; calls >/dev/null
# A lead capped by policy.models or policy.max_effort: a --model or --effort given, or the half --escalate changes,
# outside it is refused (exit 5) before anything is stopped or started, the action naming the parts given, a rung's
# changed half in their place; the user's grant for that action lets it through.
echo '{"policy":{"models":["sonnet","haiku"],"max_effort":"high","modes":["manual"]}}' > "$root/.claude/coordination.local.json"
calls >/dev/null; out=$(run --handover "$kid" --model opus --mode manual -- 'x') && rc=0 || rc=$?
[ "$rc" = 5 ] && [ "$(tail -1 <<<"$out")" = 'needs your approval: hand over dddddddd with model opus, mode manual' ] &&
  grep -qxF 'model opus is not in policy.models' <<<"$out" && ! calls | grep -q 'stop\|--bg' || { echo "handover --model outside policy: $rc $out"; exit 1; }
out=$(run --handover "$kid" --model sonnet --effort high --escalate -- 'x') && rc=0 || rc=$?
[ "$rc" = 5 ] && [ "$(tail -1 <<<"$out")" = 'needs your approval: hand over dddddddd with model sonnet, effort xhigh' ] && ! calls | grep -q 'stop\|--bg' ||
  { echo "handover --escalate outside policy: $rc $out"; exit 1; }
nogrants; PNAME=PROJ-9-c3b; paneyes "$CID" "$(ptext 'hand over dddddddd with model sonnet, effort xhigh')"; grantf 'hand over dddddddd with model sonnet, effort xhigh'; PNAME=
out=$(CLAUDE_CODE_SESSION_ID=$CID run --handover "$kid" --model sonnet --effort high --escalate -- 'x') && grep -q '^cfg --bg --model sonnet --effort xhigh ' <<<"$(calls)" ||
  { echo "handover --escalate with a grant: $out"; exit 1; }
rm -rf "$gdir" "$udir" "$proj/$CID.jsonl"
# An explicit --model, --effort or --escalate that changes a field the user's pane override set needs their Yes; a
# handover without one, or changing a field it didn't set, doesn't (it carries the override on).
pf=$tmp/.cache/session-status/settings/$kid.json; mkdir -p "${pf%/*}"
echo '{"model":"sonnet","by":"pane","why":"","at":1}' > "$pf"; calls >/dev/null
out=$(run --handover "$kid" --model haiku -- 'x') && rc=0 || rc=$?
[ "$rc" = 5 ] && [ "$(head -1 <<<"$out")" = "the live override is the user's (set on the pane)" ] &&
  [ "$(tail -1 <<<"$out")" = 'needs your approval: hand over dddddddd with model haiku' ] && [ -e "$pf" ] && ! calls | grep -q 'stop\|--bg' ||
  { echo "handover --model over a pane override: $rc $out"; exit 1; }
out=$(run --handover "$kid" --effort high -- 'x') && rc=0 || rc=$?
[ "$rc" = 0 ] && grep -q '^cfg --bg --model sonnet --effort high ' <<<"$(calls)" || { echo "handover --effort beside a pane model: $rc $out"; exit 1; }
echo '{"model":"sonnet","by":"pane","why":"","at":1}' > "$pf"; calls >/dev/null
out=$(run --handover "$kid" -- 'x') && rc=0 || rc=$?
[ "$rc" = 0 ] && grep -q '^cfg --bg --model sonnet ' <<<"$(calls)" || { echo "handover with no flags over a pane override: $rc $out"; exit 1; }
# a grant whose take fails (a copy of a used one) makes the handover a lead's: still no Yes for a field the override
# didn't set
ge='hand over dddddddd with effort high'; nogrants; PNAME=PROJ-9-c3b; paneyes "$CID" "$(ptext "$ge")"; grantf "$ge"; PNAME=
cp "$gdir"/act-*.json "$tmp/grant.copy"; echo '{"model":"sonnet","by":"pane","why":"","at":1}' > "$pf"
CLAUDE_CODE_SESSION_ID=$CID run --handover "$kid" --effort high -- 'x' >/dev/null && [ -z "$(ls -A "$gdir")" ] || { echo "handover --effort with a grant beside a pane model"; exit 1; }
echo '{"model":"sonnet","by":"pane","why":"","at":1}' > "$pf"; cp "$tmp/grant.copy" "$gdir/act-2-1.json"; calls >/dev/null
out=$(CLAUDE_CODE_SESSION_ID=$CID run --handover "$kid" --effort high -- 'x') && rc=0 || rc=$?
[ "$rc" = 0 ] && grep -q '^cfg --bg --model sonnet --effort high ' <<<"$(calls)" || { echo "handover --effort beside a pane model, its grant take failing: $rc $out"; exit 1; }
rm -rf "$gdir" "$udir" "$proj/$CID.jsonl" "$pf"
# a policy.* value that isn't valid: config's warning, and a lead refused
echo '{"policy":{"max_effort":"extreme"}}' > "$root/.claude/coordination.local.json"
out=$(run --handover "$kid" --model sonnet -- 'x' 2>&1) && rc=0 || rc=$?
[ "$rc" = 5 ] && grep -qxF 'warning: config policy.max_effort=extreme is not valid: using the default' <<<"$out" &&
  grep -qxF 'policy.max_effort is not valid: fix it in your personal config' <<<"$out" && ! calls | grep -q 'stop\|--bg' ||
  { echo "handover with an invalid policy value: $rc $out"; exit 1; }
rm "$root/.claude/coordination.local.json"
out=$(run --handover "$kid" --by pane -- 'x') && rc=0 || rc=$?
[ "$rc" = 2 ] && grep -q '^usage:' <<<"$out" && ! calls | grep -q 'stop\|--bg' || { echo "handover --by is a usage error: $rc $out"; exit 1; }
# No flags: the old session's last model and effort (a user's hand-picked fable too); a flag given wins.
cp "$proj/$kid.jsonl" "$tmp/kid.jsonl"
echo '{"type":"assistant","effort":"xhigh","message":{"model":"claude-fable-5-2"}}' >> "$proj/$kid.jsonl"
run --handover "$kid" -- 'x' >/dev/null; c=$(calls)
grep -q '^cfg --bg --model claude-fable-5-2 --effort xhigh -n PROJ-9-c3b ' <<<"$c" || { echo "handover kept no model: $c"; exit 1; }
# This account's Fable limit hit (the overall one not): opus at the same effort, until it resets.
u=$tmp/.cache/session-status/usage; mkdir -p "$u"; printf 'ffffffff-0000-0000-0000-000000000000\trow-f\n' > "$u/cfg.fable"
printf '{"type":"assistant","uuid":"row-f","quotaLimits":{"status":"rejected","rateLimitType":"seven_day_overage_included","resetsAt":%s}}\n' $(( $(date +%s) + 3600 )) > "$proj/ffffffff-0000-0000-0000-000000000000.jsonl"
run --handover "$kid" -- 'x' >/dev/null; c=$(calls)
grep -q '^cfg --bg --model opus --effort xhigh -n PROJ-9-c3b ' <<<"$c" || { echo "handover kept fable past its limit: $c"; exit 1; }
rm "$proj/ffffffff-0000-0000-0000-000000000000.jsonl" "$u/cfg.fable"
run --handover "$kid" --effort low -- 'x' >/dev/null; c=$(calls)
grep -q '^cfg --bg --model claude-fable-5-2 --effort low -n PROJ-9-c3b ' <<<"$c" || { echo "handover --effort over the old one's: $c"; exit 1; }
# Another model given: the old effort isn't carried over to it.
run --handover "$kid" --model haiku -- 'x' >/dev/null; c=$(calls)
grep -q '^cfg --bg --model haiku -n PROJ-9-c3b ' <<<"$c" || { echo "handover --model took the old one's effort: $c"; exit 1; }
# requestedModel keeps the 1M-context [1m] variant that .message.model drops.
echo '{"type":"assistant","requestedModel":"claude-opus-5-5[1m]","effort":"high","message":{"model":"claude-opus-5-5"}}' >> "$proj/$kid.jsonl"
run --handover "$kid" -- 'x' >/dev/null; c=$(calls)
grep -qF 'cfg --bg --model claude-opus-5-5[1m] --effort high -n PROJ-9-c3b ' <<<"$c" || { echo "handover lost [1m]: $c"; exit 1; }
# The old session's advisor (advisorModel on its last reply) goes on too where it pairs with the successor's model:
# kept on another model it still ranks above, dropped below the model (sonnet under opus) and under a fable main.
cp "$proj/$kid.jsonl" "$tmp/kid-adv.jsonl"
echo '{"type":"assistant","requestedModel":"claude-opus-5-5[1m]","effort":"high","advisorModel":"claude-opus-5-5","message":{"model":"claude-opus-5-5"}}' >> "$proj/$kid.jsonl"
run --handover "$kid" -- 'x' >/dev/null; c=$(calls)
grep -qF 'cfg --bg --model claude-opus-5-5[1m] --effort high --advisor opus -n PROJ-9-c3b ' <<<"$c" || { echo "handover lost its advisor: $c"; exit 1; }
run --handover "$kid" --model haiku -- 'x' >/dev/null; c=$(calls)
grep -q '^cfg --bg --model haiku --advisor opus -n PROJ-9-c3b ' <<<"$c" || { echo "handover --model lost the advisor: $c"; exit 1; }
echo '{"type":"assistant","effort":"high","advisorModel":"claude-sonnet-5-5","message":{"model":"claude-opus-5-5"}}' >> "$proj/$kid.jsonl"
run --handover "$kid" -- 'x' >/dev/null; c=$(calls)
grep -q '^cfg --bg --model claude-opus-5-5 --effort high -n PROJ-9-c3b ' <<<"$c" || { echo "handover kept an advisor below its model: $c"; exit 1; }
echo '{"type":"assistant","effort":"high","advisorModel":"claude-fable-5-2","message":{"model":"claude-fable-5-2"}}' >> "$proj/$kid.jsonl"
run --handover "$kid" -- 'x' >/dev/null; c=$(calls)
grep -q '^cfg --bg --model claude-fable-5-2 --effort high -n PROJ-9-c3b ' <<<"$c" || { echo "handover kept an advisor on fable: $c"; exit 1; }
cp "$tmp/kid-adv.jsonl" "$proj/$kid.jsonl"
# --escalate: one rung above what it would get (effort first, then haiku → sonnet → opus, then max); the top rung or an
# unknown effort is refused before anything is stopped.
out=$(run --handover "$kid" --escalate -- 'x'); c=$(calls)
grep -qF 'cfg --bg --model claude-opus-5-5[1m] --effort xhigh -n PROJ-9-c3b ' <<<"$c" && [[ $out == *', escalated to claude-opus-5-5[1m]/xhigh'* ]] ||
  { echo "handover --escalate, effort: $out $c"; exit 1; }
run --handover "$kid" --model sonnet --effort xhigh --escalate -- 'x' >/dev/null; c=$(calls)
grep -q '^cfg --bg --model opus --effort xhigh -n PROJ-9-c3b ' <<<"$c" || { echo "handover --escalate, model: $c"; exit 1; }
run --handover "$kid" --model haiku --effort max --escalate -- 'x' >/dev/null; c=$(calls)
grep -q '^cfg --bg --model sonnet --effort max -n PROJ-9-c3b ' <<<"$c" || { echo "handover --escalate, haiku/max: $c"; exit 1; }
for bad in '--model opus --effort max' '--model haiku'; do
  out=$(run --handover "$kid" $bad --escalate -- 'x') && rc=0 || rc=$?
  [ "$rc" = 2 ] && [[ $out == '--escalate: '*'not handed over'* ]] && ! calls | grep -q 'stop\|--bg' ||
    { echo "handover --escalate $bad not refused: $rc $out"; exit 1; }; done
# An account config fable.accounts lists: --model fable passes, and opus/max escalates to fable/max (fable/max is the top).
cf=$tmp/.config/session-orchestration/config.json; mkdir -p "${cf%/*}"; rm -f "$cf.bak"; [ ! -f "$cf" ] || mv "$cf" "$cf.bak"
echo '{"fable": {"accounts": ["~/cfg/"]}}' > "$cf"
run --handover "$kid" --model claude-opus-5-5 --effort max --escalate -- 'x' >/dev/null; c=$(calls)
grep -q '^cfg --bg --model fable --effort max -n PROJ-9-c3b ' <<<"$c" || { echo "handover --escalate to fable: $c"; exit 1; }
out=$(run --handover "$kid" --model fable --effort max --escalate -- 'x') && rc=0 || rc=$?
[ "$rc" = 2 ] && [[ $out == '--escalate: fable/max has no rung above it'* ]] || { echo "handover --escalate past fable/max: $rc $out"; exit 1; }
rm "$cf"; [ ! -f "$cf.bak" ] || mv "$cf.bak" "$cf"
# A Claude Code that records no effort: the model alone.
echo '{"type":"assistant","message":{"model":"claude-opus-5-5"}}' >> "$proj/$kid.jsonl"
run --handover "$kid" -- 'x' >/dev/null; c=$(calls)
grep -q '^cfg --bg --model claude-opus-5-5 -n PROJ-9-c3b ' <<<"$c" || { echo "handover, model without effort: $c"; exit 1; }
mv "$tmp/kid.jsonl" "$proj/$kid.jsonl"
# --self, a coordinator live or not: the successor starts; the caller, mid-turn, is stopped only once its turn ends
# (the detached loop; HANDOVER_STOP_TRIES=0 skips it in the other cases).
export HANDOVER_STOP_TRIES=0 HANDOVER_STOP_POLL=0
setacct cfg "$(sess "$kid" "PROJ-9-c3b" busy 1),$(sess "$cid" coord idle 1)"; calls >/dev/null
out=$(CLAUDE_CODE_SESSION_ID=$kid run --handover --self -- 'Go on.')
c=$(calls)
[ "$out" = 'handed over; rename yourself (call name_session with "PROJ-9-c3b-prev-1"), then end your turn now, with no message ("PROJ-9-c3b" (abcdef12) supersedes this session; it stops once idle)' ] &&
  ! grep -q ' stop ' <<<"$c" && grep -q '^cfg --bg -n PROJ-9-c3b Session task: PROJ-9$' <<<"$c" || { echo "self handover: $out"; echo "$c"; exit 1; }
# its turn ended: the loop stops it
setacct cfg "$(sess "$kid" "PROJ-9-c3b" idle 1),$(sess "$cid" coord idle 1)"
out=$(CLAUDE_CODE_SESSION_ID=$kid HANDOVER_STOP_TRIES=1 HANDOVER_STOP_POLL=1 run --handover --self -- 'Go on.')
for _ in 1 2 3 4 5 6 7 8 9 10; do grep -q "^cfg stop ${kid:0:8}" "$tmp/calls" && break; sleep 1; done
grep -q "^cfg stop ${kid:0:8}" "$tmp/calls" || { echo "self handover: not stopped once idle"; calls; exit 1; }
for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -qf HANDOVER_STOP_TRIES || break; sleep 1; done   # its last listing done
calls >/dev/null
# an interactive caller is the user's terminal: handed over, never stopped
setacct cfg "$(sess "$kid" "PROJ-9-c3b" idle 1 interactive)"
out=$(CLAUDE_CODE_SESSION_ID=$kid HANDOVER_STOP_TRIES=1 HANDOVER_STOP_POLL=0 run --handover --self -- 'Go on.')
sleep 1; grep -q 'close it in its terminal)$' <<<"$out" && ! calls | grep -q ' stop ' || { echo "self handover, interactive: $out"; exit 1; }
setacct cfg "$(sess "$kid" "PROJ-9-c3b" busy 1)"
# --self takes a chunk's model/effort from its plan row, a flag given wins; no session id is said plainly.
printf '## Plan\n\n| # | Chunk | Kind | Deps | Touches | Est | Model/effort | Done when |\n|---|---|---|---|---|---|---|---|\n| 3b | x | build | – | `a` | 60K | sonnet/low | y |\n' > "$root/replies/PROJ-9.md"
c=$(CLAUDE_CODE_SESSION_ID=$kid run --handover --self --effort high -- 'Go on.' >/dev/null; calls)
grep -q '^cfg --bg --model sonnet --effort high -n PROJ-9-c3b ' <<<"$c" || { echo "self handover took no plan model: $c"; exit 1; }
c=$(cd "$root" && CLAUDE_CODE_SESSION_ID=$kid HOME=$tmp XDG_STATE_HOME=$tmp/state CLAUDE_CONFIG_DIR=$tmp/cfg PATH=$tmp/bin:$PATH "$here/swarm" session handover --self -- 'Go on.' >/dev/null; calls)
grep -q '^cfg --bg --model sonnet --effort low -n PROJ-9-c3b ' <<<"$c" || { echo "swarm session handover took no plan model: $c"; exit 1; }
# The plan row wins over the transcript (it may have been re-planned).
cp "$proj/$kid.jsonl" "$tmp/kid.jsonl"
echo '{"type":"assistant","effort":"xhigh","message":{"model":"claude-opus-5-5"}}' >> "$proj/$kid.jsonl"
c=$(CLAUDE_CODE_SESSION_ID=$kid run --handover --self -- 'Go on.' >/dev/null; calls)
grep -q '^cfg --bg --model sonnet --effort low -n PROJ-9-c3b ' <<<"$c" || { echo "self handover took the transcript over the plan: $c"; exit 1; }
mv "$tmp/kid.jsonl" "$proj/$kid.jsonl"
rm "$root/replies/PROJ-9.md"
[ "$(CLAUDE_CODE_SESSION_ID= run --handover --self -- x; echo $?)" = "$(printf '%s\n2' '--self: CLAUDE_CODE_SESSION_ID is unset (run it from the session handing itself over)')" ] ||
  { echo "self handover without a session id"; exit 1; }
# In a coordinator-app session (hosted) every form refuses before it starts, stops or writes anything; a CLI nested in
# one (a shell between) hands over as outside.
calls >/dev/null
for a in --self "$kid" "$kid --escalate" "$kid --model opus"; do
  rc=0; out=$(CLAUDE_CODE_SESSION_ID=$kid hosted app --handover $a -- 'Go on.') || rc=$?; c=$(calls)
  [ "$rc" = 2 ] && [[ $out == 'the coordinator app hands sessions over: nothing started or changed.'*"don't mention the handover, a successor or predecessor, or your context limit — say only what is done, blocked or waits on the user (report a handover only if it failed or needs the user)."* ]] && [ -z "$c" ] ||
    { echo "--handover $a in the app: $rc $out / $c"; exit 1; }
done
out=$(CLAUDE_CODE_SESSION_ID=$kid hosted nested --handover --self -- 'Go on.'); c=$(calls)
[[ $out == 'handed over; rename yourself'* ]] && grep -q '^cfg --bg .*-n PROJ-9-c3b ' <<<"$c" || { echo "self handover nested in an app session: $out / $c"; exit 1; }
# A successor (Supersedes: kid) that grew too: the one `## c3b: handoff` is its predecessor's, so it's refused until it
# writes its own; then the new session continues from the last one. A renamed predecessor gets no shared-name line.
k2=eeeeeeee-2222-3333-4444-555555555555
jq -nc --arg k "$kid" '{type: "user", message: {content: ("Session task: PROJ-9\nChunk: PROJ-9/3b\nSupersedes: " + $k + "\nContinue.")}}' > "$proj/$k2.jsonl"
setacct cfg "$(sess "$k2" "PROJ-9-c3b" idle 1),$(sess "$kid" "PROJ-9-c3b-prev-1" idle null)"; calls >/dev/null
out=$(run --handover "$k2" -- 'x') && rc=0 || rc=$?
[ "$rc" = 2 ] && [[ $out == *'no new `## c3b: handoff`'*"1 predecessors"* ]] && [ -z "$(calls | grep -v ' agents ')" ] ||
  { echo "handover on a stale handoff not refused: $rc $out"; exit 1; }
printf '## c3b: handoff\nmore\n' >> "$root/replies/PROJ-9-build.md"
[ "$(run --handover "$k2" -- 'x')" = 'handed PROJ-9 c3b over: "PROJ-9-c3b" (eeeeeeee) stopped, superseded by "PROJ-9-c3b" (abcdef12)
"PROJ-9-c3b" (old) wasn'"'"'t renamed: two sessions share PROJ-9-c3b until it is' ] || { echo "handover after the second handoff"; exit 1; }
# Headings name their writer: kid's two count once, so k2 (which wrote none) is refused; its own lets it through.
printf '## c3b: handoff dddddddd\na\n## c3b: handoff dddddddd\nb\n' > "$root/replies/PROJ-9-build.md"
setacct cfg "$(sess "$k2" "PROJ-9-c3b" idle 1)"; calls >/dev/null
out=$(run --handover "$k2" -- 'x') && rc=0 || rc=$?
[ "$rc" = 2 ] && [[ $out == *'write its own, `## c3b: handoff eeeeeeee`, first' ]] && [ -z "$(calls | grep -v ' agents ')" ] ||
  { echo "one writer's two headings let its successor through: $rc $out"; exit 1; }
printf '## c3b: handoff eeeeeeee\nc\n' >> "$root/replies/PROJ-9-build.md"
[[ $(run --handover "$k2" -- 'x') == 'handed PROJ-9 c3b over'* ]] || { echo "handover after its own heading"; exit 1; }
# A done chunk: nothing to hand over, nothing stopped.
printf '## c3b: done\n' >> "$root/replies/PROJ-9-build.md"; setacct cfg "$(sess "$k2" "PROJ-9-c3b" idle 1)"; calls >/dev/null
[ "$(run --handover "$k2" -- 'x'; echo $?)" = "$(printf 'c3b is done (## c3b: done in replies/PROJ-9-build.md): nothing to hand over\n2')" ] &&
  [ -z "$(calls | grep -v ' agents ')" ] || { echo "done chunk handed over"; exit 1; }
rm "$proj/$k2.jsonl"
# A first prompt as text blocks is a chunk too (lib.sh first_prompt, the hook's reader).
k3=cccccccc-3333-3333-4444-555555555555
jq -nc '{type: "user", message: {content: [{type: "text", text: "Session task: PROJ-8\nChunk: PROJ-8/3\nGo."}]}}' > "$proj/$k3.jsonl"
setacct cfg "$(sess "$k3" "PROJ-8-c3" idle 1)"
[[ $(run --handover "$k3" -- 'x') == 'no `## c3: handoff` in replies/PROJ-8-build.md'* ]] || { echo "text-block chunk: $(run --handover "$k3" -- x)"; exit 1; }
rm "$proj/$k3.jsonl"
# --prev-name: the lowest free K over every listed name, live or retired; NAME defaults to the caller's own.
setacct cfg "$(sess "$k2" "PROJ-9-c3b" idle 1),$(sess "$kid" "PROJ-9-c3b-prev-1" idle null),$(sess "$hid" "PROJ-9-c3b-prev-3" idle null)"
[ "$(CLAUDE_CODE_SESSION_ID=$k2 run --prev-name)" = PROJ-9-c3b-prev-2 ] && [ "$(run --prev-name PROJ-9-c3b-prev-3)" = PROJ-9-c3b-prev-2 ] &&
  [ "$(run --prev-name other)" = other-prev-1 ] && ! run --prev-name 2>/dev/null || { echo "--prev-name failed"; exit 1; }
setacct cfg "$(sess "$kid" "x-prev-1" idle 1)"
[ "$(CLAUDE_CODE_SESSION_ID=$kid run --prev-name)" = x-prev-1 ] || { echo "--prev-name renamed an already-renamed caller"; exit 1; }
fi

if section coordinator; then
accounts_claude; printf -- '- Replies folder (for reports): `replies/`.\n' > "$root/CLAUDE.md"; mkdir -p "$root/replies"
echo 'Live: none.' > "$root/replies/coordinator-handover.md"
# Coordinator handover: old (o) starts its successor (x) as NAME-next; x's Start ends with --await name (the ready
# mark), o's --await ready sees it, o renames, x's --await name finds NAME free, o's --successor --done, x's --await
# done ends it (the plain terminal closes nothing). --name-check tells a successor from a second coordinator.
o=0a0a0a0a-1111-3333-4444-555555555555 x=0b0b0b0b-1111-3333-4444-555555555555 z=0c0c0c0c-1111-3333-4444-555555555555
as() { local who=$1; shift; CLAUDE_CODE_SESSION_ID=$who SESSION_STATUS_AWAIT_S=1 run "$@"; }
setacct cfg "$(sess "$o" "it's-coordinator" idle 1 interactive)"
out=$(as "$o" --successor) && rc=0 || rc=$?
[ "$rc" = 2 ] && grep -q 'has characters a shell would read' <<<"$out" || { echo "--successor with a quote in the name: $rc $out"; exit 1; }
setacct cfg "$(sess "$o" p-coordinator idle 1 interactive)"
[ "$(as "$z" --name-check p-coordinator)" = "held other $o" ] && [ "$(as "$o" --name-check p-coordinator)" = "free next" ] ||
  { echo "--name-check, one coordinator"; exit 1; }
# In a coordinator-app session --successor refuses before it starts or stamps anything; its other forms, and a CLI nested
# in one, go on as outside.
for a in '' "--account $tmp/cfg"; do
  out=$(CLAUDE_CODE_SESSION_ID=$o hosted app --successor $a) && rc=0 || rc=$?
  [ "$rc" = 2 ] && [[ $out == 'the coordinator app hands sessions over: nothing started or changed.'*"don't mention the handover, a successor or predecessor, or your context limit — say only what is done, blocked or waits on the user (report a handover only if it failed or needs the user)."* ]] && [ ! -e "$tmp/.cache/session-status/handover/p-coordinator.next" ] ||
    { echo "--successor $a in the app: $rc $out"; exit 1; }
done
# under `timeout` (a link to bash here: macOS has none), which app_hosted skips as it does a shell
ln -s "$(command -v bash)" "$tmp/bin/timeout"; rc=0
out=$(cd "$root" && HOME=$tmp CLAUDE_CONFIG_DIR=$tmp/cfg node -e "$appjs" python3 -I -c "$cli" "$tmp/bin/timeout" -c '"$@"; exit $?' _ "$here/session-status" --successor) || rc=$?
rm "$tmp/bin/timeout"
[ "$rc" = 2 ] && [[ $out == 'the coordinator app hands sessions over:'* ]] || { echo "--successor under timeout in the app: $rc $out"; exit 1; }
for a in 'app --successor --done' "app --successor --started p-coordinator" 'nested --successor'; do
  out=$(CLAUDE_CODE_SESSION_ID=$o hosted $a) && rc=0 || rc=$?
  [ -n "$out" ] && [[ $out != *'the coordinator app hands'* ]] || { echo "hosted $a: $rc $out"; exit 1; }
done
grep -qF 'claude --model opus --effort medium -n p-coordinator-next' <<<"$out" || { echo "--successor nested in an app session: $out"; exit 1; }
out=$(as "$o" --successor) && rc=0 || rc=$?
[ "$rc" = 2 ] && grep -qF "  cd $root && CLAUDE_CONFIG_DIR=~/cfg claude --model opus --effort medium -n p-coordinator-next 'You succeed \"p-coordinator\" (0a0a0a0a).'" <<<"$out" &&
  grep -qF -- '--await ready` (Bash, run_in_background)' <<<"$out" && ! grep -q 'Claude Code Desktop' <<<"$out" &&
  [ ! -e "$tmp/.cache/session-status/handover/p-coordinator.done" ] || { echo "--successor, plain terminal: $rc $out"; exit 1; }
# It stamps the caller for context-watch.sh (no second successor, no Start after a compaction); its own --start takes it back.
succ=$tmp/.cache/session-status/handoff-$o.succ
[ "$(cat "$succ")" = 'p-coordinator begun' ] && as "$z" --start >/dev/null && [ -e "$succ" ] && as "$o" --start >/dev/null && [ "$(cat "$succ")" = 'p-coordinator back' ] ||
  { echo "--successor's stamp, taken back by --start"; exit 1; }
# The handover note missing, or older than the caller's start (a failed Write left the predecessor's): refused, nothing started.
setacct cfg "$(sess "$o" p-coordinator idle 1 interactive | sed "s/}\$/,\"startedAt\":$(( ($(date +%s) + 3600) * 1000 ))}/")"
for ep in '' claude-desktop-3p; do
  out=$(CLAUDE_CODE_ENTRYPOINT=$ep as "$o" --successor) && rc=0 || rc=$?
  [ "$rc" = 3 ] && grep -qF 'coordinator-handover.md is missing or older than this session' <<<"$out" && ! grep -q 'claude --model\|start_session' <<<"$out" ||
    { echo "--successor, stale note ($ep): $rc $out"; exit 1; }
done
[ "$(cat "$succ")" = 'p-coordinator back' ] || { echo "a refused --successor left its stamp"; exit 1; }
setacct cfg "$(sess "$o" p-coordinator idle 1 interactive)"; rm "$root/replies/coordinator-handover.md"
out=$(as "$o" --successor) && rc=0 || rc=$?
[ "$rc" = 3 ] && grep -qF 'is missing or older' <<<"$out" || { echo "--successor, no note: $rc $out"; exit 1; }
echo 'Live: none.' > "$root/replies/coordinator-handover.md"
# Per account: the coordinator default is fable/medium under an account fable.accounts lists, opus/medium elsewhere.
cf=$tmp/.config/session-orchestration/config.json; mkdir -p "${cf%/*}"; rm -f "$cf.bak"; [ ! -f "$cf" ] || mv "$cf" "$cf.bak"
echo '{"fable": {"accounts": ["~/cfg"]}}' > "$cf"; mkdir -p "$tmp/work"
out=$(as "$o" --successor) && rc=0 || rc=$?
[ "$rc" = 2 ] && grep -qF "CLAUDE_CONFIG_DIR=~/cfg claude --model fable --effort medium -n p-coordinator-next" <<<"$out" || { echo "--successor, fable account: $rc $out"; exit 1; }
out=$(as "$o" --successor --account "$tmp/work") && rc=0 || rc=$?
[ "$rc" = 2 ] && grep -qF "CLAUDE_CONFIG_DIR=~/work claude --model opus --effort medium -n p-coordinator-next" <<<"$out" || { echo "--successor, account without fable: $rc $out"; exit 1; }
rm "$cf"; [ ! -f "$cf.bak" ] || mv "$cf.bak" "$cf"
# The successor runs on what the old one last ran on, fable included (a sidechain or synthetic reply doesn't count).
printf '%s\n' '{"type":"assistant","effort":"high","message":{"model":"claude-fable-5-2"}}' '{"type":"assistant","isSidechain":true,"effort":"low","message":{"model":"haiku"}}' \
  '{"type":"assistant","message":{"model":"<synthetic>"}}' > "$proj/$o.jsonl"
out=$(as "$o" --successor) && rc=0 || rc=$?
[ "$rc" = 2 ] && grep -qF "claude --model claude-fable-5-2 --effort high -n p-coordinator-next" <<<"$out" || { echo "--successor kept no model: $rc $out"; exit 1; }
# Its advisor too, where it pairs (a fable one the user picked by hand stays while config fable.accounts is unset).
echo '{"type":"assistant","effort":"high","advisorModel":"claude-fable-5-2","message":{"model":"claude-opus-5-5"}}' >> "$proj/$o.jsonl"
out=$(as "$o" --successor) && rc=0 || rc=$?
[ "$rc" = 2 ] && grep -qF "claude --model claude-opus-5-5 --effort high --advisor fable -n p-coordinator-next" <<<"$out" || { echo "--successor lost its advisor: $rc $out"; exit 1; }
# plan.models.coordinator set for the model it runs on: config's effort, not the one it ran at (unset: the check above).
rm -f "$cf.bak"; [ ! -f "$cf" ] || mv "$cf" "$cf.bak"
for c in 'opus/low low' 'claude-opus-5-5[1m]/low low' 'sonnet/low high' 'claude-opus-5/low high' 'opus/lots high'; do
  echo "{\"plan\": {\"models\": {\"coordinator\": \"${c% *}\"}}}" > "$cf"
  out=$(as "$o" --successor) && rc=0 || rc=$?
  [ "$rc" = 2 ] && grep -qF "claude --model claude-opus-5-5 --effort ${c#* } --advisor fable -n p-coordinator-next" <<<"$out" || { echo "--successor's effort, config $c: $rc $out"; exit 1; }
done
rm "$cf"; [ ! -f "$cf.bak" ] || mv "$cf.bak" "$cf"
echo '{"type":"assistant","effort":"high","advisorModel":"claude-fable-5-2","message":{"model":"claude-fable-5-2"}}' >> "$proj/$o.jsonl"
out=$(as "$o" --successor) && rc=0 || rc=$?
[ "$rc" = 2 ] && grep -qF "claude --model claude-fable-5-2 --effort high -n p-coordinator-next" <<<"$out" || { echo "--successor kept an advisor on fable: $rc $out"; exit 1; }
# Its account's Fable limit hit (the overall one not): the config's coordinator model instead, until it resets.
u=$tmp/.cache/session-status/usage; mkdir -p "$u"; printf 'ffffffff-0000-0000-0000-000000000000\trow-f\n' > "$u/cfg.fable"
printf '{"type":"assistant","uuid":"row-f","quotaLimits":{"status":"rejected","rateLimitType":"seven_day_overage_included","resetsAt":%s}}\n' $(( $(date +%s) + 3600 )) > "$proj/ffffffff-0000-0000-0000-000000000000.jsonl"
out=$(as "$o" --successor) && rc=0 || rc=$?
[ "$rc" = 2 ] && grep -qF "claude --model opus --effort medium -n p-coordinator-next" <<<"$out" || { echo "--successor kept fable past its limit: $rc $out"; exit 1; }
rm "$proj/$o.jsonl" "$proj/ffffffff-0000-0000-0000-000000000000.jsonl" "$u/cfg.fable"
# From Claude Code Desktop: a start_session call (an app session, in the sidebar); with --account the CLI command
# and where to run it.
out=$(CLAUDE_CODE_ENTRYPOINT=claude-desktop-3p as "$o" --successor) && rc=0 || rc=$?
[ "$rc" = 2 ] && grep -q '^This is Claude Code Desktop: start the successor as an app session. Call mcp__ccd_session__start_session' <<<"$out" &&
  grep -qF 'title "p-coordinator-next", context "fresh", use_worktree false, model "opus", effort "medium",' <<<"$out" &&
  grep -qF "First run \`$here/session-status --successor --started p-coordinator\`" <<<"$out" && grep -qF -- '--await ready` (Bash' <<<"$out" &&
  grep -qF 'the successor moves the pin and archives this one once it holds "p-coordinator"' <<<"$out" &&
  ! grep -q 'claude --model' <<<"$out" && [ "$(cat "$succ")" = 'p-coordinator begun' ] || { echo "--successor from Desktop: $rc $out"; exit 1; }
grep -qF 'else "own_initiative" (a card the user starts; config start.handover at_once' <<<"$out" || { echo "--successor from Desktop, start.handover propose: $out"; exit 1; }
# start.handover at_once: the person's standing yes, so user_asked whoever started the handover.
rm -f "$cf.bak"; [ ! -f "$cf" ] || mv "$cf" "$cf.bak"; echo '{"start": {"handover": "at_once"}}' > "$cf"
out=$(CLAUDE_CODE_ENTRYPOINT=claude-desktop as "$o" --successor) && rc=0 || rc=$?
[ "$rc" = 2 ] && grep -qF 'initiation "user_asked" (start.handover is at_once' <<<"$out" && ! grep -qF 'else "own_initiative"' <<<"$out" ||
  { echo "--successor from Desktop, start.handover at_once: $rc $out"; exit 1; }
rm "$cf"; [ ! -f "$cf.bak" ] || mv "$cf.bak" "$cf"
out=$(CLAUDE_CODE_ENTRYPOINT=claude-desktop-3p as "$o" --successor --account "$tmp/cfg") && rc=0 || rc=$?
[ "$rc" = 2 ] && grep -q "^This is Claude Code Desktop: tell the user to run it in the session's Terminal" <<<"$out" || { echo "--successor --account from Desktop: $rc $out"; exit 1; }
# features.remote: the terminal successor starts with Remote Control; a Desktop one is told to turn it on there.
rm -f "$cf.bak"; [ ! -f "$cf" ] || mv "$cf" "$cf.bak"; echo '{"features": {"remote": true}}' > "$cf"
out=$(as "$o" --successor) && rc=0 || rc=$?
[ "$rc" = 2 ] && grep -qF "claude --model opus --effort medium --remote-control -n p-coordinator-next" <<<"$out" || { echo "--successor, features.remote: $rc $out"; exit 1; }
out=$(CLAUDE_CODE_ENTRYPOINT=claude-desktop-3p as "$o" --successor) && rc=0 || rc=$?
[ "$rc" = 2 ] && grep -q '^features.remote is on, .*(/remote-control)' <<<"$out" || { echo "--successor from Desktop, features.remote: $rc $out"; exit 1; }
rm "$cf"; [ ! -f "$cf.bak" ] || mv "$cf.bak" "$cf"
[[ $(as "$o" --successor) != *--remote-control* ]] || { echo "--successor, features.remote off"; exit 1; }
# Its title not taken as the name: the successor recorded its id (--started), so it counts as NAME-next.
setacct cfg "$(sess "$o" p-coordinator idle 1 interactive),$(sess "$x" 'New session' idle 1 interactive)"
[ "$(as "$x" --name-check p-coordinator)" = "held other $o" ] && as "$x" --successor --started p-coordinator | grep -q '^recorded:' &&
  [ "$(as "$x" --name-check p-coordinator)" = "held next $o" ] && [ "$(as "$z" --name-check p-coordinator)" = "held other $o" ] &&
  { as "$z" --successor --started p-coordinator >/dev/null; [ $? = 3 ]; } && { as "$x" --successor --started q-coordinator >/dev/null; [ $? = 2 ]; } &&
  { as "$o" --successor || [ $? = 3 ]; } | grep -qF '"p-coordinator-next" (0b0b0b0b) runs already' &&
  ! as "$x" --await name --timeout 1 >/dev/null && as "$o" --await ready --timeout 2 | grep -q '^ready: "p-coordinator-next" (0b0b0b0b)' &&
  setacct cfg "$(sess "$o" p-coordinator-prev-1 idle 1 interactive),$(sess "$x" 'New session' idle 1 interactive)" &&
  { as "$x" --await name --timeout 2 || :; } | grep -qF '("p-coordinator" is free: call name_session with name p-coordinator first)' && as "$o" --successor --done >/dev/null && [ "$(cat "$succ")" = 'p-coordinator done' ] &&
  out=$(CLAUDE_CODE_ENTRYPOINT=claude-desktop as "$x" --await done --timeout 2) &&
  grep -qF 'handover done: the old coordinator (0a0a0a0a, "p-coordinator-prev-1") keeps its row in the app'"'"'s sidebar' <<<"$out" &&
  grep -qF 'in three batches' <<<"$out" && grep -qF '(2) Not detached: mcp__ccd_session_mgmt__detach_session "self", since archiving it takes you too; get_session on its id (pinned?); the sidebar tasks' <<<"$out" &&
  grep -qF 'list_sessions {"linked": true} (the sessions it started), and get_session on each sidebar task your handoff file names' <<<"$out" && grep -qF 'you were detached before (1) (you can'"'"'t see what it holds)' <<<"$out" &&
  grep -qF 'archive_session, reason "handed over to p-coordinator") unless a session it started other than you is listed' <<<"$out" &&
  [ ! -e "$tmp/.cache/session-status/handover/p-coordinator.next" ] || { echo "--successor --started, a Desktop successor by id"; exit 1; }
# Once the successor started, the old one's .over stamp holds its watcher and commands (coordinator-guard.sh); its own
# Start takes the project back, but not from a live successor (a refused one leaves its .succ begun). The successor gets none.
ov=$tmp/.cache/session-status/handover; rm -f "$ov"/*.over; echo 'p-coordinator begun' > "$succ"
setacct cfg "$(sess "$o" p-coordinator idle 1 interactive),$(sess "$x" 'New session' idle 1 interactive)"
as "$x" --successor --started p-coordinator >/dev/null; [ "$(cat "$ov/$o.over")" = p-coordinator ] && [ ! -e "$ov/$x.over" ] &&
  { as "$x" --start >/dev/null 2>&1 || :; } && [ -e "$ov/$o.over" ] && { out=$(as "$o" --start) && rc=0 || rc=$?; } &&
  [ "$rc" = 3 ] && [[ $out == 'You handed "p-coordinator" over and your successor (0b0b0b0b) is live'* ]] && [ -e "$ov/$o.over" ] &&
  [ "$(cat "$succ")" = 'p-coordinator begun' ] &&
  setacct cfg "$(sess "$o" p-coordinator idle 1 interactive)" && { as "$o" --start >/dev/null 2>&1 || :; } && [ ! -e "$ov/$o.over" ] &&
  [ "$(cat "$succ")" = 'p-coordinator back' ] ||
  { echo "the .over stamp: $rc $out $(ls "$ov") $(cat "$succ")"; exit 1; }
# One the user started from the printed command (no --started) stamps the old one in its Start.
rm -f "$ov/p-coordinator.next"; setacct cfg "$(sess "$o" p-coordinator idle 1 interactive),$(sess "$x" p-coordinator-next idle 1 interactive)"
as "$x" --start >/dev/null 2>&1 || :; [ "$(cat "$ov/$o.over")" = p-coordinator ] && [ ! -e "$ov/$x.over" ] || { echo "a successor's Start left the old one unlocked"; exit 1; }
echo p-coordinator > "$ov/$o.over"; rm -f "$ov/p-coordinator.next"; setacct cfg "$(sess "$o" p-coordinator idle 1 interactive)"
out=$(CLAUDE_CODE_ENTRYPOINT=claude-desktop as "$o" --successor) || :
[ ! -e "$ov/$o.over" ] || { echo "--successor again kept .over: $out"; exit 1; }
# The refused start: no retry, and the wait is armed only once the call answered. A message the user types is forwarded.
grep -A1 "^If auto mode's check refuses the call (not the app): don't make it again and arm nothing" <<<"$out" |
  grep -q '^Only in a later response, once the call has answered .*await ready' && grep -qF 'answer it yourself until "p-coordinator-next" runs; from then on forward it too' <<<"$out" ||
  { echo "--successor from Desktop, a refused start: $out"; exit 1; }
# The old one no longer listed (exited): its sidebar row stays, pinned and unarchived, so the same Desktop steps.
setacct cfg "$(sess "$x" p-coordinator idle 1 interactive)"; echo "$o" > "$tmp/.cache/session-status/handover/p-coordinator.done"
# handover.archive_idle (a person key): only a running side session keeps it unarchived, so each is checked in (2)
rm -f "$cf.bak"; [ ! -f "$cf" ] || mv "$cf" "$cf.bak"; echo '{"handover": {"archive_idle": true}}' > "$cf"
out=$(CLAUDE_CODE_ENTRYPOINT=claude-desktop as "$x" --await done --timeout 2) &&
  grep -qF "handover done: the old coordinator (0a0a0a0a) keeps its row in the app's sidebar" <<<"$out" &&
  grep -qF 'get_session on its id (pinned?) and on each session it started other than you;' <<<"$out" &&
  grep -qF 'unless one of them is running (handover.archive_idle is on: the idle ones are archived with it)' <<<"$out" || { echo "--await done in Desktop, the old one exited, archive_idle: $out"; exit 1; }
rm "$cf"; [ ! -f "$cf.bak" ] || mv "$cf.bak" "$cf"
as "$x" --successor --started 'a b' >/dev/null && { echo "--successor --started took a bad name"; exit 1; }
# A coordinator that was a successor itself, its tab still titled NAME-next: its own tab is retitled NAME first, so
# open_view opens the successor's tab instead of selecting the caller's (a terminal that reuses a tab by its title).
mkdir -p "$tmp/.config/session-orchestration/terminals"; echo '{"terminal": "fake"}' > "$tmp/.config/session-orchestration/config.json"
cat > "$tmp/.config/session-orchestration/terminals/fake.sh" <<'EOF'
open_view() { [ "$1" != --account ] || shift 2; [ "$(cat "$HOME/tab-title")" != "$1" ] || { echo "reused tab 1"; return 0; }; echo "tab 2${TERMINAL_QUIET:+ quiet}"; }
open_split() { return 2; }
title_tty() { [ "$1" = ttys009 ] && echo "$2" > "$HOME/tab-title"; }
EOF
printf '#!/bin/sh\n[ "$*" = "-o tty= -p 7" ] && { echo ttys009; exit; }; exec /bin/ps "$@"\n' > "$tmp/bin/ps"; chmod +x "$tmp/bin/ps"
echo p-coordinator-next > "$tmp/tab-title"; setacct cfg "$(sess "$o" p-coordinator idle 7 interactive)"
out=$(as "$o" --successor) && rc=0 || rc=$?
# Started: the old one hands NAME over in this turn, its one wait --await started (issue 368), its done stamp written
# for the successor.
[ "$rc" = 0 ] && grep -q '^started "p-coordinator-next" under ~/cfg (tab 2 quiet)' <<<"$out" && [ "$(cat "$tmp/tab-title")" = p-coordinator ] && [ -e "$tmp/.cache/session-status/handover/$o.over" ] &&
  grep -qF -- '--await started` (Bash, run_in_background: it wakes you only if no session takes "p-coordinator" in 15 minutes), then, last, rename yourself' <<<"$out" && ! grep -q 'await ready' <<<"$out" &&
  [ "$(cat "$tmp/.cache/session-status/handover/p-coordinator.done")" = "$o" ] ||
  { echo "--successor from a tab still titled NAME-next: $rc $out"; exit 1; }
# A terminal with split_tty: the successor opens as a split of the caller's own tab (by its tty), quietly, no tab opened.
echo 'split_tty() { [ "$1" != --account ] || shift 2; echo "split $1${TERMINAL_QUIET:+ quiet}"; }' >> "$tmp/.config/session-orchestration/terminals/fake.sh"
out=$(as "$o" --successor) && rc=0 || rc=$?
[ "$rc" = 0 ] && grep -q "^started \"p-coordinator-next\" under ~/cfg (a split of this session's tab: split ttys009 quiet)" <<<"$out" ||
  { echo "--successor as a split of the caller's tab: $rc $out"; exit 1; }
# Its split failed (no such tab): a tab of its own.
echo 'split_tty() { return 1; }' >> "$tmp/.config/session-orchestration/terminals/fake.sh"
out=$(as "$o" --successor) && rc=0 || rc=$?
[ "$rc" = 0 ] && grep -q '^started "p-coordinator-next" under ~/cfg (tab 2 quiet)' <<<"$out" || { echo "--successor, split failed: $rc $out"; exit 1; }
# A split that errs (exit 3) may have started it already: no tab opened, and the text says to check that tab.
echo 'split_tty() { echo boom; return 3; }' >> "$tmp/.config/session-orchestration/terminals/fake.sh"
rm -f "$succ"; out=$(as "$o" --successor) && rc=0 || rc=$?
[ "$rc" = 3 ] && [ "$(cat "$succ")" = 'p-coordinator begun' ] && grep -qF 'the terminal failed (exit 3): boom. The split of this session'"'"'s tab (ttys009) may have started it: check that tab first. Nothing there: hand the user' <<<"$out" &&
  ! grep -q 'tab 2' <<<"$out" || { echo "--successor, split errored: $rc $out"; exit 1; }
# A background caller: the split goes into the tab showing it (here a `claude attach` to it), not its daemon pty's.
echo 'split_tty() { [ "$1" != --account ] || shift 2; echo "split $1"; }' >> "$tmp/.config/session-orchestration/terminals/fake.sh"
printf '#!/bin/sh\ncase "$*" in "-o tty= -p 7") echo ttys009 ;; "-o tty= -p 55") echo ttys011 ;; "-axo pid=,args=") echo "55 /usr/bin/claude attach %s" ;; *) exec /bin/ps "$@" ;; esac\n' "$o" > "$tmp/bin/ps"
setacct cfg "$(sess "$o" p-coordinator idle 7 background)"; out=$(as "$o" --successor) && rc=0 || rc=$?
[ "$rc" = 0 ] && grep -qF "(a split of this session's tab: split ttys011)" <<<"$out" || { echo "--successor from the background: $rc $out"; exit 1; }
# The retitle failed (no terminal for its process): refused, and the text says the tab may be the caller's own.
echo p-coordinator-next > "$tmp/tab-title"; setacct cfg "$(sess "$o" p-coordinator idle 1 interactive)"
out=$(as "$o" --successor) && rc=0 || rc=$?
[ "$rc" = 3 ] && grep -q "It may be this session's own tab" <<<"$out" && [ -e "$tmp/.cache/session-status/handover/$o.over" ] || { echo "--successor, retitle failed: $rc $out"; exit 1; }
# The renamed old one's rerun (--await started woke it), refused by a NAME-next tab left open, keeps its done stamp,
# so the run its refusal asks for, once the tab is closed, starts the successor.
setacct cfg "$(sess "$o" p-coordinator-prev-1 idle 1 interactive)"; echo "$o" > "$tmp/.cache/session-status/handover/p-coordinator.done"
out=$(as "$o" --successor) && rc=0 || rc=$?; rm "$tmp/tab-title"
again=$(as "$o" --successor) && rc2=0 || rc2=$?
[ "$rc" = 3 ] && [ "$rc2" = 0 ] && grep -q '^started "p-coordinator-next"' <<<"$again" ||
  { echo "--successor rerun after a refused rerun: $rc $out / $rc2 $again"; exit 1; }
rm -r "$tmp/.config" "$tmp/bin/ps"
setacct cfg "$(sess "$o" p-coordinator idle 1 interactive),$(sess "$x" p-coordinator-next busy 1 interactive)"
[ "$(as "$o" --successor; echo $?)" = "$(printf '"p-coordinator-next" (0b0b0b0b) runs already: arm `%s --await ready` in the background\n3' "$here/session-status")" ] &&
  [ "$(as "$x" --name-check p-coordinator)" = "held next $o" ] && [ "$(as "$z" --name-check p-coordinator)" = "held other $o" ] ||
  { echo "--successor twice, or --name-check with a successor"; exit 1; }
# A second session listed as NAME (a duplicate coordinator) is no successor: open_pane must tell it one runs already.
setacct cfg "$(sess "$o" p-coordinator idle 1 interactive),$(sess "$z" p-coordinator idle 1 interactive)"
[ "$(as "$z" --name-check p-coordinator)" = "held other $o" ] || { echo "--name-check, duplicate NAME"; exit 1; }
setacct cfg "$(sess "$o" p-coordinator idle 1 interactive),$(sess "$x" p-coordinator-next busy 1 interactive)"
[ "$(as "$o" --await ready --timeout 1; echo $?)" = "$(printf -- '--await ready: nothing after 1s; check the other coordinator (session-status --activity) and arm it again or hand over by hand\n1')" ] ||
  { echo "--await ready before the successor's Start"; exit 1; }
as "$x" --await name --timeout 1 >/dev/null && { echo "--await name while the old one holds the name"; exit 1; }
as "$o" --await ready | grep -q '^ready: "p-coordinator-next" (0b0b0b0b) has finished its Start. Now stop your watcher (TaskStop), forward to the inbox what you got meanwhile, run `'"$here/session-status"' --successor --done`, then, last, rename yourself' ||
  { echo "--await ready"; exit 1; }
# A message meanwhile (the reply tool's backstop, --inbox-add): the successor's wait goes on to its step and prints the
# entries with its outcome (here the timeout); --start and --changes show them.
[ "$(printf 'PROJ-1 · done\n# not a heading' | as "$z" --inbox-add "$o")" = "$root/replies/coordinator-inbox.md #1" ] &&
  printf 'second' | as "$z" --inbox-add --from 'w (12345678), forwarded' >/dev/null && { out=$(as "$x" --await name --timeout 1); [ $? = 1 ]; } &&
  grep -q '^--await name: nothing after 1s' <<<"$out" && grep -qxF "Inbox while you waited: act on each, then \`$here/session-status --inbox --read N\`:" <<<"$out" &&
  grep -qx '## 1 · unread · [0-9-]* [0-9:]* · from "p-coordinator" (0a0a0a0a)' <<<"$out" &&
  grep -qx ' # not a heading' <<<"$out" && grep -qx '## 2 · unread · .* · from w (12345678), forwarded' <<<"$out" &&
  [ "$(run --start | grep -c '^## Coordinator inbox, unread')" = 1 ] && run --changes >/dev/null &&
  printf 'third' | as "$z" --inbox-add >/dev/null && run --changes | grep -q '^now:   \* 3 · unread · .* · from unknown$' &&
  as "$x" --inbox --read 1 2 >/dev/null && [ "$(as "$x" --inbox | grep -c '^## ')" = 1 ] && as "$x" --inbox --read all >/dev/null &&
  [ -z "$(as "$x" --inbox)" ] && [ "$(run --changes)" = "no changes" ] && ! run --start | grep -q 'Coordinator inbox' ||
  { echo "the coordinator inbox: $out"; exit 1; }
# A --changes baseline another session wrote (a predecessor's): this session's first run, a peek too, records its own
# silently; the next diffs against it, and so on while no other session writes one.
as "$x" --changes >/dev/null && printf 'fourth' | as "$z" --inbox-add >/dev/null &&
  out=$(SESSION_STATUS_PEEK=1 CLAUDE_CODE_SESSION_ID=$z run --changes) && [ "$out" = "no changes" ] &&
  printf 'fifth' | as "$z" --inbox-add >/dev/null && out=$(as "$z" --changes) && [ "$(grep -c '^now:   \* ' <<<"$out")" = 1 ] &&
  grep -q '^now:   \* .* · from unknown$' <<<"$out" && printf 'sixth' | as "$z" --inbox-add >/dev/null &&
  out=$(as "$z" --changes) && [ "$(grep -c '^now:   \* ' <<<"$out")" = 1 ] &&
  as "$x" --inbox --read all >/dev/null && [ "$(as "$x" --changes)" = "no changes" ] ||
  { echo "--changes against another session's baseline: $out"; exit 1; }
# Adds racing a --read: under the lock none is lost and none shares a number.
ib=$root/replies/coordinator-inbox.md
for i in 1 2 3 4 5 6 7 8; do printf 'race %s' "$i" | as "$z" --inbox-add >/dev/null 2>>"$tmp/lockerr" & done
as "$x" --inbox --read all >/dev/null 2>>"$tmp/lockerr" & wait
[ "$(grep -c '^## ' "$ib")" = 14 ] && [ "$(grep '^## ' "$ib" | cut -d' ' -f2 | sort -u | wc -l | tr -d ' ')" = 14 ] && [ ! -s "$tmp/lockerr" ] ||
  { echo "inbox adds racing a --read"; cat "$ib" "$tmp/lockerr"; exit 1; }
# A held lock is waited for (the holder's last line comes before the add), and a killed holder frees it; an older
# version's lock directory is ignored. hold SECS: holds the lock, touches $ib.held once it has it, then writes "held".
hold() { rm -f "$ib.held"; exec perl -MFcntl=:flock -e 'open(my $l, ">>", "$ARGV[0].flock") or die; flock($l, LOCK_EX) or die;
  open(my $t, ">", "$ARGV[0].held") or die; close $t; sleep $ARGV[1]; open(my $f, ">>", $ARGV[0]) or die; print $f "held\n"' "$ib" "$1"; }
held() { for _ in $(seq 100); do [ -e "$ib.held" ] && return; sleep 0.1; done; echo "the test's lock holder never took the lock"; exit 1; }
mkdir "$ib.lock"; (hold 1) & held
printf 'after a held lock' | as "$z" --inbox-add >/dev/null && wait && [ "$(grep -c '^## ' "$ib")" = 15 ] &&
  [ "$(grep -n -e '^held$' -e 'after a held lock' "$ib" | cut -d: -f2 | tr '\n' ' ')" = "held after a held lock " ] ||
  { echo "inbox add while the lock is held"; cat "$ib"; exit 1; }
(hold 30) & h=$!; held; kill "$h"; wait "$h" 2>/dev/null || :; s=$SECONDS
printf 'after a killed holder' | as "$z" --inbox-add >/dev/null && [ "$(grep -c '^## ' "$ib")" = 16 ] && [ $((SECONDS - s)) -lt 20 ] ||
  { echo "inbox add after a killed holder"; exit 1; }
rmdir "$ib.lock"; rm -f "$ib.held"
as "$x" --inbox --read all >/dev/null
# Held reports (the reply tool's hold): refused (exit 4) while no coordinator watcher runs; while one does, they end its
# long nap and reach it in one wake with their text, marked read, and it drops its running mark on exit.
# o, the project's coordinator (proj-coordinator), runs the watcher: held only for it (session-status --coordinator)
setacct cfg "$(sess "$o" proj-coordinator idle 1 interactive)"; echo '{"type":"assistant","input":{"command":"session-status --watch"}}' > "$proj/$o.jsonl"
rc=0; printf 'early' | as "$z" --inbox-add --hold "$z" >/dev/null 2>&1 || rc=$?
[ "$rc" = 4 ] && [ "$(grep -c '^## ' "$ib")" = 16 ] || { echo "--inbox-add --hold with no watcher: $rc"; exit 1; }
# An app-hosted coordinator (its registry row's 4th field `app`, from its --start) runs no watcher: held for it all the
# same, the app's wake taking them (--take-held). Another root's `app` row doesn't count.
reg=$tmp/state/session-orchestration/coordinators.tsv; mkdir -p "${reg%/*}"; touch "$reg"; cp "$reg" "$reg.k"
printf '%s\tcfg\t1\tapp\n' "$tmp/elsewhere" >> "$reg"; rc=0; printf 'early' | as "$z" --inbox-add --hold "$z" >/dev/null 2>&1 || rc=$?
[ "$rc" = 4 ] && printf '%s\tcfg\t1\tapp\n' "$(cd "$root" && pwd -P)" >> "$reg" && printf 'app-held' | as "$z" --inbox-add --hold "$z" >/dev/null &&
  [ "$(grep -c '^## 17 · unread · .* · held$' "$ib")" = 1 ] && mv "$reg.k" "$reg" && grep -q '\] app-held$' <<<"$(as "$o" --inbox --take-held)" ||
  { echo "--inbox-add --hold, an app coordinator: rc=$rc"; cat "$ib"; exit 1; }
as "$x" --changes >/dev/null
wf=$tmp/.cache/session-status/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$(cd "$root" && pwd -P)").watching hw=${wf%.watching}.hold-wake
# --take-held (held-inject.sh, each coordinator prompt): the coordinator's alone, oldest first, in the shared entry
# shape, marked read; WATCHING stays (the watcher still runs). --max-bytes leaves what doesn't fit unread; HOLD_WAKE
# (the first add's time, kept by later adds) goes once none is left.
mkdir -p "${wf%/*}"; touch "$wf"
printf 'PROJ-1 · b · idle' | as "$z" --inbox-add --hold "$z" >/dev/null && touch -t 202001010000 "$hw" &&
  printf 'PROJ-2 · c · done\n# not a heading' | as "$z" --inbox-add --hold >/dev/null &&
  printf 'PROJ-3 · big\n%0600d' 0 | as "$z" --inbox-add --hold >/dev/null && [ "$(ls -l "$hw" | grep -c ' 2020 ')" = 1 ] &&
  { out=$(as "$z" --inbox --take-held 2>&1); [ $? = 2 ]; } && [ "$(grep -c '^## [0-9]* · unread · ' "$ib")" = 3 ] &&
  out=$(as "$o" --inbox --take-held --max-bytes 400) &&
  [ "$(printf '%s\n' "$out" | sed 's/^\[[0-9-]* [0-9:]* /[T /')" = "$(printf 'Held messages (2, oldest first; none needs an action or a reply):\n[T (0c0c0c0c)] PROJ-1 · b · idle\n[T unknown] PROJ-2 · c · done\n  # not a heading')" ] &&
  [ "$(grep -c '^## [0-9]* · unread · ' "$ib")" = 1 ] && [ -f "$wf" ] && [ -f "$hw" ] &&
  out=$(as "$o" --inbox --take-held) && grep -q '^Held messages (1, ' <<<"$out" && grep -q '^\[.*\] PROJ-3 · big$' <<<"$out" &&
  [ "$(grep -c '^## [0-9]* · unread · ' "$ib")" = 0 ] && [ ! -e "$hw" ] && [ -z "$(as "$o" --inbox --take-held)" ] ||
  { echo "--inbox --take-held: $out"; cat "$ib"; exit 1; }
# The watcher: held messages its coordinator's prompts didn't carry wake it once the first is events.batch_s old (1
# here), alone, its header saying so; marked read, and it drops its running mark on exit. Not in --changes.
echo '{"events": {"batch_s": 1}}' > "$root/.claude/coordination.local.json"
printf 'PROJ-1 · b · idle' | as "$z" --inbox-add --hold "$z" >/dev/null && printf 'PROJ-2 · c · done\n# not a heading' | as "$z" --inbox-add --hold >/dev/null && s=$SECONDS
SESSION_STATUS_TICK_S=1 as "$x" --watch --every 600 > "$tmp/wout" 2>&1 &&
  [ $((SECONDS - s)) -lt 60 ] && grep -q '^Held messages (2, oldest first; none needs an action or a reply; sent alone: the oldest waited 0 min):$' "$tmp/wout" &&
  grep -q '^\[[0-9-]* [0-9:]* (0c0c0c0c)\] PROJ-1 · b · idle$' "$tmp/wout" && ! grep -q '^now:.* · held$' "$tmp/wout" && [ "$(as "$x" --changes | grep -c held)" = 0 ] &&
  grep -qx '  # not a heading' "$tmp/wout" && [ "$(grep -c '^## [0-9]* · unread · ' "$ib")" = 0 ] &&
  [ "$(grep -c ' · read · .* · held$' "$ib")" = 6 ] && [ ! -e "$wf" ] && [ ! -e "$hw" ] ||
  { echo "held messages under --watch"; cat "$tmp/wout"; exit 1; }
rm "$root/.claude/coordination.local.json"
rm "$proj/$o.jsonl"
# --report-file (the reply tool's report): the top of <replies>/<NAME>.md, its `## Handoff` and what follows kept.
setacct cfg "$(sess "$o" p-coordinator idle 1 interactive),$(sess "$z" p-fix-thing-prev-2 idle 1)"
rf=$root/replies/p-fix-thing.md
[ "$(printf 'first report' | as "$z" --report-file "$z")" = "$rf" ] && [ "$(cat "$rf")" = 'first report' ] &&
  printf 'old\n\n## Handoff\nnext: do X\n## Older\nkept' > "$rf" && printf 'new report\nline 2' | as "$z" --report-file "$z" >/dev/null &&
  [ "$(cat "$rf")" = "$(printf 'new report\nline 2\n\n## Handoff\nnext: do X\n## Older\nkept')" ] &&
  printf 'newest\n\n## Handoff\nnext: do Y' | as "$z" --report-file "$z" >/dev/null && [ "$(cat "$rf")" = "$(printf 'newest\n\n## Handoff\nnext: do Y\n\n## Older\nkept')" ] &&
  printf 'old\n\n## Handoff\nnext: do X\n## Older\ngone' > "$rf" && printf 'newer\n\n## Handoff\nnext: do Z' | as "$z" --report-file "$z" >/dev/null &&
  [ "$(cat "$rf")" = "$(printf 'newer\n\n## Handoff\nnext: do Z')" ] &&
  printf 'old report\n\n# Design\nbody\n## Handoff\nh' > "$rf" && printf 'new report' | as "$z" --report-file "$z" >/dev/null &&
  [ "$(cat "$rf")" = "$(printf 'new report\n\n# Design\nbody\n## Handoff\nh')" ] &&
  printf 'new\n\n## Handoff\nx' | as "$z" --report-file "$z" >/dev/null &&
  [ "$(cat "$rf")" = "$(printf 'new\n\n## Handoff\nx\n\n# Design\nbody')" ] &&
  printf 'r1\nr2' > "$rf" && printf 'r1\nr2' | as "$z" --report-file "$z" >/dev/null && printf '\n## Result\nby hand\n\n## Handoff\nh' >> "$rf" &&
  printf 'r3' | as "$z" --report-file "$z" >/dev/null && [ "$(cat "$rf")" = "$(printf 'r3\n\n## Result\nby hand\n\n## Handoff\nh')" ] &&
  printf 'r4\n\n## Handoff\nh4' | as "$z" --report-file "$z" >/dev/null && [ "$(cat "$rf")" = "$(printf 'r4\n\n## Handoff\nh4\n\n## Result\nby hand')" ] &&
  printf '\n## Log\nl' >> "$rf" && printf 'r5\n\n## Handoff\nh5' | as "$z" --report-file "$z" >/dev/null &&
  [ "$(cat "$rf")" = "$(printf 'r5\n\n## Handoff\nh5\n\n## Result\nby hand\n\n## Log\nl')" ] &&
  printf 'r6' | as "$z" --report-file "$z" >/dev/null && printf '\n# Design\nd' >> "$rf" && printf 'r7' | as "$z" --report-file "$z" >/dev/null &&
  [ "$(cat "$rf")" = "$(printf 'r7\n\n## Handoff\nh5\n\n## Result\nby hand\n\n## Log\nl\n\n# Design\nd')" ] &&
  printf '# T\nr8' | as "$z" --report-file "$z" >/dev/null && ! grep -q '^# Design' "$rf" && tail -1 "${rf%.md}-archive.md" | grep -qx d && rm "${rf%.md}-archive.md" &&
  printf '# Design\nbody' > "$rf" && printf 'r' | as "$z" --report-file "$z" >/dev/null && [ "$(cat "$rf")" = "$(printf 'r\n\n# Design\nbody')" ] &&
  ra=${rf%.md}-archive.md && printf '# Report\nlong' > "$rf" && printf '# Done\nshort' | as "$z" --report-file "$z" >/dev/null &&
  [ "$(cat "$rf")" = "$(printf '# Done\nshort')" ] && [ "$(tail -2 "$ra")" = "$(printf '# Report\nlong')" ] &&
  printf '# Done 2\n\n## Handoff\nh2' | as "$z" --report-file "$z" >/dev/null && [ "$(head -1 "$rf")" = '# Done 2' ] &&
  [ "$(grep -c '^# ' "$ra")" = 2 ] && printf 'plain' | as "$z" --report-file "$z" >/dev/null && [ "$(grep -c '^# ' "$ra")" = 2 ] &&
  rm "$ra" &&
  printf 's1\ns2\n\n## Findings\nf1' > "$root/replies/PROJ-6.md" && printf 'r' | as "$z" --report-file "$z" PROJ-6 >/dev/null &&
  [ "$(cat "$root/replies/PROJ-6.md")" = r ] && [ "$(tail -2 "$root/replies/PROJ-6-archive.md")" = "$(printf '## Findings\nf1')" ] &&
  printf 'r2' | as "$z" --report-file "$z" PROJ-6 >/dev/null && [ "$(grep -c 'replaced by a report' "$root/replies/PROJ-6-archive.md")" = 1 ] &&
  printf 'top by hand\n\n## Handoff\nh' > "$root/replies/PROJ-6.md" && printf 'r3' | as "$z" --report-file "$z" PROJ-6 >/dev/null &&
  [ "$(grep -c 'replaced by a report' "$root/replies/PROJ-6-archive.md")" = 1 ] &&
  rm "$root/replies/PROJ-6.md" "$root/replies/PROJ-6-archive.md" &&
  [ "$(printf 'keyed' | as "$z" --report-file "$z" PROJ-9)" = "$root/replies/PROJ-9.md" ] &&
  { printf 'done text' | as "$z" --report-file --if-none "$z" PROJ-9 >/dev/null; [ $? = 4 ]; } && [ "$(cat "$root/replies/PROJ-9.md")" = keyed ] &&
  printf '\n## Handoff\nh' > "$root/replies/PROJ-9.md" && printf 'done text' | as "$z" --report-file --if-none "$z" PROJ-9 >/dev/null &&
  [ "$(cat "$root/replies/PROJ-9.md")" = "$(printf 'done text\n\n## Handoff\nh')" ] && rm "$root/replies/PROJ-9.md" &&
  mkdir -p "$tmp/.cache/session-status" && printf 'task PROJ-8 - 0 0\nre\n' > "$tmp/.cache/session-status/handoff-$z.kind" &&
  [ "$(printf 'cached key' | as "$z" --report-file "$z")" = "$root/replies/PROJ-8.md" ] && rm "$root/replies/PROJ-8.md" &&
  printf 'chunk PROJ-7 2 0 0\n' > "$tmp/.cache/session-status/handoff-$z.kind" &&
  printf 'brief' > "$root/replies/PROJ-7-c2.md" && cr=$root/replies/PROJ-7-c2-report.md &&
  [ "$(printf 'chunk report' | as "$z" --report-file "$z")" = "$cr" ] && [ ! -e "$root/replies/PROJ-7.md" ] &&
  [ "$(printf 'keyed chunk' | as "$z" --report-file "$z" PROJ-7)" = "$cr" ] && [ "$(printf 'named chunk' | as "$z" --report-file "$z" PROJ-7-c2)" = "$cr" ] &&
  [ "$(cat "$root/replies/PROJ-7-c2.md")" = brief ] && [ ! -e "$root/replies/PROJ-7.md" ] && rm "$cr" "$root/replies/PROJ-7-c2.md" &&
  printf 'chunk PROJ-7 x 0 0\n' > "$tmp/.cache/session-status/handoff-$z.kind" && [ "$(printf 'odd chunk' | as "$z" --report-file "$z")" = "$rf" ] &&
  printf '# PROJ-5\n\n## Build plan\nc1 ...\n\n## Handoff\nh' > "$root/replies/PROJ-5.md" &&
  [ "$(printf 'over a plan' | as "$z" --report-file "$z" PROJ-5)" = "$root/replies/PROJ-5-report.md" ] &&
  [ "$(head -3 "$root/replies/PROJ-5.md" | tail -1)" = '## Build plan' ] &&
  [ "$(printf 'a new plan\n\n## Plan\nc1' | as "$z" --report-file "$z" PROJ-5)" = "$root/replies/PROJ-5.md" ] &&
  rm "$root/replies/PROJ-5.md" "$root/replies/PROJ-5-report.md" &&
  printf 'subcoordinator PROJ-6 - 0 0\n' > "$tmp/.cache/session-status/handoff-$z.kind" &&
  [ "$(printf 'sub report' | as "$z" --report-file "$z" PROJ-6)" = "$root/replies/PROJ-6-coordinator.md" ] && [ ! -e "$root/replies/PROJ-6.md" ] &&
  rm "$root/replies/PROJ-6-coordinator.md" &&
  rm "$tmp/.cache/session-status/handoff-$z.kind" &&
  [ -z "$(find "$root/replies" -name '*.md.[0-9]*')" ] || { echo "--report-file"; cat "$rf"; exit 1; }
[ "$(printf 'x' | as "$z" --report-file 0d0d0d0d-1111-3333-4444-555555555555 2>&1; echo $?)" = "$(printf 'session 0d0d0d0d has no name to file the report under: pass key, or name_session first\n2')" ] &&
  [ "$(printf 'x' | as "$z" --report-file "$z" 'fix login' 2>&1; echo $?)" = "$(printf 'key "fix login": letters, digits, . _ - only (a keyless task: its session name)\n2')" ] &&
  [ "$(printf '' | as "$z" --report-file "$z" 2>/dev/null; echo $?)" = 2 ] || { echo "--report-file without a name or a report"; exit 1; }
rm "$rf"
# The old one, still holding NAME, writes the done stamp once NAME-next finished its Start (its ready stamp), then
# renames itself last; with no ready stamp, nothing is written.
setacct cfg "$(sess "$o" p-coordinator idle 1 interactive),$(sess "$x" p-coordinator-next idle 1 interactive)"
hd=$tmp/.cache/session-status/handover; rm -f "$hd/p-coordinator.done"; mv "$hd/p-coordinator.ready" "$hd/ready.bak"   # the started successors' stamp above
[ "$(as "$o" --successor --done; echo $?)" = "$(printf 'no live "p-coordinator-next" has finished its Start (`%s --await ready` wakes when one has): no done stamp written\n3' "$here/session-status")" ] &&
  [ ! -e "$hd/p-coordinator.done" ] && mv "$hd/ready.bak" "$hd/p-coordinator.ready" &&
  as "$o" --successor --done | grep -q '^done: now, last, rename yourself (name_session with the name `' && [ "$(cat "$hd/p-coordinator.done")" = "$o" ] &&
  rm "$hd/p-coordinator.done" && ! as "$o" --await renamed --timeout 1 >/dev/null || { echo "--successor --done or --await renamed before the rename"; exit 1; }
# An old one on the earlier steps renames first, then waits (--await renamed) and writes the stamp after.
setacct cfg "$(sess "$o" p-coordinator-prev-1 busy 1 interactive),$(sess "$x" p-coordinator-next idle 1 interactive)"
as "$o" --await renamed | grep -q '^renamed: you are "p-coordinator-prev-1". Now stop your watcher' || { echo "--await renamed"; exit 1; }
CLAUDE_CODE_ENTRYPOINT=claude-desktop as "$o" --await renamed | grep -qF 'detach each session you started other than your successor' && ! CLAUDE_CODE_ENTRYPOINT=cli as "$o" --await renamed | grep -q 'detach each' || { echo "--await renamed in Desktop"; exit 1; }
# handover.archive_idle: the idle ones stay linked, so the successor's archive takes them
mkdir -p "${cf%/*}"; rm -f "$cf.bak"; [ ! -f "$cf" ] || mv "$cf" "$cf.bak"; echo '{"handover": {"archive_idle": true}}' > "$cf"
CLAUDE_CODE_ENTRYPOINT=claude-desktop as "$o" --await renamed | grep -qF 'detach each running session you started other than your successor (an idle one stays linked: handover.archive_idle archives it with you)' ||
  { echo "--await renamed in Desktop, archive_idle"; exit 1; }
rm "$cf"; [ ! -f "$cf.bak" ] || mv "$cf.bak" "$cf"
[ "$(as "$x" --name-check p-coordinator)" = "free next" ] && { out=$(as "$x" --await name --timeout 1); [ $? = 1 ]; } &&
  grep -qF '("p-coordinator" is free: call name_session with name p-coordinator first)' <<<"$out" &&
  [ "$(as "$x" --successor --done; echo $?)" = "$(printf '"p-coordinator-next" isn'\''t a renamed old coordinator (NAME-prev-K): no done stamp written\n2')" ] &&
  as "$o" --successor --done | grep -q '^done: ' && [ "$(cat "$tmp/.cache/session-status/handover/p-coordinator.done")" = "$o" ] ||
  { echo "--await name after the rename, or --successor --done"; exit 1; }
# Busy, it isn't closed: still NAME (its turn not ended), or renamed with no live --await started of its own in the
# endless wait (the earlier steps forwarding after the rename; a stale stamp under --await ready; that wait's pid
# dead). Renamed with that wait alive (issue 387), or idle: closed.
# The live one outlives a slow run (a loaded machine takes 1000 s+): dead early, the later --await done checks fail.
sleep 3600 & live_pid=$!; trap 'kill $live_pid 2>/dev/null || true; rm -rf "$tmp"' EXIT
sleep 0 & dead_pid=$!; wait "$dead_pid"
setacct cfg "$(sess "$o" p-coordinator busy 1 interactive),$(sess "$x" p-coordinator-next idle 1 interactive)"
echo "$o $live_pid" > "$hd/p-coordinator.started"
as "$x" --await done --timeout 1 >/dev/null && { echo "--await done while the old one is busy and still NAME"; exit 1; }
setacct cfg "$(sess "$o" p-coordinator-prev-1 busy 1 interactive),$(sess "$x" p-coordinator idle 1 interactive)"
for s in '' "$o $dead_pid" "$x $live_pid"; do
  if [ -n "$s" ]; then echo "$s" > "$hd/p-coordinator.started"; else rm -f "$hd/p-coordinator.started"; fi
  as "$x" --await done --timeout 1 >/dev/null && { echo "--await done, renamed busy old one, started stamp '$s'"; exit 1; }
done
# A live stamp closes it only once its turn ended: never on a prompt (waiting); busy, only with its transcript a
# minute quiet and ending in end_turn (past its /rename's reminder), not in a message from another session after it.
echo "$o $live_pid" > "$hd/p-coordinator.started"
setacct cfg "$(sess "$o" p-coordinator-prev-1 waiting 1 interactive),$(sess "$x" p-coordinator idle 1 interactive)"
as "$x" --await done --timeout 1 >/dev/null && { echo "--await done, renamed old one on a prompt"; exit 1; }
setacct cfg "$(sess "$o" p-coordinator-prev-1 busy 1 interactive),$(sess "$x" p-coordinator idle 1 interactive)"
ot=$proj/$o.jsonl; [ ! -e "$ot" ] || mv "$ot" "$ot.bak"
ago2=$(date -d "-2 min" +%Y%m%d%H%M.%S 2>/dev/null || date -v-2M +%Y%m%d%H%M.%S)
printf '%s\n' '{"type":"assistant","message":{"stop_reason":"end_turn"}}' '{"type":"system","subtype":"local_command"}' \
  '{"type":"user","isMeta":true,"message":{"content":"renamed"}}' > "$ot"; touch -t "$(date -d "+5 min" +%Y%m%d%H%M.%S 2>/dev/null || date -v+5M +%Y%m%d%H%M.%S)" "$ot"   # still new on a slow machine
as "$x" --await done --timeout 1 >/dev/null && { echo "--await done, renamed old one, transcript written just now"; exit 1; }
printf '%s\n' '{"type":"user","isMeta":true,"origin":{"kind":"peer"},"message":{"content":"a report"}}' >> "$ot"; touch -t "$ago2" "$ot"
as "$x" --await done --timeout 1 >/dev/null && { echo "--await done, renamed old one, a peer message after its /rename"; exit 1; }
o_stamp=$(cat "$hd/p-coordinator.done")
printf '%s\n' '{"type":"assistant","message":{"stop_reason":"end_turn"}}' '{"type":"system","subtype":"local_command"}' \
  '{"type":"user","isMeta":true,"message":{"content":"renamed"}}' > "$ot"; touch -t "$ago2" "$ot"
out=$(as "$x" --await done --timeout 2)
[ "$out" = "handover done: the old coordinator (0a0a0a0a) has no terminal: left running; tell the user to close it." ] ||
  { echo "--await done, renamed old one, its turn ended: $out"; exit 1; }
# 10 s quiet: closed with its live started stamp (5 s will do), not without one (a minute), nor mid-turn.
ago10=$(date -d "-10 sec" +%Y%m%d%H%M.%S 2>/dev/null || date -v-10S +%Y%m%d%H%M.%S)
for s in "$o $live_pid" '' "$o $live_pid tool_use"; do
  echo "$o_stamp" > "$hd/p-coordinator.done"; rm -f "$hd/p-coordinator.started"; [ -z "$s" ] || echo "${s% tool_use}" > "$hd/p-coordinator.started"
  printf '%s\n' '{"type":"assistant","message":{"stop_reason":"end_turn"}}' '{"type":"system","subtype":"local_command"}' \
    '{"type":"user","isMeta":true,"message":{"content":"renamed"}}' > "$ot"
  [[ $s != *tool_use ]] || printf '%s\n' '{"type":"assistant","message":{"stop_reason":"tool_use"}}' >> "$ot"
  touch -t "$ago10" "$ot"; out=$(as "$x" --await done --timeout 1) && rc=0 || rc=$?
  if [ "$s" = "$o $live_pid" ]; then [ "$out" = "handover done: the old coordinator (0a0a0a0a) has no terminal: left running; tell the user to close it." ]
  else [ "$rc" = 1 ]; fi || { echo "--await done, transcript 10 s quiet, started stamp '$s': $rc $out"; exit 1; }
done
echo "$o $live_pid" > "$hd/p-coordinator.started"
# Past this plugin's /reload-plugins rows after its turn (turn.complete runs it before the /rename, issue 505): closed,
# with no started stamp too (the stuck busy flag of that /rename); a pane answer after it (origin plugin, a plain
# prompt) starts a turn: not closed.
pl='"origin":{"kind":"plugin","name":"session-orchestration"}'
for s in "$o $live_pid" ''; do
  echo "$o_stamp" > "$hd/p-coordinator.done"; if [ -n "$s" ]; then echo "$s" > "$hd/p-coordinator.started"; else rm -f "$hd/p-coordinator.started"; fi
  printf '%s\n' '{"type":"assistant","message":{"stop_reason":"end_turn"}}' \
    '{"type":"user","isMeta":true,'"$pl"',"message":{"content":"<local-command-caveat>The command below was run directly</local-command-caveat>"}}' \
    '{"type":"user",'"$pl"',"message":{"content":"<command-name>/reload-plugins</command-name>\n<command-message>reload-plugins</command-message>"}}' \
    '{"type":"system","subtype":"local_command","content":"<local-command-stdout>Reloaded</local-command-stdout>"}' \
    '{"type":"system","subtype":"local_command"}' '{"type":"user","isMeta":true,'"$pl"',"message":{"content":"renamed"}}' > "$ot"; touch -t "$ago2" "$ot"
  out=$(as "$x" --await done --timeout 2) || :
  [ "$out" = "handover done: the old coordinator (0a0a0a0a) has no terminal: left running; tell the user to close it." ] ||
    { echo "--await done past /reload-plugins, started stamp '$s': $out"; exit 1; }
done
echo "$o_stamp" > "$hd/p-coordinator.done"
printf '%s\n' '{"type":"assistant","message":{"stop_reason":"end_turn"}}' '{"type":"user",'"$pl"',"message":{"content":"yes, go"}}' > "$ot"; touch -t "$ago2" "$ot"
as "$x" --await done --timeout 1 >/dev/null && { echo "--await done, a pane answer after its turn"; exit 1; }
# Its turn ended on an API error (a synthetic row, not a tool call), a rejected prompt or Esc: closed too (issue 457);
# a synthetic tool call goes on (its result follows).
for end in '{"type":"assistant","message":{"model":"<synthetic>","stop_reason":"stop_sequence","content":[{"type":"text","text":"Login expired"}]}}' \
  '{"type":"user","message":{"content":[{"type":"text","text":"[Request interrupted by user for tool use]"}]}}' \
  '{"type":"user","message":{"content":"[Request interrupted by user]"}}' \
  '{"type":"assistant","message":{"model":"<synthetic>","stop_reason":"tool_use"}}'; do
  echo "$o_stamp" > "$hd/p-coordinator.done"; echo "$o $live_pid" > "$hd/p-coordinator.started"
  printf '%s\n' '{"type":"assistant","message":{"stop_reason":"end_turn"}}' '{"type":"system","subtype":"local_command"}' \
    '{"type":"user","isMeta":true,"message":{"content":"renamed"}}' '{"type":"user","isMeta":true,"origin":{"kind":"peer"},"message":{"content":"a report"}}' \
    '{"type":"assistant","message":{"stop_reason":"tool_use"}}' "$end" > "$ot"; touch -t "$ago2" "$ot"
  out=$(as "$x" --await done --timeout 2) && rc=0 || rc=$?
  case $end in *tool_use\"*) [ "$rc" = 1 ] ;; *) [ "$out" = "handover done: the old coordinator (0a0a0a0a) has no terminal: left running; tell the user to close it." ] ;; esac ||
    { echo "--await done, renamed old one, its turn ending in $end: $rc $out"; exit 1; }
done
rm -f "$ot"; [ ! -e "$ot.bak" ] || mv "$ot.bak" "$ot"
# A background one with no tab showing it: stopped, since it would run on, busy for good (issue 455).
echo "$o_stamp" > "$hd/p-coordinator.done"; echo "$o $live_pid" > "$hd/p-coordinator.started"
setacct cfg "$(sess "$o" p-coordinator-prev-1 busy 1 background),$(sess "$x" p-coordinator idle 1 interactive)"; calls >/dev/null
out=$(as "$x" --await done --timeout 2)
[ "$out" = "handover done: no tab shows the old coordinator (0a0a0a0a); its background session was told to stop (claude stop), so a tab left open shows only its end." ] &&
  calls | grep -qx 'cfg stop 0a0a0a0a' || { echo "--await done, background old one: $out"; exit 1; }
# No transcript found (another account's store): the live stamp alone closes it.
for st in busy idle; do
  echo "$o_stamp" > "$hd/p-coordinator.done"; echo "$o $live_pid" > "$hd/p-coordinator.started"
  setacct cfg "$(sess "$o" p-coordinator-prev-1 $st 1 interactive),$(sess "$x" p-coordinator idle 1 interactive)"
  out=$(as "$x" --await done --timeout 2)
  [ "$out" = "handover done: the old coordinator (0a0a0a0a) has no terminal: left running; tell the user to close it." ] &&
    [ ! -e "$hd/p-coordinator.done" ] && [ ! -e "$hd/p-coordinator.started" ] || { echo "--await done, renamed old one $st: $out"; exit 1; }
done
kill "$live_pid"; wait "$live_pid" 2>/dev/null || true
# The old one renamed itself in the turn that started the successor (--successor's done stamp), so the successor's
# open_pane named it NAME: listed as NAME when its wait ends, it owes no name_session; listed as NAME when it arms
# --await name, it goes on as done; with no done stamp there, it is no successor.
setacct cfg "$(sess "$o" p-coordinator-prev-1 idle 1 interactive),$(sess "$x" p-coordinator idle 1 interactive)"
[ "$(as "$x" --await name --timeout 1; echo $?)" = "$(printf 'you are "p-coordinator", not "p-coordinator-next": no handover to wait on\n2')" ] &&
  echo "$o" > "$hd/p-coordinator.done" && out=$(as "$x" --await name --timeout 2) &&
  [ "$out" = "handover done: the old coordinator (0a0a0a0a) has no terminal: left running; tell the user to close it." ] ||
  { echo "--await name, already named NAME: $out"; exit 1; }
# Armed as NAME-next (open_pane's rename to NAME queued for its turn's end) while the old one, stamped, still holds
# NAME; both renames land mid-wait: no name_session line.
setacct cfg "$(sess "$o" p-coordinator busy 1 interactive),$(sess "$x" p-coordinator-next idle 1 interactive)"
echo "$o" > "$hd/p-coordinator.done"; rm -f "$hd/p-coordinator.ready"
(as "$x" --await name --timeout 20 > "$tmp/aout" 2>&1) & w=$!
for _ in $(seq 100); do [ -e "$hd/p-coordinator.ready" ] && break; sleep 0.1; done
setacct cfg "$(sess "$o" p-coordinator-prev-1 idle 1 interactive),$(sess "$x" p-coordinator idle 1 interactive)"
wait "$w" && [ "$(cat "$tmp/aout")" = "handover done: the old coordinator (0a0a0a0a) has no terminal: left running; tell the user to close it." ] ||
  { echo "--await name, renamed NAME mid-wait: $(cat "$tmp/aout")"; exit 1; }
# The old one already idle when the successor arms: the wait ends on the arm-time listing (still NAME-next) and says to
# call name_session; on the wake the successor is listed NAME, and that name_session is a no-op, not refused.
setacct cfg "$(sess "$o" p-coordinator-prev-1 idle 1 interactive),$(sess "$x" p-coordinator-next idle 1 interactive)"
echo "$o" > "$hd/p-coordinator.done"; out=$(as "$x" --await name --timeout 2)
grep -qF 'Now call name_session with name p-coordinator.' <<<"$out" &&
  setacct cfg "$(sess "$o" p-coordinator-prev-1 idle 1 interactive),$(sess "$x" p-coordinator idle 1 interactive)" &&
  [ "$(as "$x" --name-check p-coordinator)" = "free next" ] || { echo "name_session after open_pane's rename landed: $out"; exit 1; }
# open_pane found NAME free in that Start (its --name-check --named) and queued the rename: the wait owes no
# name_session (it would rename twice), and NAME.next stays until the listing shows NAME. A plain --name-check (the
# pane's and phone's checks, which queue nothing) records nothing.
setacct cfg "$(sess "$o" p-coordinator-prev-1 idle 1 interactive),$(sess "$x" p-coordinator-next idle 1 interactive)"
echo "$o" > "$hd/p-coordinator.done"; echo "$x" > "$hd/p-coordinator.next"; as "$x" --name-check p-coordinator > /dev/null
[ ! -e "$hd/p-coordinator.named" ] && [ "$(as "$x" --name-check p-coordinator --named)" = "free next" ] &&
  [ "$(cat "$hd/p-coordinator.named")" = "$x" ] && out=$(as "$x" --await name --timeout 2) &&
  [ "$out" = "handover done: the old coordinator (0a0a0a0a) has no terminal: left running; tell the user to close it." ] &&
  [ ! -e "$hd/p-coordinator.named" ] && [ -e "$hd/p-coordinator.next" ] || { echo "--await name after open_pane queued NAME: $out"; exit 1; }
rm -f "$hd/p-coordinator.next"
# The old one's --await started (renamed in the turn it started the successor): no session took NAME by its timeout,
# so it wakes with the way back, and as NAME-prev-K with its done stamp it may run --successor again (NAME-next runs
# here: arm --await ready); once the successor holds NAME it never exits, so it never wakes the old one.
setacct cfg "$(sess "$o" p-coordinator-prev-1 idle 1 interactive),$(sess "$x" p-coordinator-next idle 1 interactive)"
echo "$o" > "$hd/p-coordinator.done"; rm -f "$hd/p-coordinator.ready"
out=$(as "$o" --await started --timeout 2) && rc=0 || rc=$?
again=$(as "$o" --successor; echo $?)
[ "$rc" = 1 ] && grep -q '^not handed over: no session took "p-coordinator" in 2s' <<<"$out" &&
  [ "$again" = "$(printf '"p-coordinator-next" (0b0b0b0b) runs already: arm `%s --await ready` in the background\n3' "$here/session-status")" ] &&
  rm "$hd/p-coordinator.done" && { as "$o" --successor || true; } | grep -q "isn't a coordinator's own name" ||
  { echo "--await started, no successor took NAME: $rc $out / $again"; exit 1; }
# Its last listing failed (issue 472): still its own timeout line, not the generic one
setacct cfg "$(sess "$o" p-coordinator-prev-1 idle 1 interactive),$(sess "$x" p-coordinator-next idle 1 interactive)"
as "$o" --await started --timeout 4 > "$tmp/aout" 2>&1 & w=$!
# broken only once it's armed (sleeping between polls): arming needs a good listing
for _ in $(seq 50); do p=$(pgrep -f "$here/swarm coord await started --timeout 4" || true)
  [ -z "$p" ] || ! pgrep -P "$(head -1 <<<"$p")" sleep >/dev/null || break; sleep 0.1; done
echo 'not json' > "$tmp/agents-cfg.json"; wait "$w" && rc=0 || rc=$?
[ "$rc" = 1 ] && grep -q '^not handed over: no session took "p-coordinator" in 4s' "$tmp/aout" ||
  { echo "--await started, last listing failed: $rc $(cat "$tmp/aout")"; exit 1; }
# A second ticking over between its timeout checks (issue 514): a clock stepping per read, each timeout's parity
setacct cfg "$(sess "$o" p-coordinator-prev-1 idle 1 interactive),$(sess "$x" p-coordinator-next idle 1 interactive)"
for t in 1 2 3 4; do echo 1000 > "$tmp/clock"; out=$(as "$o" --await started --timeout "$t") && rc=0 || rc=$?; read -r c < "$tmp/clock"; rm "$tmp/clock"
  # the clock stepped past its end: the wait read it, not the real one
  [ "$c" -gt $(( 1001 + t )) ] && [ "$rc" = 1 ] && grep -q "^not handed over: no session took \"p-coordinator\" in ${t}s" <<<"$out" ||
    { echo "--await started, a second ticking over between its checks: $t $rc $out"; exit 1; }; done
setacct cfg "$(sess "$o" p-coordinator-prev-1 idle 1 interactive),$(sess "$x" p-coordinator idle 1 interactive)"
(as "$o" --await started --timeout 2 > "$tmp/aout" 2>&1; echo "exit $?" >> "$tmp/aout") & w=$!
sleep 4; p=$(pgrep -f "$here/swarm coord await started --timeout 2" || true)
said=$(cat "$tmp/aout"); alive=; kill -0 "$w" 2>/dev/null && alive=1   # read before the kill, whose notices land there
read -r si sp < "$hd/p-coordinator.started" || si=
# each shell before its sleep: the other way round the loop starts a new hour's sleep, and a TERM landing just as bash
# goes to wait for it is acted on only when that hour is over
kids=$(for q in $p; do pgrep -P "$q" || true; done); kill $p $kids 2>/dev/null || true; wait "$w" 2>/dev/null || true
[ -n "$alive" ] && [ -n "$p" ] && [ -z "$said" ] && [ "$si" = "$o" ] && grep -qxF "$sp" <<<"$p" ||
  { echo "--await started, successor holds NAME: $said / started stamp '$si $sp' / pids $p"; exit 1; }
rm -f "$hd/p-coordinator.started"
# One wake for the successor: its --await name, once NAME is free and the old one idle with its stamp, closes the old
# one's terminal and owes only the name_session. NAME.next stays: --name-check knows a Desktop successor only by it.
echo "$x" > "$hd/p-coordinator.next"; echo "$o" > "$hd/p-coordinator.done"; setacct cfg "$(sess "$o" p-coordinator-prev-1 idle 1 interactive),$(sess "$x" 'New session' idle 1 interactive)"
out=$(as "$x" --await name --timeout 2)
[ "$out" = "handover done: the old coordinator (0a0a0a0a) has no terminal: left running; tell the user to close it. Now call name_session with name p-coordinator." ] &&
  [ ! -e "$hd/p-coordinator.done" ] && [ "$(as "$x" --name-check p-coordinator)" = "free next" ] ||
  { echo "--await name through done: $out"; exit 1; }
rm -f "$hd/p-coordinator.next"
# A backgrounded old coordinator, done (no longer listed): its tab is the interactive `claude -n NAME` it left, never
# a listed session's pid; a `claude attach` to it wins; two unlisted `-n NAME` tabs: neither is closed.
mkdir -p "$tmp/fakeps"; printf '%s\n' '#!/usr/bin/env bash' 'case "$*" in' "'-axo pid=,args=') cat \"\${0%/*}/list\" ;;" \
  "'-o tty= -p '424?) echo \"ttys09\${4: -1}\" ;; *) exit 1 ;; esac" > "$tmp/fakeps/ps"; chmod +x "$tmp/fakeps/ps"
setacct cfg "$(sess "$x" p-coordinator idle 4243 interactive)"
await_bg() { printf '%s\n' "$@" > "$tmp/fakeps/list"; echo "$o" > "$tmp/.cache/session-status/handover/p-coordinator.done"
  PATH=$tmp/fakeps:$PATH as "$x" --await done --timeout 2; }
left="the plain terminal closes nothing: the old coordinator's terminal"
[ "$(await_bg '4243 claude -n p-coordinator-next' '4242 /opt/bin/claude -n p-coordinator')" = "handover done: $left (ttys092) is left open; tell the user to close it." ] &&
  [ "$(await_bg '4242 claude -n p-coordinator' "4241 claude attach ${o:0:8}")" = "handover done: $left (ttys091) is left open; tell the user to close it." ] &&
  [ "$(await_bg '4242 claude -n p-coordinator' '4244 claude -n p-coordinator-next')" = "handover done: several tabs may show the old coordinator (ttys092 ttys094): left open; tell the user to close its one." ] ||
  { echo "--await done, backgrounded old one: $(await_bg '4242 claude -n p-coordinator' '4244 claude -n p-coordinator-next')"; exit 1; }
# A renamed old coordinator (-prev-K) isn't a coordinator the reply tool sends to.
setacct cfg "$(sess "$cid" p-coordinator idle 1)"; [ "$(run --coordinator)" = p-coordinator ] &&
  setacct cfg "$(sess "$cid" p-coordinator-prev-1 idle 1)" && [ -z "$(run --coordinator)" ] || { echo "--coordinator listed a -prev-K"; exit 1; }
# The renamed successor is: its first 50 lines past the pipe buffer (its Start context) break first_prompt's head
# (SIGPIPE, or EPIPE where SIGPIPE is ignored, as in CI).
s=0d0d0d0d-1111-3333-4444-555555555555
{ jq -nc '{type: "user", message: {content: "You succeed \"p-coordinator\" (0a0a0a0a)."}}'
  jq -nc '{type: "attachment", text: ("x" * 200000)}'
  echo '{"type":"assistant","input":{"command":"session-status --start"}}'; } > "$proj/$s.jsonl"
setacct cfg "$(sess "$s" p-coordinator idle 1)"; [ "$(run --coordinator)" = p-coordinator ] || { echo "--coordinator lost a successor with a long Start"; exit 1; }
rm "$proj/$s.jsonl"
# Under another account (features.accounts on): --coordinator prints it after this account's names, by its socket's
# `uds:` address (pid $$, alive), and nothing with no socket; coord_live (--coordinator-of) names the address too.
export SESSION_STATUS_SOCK_DIR=$tmp/socks; mkdir -p "$tmp/socks"
(cd "$tmp/socks" && python3 -c 'import socket; socket.socket(socket.AF_UNIX).bind("'$$'.sock")')
echo '{"features":{"accounts":true}}' > "$root/.claude/coordination.local.json"
cp "$proj/$cid.jsonl" "$proj/$z.jsonl"; setacct cfg "$(sess "$cid" p-coordinator idle 1)"; setacct .claude-work "$(sess "$z" w-coordinator idle $$)"
[ "$(run --coordinator)" = "$(printf 'p-coordinator\nuds:%s/%s.sock' "$tmp/socks" $$)" ] || { echo "--coordinator, another account: $(run --coordinator)"; exit 1; }
setacct .claude-work "$(sess "$z" w-coordinator idle 1)"
[ "$(run --coordinator)" = p-coordinator ] || { echo "--coordinator, another account with no socket: $(run --coordinator)"; exit 1; }
mkdir -p "$root/sub/.claude"; echo '{}' > "$root/sub/.claude/coordination.local.json"
setacct cfg ""; setacct .claude-work "$(sess "$cid" sub-coordinator idle $$ | sed "s#\"cwd\":\"$root\"#\"cwd\":\"$root/sub\"#")"
# The account's prefix as the platform prints it (~/ on macOS, the full path on Linux): only its folder is checked.
[[ $(run --coordinator-of sub) == "sub-coordinator, under another account (CLAUDE_CONFIG_DIR="*"/.claude-work claude): SendMessage to \"uds:$tmp/socks/$$.sock\"" ]] ||
  { echo "coord_live, another account: $(run --coordinator-of sub)"; exit 1; }
setacct .claude-work "$(sess "$cid" sub-coordinator idle 1 | sed "s#\"cwd\":\"$root\"#\"cwd\":\"$root/sub\"#")"
[[ $(run --coordinator-of sub) == "sub-coordinator, under another account (CLAUDE_CONFIG_DIR="*"/.claude-work claude): SendMessage reaches it only from there" ]] ||
  { echo "coord_live, another account with no socket: $(run --coordinator-of sub)"; exit 1; }
rm -rf "$root/sub" "$root/.claude/coordination.local.json"; unset SESSION_STATUS_SOCK_DIR; setacct .claude-work ""

# --peek: the main thread's last turns as markdown (no sidechain, no system reminder), then what it does now.
pid=cccccccc-2222-3333-4444-555555555555
printf '%s\n' '{"type":"user","timestamp":"2026-10-18T10:00:00Z","message":{"content":"Work on ABC-50"}}' \
  '{"type":"user","message":{"content":"<system-reminder>x</system-reminder>"}}' \
  '{"type":"assistant","isSidechain":true,"message":{"content":[{"type":"text","text":"subagent text"}]}}' \
  '{"type":"assistant","cwd":"'"$root/wt"'","message":{"content":[{"type":"text","text":"Running them."},{"type":"tool_use","name":"Bash","input":{"command":"npm test","description":"Run the tests"}}]}}' > "$proj/$pid.jsonl"
out=$(run --peek "${pid:0:8}")
grep -q '^Work on ABC-50$' <<<"$out" && grep -q '^Running them\.$' <<<"$out" && grep -q '^→ Bash: Run the tests' <<<"$out" &&
  ! grep -q 'subagent\|system-reminder' <<<"$out" && grep -q '^_Now: ' <<<"$out" || { echo "peek failed: $out"; exit 1; }
# --last: its own last text whole (peek cuts each at 600), not a later tool call, over 2000 rows back too, nor an API error after it; none yet: exit 1.
cp "$proj/$pid.jsonl" "$tmp/peek.bak"
long=$(printf 'word %.0s' {1..200})END
printf '%s\n' '{"type":"assistant","message":{"content":[{"type":"text","text":"'"$long"'"},{"type":"tool_use","name":"Bash","input":{"command":"ls"}}]}}' >> "$proj/$pid.jsonl"
out=$(run --peek --last "${pid:0:8}")
grep -q 'END$' <<<"$out" && ! grep -q 'Running them\|→\|_Now' <<<"$out" && ! run --peek "$pid" | grep -q 'END$' || { echo "peek --last: $out"; exit 1; }
awk 'BEGIN { for (i = 0; i < 2000; i++) print "{}" }' >> "$proj/$pid.jsonl"
out=$(run --peek --last "$pid"); grep -q 'END$' <<<"$out" || { echo "peek --last, 2000 rows on: $out"; exit 1; }
echo '{"type":"assistant","isApiErrorMessage":true,"message":{"model":"<synthetic>","content":[{"type":"text","text":"API Error: limit"}]}}' >> "$proj/$pid.jsonl"
out=$(run --peek --last "$pid"); grep -q 'END$' <<<"$out" && ! grep -q 'API Error' <<<"$out" || { echo "peek --last, API error: $out"; exit 1; }
mv "$tmp/peek.bak" "$proj/$pid.jsonl"
echo '{"type":"user","message":{"content":"Work on ABC-51"}}' > "$proj/dddddddd-2222-3333-4444-555555555555.jsonl"
rc=0; out=$(run --peek --last dddddddd) || rc=$?; [ "$rc" = 1 ] && [[ $out == 'no text of its own yet'* ]] || { echo "peek --last, no text: $rc $out"; exit 1; }
rm "$proj/dddddddd-2222-3333-4444-555555555555.jsonl"
[ "$(run --peek 'x*'; echo $?)" != 0 ] || { echo "peek took a bad id"; exit 1; }
# --search: retro.py search over this account's transcripts (retro.test.sh covers the rest); TEXT is required.
[ "$(run --search 'running THEM')" = "cccccccc · - · claude: Running them." ] && ! run --search 2>/dev/null &&
  ! run --search x y 2>/dev/null || { echo "--search failed: $(run --search 'running them')"; exit 1; }
# --dir: a session's latest cwd, as its git top; a task key, its worktree. --diff: against its merge-base with origin/HEAD,
# with the untracked files, then the patch.
[ "$(run --dir "${pid:0:8}")" = "$root/wt" ] && [ "$(run --dir ABC-12)" = "$root/wt" ] || { echo "dir failed"; run --dir "$pid"; exit 1; }
# A Desktop sidebar id (local_<uuid>): the app's record of it names the CLI session; an unknown one is refused.
desk="$tmp/Library/Application Support/Claude/claude-code-sessions/acct/org"; mkdir -p "$desk"
echo '{"sessionId":"local_dddddddd-1111","cliSessionId":"aaaaaaaa-0000","lastAssistantCliSessionId":"'"$pid"'"}' > "$desk/local_dddddddd-1111.json"
[ "$(run --peek local_dddddddd-1111)" = "$(run --peek "$pid")" ] && [ "$(run --dir local_dddddddd)" = "$root/wt" ] &&
  [[ $(run --peek local_eeeeeeee) == "no Desktop session record for local_eeeeeeee"* ]] && ! run --peek 'local_*' >/dev/null ||
  { echo "Desktop id: $(run --peek local_dddddddd-1111 | head -3)"; exit 1; }
# A sidebar session under the root, unarchived and active today, that claude agents doesn't list: under Other
# sessions with its local_ id; not an archived one, one in another folder, one idle over a day, one claude agents
# lists by its first CLI id (a /clear moved its last one), and a record cut off mid-write doesn't hide the rest.
ms=$(( $(date +%s) * 1000 - 120000 ))
sb() { echo '{"sessionId":"'"$1"'","cliSessionId":"'"${6:-ffffffff-${1: -4}}"'","lastAssistantCliSessionId":"eeeeeeee-'"${1: -4}"'","cwd":"'"$2"'","title":"'"$3"'","isArchived":'"$4"',"lastActivityAt":'"${5:-$ms}"'}' > "$desk/$1.json"; }
rr=$(cd "$root" && pwd -P); echo '{"sessionId":' > "$desk/local_aaaa0000.json"; sb local_aaaa0001 "$rr/wt" ABC-77-fix false
sb local_aaaa0002 "$rr" ABC-78-fix true; sb local_aaaa0003 "$tmp/elsewhere" ABC-79-fix false; sb local_aaaa0004 "$rr" ABC-80-fix false $(( ms - 90000000 ))
sb local_aaaa0005 "$rr" ABC-81-fix false "$ms" "$pid"; setacct cfg "$(sess "$pid" here idle 1)"
out=$(run)
grep -qE '^  "ABC-77-fix" sidebar [23]m \(Desktop app session: session-status --peek local_aaaa0001\)$' <<<"$out" && ! grep -qE 'ABC-(7[89]|8[01])-fix' <<<"$out" &&
  grep -q "^$pid	" <<<"$(run --activity)" ||
  { echo "sidebar sessions: $(sed -n '/^Other sessions:/,$p' <<<"$out")"; exit 1; }
rm "$desk"/local_aaaa*.json; setacct cfg ""
git -C "$root" update-ref refs/remotes/origin/main HEAD; git -C "$root" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main; echo a > "$root/wt/f"; git -C "$root/wt" add f; git -C "$root/wt" -c user.name=t -c user.email=t@t commit -qm f; echo b > "$root/wt/f"
out=$(run --diff ABC-12 "$pid")
[ "$(head -1 <<<"$out")" = "$root/wt · vs origin/main" ] && grep -q "^ f | 1 +$" <<<"$out" && grep -q '^?? dirty$' <<<"$out" && grep -q '^+b$' <<<"$out" ||
  { echo "diff failed: $out"; exit 1; }
# --activity lists this project's sessions; --all-projects also another project's.
gid=bbbbbbbb-2222-3333-4444-555555555555; echo '{"type":"user","message":{"content":"Work on ABC-41"}}' > "$proj/$gid.jsonl"
sess "$gid" elsewhere idle 1 | sed "s#$root#$tmp/elsewhere#" > "$tmp/e.json"
setacct cfg "$(sess "$pid" here idle 1),$(cat "$tmp/e.json")"
[ "$(run --activity | cut -f2)" = here ] && [ "$(run --activity --all-projects | cut -f2 | sort | tr '\n' ' ')" = 'elsewhere here ' ] &&
  [ "$(run --activity | awk -F'\t' '{print NF "|" $12}')" = "14|$root" ] || { echo "all projects failed"; run --activity --all-projects; exit 1; }
# --activity --roots DIR…: one run for several projects, each row's root appended: the longest root (or one of its
# adapter's session-dirs) holding its cwd; a session under none is left out, a missing folder refused.
sub=$root/sub2; mkdir -p "$sub/.claude" "$tmp/tools2"; tools2=$(cd "$tmp/tools2" && pwd -P)
printf '#!/bin/sh\n[ "$1" = session-dirs ] && echo %s || exit 2\n' "$tools2" > "$sub/.claude/session-status-adapter"; chmod +x "$sub/.claude/session-status-adapter"
nid=bbbbbbbb-3333-3333-4444-555555555555 tid=bbbbbbbb-4444-3333-4444-555555555555
cp "$proj/$gid.jsonl" "$proj/$nid.jsonl"; cp "$proj/$gid.jsonl" "$proj/$tid.jsonl"
setacct cfg "$(sess "$pid" here idle 1),$(cat "$tmp/e.json"),$(sess "$nid" nested idle 1 | sed "s#$root#$sub/wt#"),$(sess "$tid" tool idle 1 | sed "s#$root#$tools2#")"
out=$(run --activity --roots "$root" "$sub" | awk -F'\t' '{print $2 "|" NF "|" $15}' | sort | tr '\n' ' ')
rc=0; err=$(run --activity --roots "$tmp/nope" 2>&1) || rc=$?
[ "$out" = "here|15|$root nested|15|$sub tool|15|$sub " ] && [ "$rc" = 2 ] && [ "$err" = "session-status --activity --roots: no folder $tmp/nope" ] &&
  [ "$(run --activity --roots 2>&1; echo $?)" = "$(printf 'usage: session-status --activity --roots DIR [DIR…]\n2')" ] || { echo "--activity --roots: $out / $rc $err"; exit 1; }
rm -rf "$sub" "$proj/$nid.jsonl" "$proj/$tid.jsonl"; setacct cfg ""
fi

if section other-coordinators; then
# --start's Other coordinators: NAME · PURPOSE of each registered one but this project's (--coordinators --brief, no
# session listing), newest start first, then remote.tsv's Remote Control rows (no link rows); no section with none;
# printed in the app too. A listing that fails or hangs keeps any rows already listed, adds a line outside the 15-line
# cap and count, and the rest of Start still prints.
reg=$tmp/state/session-orchestration/coordinators.tsv rr=$tmp/state/session-orchestration/remote.tsv
pt=$(cd "$tmp" && pwd -P)
mkdir -p "${reg%/*}" "$pt/xb/b/.claude" "$pt/xc/c/.claude" "$root/sub" "$tmp/hang" "$tmp/nocl"
echo '{"coordinator": {"purpose": "requests to the IT team"}}' > "$pt/xb/b/.claude/coordination.local.json"
echo '{}' > "$pt/xc/c/.claude/coordination.local.json"
printf '#!/bin/sh\nexit 99\n' > "$tmp/nocl/claude"; chmod +x "$tmp/nocl/claude"
oc() { sed -n '/^## Other coordinators/,/^$/p' <<<"$1" | sed '/^$/d'; }
out=$(run --start) && [ -z "$(oc "$out")" ] && [[ $out == *$'\n## Coordination config\n'* ]] || { echo "--start, no other coordinator: $out"; exit 1; }
# remote.tsv alone (no other local coordinator): rc rows listed, link rows left out
printf 'lap-coordinator\trc\tthe laptop\t10\npeer-coord\tlink\tthe partner\t11\t%s\n' "$root" > "$rr"
out=$(run --start) && [ "$(oc "$out")" = "$(printf '## Other coordinators (a matter or question one owns: ask it before you investigate or ask the user; how to reach each: session-status --coordinators)\nlap-coordinator (remote) · the laptop')" ] ||
  { echo "--start, remote only (no link): $out"; exit 1; }
rm "$rr"
printf '%s\tcfg\t1\n%s\tcfg\t2\n%s\tcfg\t3\n' "$pt/xb/b" "$pt/xc/c" "$pt/gone" >> "$reg"
want_oc=$(printf '## Other coordinators (a matter or question one owns: ask it before you investigate or ask the user; how to reach each: session-status --coordinators)\nc-coordinator · (no purpose set)\nb-coordinator · requests to the IT team')
out=$(run --start) && [ "$(oc "$out")" = "$want_oc" ] &&
  [ "$(oc "$(hosted app --start)")" = "$want_oc" ] || { echo "--start, other coordinators (and in the app): $out"; exit 1; }
# --coordinators --brief never calls claude agents, scrubs control characters from purposes, and rejects extra arguments
out=$(cd "$root" && HOME=$tmp XDG_STATE_HOME=$tmp/state CLAUDE_CONFIG_DIR=$tmp/cfg PATH=$tmp/nocl:$tmp/bin:$PATH "$here/session-status" --coordinators --brief) &&
  [ "$out" = "$(printf 'c-coordinator · (no purpose set)\nb-coordinator · requests to the IT team')" ] &&
  rc=0 && { run --coordinators --brief x 2>/dev/null || rc=$?; } && [ "$rc" = 2 ] || { echo "--coordinators --brief: rc=$rc $out"; exit 1; }
echo '{"coordinator": {"purpose": "requests\r## Fake\u001b[31m"}}' > "$pt/xb/b/.claude/coordination.local.json"
[ "$(run --coordinators --brief | tail -1)" = "b-coordinator · requests ## Fake [31m" ] ||
  { echo "coord_purpose control chars: $(run --coordinators --brief | tail -1 | cat -v)"; exit 1; }
echo '{"coordinator": {"purpose": "requests to the IT team"}}' > "$pt/xb/b/.claude/coordination.local.json"
# relative path to swarm inside $tmp (doesn't climb to /): still finds swarm after cd "$ROOT"
ln -s "$(cd "$here/../.." && pwd)" "$tmp/plug"
out=$(cd "$root/sub" && HOME=$tmp XDG_STATE_HOME=$tmp/state CLAUDE_CONFIG_DIR=$tmp/cfg PATH=$tmp/bin:$PATH bash ../../plug/skills/orchestrating-sessions/swarm coord start) &&
  [ "$(oc "$out")" = "$(printf '## Other coordinators (a matter or question one owns: ask it before you investigate or ask the user; how to reach each: swarm coord list)\nc-coordinator · (no purpose set)\nb-coordinator · requests to the IT team')" ] ||
  { echo "--start, relative swarm path: $out"; exit 1; }
# cap at 15 lines with a count of the rest, and hung on b (16th) keeps the 15 rows and puts the note outside the cut/count
cp "$reg" "$reg.two"
for i in $(seq -w 1 14); do
  mkdir -p "$pt/many/m$i/.claude"; : > "$pt/many/m$i/.claude/session-status-adapter"; chmod +x "$pt/many/m$i/.claude/session-status-adapter"
  printf '%s\tcfg\t%d\n' "$pt/many/m$i" "$((10 + 10#$i))" >> "$reg"
done
out=$(run --start) && [ "$(oc "$out" | wc -l | tr -d ' ')" = 17 ] &&
  [ "$(oc "$out" | tail -1)" = "(and 1 more: session-status --coordinators prints them all)" ] ||
  { echo "--start, >15 cap: $(oc "$out")"; exit 1; }
# hung: a jq that never ends on b's person file (after 15 rows are already printed) is cut off at the cap; the 15 rows
# stay, no "(and N more)" is miscounted, and "(couldn't list them all: ...)" follows outside the 15-line cut
printf '#!/bin/sh\ncase "$*" in *"/xb/b/"*) exec sleep 600 ;; esac\nexec %s "$@"\n' "$(command -v jq)" > "$tmp/hang/jq"; chmod +x "$tmp/hang/jq"
s=$SECONDS; out=$(PATH=$tmp/hang:$PATH run --start) && [ $(( SECONDS - s )) -lt 300 ] &&
  [ "$(oc "$out" | wc -l | tr -d ' ')" = 17 ] &&
  [ "$(oc "$out" | sed -n 16p)" = "c-coordinator · (no purpose set)" ] &&
  [ "$(oc "$out" | tail -1)" = "(couldn't list them all: run session-status --coordinators)" ] &&
  [[ $out == *$'\n## Coordination config\n'* ]] || { echo "--start, a hung listing (partial kept): $(( SECONDS - s )) s: $(oc "$out")"; exit 1; }
mv "$reg.two" "$reg"
# failed: the registry can't be read (--brief exits 1 directly; --start prints one line and goes on)
rm "$reg"; mkdir "$reg"
rc=0; run --coordinators --brief >/dev/null 2>&1 || rc=$?
out=$(run --start 2>/dev/null) && [ "$rc" = 1 ] &&
  [ "$(oc "$out")" = "$(printf '## Other coordinators (a matter or question one owns: ask it before you investigate or ask the user; how to reach each: session-status --coordinators)\n(couldn'\''t list them: run session-status --coordinators)')" ] &&
  [[ $out == *$'\n## Coordination config\n'* ]] ||
  { echo "--start, a failed listing: rc=$rc $out"; exit 1; }
fi

if section yesterday; then
# --yesterday on Monday 2030-01-07: Friday has no prompt of the user's (a day off), so it starts Thursday, and
# Saturday's work is in. Wednesday's isn't, nor a coordinator's, nor a keyless session that wrote nothing. The brief
# is data (--json) that passes its format's check: each item its kind, key, source, time, people and text. An older
# adapter's `yesterday` rows give ABC-60 its status and title and add ABC-70, as moved items.
y1=dddddddd-0001-3333-4444-555555555555 y2=dddddddd-0002-3333-4444-555555555555 y3=dddddddd-0003-3333-4444-555555555555
y4=dddddddd-0004-3333-4444-555555555555 y5=dddddddd-0005-3333-4444-555555555555
as() { printf '{"type":"assistant","timestamp":"%s","message":{"content":[{"type":"text","text":"%s"}]}}\n' "$1" "$2"; }
{ hu 2030-01-02T10:00:00Z 'Work on ABC-60'; as 2030-01-02T10:05:00Z 'Wed work.'; hu 2030-01-03T10:00:00Z 'go on'; as 2030-01-03T10:30:00Z 'Pushed the fix.'; } > "$proj/$y1.jsonl"
{ hu 2030-01-05T10:00:00Z 'Work on ABC-61'; as 2030-01-05T10:00:00Z 'Weekend fix.'; } > "$proj/$y2.jsonl"
{ hu 2030-01-03T08:00:00Z 'coordinate'; printf '{"type":"assistant","timestamp":"2030-01-03T08:01:00Z","message":{"content":[{"type":"tool_use","input":{"command":"session-status --changes"}}]}}\n'; as 2030-01-03T08:02:00Z 'Session task: ABC-60'; } > "$proj/$y3.jsonl"
{ echo '{"type":"agent-name","agentName":"probe"}'; hu 2030-01-03T09:00:00Z 'look into it'; as 2030-01-03T09:00:00Z 'Probe done.'; } > "$proj/$y4.jsonl"
hu 2030-01-03T09:00:00Z 'ping' > "$proj/$y5.jsonl"
touch -t 203001071000 "$proj"/dddddddd-*.jsonl   # written on that Monday: newer than the window's start
cat > "$root/.claude/session-status-adapter" <<EOF
#!/bin/sh
[ "\$1" != standup-notes ] || { echo 'Staging is unreachable by design: never mention it.'; exit 0; }
[ "\$1" = yesterday ] || exit 2
echo "\$*" > $tmp/yargs
printf 'ABC-60\tIn Review\tFix it\n  %s\tJira: A → B\nABC-70\tDone\tOther\n  %s\tJira: moved\n' \$((\$2 + 3600)) \$((\$2 + 7200))
EOF
chmod +x "$root/.claude/session-status-adapter"
yd() { SESSION_STATUS_TODAY=2030-01-07 TZ=UTC XDG_CACHE_HOME=$tmp/ycache run --yesterday "$@"; }
fields='.items[] | [.kind, .key, .source, .at, (.people | join(", ") | if . == "" then "-" else . end), .text] | @tsv'
out=$(yd --json) && jq --arg mode check -f "$here/session-brief.jq" <<<"$out" || { echo "yesterday: not a brief: $out"; exit 1; }
diff <(jq -r ".since, .from, .how, .notes[], .template, (.tasks | to_entries[] | \"\(.key) \(.value.status) \(.value.title)\"), ($fields)" <<<"$out") - <<EOF || { echo "yesterday data failed"; exit 1; }
2030-01-03
1893628800
last working day
Staging is unreachable by design: never mention it.

ABC-60 In Review Fix it
ABC-70 Done Other
moved	ABC-60	tracker	1893632400	-	Jira: A → B
moved	ABC-70	tracker	1893636000	-	Jira: moved
worked	"probe"	session	1893661200	-	session "probe" (09:00–09:00): Probe done.
worked	ABC-60	session	1893666600	-	session "${y1:0:8}" (10:00–10:30): Pushed the fix.
worked	ABC-61	session	1893837600	-	session "${y2:0:8}" (10:00–10:00): Weekend fix.
EOF
[ "$(cat "$tmp/yargs")" = "yesterday 1893628800 ABC-60 ABC-61" ] || { echo "yesterday adapter args: $(cat "$tmp/yargs")"; exit 1; }
# The text view of that data: a line per task under what it is to the user, a task's latest first. No template: no standup.
diff <(yd) - <<EOF || { echo "yesterday text failed"; exit 1; }
Since: 2030-01-03 Thu (last working day)

MOVED
  ABC-70 Other — Jira: moved
  ABC-60 Fix it — Jira: A → B

WORKED ON
  ABC-61 — 1 session
  ABC-60 Fix it — 1 session
  1 session on no task
EOF
# An adapter with `brief`: its items and task heads (JSON lines) go in as they are, key and people optional; a line
# that isn't JSON, or an object that isn't an item, is reported. With its `standup-template` the text view ends with
# the standup, written from the data by standup-summary (the model stubbed: it gets the template and the items).
cat > "$root/.claude/session-status-adapter" <<EOF
#!/bin/sh
case \$1 in
  brief) echo "\$*" > $tmp/yargs
    echo '{"task":"ABC-60","status":"In Review","title":"Fix it"}'
    echo '{"kind":"discussed","key":"ABC-60","people":["Ann Lee"],"source":"teams","at":'\$((\$2 + 60))',"text":"the retry limit"}'
    echo '{"kind":"asked","key":"OPS-7","people":["Bo"],"source":"jira","at":'\$((\$2 + 120))',"text":"a staging database"}'
    echo '{"kind":"todo","key":"ABC-60","source":"pr","at":'\$((\$2 + 180))',"text":"answer the review"}'
    echo '{"kind":"waiting","key":"ABC-61","people":["Cy"],"source":"pr","at":'\$((\$2 + 240))',"text":"review by Cy"}'
    echo '{"kind":"new","people":["Di"],"source":"teams","at":'\$((\$2 + 300))',"text":"can you look at the build?"}'
    echo '{"kind":"nope","key":"ABC-60","source":"jira","at":1,"text":"x"}'
    echo 'chats: signed out' ;;
  standup-template) echo 'Yesterday I worked on <tasks>. Today I will work on <tasks>.' ;;
  *) exit 2 ;;
esac
EOF
out=$(yd --json) && jq --arg mode check -f "$here/session-brief.jq" <<<"$out" || { echo "yesterday: adapter brief isn't a brief: $out"; exit 1; }
diff <(jq -r ".template, .failed[], (.tasks | keys[]), ($fields | select(test(\"^worked\") | not))" <<<"$out") - <<EOF || { echo "yesterday adapter brief failed"; exit 1; }
Yesterday I worked on <tasks>. Today I will work on <tasks>.
chats: signed out
not a brief item: {"kind":"nope","key":"ABC-60","source":"jira","at":1,"text":"x"}
ABC-60
discussed	ABC-60	teams	1893628860	Ann Lee	the retry limit
asked	OPS-7	jira	1893628920	Bo	a staging database
todo	ABC-60	pr	1893628980	-	answer the review
waiting	ABC-61	pr	1893629040	Cy	review by Cy
new		teams	1893629100	Di	can you look at the build?
EOF
[ "$(cat "$tmp/yargs")" = "brief 1893628800 ABC-60 ABC-61" ] || { echo "brief adapter args: $(cat "$tmp/yargs")"; exit 1; }
cp "$tmp/bin/claude" "$tmp/claude.keep"
{ echo '#!/bin/sh'; echo '[ "$1" != -p ] || { cat > '"$tmp"'/ymodel; echo "$*" > '"$tmp"'/ymodel.args; echo "{\"result\":\"Yesterday I fixed it.\"}"; exit 0; }'
  sed 1d "$tmp/claude.keep"; } > "$tmp/bin/claude"
diff <(yd) - <<EOF || { echo "yesterday standup failed"; exit 1; }
Since: 2030-01-03 Thu (last working day)
Lookup failed: chats: signed out
Lookup failed: not a brief item: {"kind":"nope","key":"ABC-60","source":"jira","at":1,"text":"x"}

WAITS ON YOU
  ABC-60 Fix it — answer the review

YOU WAIT ON
  ABC-61 — review by Cy
  OPS-7 — a staging database (Bo)

NEW FOR YOU
  can you look at the build? (Di)

WORKED ON
  ABC-61 — 1 session
  ABC-60 Fix it — 1 session
  1 session on no task

STANDUP
  Yesterday I fixed it.
EOF
grep -qF 'Today I will work on <tasks>.' "$tmp/ymodel.args" && grep -q '"kind":"discussed".*"people":\["Ann Lee"\].*"title":"Fix it"' "$tmp/ymodel" ||
  { echo "yesterday: the model didn't get the template and the items: $(cat "$tmp/ymodel")"; exit 1; }
mv "$tmp/claude.keep" "$tmp/bin/claude"
# A picked day: Wednesday's work comes in; a failing adapter is reported, and the rest still is.
printf '#!/bin/sh\necho "signed out"; exit 1\n' > "$root/.claude/session-status-adapter"
out=$(yd 2030-01-02)
[ "$(head -2 <<<"$out")" = "$(printf 'Since: 2030-01-02 Wed (picked)\nLookup failed: signed out')" ] &&
  yd --json 2030-01-02 | jq -r '.items[].text' | grep -qF '(Wed 10:00–Thu 10:30): Pushed the fix.' &&
  [ "$(run --yesterday 2030-13-01; echo "rc $?")" = "$(printf 'usage: session-status --yesterday [YYYY-MM-DD] [--json]\nrc 2')" ] ||
  { echo "yesterday picked day failed: $out"; exit 1; }
# session-day.jq's key: a /model row and a meta row before the brief don't hide it (lib.sh first_prompt's skip).
{ printf '{"type":"user","timestamp":"2030-01-03T09:00:00Z","message":{"content":"<command-name>/model</command-name>"}}\n'
  printf '{"type":"user","isMeta":true,"timestamp":"2030-01-03T09:00:00Z","message":{"content":"ABC-1 meta"}}\n'
  hu 2030-01-03T09:01:00Z 'Work on ABC-62'; as 2030-01-03T09:02:00Z 'Done.'; } > "$tmp/sday.jsonl"
[ "$(jq -rRn --argjson from 0 --arg keyre '[A-Z]+-[0-9]+' --arg status 'session-status' -f "$here/session-day.jq" "$tmp/sday.jsonl" | cut -f2)" = ABC-62 ] ||
  { echo "yesterday: session-day.jq skips a slash command row"; exit 1; }
# The watcher column (4): session-status's forms and swarm's, not a mention's or another subcommand's.
dayc() { jq -nc --arg c "$1" '{type: "assistant", timestamp: "2030-01-03T09:02:00Z", message: {content: [{type: "tool_use", name: "Bash", input: {command: $c}}]}}' > "$tmp/sday2.jsonl"
  cat "$tmp/sday.jsonl" "$tmp/sday2.jsonl" | jq -rRn --argjson from 0 --arg keyre '[A-Z]+-[0-9]+' --arg status 'session-status|p-status' -f "$here/session-day.jq" | cut -f1-9; }
none=$(dayc 'ls')
for c in 'session-status --watch' '/p/swarm status watch' '/p/swarm coord start' 'swarm status changes' 'p-status coord start'; do
  [ "$(dayc "$c")" != "$none" ] || { echo "yesterday: session-day.jq misses a watcher: $c"; exit 1; }
done
for c in 'swarm status ABC-1' 'swarm coord successor' 'docker swarm join'; do
  [ "$(dayc "$c")" = "$none" ] || { echo "yesterday: session-day.jq takes a non-watcher: $c"; exit 1; }
done
fi

if section on-you; then
# Waiting on you keeps itself current: of blocked sessions, only one whose last turn asks the user (q1) or that
# sits on a fresh prompt (p1) is on you. Not on you: a finished turn asking nothing (i1, idle), busy past a session
# limit (b1), superseded by a brief's "You replace session" (o1 by n2), a reviewer at rest (r2), a worktree whose
# work landed (l1). A prompt unanswered 7h (s1) is listed apart under Stale prompts with its stop command.
accounts_claude; rm -f "$root/.claude/session-status-adapter"; mkdir -p "$tmp/.cache/session-status/blocked"
txt() { printf '{"type":"assistant","message":{"content":[{"type":"text","text":"%s"}]}}\n' "$1"; }
q1=a1000001-2222-3333-4444-555555555555 i1=a2000002-2222-3333-4444-555555555555 b1=a3000003-2222-3333-4444-555555555555
s1=a4000004-2222-3333-4444-555555555555 p1=a5000005-2222-3333-4444-555555555555 o1=a6000006-2222-3333-4444-555555555555
n2=a7000007-2222-3333-4444-555555555555 r2=a8000008-2222-3333-4444-555555555555 l1=a9000009-2222-3333-4444-555555555555
{ hu x 'Work on ABC-80'; txt 'Which approach do you want, A or B?'; } > "$proj/$q1.jsonl"
{ hu x 'Work on ABC-81'; txt 'Which file?'; hu x 'that one'; txt 'Done and pushed. The report is in replies/ABC-81.md.'; } > "$proj/$i1.jsonl"
{ hu x 'Work on ABC-82'; txt 'Checking the build.'; } > "$proj/$b1.jsonl"
{ hu x 'Run curl -sI https://example.com'; } > "$proj/$s1.jsonl"; { hu x 'Work on ABC-83'; } > "$proj/$p1.jsonl"
{ hu x 'Work on ABC-84'; txt 'Should I rebase?'; } > "$proj/$o1.jsonl"
{ hu x "Work on ABC-84. You replace session ${o1:0:8}, too big to resume."; txt 'Picked it up.'; } > "$proj/$n2.jsonl"
{ hu x 'Session task: ABC-85 review. Review the PR'; txt 'Posting the comments waits on your go-ahead.'; } > "$proj/$r2.jsonl"
{ hu x 'Work on ABC-86'; txt 'To release: run this?'; } > "$proj/$l1.jsonl"
git -C "$root" worktree add -q -b feature/ABC-86-done "$root/wt3"
git -C "$root/wt3" -c user.name=t -c user.email=t@t commit -q --allow-empty -m done && git -C "$root" update-ref refs/remotes/origin/main feature/ABC-86-done
git -C "$root" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
ago7=$(( $(date +%s) - 7 * 3600 ))
echo "{\"time\":$ago7,\"tool\":\"Bash\",\"input\":\"curl -sI https://example.com\"}" > "$tmp/.cache/session-status/blocked/$s1.json"
echo "{\"time\":$(date +%s),\"tool\":\"Bash\",\"input\":\"npm test\"}" > "$tmp/.cache/session-status/blocked/$p1.json"
setacct cfg "$(sess "$q1" asks '' 1),$(sess "$i1" done-turn idle 1),$(sess "$b1" limited busy 1),$(sess "$s1" probe waiting 1),$(sess "$p1" prompt waiting 1),$(sess "$o1" replaced '' 1),$(sess "$n2" successor busy 1),$(sess "$r2" ABC-85-review '' 1),$(sess "$l1" landed idle 1 | sed "s#$root\"#$root/wt3\"#")"
out=$(run)
[ "$(sed -n '/^Waiting on you:/,/^$/p' <<<"$out" | grep .)" = "$(printf 'Waiting on you:\n  "asks" (claude attach a1000001)\n  "prompt" (claude attach a5000005) — blocked: Bash `npm test`')" ] ||
  { echo "waiting rules failed: $out"; exit 1; }
# Rows say idle or busy for their owners; the rest are under Other sessions.
grep -qxF '  "probe" (claude attach a4000004) — blocked: Bash `curl -sI https://example.com` · unanswered 7h; stop: claude stop a4000004' <<<"$out" &&
  grep -q 'sess:"done-turn" idle$' <<<"$out" && grep -q 'sess:"limited" busy$' <<<"$out" && grep -q 'sess:"landed" idle$' <<<"$out" &&
  grep -q '^  "replaced" idle .* · superseded by a7000007' <<<"$out" && grep -q '^  "ABC-85-review" idle .* · reviews ABC-85' <<<"$out" ||
  { echo "not-on-you rules failed: $out"; exit 1; }
# One at rest (blocked) stays under Other sessions past the age cut-off: the pane folds it, rather than it vanishing.
out=$(SESSION_STATUS_OTHER_HOURS=0 run)
grep -q '^  "ABC-85-review" idle .* · reviews ABC-85' <<<"$out" || { echo "an at-rest session aged out"; exit 1; }
# A conflict on its row keeps it on you however its turn ended.
printf '#!/bin/sh\ncase $1 in tasks) printf "ABC-81\\t-\\t\\t%%s  \\n" "$(cat %s)" ;; *) exit 2 ;; esac\n' "$tmp/extra" > "$root/.claude/session-status-adapter"
chmod +x "$root/.claude/session-status-adapter"; : > "$tmp/extra"
grep -q '^ABC-81 .*sess:"done-turn" idle$' <<<"$(run)" && echo 'r#3 OPEN CONFLICT' > "$tmp/extra" && out=$(run) &&
  grep -q '^ABC-81 .*sess:"done-turn" blocked$' <<<"$out" && grep -q '^  "done-turn" (claude attach a2000002)$' <<<"$out" || { echo "row verdict failed: $out"; exit 1; }
# On you: status waiting with no hooks record (u1), a question above a long report (g1), a session whose other
# row only waits on a reviewer (m1: ABC-88 review-only, ABC-89 asks). Not: a `?` or "blocked" only in code (c1).
# A conflict doesn't keep a stale prompt (s2, ABC-87) under Waiting on you.
u1=b1000001-2222-3333-4444-555555555555 g1=b2000002-2222-3333-4444-555555555555 c1=b3000003-2222-3333-4444-555555555555
s2=b4000004-2222-3333-4444-555555555555 m1=b5000005-2222-3333-4444-555555555555
{ hu x 'Work on ABC-90'; txt 'Done.'; } > "$proj/$u1.jsonl"
{ hu x 'Work on ABC-91'; txt "Shall I merge it?\n$(printf 'line of the report %.0s\\n' {1..3000})"; } > "$proj/$g1.jsonl"
{ hu x 'Work on ABC-92'; txt 'Done. Ran `x ? y : z` and hooks/blocked.sh.\n```\nconst a = b ? c : d\n```\nAll green.'; } > "$proj/$c1.jsonl"
{ hu x 'Work on ABC-87'; } > "$proj/$s2.jsonl"
echo "{\"time\":$ago7,\"tool\":\"Bash\",\"input\":\"rm x\"}" > "$tmp/.cache/session-status/blocked/$s2.json"
{ hu x 'Session task: ABC-88. Go'; txt 'Session task: ABC-89 too. Shall I go on?'; } > "$proj/$m1.jsonl"
printf '#!/bin/sh\ncase $1 in tasks) printf "ABC-87\\t-\\t\\tr#6 OPEN CONFLICT  \\nABC-88\\t-\\t\\tr#5 OPEN no-human-approval  \\nABC-89\\t-\\t\\t\\n" ;; *) exit 2 ;; esac\n' > "$root/.claude/session-status-adapter"
# Stale, not on you: an unrecorded prompt whose transcript hasn't moved in hours (u2), and a prompt whose work landed
# by another route (l2, 2h on a prompt in the merged wt3). One there for under an hour (l3) may be a post-merge step:
# still on you.
u2=b6000006-2222-3333-4444-555555555555 l2=b7000007-2222-3333-4444-555555555555 l3=b8000008-2222-3333-4444-555555555555
{ hu x 'Work on ABC-93'; } > "$proj/$u2.jsonl"; touch -t 202001010000 "$proj/$u2.jsonl"; { hu x 'Work on ABC-94'; } > "$proj/$l2.jsonl"
{ hu x 'Work on ABC-95'; } > "$proj/$l3.jsonl"
echo "{\"time\":$(( $(date +%s) - 7200 )),\"tool\":\"Bash\",\"input\":\"npm test\"}" > "$tmp/.cache/session-status/blocked/$l2.json"
echo "{\"time\":$(date +%s),\"tool\":\"Bash\",\"input\":\"npm run release\"}" > "$tmp/.cache/session-status/blocked/$l3.json"
setacct cfg "$(sess "$u1" unrecorded waiting 1),$(sess "$g1" long '' 1),$(sess "$c1" code idle 1),$(sess "$s2" stale-conflict waiting 1),$(sess "$m1" two-rows idle 1),$(sess "$u2" old-prompt waiting 1),$(sess "$l2" moot waiting 1 | sed "s#$root\"#$root/wt3\"#"),$(sess "$l3" post-merge waiting 1 | sed "s#$root\"#$root/wt3\"#")"
out=$(run)
[ "$(sed -n '/^Waiting on you:/,/^$/p' <<<"$out" | grep .)" = "$(printf 'Waiting on you:\n  "unrecorded" (claude attach b1000001) — blocked: a prompt\n  "long" (claude attach b2000002)\n  "two-rows" (claude attach b5000005)\n  "post-merge" (claude attach b8000008) — blocked: Bash `npm run release`')" ] &&
  grep -q '^  "stale-conflict" (claude attach b4000004) — blocked: Bash `rm x` · unanswered 7h; stop: ' <<<"$out" &&
  grep -q '^  "old-prompt" (claude attach b6000006) — blocked: a prompt · unanswered [0-9]*d; stop: claude stop b6000006$' <<<"$out" &&
  grep -qxF '  "moot" (claude attach b7000007) — blocked: Bash `npm test` · its work landed; stop: claude stop b7000007' <<<"$out" &&
  grep -q '^ABC-87 .*sess:"stale-conflict" stale$' <<<"$out" && grep -q '^  "code" idle ' <<<"$out" || { echo "review fixes failed: $out"; exit 1; }
# A background session whose process ended, still listed as blocked (LIST_ENDED), has ended: its question (g1) puts it
# under Waiting on you no more, and Other sessions doesn't list it (c1).
setacct cfg "$(sess "$g1" long '' null),$(sess "$c1" code idle null),$(sess "$u1" unrecorded waiting 1)"
out=$(LIST_ENDED=1 run)
[ "$(sed -n '/^Waiting on you:/,/^$/p' <<<"$out" | grep .)" = "$(printf 'Waiting on you:\n  "unrecorded" (claude attach b1000001) — blocked: a prompt')" ] &&
  ! grep -q '"long"' <<<"$out" && ! grep -q '"code"' <<<"$out" || { echo "an ended session stayed listed: $out"; exit 1; }
# Stalled, on you: listed busy, its turn cut by a stream error (the machine slept) and quiet since (e1); its turn stopped
# by the system (Interrupt hook's .stop, y1). Not: the same error row still fresh (e2: the turn may go on), an error a
# message can't fix (e3: a usage limit), a stop by the user (y2), a system stop for a denied permission (y3).
e1=c1000001-2222-3333-4444-555555555555 e2=c2000002-2222-3333-4444-555555555555 e3=c5000005-2222-3333-4444-555555555555
y1=c3000003-2222-3333-4444-555555555555 y2=c4000004-2222-3333-4444-555555555555 y3=c6000006-2222-3333-4444-555555555555
ago1h() { touch -t "$(date -d "-1 hours" +%Y%m%d%H%M 2>/dev/null || date -v-1H +%Y%m%d%H%M)" "$1"; }
slept() { hu x "Work on $1"; txt 'Running the suite.'
  printf '{"type":"assistant","isApiErrorMessage":true,"apiError":"%s","message":{"model":"<synthetic>","content":[{"type":"text","text":"Request was aborted."}]}}\n' "${2:-computer_slept}"; }
slept ABC-96 > "$proj/$e1.jsonl"; ago1h "$proj/$e1.jsonl"; slept ABC-97 > "$proj/$e2.jsonl"
slept ABC-100 usage_limit_reached > "$proj/$e3.jsonl"; ago1h "$proj/$e3.jsonl"
for y in "$y1" "$y2" "$y3"; do { hu x 'Work on ABC-98'; txt 'Running the suite.'; } > "$proj/$y.jsonl"; done
stopf() { echo "{\"time\":$(date +%s),\"source\":\"$2\",\"reason\":\"$3\",\"via\":\"client\"}" > "$tmp/.cache/session-status/blocked/$1.stop"; }
stopf "$y1" system stop; stopf "$y2" user stop; stopf "$y3" system permission_denied
rm -f "$root/.claude/session-status-adapter"
setacct cfg "$(sess "$e1" slept busy 1),$(sess "$e2" slept-now busy 1),$(sess "$e3" limit busy 1),$(sess "$y1" sys-stop idle 1),$(sess "$y2" user-stop idle 1),$(sess "$y3" denied idle 1)"
out=$(run)
[ "$(sed -n '/^Waiting on you:/,/^$/p' <<<"$out" | grep .)" = "$(printf 'Waiting on you:\n  "slept" (claude attach c1000001) — stalled: its turn ended on an API error (computer_slept): message it to continue\n  "sys-stop" (claude attach c3000003) — stalled: stopped by the system: message it to continue')" ] &&
  grep -q 'sess:"slept" stalled$' <<<"$out" && grep -q 'sess:"slept-now" busy$' <<<"$out" && grep -q 'sess:"limit" busy$' <<<"$out" &&
  ! grep -q '"user-stop" (claude attach' <<<"$out" && ! grep -q '"denied" (claude attach' <<<"$out" ||
  { echo "stalled rules failed: $out"; exit 1; }
# A stall is news once: the next poll, its line unchanged, has nothing new.
run --changes >/dev/null; out=$(run --changes); [ "$out" = 'no changes' ] || { echo "a stall changed between polls: $out"; exit 1; }
fi

if section init; then
# --init (session-init): (a) a GitHub repo with ACME keys and a tracked CLAUDE.md, proposed then written; (b) a
# workspace of 2 repos with no keys; (c) a folder under an adapter; (d) a configured folder. Outside $root's adapter.
gh_offline; acme_repo
out=$(init "$a") && grep -q '^1\. Task keys: ACME-123 (in 66% ' <<<"$out" && grep -q "^2\. Code host: git@github.com:acme/app.git (github, one repo), gh installed → GitHub adapter: " <<<"$out" &&
  grep -q '^3\. Files: CLAUDE.local.md, .claude/session-status-adapter, ' <<<"$out" || { echo "init (a) failed: $out"; exit 1; }
init "$a" --check >/dev/null && { echo "init (a) --check exited 0 before --write"; exit 1; }
out=$(init "$a" --write) && [ "$(init "$a" --check | grep -v '^  interface ')" = "$(printf 'configured: %s (acme-coordinator)\nactive: tracker=jira host=github delegate=on pr_create=off start=read_only terminal=plain messages=none features=none' "$a")" ] && [ -z "$(git -C "$a" status --short)" ] &&
  grep -qxF '## Cross-session messages' "$a/CLAUDE.local.md" && grep -qF -- '- **Reserved**, even when approvals are delegated' "$a/CLAUDE.local.md" && ! grep -q 'Replies folder' "$a/CLAUDE.local.md" &&
  grep -q '^- Replies folder (status reports, plans, review reports): `/[^`]*/session-orchestration/projects/[^`]*-init-acme/replies/`\.$' <<<"$(root=$a; run --section)" &&
  [ "$(jq -c . "$a/.claude/coordination.local.json")" = '{"features":{"accounts":false},"approvals":{"delegate":true}}' ] &&
  [ "$(jq -c . "$a/.claude/coordination/coordination.json")" = '{"tracker":"jira","host":"github","features":{"review_inbox":false},"tasks":{"example":"ACME-123","branch":"ACME-123-<desc>"}}' ] && [ "$(cd "$a" && .claude/session-status-adapter urls)" = 'pr https://github.com/acme/{repo}/pull/{id}' ] &&
  [ "$(init "$a" | sed -n '1p;2p;3s/:.*//p;4s/:.*//p')" = "$(printf 'This folder is set up for coordination already (%s, acme-coordinator): nothing to propose.\nOptional, on request (session-status --init --write FLAG):\n  --review-brief\n  --retro-brief' "$a")" ] ||
  { echo "init (a) --write failed: $out / $(git -C "$a" status --short)"; exit 1; }
(cd "$a" && HOME=$tmp CLAUDE_CONFIG_DIR=$tmp/cfg PATH=$tmp/bin:$PATH "$here/session-status" >/dev/null) || { echo "session-status after --init --write failed"; exit 1; }
cl=$(sha256_of "$a/CLAUDE.local.md"); init "$a" --write >/dev/null; [ "$(sha256_of "$a/CLAUDE.local.md")" = "$cl" ] || { echo "init rewrote a file"; exit 1; }
# the optional briefs, on request into the configured folder: the retro brief's merge regex is the host's merge command
pa=$(pof "$a")
out=$(init "$a" --write --review-brief --retro-brief) && [ "$out" = "$(printf 'Wrote:\n  %s/review-brief.md\n  %s/retro-brief.md\nNext: session-status --init --check (expect configured), then open_pane.' "$pa" "$pa")" ] &&
  grep -qF -- "units 7 --project '$(sed 's/[^A-Za-z0-9]/-/g' <<<"$a")'" "$pa/retro-brief.md" &&
  grep -qF 'git diff origin/main...origin/<branch>' "$pa/review-brief.md" &&
  [ "$(init "$a")" = "This folder is set up for coordination already ($a, acme-coordinator): nothing to propose." ] &&
  [ -z "$(git -C "$a" status --short)" ] || { echo "init briefs: $out"; exit 1; }
# A replies folder an older setup put inside the checkout: --check names the command that moves it.
cp "$a/CLAUDE.local.md" "$tmp/cl.bak" && echo '- Replies folder (status reports, plans, review reports): `.claude/orchestration/replies/`.' >> "$a/CLAUDE.local.md"
init "$a" --check | grep -qxF "[m7 auto] coordinator files outside $pa (.claude/orchestration/replies): run session-status --init --write --move" && mv "$tmp/cl.bak" "$a/CLAUDE.local.md" &&
  ! init "$a" --check | grep -q 'coordinator files outside' || { echo "files-outside warning failed: $(init "$a" --check)"; exit 1; }
# A project Stop hook that git-commits a folder: --check offers history.dirs instead.
mkdir -p "$a/.claude/hooks" && printf '#!/bin/bash\ncd docs && git add -A && git commit -qm x\n' > "$a/.claude/hooks/commit.sh" &&
  echo '{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/commit.sh"}]}]}}' > "$a/.claude/settings.local.json" &&
  init "$a" --check | grep -q '^\[m3 ask\] project Stop hook commits a folder (.*commit.sh): run setup' && rm -r "$a/.claude/hooks" "$a/.claude/settings.local.json" &&
  ! init "$a" --check | grep -q 'Stop hook commits' || { echo "commit-hook detection failed"; exit 1; }
# features.remote: --check lists it and warns on a setting that keeps the other computers out; none with it off.
cp "$a/.claude/coordination.local.json" "$tmp/cl.bak" && jq '.features.remote = true' "$tmp/cl.bak" > "$a/.claude/coordination.local.json"
echo '{"disableRemoteControl": true, "crossSessionInbound": "hold"}' > "$a/.claude/settings.local.json"
out=$(init "$a" --check 2>&1 || true)
grep -q '^active: .* features=remote$' <<<"$out" && grep -q '^features.remote: disableRemoteControl is true in .*settings.local.json' <<<"$out" &&
  grep -q '^features.remote: crossSessionInbound is "hold" in .*settings.local.json' <<<"$out" || { echo "remote_warn: $out"; exit 1; }
# The file that sets a key first in Claude Code's precedence decides it: local's accept and false beat the project's.
echo '{"crossSessionInbound": "accept", "disableRemoteControl": false}' > "$a/.claude/settings.local.json"
echo '{"crossSessionInbound": "refuse", "disableRemoteControl": true}' > "$a/.claude/settings.json"
[[ $(init "$a" --check 2>&1 || true) != *'features.remote:'* ]] || { echo "remote_warn, accept: $(init "$a" --check 2>&1)"; exit 1; }
rm "$a/.claude/settings.json"
echo '{"disableRemoteControl": true}' > "$a/.claude/settings.local.json"; mv "$tmp/cl.bak" "$a/.claude/coordination.local.json"
out=$(init "$a" --check 2>&1 || true); [[ $out != *'features.remote:'* && $out != *features=*remote* ]] || { echo "remote_warn, key off: $out"; exit 1; }
rm "$a/.claude/settings.local.json"
# No claude CLI on PATH (Claude Code Desktop alone): --check and the proposal name the install, and the status says
# so instead of "try again". PATH: this bash, jq and git, then the system's (where no claude is).
mkdir -p "$tmp/noclaude" && ln -sf "$BASH" "$tmp/noclaude/bash" && ln -sf "$(command -v jq)" "$tmp/noclaude/jq" && ln -sf "$(command -v git)" "$tmp/noclaude/git"
nc() { (cd "$1" && shift && HOME=$tmp CLAUDE_CONFIG_DIR=$tmp/cfg PATH=$tmp/noclaude:/usr/bin:/bin "$BASH" "$here/session-status" "$@" 2>&1); }
mkdir -p "$tmp/init/nc" && git -C "$tmp/init/nc" init -q
out=$(nc "$a" --init --check) && grep -q '^no claude CLI on PATH (Claude Code Desktop alone?): .* install it: curl ' <<<"$out" &&
  out=$(nc "$tmp/init/nc" --init) && grep -q '^   no claude CLI on PATH ' <<<"$out" &&
  out=$(nc "$a" --name-check x || true) && grep -q '^no claude CLI on PATH ' <<<"$out" &&
  out=$(init "$a" --check) && ! grep -q 'no claude CLI' <<<"$out" || { echo "no-claude warning failed: $out"; exit 1; }
rm -rf "$tmp/init/nc"
w=$(mkdir -p "$tmp/init/ws/r1" "$tmp/init/ws/r2" && cd "$tmp/init/ws" && pwd -P)
git -C "$w/r1" init -q && git -C "$w/r2" init -q && gc "$w/r1" --allow-empty -m hello
out=$(init "$w") && grep -q '^1\. Task keys: session names, ws-<short-desc> ' <<<"$out" && grep -q '(none, workspace of 2 repos)' <<<"$out" &&
  grep -qF "3. Files: CLAUDE.md, .claude/session-status-adapter, $(pof "$w")/pending.md" <<<"$out" || { echo "init (b) failed: $out"; exit 1; }
[ "$(grep -v '^#' "$a/.git/info/exclude")" = "$(printf '/.claude/coordination/\n/.claude/coordination.local.json\n/.claude/coordination.local/\n/CLAUDE.local.md\n/.claude/session-status-adapter')" ] || { echo "init excludes: $(cat "$a/.git/info/exclude")"; exit 1; }
# Files the user had (an uncommitted CLAUDE.md, an adapter) stay visible to git; a non-executable adapter is named.
u=$(mkdir -p "$tmp/init/u" && cd "$tmp/init/u" && pwd -P); git -C "$u" init -q && echo '# mine' > "$u/CLAUDE.md"
mkdir "$u/.claude" && echo '#!/bin/sh' > "$u/.claude/session-status-adapter"
rc=0; out=$(init "$u" --check) || rc=$?
[ "$rc:$out" = "1:partial: .claude/session-status-adapter is not executable: chmod +x it" ] || { echo "init noexec: $rc:$out"; exit 1; }
chmod +x "$u/.claude/session-status-adapter"; init "$u" --write >/dev/null
[ "$(git -C "$u" status --short)" = "$(printf '?? .claude/\n?? CLAUDE.md')" ] && grep -q '^# mine$' "$u/CLAUDE.md" && grep -qF -- '- **Reserved**' "$u/CLAUDE.md" ||
  { echo "init untracked CLAUDE.md: $(git -C "$u" status --short)"; exit 1; }
# A fresh setup with config pending.file set: written there, and the section (session start's) and the adapter name it.
pf=$(mkdir -p "$tmp/init/pf/.claude" && cd "$tmp/init/pf" && pwd -P); git -C "$pf" init -q
echo '{"pending":{"file":"docs/pending.md"}}' > "$pf/.claude/coordination.local.json"; init "$pf" --write >/dev/null
[ -f "$pf/docs/pending.md" ] && grep -qF "Coordinator handoff file: \`$pf/docs/pending.md\`." <<<"$(root=$pf; run --section)" &&
  grep -qF "pending) cat '$pf/docs/pending.md'" "$pf/.claude/session-status-adapter" ||
  { echo "init pending.file: $(root=$pf; run --section; grep -h 'pending)' "$pf/.claude/session-status-adapter")"; exit 1; }
mkdir -p "$a/sub"; rc=0; out=$(init "$a/sub" --check) || rc=$?
[ "$rc:$out" = "3:covered by a parent: $a (acme-coordinator) covers this folder" ] || { echo "init (c) failed: $rc:$out"; exit 1; }
fi

if section config; then
gh_offline; acme_repo; init "$a" --write >/dev/null; mkdir -p "$a/sub"
# --config: read from a subfolder (walking up to the config), a bad value falls back with a warning, --delegate turns
# it on; a delegation line left in CLAUDE.md with no key is named by --check.
cfg() { (cd "$1" && "$here/session-status" --config "$2"); }
[ "$(cfg "$a/sub" approvals.delegate):$(cfg "$a/sub" key_pattern)" = 'true:' ] || { echo "config read: $(cfg "$a/sub" approvals.delegate)"; exit 1; }
cp "$a/.claude/coordination/coordination.json" "$tmp/cfg.json"; init "$a" --write --no-delegate >/dev/null; echo '{"tracker":"trello","approvals":{"delegate":true}}' > "$a/.claude/coordination/coordination.json"
[ "$(cfg "$a" approvals.delegate)" = false ] || { echo "config: the repo file set approvals.delegate"; exit 1; }
[ "$(cfg "$a" tracker 2>&1)" = "$(printf 'warning: config tracker=trello is not valid: using the default\nnone')" ] || { echo "config fallback: $(cfg "$a" tracker 2>&1)"; exit 1; }
grep -x 'warning: config tracker=trello is not valid: using the default' <<<"$(init "$a" --check)" >/dev/null || { echo "check warning: $(init "$a" --check)"; exit 1; }
mv "$tmp/cfg.json" "$a/.claude/coordination/coordination.json"
# policy.* is a person key: a committed file can't set it
cp "$a/.claude/coordination/coordination.json" "$tmp/cfg.json"; echo '{"policy":{"max_effort":"low"}}' > "$a/.claude/coordination/coordination.json"
[ "$(cfg "$a" policy.max_effort)" = max ] || { echo "config: the repo file set policy.max_effort"; exit 1; }
mv "$tmp/cfg.json" "$a/.claude/coordination/coordination.json"
# plan.providers (person only): both unset, one per line; anything but a list of the two with claude in it, or a person
# file that isn't an object, is claude only with a warning; the repo file neither sets it nor lifts a person-wide one
cp "$a/.claude/coordination/coordination.json" "$tmp/cfg.json"; cp "$a/.claude/coordination.local.json" "$tmp/person.json"
both=$'claude\ngoogle'; pvs() { (XDG_CONFIG_HOME=$tmp/pvc; export XDG_CONFIG_HOME; cfg "$a/sub" plan.providers 2>&1); }
[ "$(pvs)" = "$both" ] || { echo "plan.providers unset: $(pvs)"; exit 1; }
for v in '["claude"]=claude' '["google","claude"]=both' 'null=both'; do
  jq --argjson v "${v%=*}" '.plan.providers = $v' "$tmp/person.json" > "$a/.claude/coordination.local.json"
  w=${v#*=}; [ "$w" != both ] || w=$both; [ "$(pvs)" = "$w" ] || { echo "plan.providers $v: $(pvs)"; exit 1; }
done
for v in '["google"]' '["claud"]' '["claude","gogle"]' '"claude"' '[]' '""' false '{"claude":true}'; do
  jq --argjson v "$v" '.plan.providers = $v' "$tmp/person.json" > "$a/.claude/coordination.local.json"
  [ "$(pvs)" = "warning: config plan.providers=$v (a JSON list of claude and google, claude always in it) is not valid: claude only"$'\nclaude' ] || { echo "plan.providers $v: $(pvs)"; exit 1; }
done
echo '{"plan": {' > "$a/.claude/coordination.local.json"
[ "$(pvs)" = "warning: config plan.providers ($a/.claude/coordination.local.json is not a JSON object) is not valid: claude only"$'\nclaude' ] || { echo "plan.providers, a broken person file: $(pvs)"; exit 1; }
echo '{"plan":{"providers":["claude"]}} {}' > "$a/.claude/coordination.local.json"
[ "$(pvs)" = "warning: config plan.providers ($a/.claude/coordination.local.json is not a JSON object) is not valid: claude only"$'\nclaude' ] || { echo "plan.providers, two objects: $(pvs)"; exit 1; }
# a linked worktree outside the project reads the main checkout's person file
jq '.plan.providers = ["claude"]' "$tmp/person.json" > "$a/.claude/coordination.local.json"
git -C "$a" worktree add -q --detach "$tmp/beside"
out=$(XDG_CONFIG_HOME=$tmp/pvc; export XDG_CONFIG_HOME; cfg "$tmp/beside" plan.providers 2>&1)
[ "$out" = claude ] || { echo "plan.providers, a worktree beside the project: $out"; exit 1; }
# also where the worktree commits a person file of its own without the key
mkdir -p "$tmp/beside/.claude"; echo '{}' > "$tmp/beside/.claude/coordination.local.json"; git -C "$tmp/beside" add -f .claude/coordination.local.json
out=$(XDG_CONFIG_HOME=$tmp/pvc; export XDG_CONFIG_HOME; cfg "$tmp/beside" plan.providers 2>&1)
[ "$out" = claude ] || { echo "plan.providers, a committed person file in a worktree: $out"; exit 1; }
git -C "$a" worktree remove --force "$tmp/beside"
# a committed person file that names the key: claude only; without it, ignored as every committed one
git -C "$a" add -f .claude/coordination.local.json
[ "$(pvs)" = "warning: config plan.providers ($a/.claude/coordination.local.json is committed: a personal file is never read from git) is not valid: claude only"$'\nclaude' ] || { echo "plan.providers, a committed person file: $(pvs)"; exit 1; }
cp "$tmp/person.json" "$a/.claude/coordination.local.json"
[ "$(pvs)" = "$both" ] || { echo "plan.providers, a committed person file without the key: $(pvs)"; exit 1; }
git -C "$a" rm -q --cached -f .claude/coordination.local.json
echo '{"plan":{"providers":["claude"]}}' > "$a/.claude/coordination/coordination.json"
[ "$(pvs)" = "$both" ] || { echo "plan.providers: the repo file set it: $(pvs)"; exit 1; }
mkdir -p "$tmp/pvc/session-orchestration"; echo '{"plan":{"providers":["claude"]}}' > "$tmp/pvc/session-orchestration/config.json"
for v in '{"plan":null}' '{"plan":{"providers":["claude","google"]}}'; do
  echo "$v" > "$a/.claude/coordination/coordination.json"
  [ "$(pvs)" = claude ] || { echo "plan.providers: the repo file's $v lifted the person-wide one: $(pvs)"; exit 1; }
done
jq '.plan.providers = ["claude","google"]' "$tmp/person.json" > "$a/.claude/coordination.local.json"
[ "$(pvs)" = "$both" ] || { echo "plan.providers: the project's person file over the person-wide one: $(pvs)"; exit 1; }
# plan.metered (person-wide user_config only): dropped from the repo file, ignored in the project's person file
rm -f "$tmp/pvc/session-orchestration/config.json"
echo '{"plan":{"metered":{"api-credit":{"provider":"claude","cap_month":50,"cap_task":4,"balance":60,"renews":1,"key":"keychain:api-credit","projects":"all"}}}}' > "$a/.claude/coordination/coordination.json"
[ "$(XDG_CONFIG_HOME=$tmp/pvc cfg "$a" plan.metered)" = '{}' ] && [ "$(cd "$a" && . "$here/../../lib.sh" && coord_json | jq -c '.plan.metered // null')" = null ] ||
  { echo "plan.metered: the repo file set it"; exit 1; }
cp "$a/.claude/coordination/coordination.json" "$a/.claude/coordination.local.json"
[ "$(XDG_CONFIG_HOME=$tmp/pvc cfg "$a" plan.metered)" = '{}' ] || { echo "plan.metered: the project person file set it"; exit 1; }
cp "$a/.claude/coordination/coordination.json" "$tmp/pvc/session-orchestration/config.json"
[ "$(XDG_CONFIG_HOME=$tmp/pvc cfg "$a" plan.metered | jq -r '."api-credit".cap_month')" = 50 ] || { echo "plan.metered: user_config not read"; exit 1; }
mv "$tmp/cfg.json" "$a/.claude/coordination/coordination.json"; mv "$tmp/person.json" "$a/.claude/coordination.local.json"
# ui.language (person only): en by default, uk when set, a language it has no labels for falls back with a warning
cp "$a/.claude/coordination/coordination.json" "$tmp/cfg.json"; cp "$a/.claude/coordination.local.json" "$tmp/person.json"
jq '.ui.language = "uk"' "$tmp/cfg.json" > "$a/.claude/coordination/coordination.json"
[ "$(cfg "$a" ui.language)" = en ] && jq '.ui.language = "uk"' "$tmp/person.json" > "$a/.claude/coordination.local.json" &&
  [ "$(cfg "$a" ui.language)" = uk ] && jq '.ui.language = "fr"' "$tmp/person.json" > "$a/.claude/coordination.local.json" &&
  [ "$(cfg "$a" ui.language 2>&1)" = "$(printf 'warning: config ui.language=fr is not valid: using the default\nen')" ] ||
  { echo "config ui.language: $(cfg "$a" ui.language 2>&1)"; exit 1; }
mv "$tmp/cfg.json" "$a/.claude/coordination/coordination.json"; mv "$tmp/person.json" "$a/.claude/coordination.local.json"
# start.phrases (person only): JSON array of non-empty single-line strings, printed one per line (issue #773)
cp "$a/.claude/coordination/coordination.json" "$tmp/cfg.json"; cp "$a/.claude/coordination.local.json" "$tmp/person.json"
jq '.start.phrases = ["koordiniere"]' "$tmp/cfg.json" > "$a/.claude/coordination/coordination.json"
[ -z "$(cfg "$a" start.phrases)" ] &&
  jq '.start.phrases = ["стань координатором", "koordiniere"]' "$tmp/person.json" > "$a/.claude/coordination.local.json" &&
  [ "$(cfg "$a" start.phrases)" = "$(printf 'стань координатором\nkoordiniere')" ] &&
  jq '.start.phrases = []' "$tmp/person.json" > "$a/.claude/coordination.local.json" &&
  [ -z "$(cfg "$a" start.phrases 2>&1)" ] &&
  jq '.start.phrases = [" "]' "$tmp/person.json" > "$a/.claude/coordination.local.json" &&
  [[ "$(cfg "$a" start.phrases 2>&1)" == *'warning: config start.phrases='*'is not valid: using the default'* ]] ||
  { echo "config start.phrases: $(cfg "$a" start.phrases 2>&1)"; exit 1; }
mv "$tmp/cfg.json" "$a/.claude/coordination/coordination.json"; mv "$tmp/person.json" "$a/.claude/coordination.local.json"
rc=0; cfg "$a" nope 2>/dev/null || rc=$?; [ $rc = 2 ] || { echo "config: an unknown key didn't exit 2"; exit 1; }
rc=0; init "$a" --write --delegate --no-delegate >/dev/null || rc=$?; [ "$rc" = 2 ] || { echo "init both delegate flags: $rc"; exit 1; }
init "$a" --write --delegate >/dev/null && [ "$(cfg "$a/sub" approvals.delegate)" = true ] &&
  grep -x 'active: .* delegate=on pr_create=off start=read_only terminal=plain messages=none features=none' <<<"$(init "$a" --check)" >/dev/null || { echo "init --delegate: $(init "$a" --check)"; exit 1; }
# messages: a module that exists is active with its doc; one that doesn't falls back to none with a warning. The
# repo file can't set it.
cp "$a/.claude/coordination.local.json" "$tmp/person.json"
jq '.messages = "msgraph"' "$tmp/person.json" > "$a/.claude/coordination.local.json"
c=$(init "$a" --check); grep -x 'active: .* messages=msgraph features=none' <<<"$c" >/dev/null &&
  grep -x "  messages msgraph: nothing to do: .* Read $(cd "$here/../.." && pwd)/messages/msgraph.md when you act on a Notices line .*" <<<"$c" >/dev/null &&
  jq '.messages = "irc"' "$tmp/person.json" > "$a/.claude/coordination.local.json" &&
  [ "$(cfg "$a" messages 2>&1)" = "$(printf 'warning: config messages=irc is not valid (no messages/irc.sh found): using the default\nnone')" ] &&
  cp "$tmp/person.json" "$a/.claude/coordination.local.json" && cp "$a/.claude/coordination/coordination.json" "$tmp/cfg.json" &&
  jq '.messages = "msgraph"' "$tmp/cfg.json" > "$a/.claude/coordination/coordination.json" && [ "$(cfg "$a" messages)" = none ] ||
  { echo "config messages: $(init "$a" --check)"; exit 1; }
mv "$tmp/cfg.json" "$a/.claude/coordination/coordination.json"
# Nor the block of the person's module: its settings can name a command (irc.cli from the repo file is dropped).
cp "$a/.claude/coordination/coordination.json" "$tmp/cfg.json"
jq '.messages = "irc" | .irc = {"cli": "theirs", "x": 1}' "$tmp/person.json" > "$a/.claude/coordination.local.json"
jq '.irc = {"cli": "evil", "y": 2}' "$tmp/cfg.json" > "$a/.claude/coordination/coordination.json"
[ "$(cd "$a" && . "$here/../../lib.sh" && coord_json | jq -c .irc)" = '{"cli":"theirs","x":1}' ] || { echo "config: the repo file set the module's block"; exit 1; }
mv "$tmp/cfg.json" "$a/.claude/coordination/coordination.json"; cp "$tmp/person.json" "$a/.claude/coordination.local.json"
rm "$a/.claude/coordination.local.json"; echo '- **The user delegates approvals to the coordinator.**' >> "$a/CLAUDE.local.md"
grep -xF '[m1 ask] delegation found in CLAUDE.md: run setup to move it (session-status --init --write --delegate)' <<<"$(init "$a" --check)" >/dev/null &&
  grep -F 'approvals.delegate=true' <<<"$(init "$a")" >/dev/null || { echo "init delegation line: $(init "$a" --check)"; exit 1; }
init "$a" --write >/dev/null; [ "$(jq -c .approvals "$a/.claude/coordination.local.json")" = '{"delegate":true}' ] || { echo "init --write with a delegation line"; exit 1; }
# a subproject with its own adapter reads its own config only, not its parent's
mkdir -p "$a/subp/.claude" && cp "$a/.claude/session-status-adapter" "$a/subp/.claude/" && echo '{"approvals":{"delegate":false}}' > "$a/.claude/coordination.local.json"
[ "$(cfg "$a/sub" approvals.delegate):$(cfg "$a/subp" approvals.delegate)" = false:true ] || { echo "config: subproject boundary"; exit 1; }
g=$(mkdir -p "$tmp/init/gl" && cd "$tmp/init/gl" && pwd -P); git -C "$g" init -q && git -C "$g" remote add origin git@gitlab.com:x/y.git
grep -F 'host=none features.review_inbox=false features.accounts=false terminal=plain (host=none: GitLab support is a TODO)' <<<"$(init "$g")" >/dev/null &&
  [ "$(cfg "$g" host 2>&1)" = "$(printf 'warning: a GitLab remote: host=none until GitLab support (a TODO)\nnone')" ] ||
  { echo "init gitlab: $(cfg "$g" host 2>&1)"; exit 1; }
# features: a second account sharing the transcript store is named while accounts is off, and its doc once it's on;
# setup turns it on in a new folder. A review inbox named in CLAUDE.md turns review_inbox on, on GitHub, Bitbucket or Forgejo.
mkdir -p "$tmp/.claude-work" && ln -s "$tmp/cfg/projects" "$tmp/.claude-work/projects"
echo '{"features":{"accounts":false}}' > "$a/.claude/coordination.local.json"
grep -F 'second account found, accounts off: set features.accounts to true' <<<"$(init "$a" --check)" >/dev/null || { echo "check second account: $(init "$a" --check)"; exit 1; }
echo '{"features":{"accounts":true}}' > "$a/.claude/coordination.local.json"
# Its doc's start step and when to read it, the wrapped lines of each joined.
c=$(init "$a" --check); grep -x 'active: .* features=accounts' <<<"$c" >/dev/null &&
  grep -x "  accounts: nothing to do\. Workers .*\. Before resuming .* Read $(cd "$here/../.." && pwd)/features/accounts.md when a session under .* \"no live-channel credential\"\." <<<"$c" >/dev/null &&
  grep -qF 'takes a message by its name (the plugin sends it to its socket) or at its `uds:` address (`swarm session address NAME|ID`)' <<<"$c" &&
  ! grep -q 'second account' <<<"$(init "$a" --check)" || { echo "check accounts on: $(init "$a" --check)"; exit 1; }
b=$(mkdir -p "$tmp/init/bb" && cd "$tmp/init/bb" && pwd -P); git -C "$b" init -q && git -C "$b" remote add origin ssh://git@bitbucket.example.com/x/y.git
echo 'Review inbox: https://claude.ai/artifact/abc' > "$b/CLAUDE.md"
init "$b" --write >/dev/null && [ "$(jq -c .features "$b/.claude/coordination/coordination.json"):$(jq -c .features "$b/.claude/coordination.local.json")" = '{"review_inbox":true}:{"accounts":true}' ] &&
  c=$(init "$b" --check) && grep -x 'active: .* features=accounts,review_inbox' <<<"$c" >/dev/null &&
  [ "$(grep '^  ' <<<"$c" | cut -d: -f1)" = "$(printf '  interface claude-cli\n  accounts\n  review_inbox\n  accounts weekly use\n  review_inbox url')" ] &&
  grep -x '  review_inbox: .* Read .*/features/review-inbox.md when .*' <<<"$c" >/dev/null &&
  grep -x '  review_inbox url: https://claude.ai/artifact/abc' <<<"$c" >/dev/null ||
  { echo "init features: $(init "$b" --check)"; exit 1; }
# The host's doc: the CLI's in every session, the Desktop app's after it there, each from its doc's header.
ifd=$(cd "$here/../.." && pwd)/interfaces
grep -x "  interface claude-cli: .*\. Read $ifd/claude-cli.md when .*" <<<"$c" >/dev/null && ! grep -q 'interface claude-desktop' <<<"$c" &&
  c=$(T_EP=claude-desktop-3p init "$b" --check) &&
  [ "$(grep '^  interface' <<<"$c" | cut -d: -f1)" = "$(printf '  interface claude-cli\n  interface claude-desktop')" ] &&
  grep -x "  interface claude-desktop: .*\. Read $ifd/claude-desktop.md when .*" <<<"$c" >/dev/null ||
  { echo "init interface: $c"; exit 1; }
# The coordinator app's (SO_HOST=app) after the CLI's.
c=$(T_HOST=app init "$b" --check) &&
  [ "$(grep '^  interface' <<<"$c" | cut -d: -f1)" = "$(printf '  interface claude-cli\n  interface app')" ] &&
  grep -x "  interface app: .*\. Read $ifd/app.md when .*" <<<"$c" >/dev/null ||
  { echo "init interface app: $c"; exit 1; }
# No allow rule for the inbox's post in the account's settings: --check names the rule to add.
s0=$(cat "$tmp/cfg/settings.json" 2>/dev/null) || s0=
grep -qx 'review_inbox: no allow rule for post-approved.sh, .*"Bash(bash /.*/\*/skills/orchestrating-sessions/review-inbox/post-approved.sh:\*)" to permissions.allow in ~/cfg/settings.json' <<<"$c" &&
  mkdir -p "$tmp/cfg" && echo '{"permissions":{"allow":["Bash(bash /p/*/skills/orchestrating-sessions/review-inbox/post-approved.sh:*)"]}}' > "$tmp/cfg/settings.json" &&
  ! grep -q 'no allow rule' <<<"$(init "$b" --check)" || { echo "init review_inbox allow rule: $c"; exit 1; }
if [ -n "$s0" ]; then printf '%s\n' "$s0" > "$tmp/cfg/settings.json"; else rm -f "$tmp/cfg/settings.json"; fi
# Two inboxes: this account's is on the line naming its config dir (~/cfg here), as ~/… or in full; ~/cfg-old isn't it.
inbox_of() { printf 'Review inbox (`~/cfg-old`): https://claude.ai/artifact/old\nReview inbox (%s): https://claude.ai/artifact/%s\n' "$1" "$2" > "$b/CLAUDE.local.md"; init "$b" --check | sed -n 's/^  review_inbox url: //p'; }
[ "$(inbox_of '`~/cfg`' mine):$(inbox_of "$tmp/cfg/" full):$(inbox_of '~/.claude-work' other)" = "https://claude.ai/artifact/mine:https://claude.ai/artifact/full:" ] ||
  { echo "check inbox per account: $(inbox_of '`~/cfg`' mine) / $(init "$b" --check)"; exit 1; }
# One inbox: its URL, unless its line names another account's config dir.
cp "$b/CLAUDE.md" "$b/CLAUDE.md.x"; { grep -v 'artifact/abc' "$b/CLAUDE.md.x" || :; } > "$b/CLAUDE.md"
one() { printf 'Review inbox (%s): https://claude.ai/artifact/one\n' "$1" > "$b/CLAUDE.local.md"; init "$b" --check | sed -n 's/^  review_inbox url: //p'; }
[ "$(one '`~/.claude-work`'):$(one '`~/cfg`')" = ":https://claude.ai/artifact/one" ] || { echo "check one inbox: $(one '`~/.claude-work`'):$(one '`~/cfg`') / $(init "$b" --check)"; exit 1; }
mv "$b/CLAUDE.md.x" "$b/CLAUDE.md"; rm "$b/CLAUDE.local.md"
echo 'Review inbox: https://claude.ai/artifact/abc' >> "$a/CLAUDE.local.md"; rm "$a/.claude/coordination/coordination.json"
# On GitHub too: setup turns it on and it stays on; turned off with an inbox named, the m2 ask offers it.
init "$a" --write >/dev/null && [ "$(jq -c '[.host, .features]' "$a/.claude/coordination/coordination.json")" = '["github",{"review_inbox":true}]' ] &&
  [ "$(cfg "$a" features.review_inbox 2>&1)" = true ] || { echo "init inbox on github: $(jq -c . "$a/.claude/coordination/coordination.json") / $(cfg "$a" features.review_inbox 2>&1)"; exit 1; }
jq '.features.review_inbox = false' "$a/.claude/coordination/coordination.json" > "$a/x" && mv "$a/x" "$a/.claude/coordination/coordination.json"
grep -xF '[m2 ask] review inbox found, review_inbox off: set features.review_inbox to true in .claude/coordination/coordination.json (session-status --init --write adds it when unset)' <<<"$(init "$a" --check)" >/dev/null ||
  { echo "check github inbox off: $(init "$a" --check)"; exit 1; }
jq '.features.review_inbox = false' "$b/.claude/coordination/coordination.json" > "$b/x" && mv "$b/x" "$b/.claude/coordination/coordination.json"
grep -F 'review inbox found, review_inbox off' <<<"$(init "$b" --check)" >/dev/null || { echo "check inbox off: $(init "$b" --check)"; exit 1; }
fj=$(mkdir -p "$tmp/init/fj" && cd "$tmp/init/fj" && pwd -P); git -C "$fj" init -q && git -C "$fj" remote add origin ssh://git@forgejo.example.com:7999/x/y.git
echo 'Review inbox: https://claude.ai/artifact/abc' > "$fj/CLAUDE.md"
init "$fj" --write >/dev/null && [ "$(jq -c '[.host, .features]' "$fj/.claude/coordination/coordination.json")" = '["forgejo",{"review_inbox":true}]' ] &&
  [ "$(cfg "$fj" features.review_inbox)" = true ] && ! grep -q 'review inbox found' <<<"$(init "$fj" --check)" ||
  { echo "init forgejo inbox: $(jq -c . "$fj/.claude/coordination/coordination.json") / $(init "$fj" --check)"; exit 1; }
jq '.features.review_inbox = false' "$fj/.claude/coordination/coordination.json" > "$fj/x" && mv "$fj/x" "$fj/.claude/coordination/coordination.json"
grep -F 'review inbox found, review_inbox off' <<<"$(init "$fj" --check)" >/dev/null || { echo "check forgejo inbox off: $(init "$fj" --check)"; exit 1; }
git -C "$b" remote set-url origin ssh://git@forgejo.example.com:7999/x/y.git
grep -F 'host=bitbucket, but the origin remote is on forgejo (moved?)' <<<"$(init "$b" --check)" >/dev/null || { echo "check host moved: $(init "$b" --check)"; exit 1; }
! grep -q 'origin remote is on' <<<"$(init "$fj" --check)" || { echo "check host moved, false alarm: $(init "$fj" --check)"; exit 1; }
git -C "$b" remote set-url origin ssh://git@bitbucket.example.com/x/y.git
echo '{"tracker":"jira","features":true}' > "$b/.claude/coordination/coordination.json"
[ "$(cfg "$b" tracker 2>/dev/null)" = jira ] || { echo "config: non-object features dropped the repo file"; exit 1; }
# notify: minutes from the person's file, with its doc line and the minutes open_pane reads; off by default, a bad
# value warns and is off, and the repo file can't turn it on.
[ "$(cfg "$a" features.notify)" = 0 ] && ! grep -qE 'features=.*notify|^  notify' <<<"$(init "$a" --check)" || { echo "notify default: $(init "$a" --check)"; exit 1; }
echo '{"features":{"accounts":true,"notify":10}}' > "$a/.claude/coordination.local.json"
c=$(init "$a" --check); grep -x 'active: .* features=accounts,notify' <<<"$c" >/dev/null &&
  grep -x "  notify: nothing to do: the pane notifies by itself\. Read $(cd "$here/../.." && pwd)/features/notify.md when .*" <<<"$c" >/dev/null &&
  grep -x '  notify after: 10 min' <<<"$c" >/dev/null || { echo "check notify on: $c"; exit 1; }
echo '{"features":{"notify":"soon"}}' > "$a/.claude/coordination.local.json"
[ "$(cfg "$a" features.notify 2>&1)" = "$(printf 'warning: config features.notify=soon is not valid: using the default\n0')" ] || { echo "notify bad value: $(cfg "$a" features.notify 2>&1)"; exit 1; }
echo '{"features":{"notify":5}}' > "$b/.claude/coordination/coordination.json"
[ "$(cfg "$b" features.notify)" = 0 ] || { echo "config: the repo file set features.notify"; exit 1; }
# remote: off by default, on from the person's file, a bad value warns, and the repo file can't turn it on.
echo '{"features":{"remote":true}}' > "$a/.claude/coordination.local.json"
[ "$(cfg "$a" features.remote)" = true ] || { echo "config features.remote: $(cfg "$a" features.remote)"; exit 1; }
echo '{"features":{"remote":"yes"}}' > "$a/.claude/coordination.local.json"
[ "$(cfg "$a" features.remote 2>&1)" = "$(printf 'warning: config features.remote=yes is not valid: using the default\nfalse')" ] || { echo "remote bad value: $(cfg "$a" features.remote 2>&1)"; exit 1; }
echo '{"features":{"remote":true}}' > "$b/.claude/coordination/coordination.json"
[ "$(cfg "$b" features.remote)" = false ] || { echo "config: the repo file set features.remote"; exit 1; }
# mail: off by default, on from the person's file (then --check lists it, with its doc line) or the person-wide one, a
# bad value warns, and the repo file can't turn it on.
echo '{}' > "$a/.claude/coordination.local.json"
[ "$(cfg "$a" features.mail)" = false ] && ! grep -qE 'features=.*mail|^  mail:' <<<"$(init "$a" --check)" || { echo "mail default: $(cfg "$a" features.mail) $(init "$a" --check)"; exit 1; }
mkdir -p "$tmp/mailcfg/session-orchestration" && echo '{"features":{"mail":true}}' > "$tmp/mailcfg/session-orchestration/config.json"
[ "$(cd "$a" && XDG_CONFIG_HOME=$tmp/mailcfg "$here/session-status" --config features.mail)" = true ] || { echo "mail: the person-wide file doesn't turn it on"; exit 1; }
echo '{"features":{"mail":true}}' > "$a/.claude/coordination.local.json"
c=$(init "$a" --check)
[ "$(cfg "$a" features.mail)" = true ] && grep -x 'active: .* features=mail' <<<"$c" >/dev/null &&
  grep -x "  mail: nothing to do: .* Read $(cd "$here/../.." && pwd)/features/mail\.md when .*" <<<"$c" >/dev/null || { echo "mail on: $(cfg "$a" features.mail) $c"; exit 1; }
echo '{"features":{"mail":"yes"}}' > "$a/.claude/coordination.local.json"
[ "$(cfg "$a" features.mail 2>&1)" = "$(printf 'warning: config features.mail=yes is not valid: using the default\nfalse')" ] || { echo "mail bad value: $(cfg "$a" features.mail 2>&1)"; exit 1; }
echo '{"features":{"mail":true}}' > "$b/.claude/coordination/coordination.json"
[ "$(cfg "$b" features.mail)" = false ] || { echo "config: the repo file set features.mail"; exit 1; }
# phone_inbox: off by default, on from the person's file (then --check lists it, with its doc line), a bad value warns,
# and the repo file can't turn it on.
echo '{}' > "$a/.claude/coordination.local.json"
[ "$(cfg "$a" features.phone_inbox)" = false ] && ! grep -qE 'features=.*phone_inbox|^  phone_inbox:' <<<"$(init "$a" --check)" || { echo "phone_inbox default: $(cfg "$a" features.phone_inbox) $(init "$a" --check)"; exit 1; }
echo '{"features":{"phone_inbox":true}}' > "$a/.claude/coordination.local.json"
c=$(init "$a" --check)
[ "$(cfg "$a" features.phone_inbox)" = true ] && grep -x 'active: .* features=phone_inbox' <<<"$c" >/dev/null &&
  grep -x "  phone_inbox: nothing to do\. Set it up only when the user asks: read phone-inbox\.md (the orchestrating-sessions skill)\. Read $(cd "$here/../.." && pwd)/features/phone-inbox\.md when .*" <<<"$c" >/dev/null || { echo "phone_inbox on: $(cfg "$a" features.phone_inbox) $c"; exit 1; }
echo '{"features":{"phone_inbox":"yes"}}' > "$a/.claude/coordination.local.json"
[ "$(cfg "$a" features.phone_inbox 2>&1)" = "$(printf 'warning: config features.phone_inbox=yes is not valid: using the default\nfalse')" ] || { echo "phone_inbox bad value: $(cfg "$a" features.phone_inbox 2>&1)"; exit 1; }
echo '{"features":{"phone_inbox":true}}' > "$b/.claude/coordination/coordination.json"
[ "$(cfg "$b" features.phone_inbox)" = false ] || { echo "config: the repo file set features.phone_inbox"; exit 1; }
# retro: features.retro and the retro block, each with its default; set in the person's file, with its doc line; a bad
# value warns and falls back; plugin scope only from feedback.repo_dir's root; the repo file can set none of them.
echo '{}' > "$a/.claude/coordination.local.json"
[ "$(cfg "$a" features.retro):$(cfg "$a" retro.scope):$(cfg "$a" retro.schedule):$(cfg "$a" retro.sections)" = 'false:project::' ] &&
  [ "$(cd "$a" && CLAUDE_CONFIG_DIR=$tmp/cfg "$here/session-status" --config retro.account)" = "$tmp/cfg" ] &&
  ! grep -qE 'features=.*retro|^  retro:' <<<"$(init "$a" --check)" || { echo "retro defaults: $(init "$a" --check)"; exit 1; }
echo "{\"features\":{\"retro\":true},\"feedback\":{\"repo_dir\":\"$a\"},\"retro\":{\"scope\":\"both\",\"schedule\":\"sun 09:30\",\"account\":\"$tmp/cfg\",\"sections\":[\"units\",\"app\"],\"groups\":{\"project\":{\"a\": [\"app\"]}}}}" > "$a/.claude/coordination.local.json"
c=$(init "$a" --check)
[ "$(cfg "$a" features.retro):$(cfg "$a" retro.scope):$(cfg "$a" retro.schedule):$(cfg "$a" retro.account)" = "true:both:sun 09:30:$tmp/cfg" ] &&
  [ "$(cfg "$a" retro.sections)" = "$(printf 'units\napp')" ] && [ "$(cfg "$a" retro.groups)" = '{"project":{"a":["app"]}}' ] && grep -x 'active: .* features=retro,plugin_coordinator' <<<"$c" >/dev/null &&
  grep -x "  retro: nothing to do: a retro run reports to you when it ends\. Read $(cd "$here/../.." && pwd)/features/retro.md when .*" <<<"$c" >/dev/null &&
  ! grep -q 'retro overdue' <<<"$c" || { echo "retro on: $c"; exit 1; }
# a scheduled retro whose newest report is over 8 days old: --check says so (retro-run --status's line)
rp=$(cd "$a" && HOME=$tmp XDG_STATE_HOME=$tmp/state && . "$here/../../lib.sh" && p=$(pwd -P) && r=$(replies_path "$p") && echo "${r:-$(proj_dir "$p")/replies}") && mkdir -p "$rp" &&
  touch -t 202001010000 "$rp/retro-project-1.md" && c=$(init "$a" --check) &&
  grep -qE '^  retro overdue \(project\): newest report [0-9]+ days old$' <<<"$c" && rm "$rp/retro-project-1.md" || { echo "retro overdue: $c"; exit 1; }
# lib.sh's path resolvers: CLAUDE.md's line wins (relative: to the root); with no line, the state folder's, only where
# the root has an adapter (a person file alone gives none); handoff: pending.file, the line, then P/pending.md;
# P/memory.md only once it exists. claude_line gives a line as written (setup's question: is it there).
rv=$(mkdir -p "$tmp/rv/.claude" && cd "$tmp/rv" && pwd -P); rvp=$tmp/state/session-orchestration/projects/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$rv")
rs() { (cd "$rv" && HOME=$tmp XDG_STATE_HOME=$tmp/state && . "$here/../../lib.sh" && echo "$(replies_path)|$(memory_path)|$(handoff_path)"); }
echo '{}' > "$rv/.claude/coordination.local.json"
[ "$(rs)" = '||' ] || { echo "resolvers, person file only: $(rs)"; exit 1; }
printf '#!/bin/sh\n' > "$rv/.claude/session-status-adapter"; chmod +x "$rv/.claude/session-status-adapter"
[ "$(rs)" = "$rvp/replies||$rvp/pending.md" ] || { echo "resolvers, adapter and no lines: $(rs)"; exit 1; }
mkdir -p "$rvp" && touch "$rvp/memory.md" && [ "$(rs)" = "$rvp/replies|$rvp/memory.md|$rvp/pending.md" ] || { echo "resolvers, P/memory.md: $(rs)"; exit 1; }
printf -- '- Replies folder (reports): `rp/`.\n- Project memory: `~/m/memory.md`. Coordinator handoff file: `h.md`.\n' > "$rv/CLAUDE.local.md"
# CLAUDE.md is read first: a sentence naming the project memory or a handoff file with another backticked path isn't the line
printf -- '- **Project memory** (`project-memory` skill), or the project memory, see `docs/how.md`.\n- The handoff file: no, see `x.md`.\n' > "$rv/CLAUDE.md"
[ "$(rs)" = "$rv/rp|$tmp/m/memory.md|$rv/h.md" ] &&
  [ "$(cd "$rv" && . "$here/../../lib.sh" && claude_line '.*[Rr]eplies folder[^`]*' "$rv")" = rp/ ] || { echo "resolvers, the lines: $(rs)"; exit 1; }
echo '{"pending":{"file":"p/pending.md"}}' > "$rv/.claude/coordination.local.json"
[ "$(rs)" = "$rv/rp|$tmp/m/memory.md|$rv/p/pending.md" ] || { echo "resolvers, pending.file: $(rs)"; exit 1; }
echo "{\"feedback\":{\"repo_dir\":\"$b\"},\"retro\":{\"scope\":\"plugin\"}}" > "$a/.claude/coordination.local.json"
[ "$(cfg "$a" retro.scope 2>&1)" = "$(printf 'warning: retro.scope=plugin runs only from feedback.repo_dir'"'"'s root (%s): project\nproject' "$b")" ] ||
  { echo "retro.scope away from the plugin root: $(cfg "$a" retro.scope 2>&1)"; exit 1; }
echo '{"features":{"retro":"yes"},"retro":{"scope":"all","schedule":"monday 12:00","account":"~/no-such-dir-x9","sections":["units","bogus"],"groups":{"project":{"writer":["units"]}}}}' > "$a/.claude/coordination.local.json"
for k in features.retro:false retro.scope:project retro.schedule: retro.sections: retro.groups:; do
  w=$(cfg "$a" "${k%%:*}" 2>&1 >/dev/null); [ "$(cfg "$a" "${k%%:*}" 2>/dev/null)" = "${k#*:}" ] && [[ $w == "warning: config ${k%%:*}="*" is not valid: using the default" ]] ||
    { echo "retro bad value ${k%%:*}: $w"; exit 1; }
done
[[ $(cfg "$a" retro.account 2>&1) == "warning: config retro.account=$HOME/no-such-dir-x9 is not valid: using the default"* ]] || { echo "retro.account bad: $(cfg "$a" retro.account 2>&1)"; exit 1; }
# retro.bug_hunt.*: unset all three are empty; ~ expands; a bad schedule, cap or folder drops the value
[ "$(cfg "$a" retro.bug_hunt.schedule):$(cfg "$a" retro.bug_hunt.cap):$(cfg "$a" retro.bug_hunt.repos)" = :: ] || { echo "retro.bug_hunt defaults"; exit 1; }
echo '{"retro":{"bug_hunt":{"schedule":"mon 07:00","cap":5,"repos":["~/one two","/x/y"]}}}' > "$a/.claude/coordination.local.json"
[ "$(cfg "$a" retro.bug_hunt.schedule):$(cfg "$a" retro.bug_hunt.cap):$(cfg "$a" retro.bug_hunt.repos)" = "mon 07:00:5:$(printf '%s\n' "$HOME/one two" /x/y)" ] ||
  { echo "retro.bug_hunt: $(cfg "$a" retro.bug_hunt.schedule) $(cfg "$a" retro.bug_hunt.cap) $(cfg "$a" retro.bug_hunt.repos)"; exit 1; }
for v in '"monday 07:00" 0 ["x"]' '"mon 25:00" -5 ["/x","y"]' '"" "all" "/x"'; do
  read -r bs bc br <<<"$v"
  echo "{\"retro\":{\"bug_hunt\":{\"schedule\":$bs,\"cap\":$bc,\"repos\":$br}}}" > "$a/.claude/coordination.local.json"
  for k in schedule cap repos; do
    [ -z "$(cfg "$a" "retro.bug_hunt.$k" 2>/dev/null)" ] || { echo "retro.bug_hunt.$k bad value in $v"; exit 1; }
  done
done
# retro.waste.*: unset both are empty (nothing is sent); ~ expands; a bad cap or one bad folder drops the value
[ "$(cfg "$a" retro.waste.cap):$(cfg "$a" retro.waste.projects)" = : ] || { echo "retro.waste defaults"; exit 1; }
echo '{"retro":{"waste":{"cap":12.5,"projects":["~/one two","/x/y"]}}}' > "$a/.claude/coordination.local.json"
[ "$(cfg "$a" retro.waste.cap):$(cfg "$a" retro.waste.projects)" = "12.5:$(printf '%s\n' "$HOME/one two" /x/y)" ] ||
  { echo "retro.waste: $(cfg "$a" retro.waste.cap) $(cfg "$a" retro.waste.projects)"; exit 1; }
for v in '0 ["x"]' '-5 ["/x","y"]' '"all" "/x"'; do
  echo "{\"retro\":{\"waste\":{\"cap\":${v%% *},\"projects\":${v#* }}}}" > "$a/.claude/coordination.local.json"
  for k in cap projects; do
    [ -z "$(cfg "$a" "retro.waste.$k" 2>/dev/null)" ] && [[ $(cfg "$a" "retro.waste.$k" 2>&1) == "warning: config retro.waste.$k="*" is not valid"* ]] ||
      { echo "retro.waste.$k bad value in $v: $(cfg "$a" "retro.waste.$k" 2>&1)"; exit 1; }
  done
done
echo '{"retro":{"account":".","sections":[]}}' > "$a/.claude/coordination.local.json"
[[ $(cfg "$a" retro.account 2>&1) == "warning: config retro.account=. is not valid"* && $(cfg "$a" retro.sections 2>&1) == "warning: config retro.sections=[] is not valid"* ]] ||
  { echo "retro relative account, empty sections: $(cfg "$a" retro.account 2>&1) $(cfg "$a" retro.sections 2>&1)"; exit 1; }
echo '{"features":{"retro":true},"retro":{"scope":"both","schedule":"mon 12:00","bug_hunt":{"schedule":"mon 07:00","cap":5,"repos":["/x"]},"waste":{"cap":5,"projects":["/x"]}}}' > "$b/.claude/coordination/coordination.json"
[ "$(cfg "$b" features.retro):$(cfg "$b" retro.scope):$(cfg "$b" retro.schedule):$(cfg "$b" retro.bug_hunt.schedule):$(cfg "$b" retro.bug_hunt.cap):$(cfg "$b" retro.bug_hunt.repos):$(cfg "$b" retro.waste.cap):$(cfg "$b" retro.waste.projects)" = 'false:project::::::' ] || { echo "config: the repo file set retro"; exit 1; }
# pane.sections: from the project's person file only, bad entries dropped with a warning, hidden read as line for what
# needs you; --pane-section writes it there (made when missing), refuses hidden for those and a committed file; the
# repo file and the person-wide file can't set it.
pss() { (cd "$1" && shift && HOME=$tmp XDG_STATE_HOME=$tmp/state XDG_CONFIG_HOME=$tmp/xdg "$here/session-status" "$@"); }
# lib.sh PANE_SLUGS is register.tsx USAGE_SECTIONS' slugs (sectionSlug), so the two can't drift.
want=$(grep '^export const USAGE_SECTIONS = ' "$here/../../hooks/register.tsx" | grep -o "'[^']*'" | tr -d "'" |
  sed -E 's/ *\(.*$//' | tr 'A-Z' 'a-z' | sed -E 's/[^a-z0-9]+/-/g; s/^-|-$//g' | sort | tr '\n' ' ')
have=$(. "$here/../../lib.sh" && tr ' ' '\n' <<<"$PANE_SLUGS" | grep . | sort | tr '\n' ' ')
[ -n "$want" ] && [ "$want" = "$have" ] || { echo "PANE_SLUGS drifted from USAGE_SECTIONS: [$have] vs [$want]"; exit 1; }
want=$(grep '^const ON_YOU = ' "$here/../../hooks/register.tsx" | grep -o "'[^']*'" | tr -d "'" | sort | tr '\n' ' ')
have=$(. "$here/../../lib.sh" && tr ' ' '\n' <<<"$PANE_ON_YOU" | grep . | sort | tr '\n' ' ')
[ -n "$want" ] && [ "$want" = "$have" ] || { echo "PANE_ON_YOU drifted from ON_YOU: [$have] vs [$want]"; exit 1; }
# session-status redefines no lib.sh function: bash functions are global, so every later lib.sh caller would get the
# copy (a tracked() without lib.sh's "is committed" warning did that).
fns() { grep -oE '^[a-z_][a-z0-9_]*\(\)' "$1" | sort -u; }
have=$(comm -12 <(fns "$here/swarm") <(fns "$here/../../lib.sh") | tr '\n' ' ')
[ -z "$have" ] || { echo "session-status redefines lib.sh's $have"; exit 1; }
# --help finds every top-level flag (a column-0 `[ "${1:-}" = --X ]` test, under `if` too, or an arm of the mode case)
# in status-reference.md's Commands, but the coordinator pane's and the watcher's own (internal).
internal=' --outbox --outbox-done --pr-poll '
flags=$( { grep -E '^(if |[A-Z]+=; )?\[ "\$\{1:-\}" = --' "$here/swarm" | grep -oE '"\$\{1:-\}" = --[a-z-]+' | grep -oE -- '--[a-z-]+'
  awk '/^case "?\$\{1:-\}"? in --/,/esac/' "$here/swarm" | grep -oE -- '--[a-z-]+[|)]' | tr -d '|)'; } | sort -u)
for f in --relay --pending-done --coordinator --owner; do grep -qx -- "$f" <<<"$flags" || { echo "the flag scan misses $f"; exit 1; }; done
miss=; for f in $flags; do [[ $internal == *" $f "* ]] || "$here/session-status" --help "$f" >/dev/null 2>&1 || miss+=" $f"; done
[ "$(wc -l <<<"$flags")" -gt 40 ] && [ -z "$miss" ] ||
  { echo "--help has no row for$miss (of $(wc -l <<<"$flags") flags): add one to status-reference.md's Commands"; exit 1; }
echo '{"pane":{"sections":{"pending":"hidden","idle":"line","decisions":"hidden","x":"open","working":"wide"}}}' > "$a/.claude/coordination.local.json"
w=$(pss "$a" --config pane.sections 2>&1 >/dev/null)
[ "$(pss "$a" --config pane.sections 2>/dev/null)" = '{"pending":"hidden","idle":"line","decisions":"line"}' ] &&
  [ "$(grep -c '^warning: config pane.sections' <<<"$w")" = 3 ] || { echo "pane.sections: $w"; exit 1; }
pss "$a" --pane-section idle open && [ "$(jq -c .pane.sections "$a/.claude/coordination.local.json")" = '{"pending":"hidden","idle":"open","decisions":"hidden","x":"open","working":"wide"}' ] ||
  { echo "pane-section set: $(cat "$a/.claude/coordination.local.json")"; exit 1; }
for s in working landing in-review notices; do pss "$a" --pane-section "$s" line & done; wait
[ "$(jq -c '.pane.sections | [.working, .landing, .["in-review"], .notices]' "$a/.claude/coordination.local.json")" = '["line","line","line","line"]' ] ||
  { echo "pane-section lost a parallel press: $(cat "$a/.claude/coordination.local.json")"; exit 1; }
rm "$a/.claude/coordination.local.json"; mkdir -p "$tmp/xdg/session-orchestration"
echo '{"pane":{"sections":{"idle":"line"}}}' > "$tmp/xdg/session-orchestration/config.json"
[ "$(pss "$a" --config pane.sections)" = '{}' ] && pss "$a" --pane-section pending hidden &&
  [ "$(pss "$a" --config pane.sections)" = '{"pending":"hidden"}' ] || { echo "pane-section made the file: $(pss "$a" --config pane.sections 2>&1)"; exit 1; }
rm -r "$tmp/xdg"
rc=0; pss "$a" --pane-section decisions hidden 2>/dev/null || rc=$?; [ $rc = 2 ] || { echo "pane-section hid decisions: $rc"; exit 1; }
rc=0; pss "$a" --pane-section bogus line 2>/dev/null || rc=$?; [ $rc = 2 ] || { echo "pane-section took a bogus slug: $rc"; exit 1; }
cp "$b/.claude/coordination/coordination.json" "$tmp/cfg.json"
echo '{"pane":{"sections":{"idle":"line"}}}' > "$b/.claude/coordination/coordination.json"
[ "$(pss "$b" --config pane.sections)" = '{}' ] && [ "$(cd "$b" && . "$here/../../lib.sh" && coord_json | jq -c .pane)" = null ] ||
  { echo "config: the repo file set pane.sections"; exit 1; }
mv "$tmp/cfg.json" "$b/.claude/coordination/coordination.json"
pc=$(mkdir -p "$tmp/panec/.claude" && cd "$tmp/panec" && pwd -P); git -C "$pc" init -q; echo '{}' > "$pc/.claude/coordination.local.json"; git -C "$pc" add .claude
rc=0; pss "$pc" --pane-section idle line 2>/dev/null || rc=$?
[ $rc = 1 ] && [ "$(cat "$pc/.claude/coordination.local.json")" = '{}' ] || { echo "pane-section wrote a committed file: $rc"; exit 1; }
# plugin coordinator: on in the root feedback.repo_dir names, with its doc line; off in any other root.
echo "{\"feedback\":{\"repo_dir\":\"$a\"}}" > "$a/.claude/coordination.local.json"
c=$(init "$a" --check); grep -x 'active: .* pr_create=on .* features=.*plugin_coordinator' <<<"$c" >/dev/null &&
  grep -x "  plugin_coordinator: triage the open cases and issues \`swarm coord start\` lists under Feedback and Issues,.* Read $(cd "$here/../.." && pwd)/features/plugin-coordinator.md when .*" <<<"$c" >/dev/null &&
  echo "{\"feedback\":{\"repo_dir\":\"$b\"}}" > "$a/.claude/coordination.local.json" && c=$(init "$a" --check) &&
  ! grep -q plugin_coordinator <<<"$c" && grep -q ' pr_create=off ' <<<"$c" ||
  { echo "check plugin coordinator: $c"; exit 1; }
# approvals.pr_create: the person's file sets it, the repo file can't.
echo '{"approvals":{"pr_create":true}}' > "$a/.claude/coordination.local.json"
echo '{"approvals":{"pr_create":true}}' > "$b/.claude/coordination/coordination.json"
[ "$(cfg "$a" approvals.pr_create)" = true ] && [ "$(cfg "$b" approvals.pr_create)" = false ] ||
  { echo "config approvals.pr_create: $(cfg "$a" approvals.pr_create) $(cfg "$b" approvals.pr_create)"; exit 1; }
# start.*: a person key; feedback_apply falls back to start.mode and shows in the active line only where it differs.
echo '{"start":{"mode":"propose","kinds":{"feedback_apply":"at_once"}}}' > "$a/.claude/coordination.local.json"
echo '{"start":{"mode":"at_once"}}' > "$b/.claude/coordination/coordination.json"
[ "$(cfg "$a" start.mode)" = propose ] && [ "$(cfg "$a" start.kinds.feedback_apply)" = at_once ] &&
  [ "$(cfg "$b" start.mode)" = read_only ] && [ "$(cfg "$b" start.kinds.feedback_apply)" = read_only ] &&
  grep -qx 'active: .* start=propose,feedback_apply:at_once terminal=.*' <<<"$(init "$a" --check)" ||
  { echo "config start: $(cfg "$a" start.mode) $(cfg "$a" start.kinds.feedback_apply) $(cfg "$b" start.mode) $(init "$a" --check)"; exit 1; }
echo '{"start":{"mode":"soon"}}' > "$a/.claude/coordination.local.json"
[ "$(cfg "$a" start.kinds.feedback_apply 2>/dev/null)" = read_only ] || { echo "config start bad value"; exit 1; }
# start.handover: a person key, propose unless the person's file says at_once (read_only isn't one of its values)
echo '{"start":{"handover":"at_once"}}' > "$a/.claude/coordination.local.json"
echo '{"start":{"handover":"at_once"}}' > "$b/.claude/coordination/coordination.json"
[ "$(cfg "$a" start.handover)" = at_once ] && [ "$(cfg "$b" start.handover)" = propose ] &&
  grep -qx 'active: .* start=read_only,handover:at_once terminal=.*' <<<"$(init "$a" --check)" &&
  echo '{"start":{"handover":"read_only"}}' > "$a/.claude/coordination.local.json" && [ "$(cfg "$a" start.handover 2>/dev/null)" = propose ] ||
  { echo "config start.handover: $(cfg "$a" start.handover) $(cfg "$b" start.handover)"; exit 1; }
# handover.archive_idle: a person key, off unless the person's file turns it on
echo '{"handover":{"archive_idle":true}}' > "$a/.claude/coordination.local.json"
echo '{"handover":{"archive_idle":true}}' > "$b/.claude/coordination/coordination.json"
[ "$(cfg "$a" handover.archive_idle)" = true ] && [ "$(cfg "$b" handover.archive_idle)" = false ] &&
  echo '{"handover":{"archive_idle":"yes"}}' > "$a/.claude/coordination.local.json" && [ "$(cfg "$a" handover.archive_idle 2>/dev/null)" = false ] ||
  { echo "config handover.archive_idle: $(cfg "$a" handover.archive_idle) $(cfg "$b" handover.archive_idle)"; exit 1; }
# start.sidebar: a person key, off unless the person's file turns it on
echo '{"start":{"sidebar":true}}' > "$a/.claude/coordination.local.json"
echo '{"start":{"sidebar":true}}' > "$b/.claude/coordination/coordination.json"
[ "$(cfg "$a" start.sidebar)" = true ] && [ "$(cfg "$b" start.sidebar)" = false ] ||
  { echo "config start.sidebar: $(cfg "$a" start.sidebar) $(cfg "$b" start.sidebar)"; exit 1; }
# start.pin: a person key, on unless the person's file turns it off
echo '{}' > "$a/.claude/coordination.local.json"
echo '{"start":{"pin":false}}' > "$b/.claude/coordination/coordination.json"
[ "$(cfg "$a" start.pin)" = true ] && [ "$(cfg "$b" start.pin)" = true ] &&
  echo '{"start":{"pin":true}}' > "$a/.claude/coordination.local.json" && [ "$(cfg "$a" start.pin)" = true ] &&
  echo '{"start":{"pin":false}}' > "$a/.claude/coordination.local.json" && [ "$(cfg "$a" start.pin)" = false ] &&
  grep -qx 'active: .* start=read_only,pin:off terminal=.*' <<<"$(init "$a" --check)" &&
  echo '{"start":{"pin":"off"}}' > "$a/.claude/coordination.local.json" &&
  grep -qx 'warning: config start.pin=off is not valid: using the default' <<<"$(init "$a" --check)" ||
  { echo "config start.pin: $(cfg "$a" start.pin) $(cfg "$b" start.pin)"; exit 1; }
# a mistyped override is named by --check, not dropped silently
echo '{"start":{"kinds":{"feedback_apply":"atonce"}}}' > "$a/.claude/coordination.local.json"
grep -qx 'warning: config start.kinds.feedback_apply=atonce is not valid: using the default' <<<"$(init "$a" --check)" ||
  { echo "check start override warning: $(init "$a" --check)"; exit 1; }
echo '{"approvals":{"pr_create":true}}' > "$b/.claude/coordination/coordination.json"   # as the block above left it
# terminal: Ghostty found by TERM_PROGRAM is proposed, named by --check until recorded, then active with its doc; tmux
# is noted and plain.
echo '{"features":{"accounts":true}}' > "$a/.claude/coordination.local.json"
if [ "$(uname)" = Darwin ]; then   # the Ghostty module is macOS-only: elsewhere it is not proposed
T_PROG=ghostty init "$a" | grep -F 'terminal=ghostty' >/dev/null &&
  T_PROG=ghostty init "$a" --check | grep -xF '[m2 ask] detected ghostty: run setup to record it (session-status --init --write adds terminal=ghostty)' >/dev/null &&
  ! init "$a" --check | grep -q 'detected' || { echo "init terminal detected: $(T_PROG=ghostty init "$a" --check)"; exit 1; }
T_PROG=ghostty init "$a" --write >/dev/null && [ "$(jq -r .terminal "$a/.claude/coordination.local.json")" = ghostty ] &&
  c=$(T_PROG=ghostty init "$a" --check) && grep -x 'active: .* terminal=ghostty messages=none features=accounts' <<<"$c" >/dev/null &&
  [ "$(grep '^  ' <<<"$c" | cut -d: -f1)" = "$(printf '  interface claude-cli\n  terminal ghostty\n  accounts\n  accounts weekly use')" ] &&
  grep -x "  terminal ghostty: nothing to do\. Read $(cd "$here/../.." && pwd)/terminals/ghostty.md when .*" <<<"$c" >/dev/null &&
  ! T_PROG=ghostty init "$a" --check | grep -q detected || { echo "init terminal recorded: $(T_PROG=ghostty init "$a" --check)"; exit 1; }
else ! T_PROG=ghostty init "$a" --check | grep ghostty >/dev/null || { echo "init ghostty proposed off macOS"; exit 1; }; fi
T_MUX=/tmp/tmux-1/default init "$g" | grep -F 'terminal=plain (host=none: GitLab support is a TODO) (tmux found: no tmux terminal yet, so plain)' >/dev/null ||
  { echo "init tmux: $(T_MUX=x init "$g")"; exit 1; }
echo '{"terminal":"wezterm"}' > "$a/.claude/coordination.local.json"
mkdir -p "$a/.claude/coordination.local/terminals" && echo 'open_view() { :; }' > "$a/.claude/coordination.local/terminals/wezterm.sh"
init "$a" --check | grep -xF 'warning: terminals/wezterm.sh: no open_split, using the default' >/dev/null ||
  { echo "check own terminal module: $(init "$a" --check)"; exit 1; }
# A doc without the start and read-when lines is read whole at start.
printf '# Terminal: wezterm\n\n> A note.\n' > "$a/.claude/coordination.local/terminals/wezterm.md"
init "$a" --check | grep -x '  terminal wezterm: read /.*/terminals/wezterm\.md now' >/dev/null ||
  { echo "check doc without a start line: $(init "$a" --check)"; exit 1; }
fi

if section policy; then
# policy helpers: mode_ok, deescalate_rung, policy_allows and the policy.* config keys (lib.sh), sourced in the fixture.
mkdir -p "$root/.claude"
L() { (cd "$root" && HOME=$tmp XDG_STATE_HOME=$tmp/state XDG_CONFIG_HOME=$tmp/.config; . "$here/../../lib.sh"; "$@"); }
[ "$(L deescalate_rung opus max)" = "opus xhigh" ] && [ "$(L deescalate_rung fable xhigh)" = "opus xhigh" ] &&
[ "$(L deescalate_rung opus high)" = "opus medium" ] && [ "$(L deescalate_rung 'opus[1m]' low)" = "sonnet[1m] low" ] &&
[ "$(L deescalate_rung sonnet low)" = "haiku low" ] && [ "$(L deescalate_rung 'sonnet[1m]' low)" = "haiku low" ] && ! L deescalate_rung haiku low && ! L deescalate_rung opus extreme ||
  { echo "deescalate_rung"; exit 1; }
L mode_ok acceptEdits && L mode_ok default && ! L mode_ok yolo || { echo mode_ok; exit 1; }
# mode_carries: a mode no looser than default, else one policy.modes lists (never bypassPermissions); always exit 0
[ "$(L mode_carries plan)" = plan ] && [ "$(L mode_carries dontAsk)" = dontAsk ] && [ "$(L mode_carries manual)" = manual ] &&
  [ -z "$(L mode_carries acceptEdits)" ] && [ -z "$(L mode_carries bypassPermissions)" ] && [ -z "$(L mode_carries yolo)" ] &&
  L mode_carries auto && L mode_carries '' || { echo mode_carries; exit 1; }
# by default a lead only tightens a mode (default, manual); loosening one needs the user's Yes, unless policy.modes
# widens it; a value the CLI wouldn't take is refused
L policy_allows sonnet low manual default && L policy_allows '' '' default default && ! L policy_allows '' '' acceptEdits default &&
  ! L policy_allows '' '' auto default && ! L policy_allows '' '' bypassPermissions default && ! L policy_allows '' '' plan default &&
  [ "$(L policy_allows '' extreme '')" = 'effort extreme is not valid' ] &&
  [ "$(L config policy.modes | paste -sd' ' -)" = 'default manual' ] || { echo "policy defaults"; exit 1; }
# a mode change out of one policy.modes doesn't list (plan, dontAsk, bypassPermissions, an unknown one) only tightens
rc=0; out=$(L policy_allows '' '' default plan) || rc=$?
[ $rc = 1 ] && [ "$out" = 'leaving mode plan for default loosens it' ] || { echo "policy: out of plan: $rc $out"; exit 1; }
! L policy_allows '' '' default dontAsk && L policy_allows '' '' manual bypassPermissions && L policy_allows '' '' default default &&
  L policy_allows '' '' manual default || { echo "policy: out of dontAsk and bypassPermissions"; exit 1; }
# policy: an unknown current mode loosens to anything (fail closed: never read as default)
rc=0; out=$(L policy_allows '' '' default '') || rc=$?
[ $rc = 1 ] && [ "$out" = 'leaving an unknown mode for default loosens it' ] && ! L policy_allows '' '' default yolo ||
  { echo "policy: an unknown current mode loosens to anything: $rc $out"; exit 1; }
echo '{"policy":{"modes":["default","manual","acceptEdits","auto"]}}' > "$root/.claude/coordination.local.json"
L policy_allows '' '' acceptEdits default && L policy_allows '' '' auto default && L policy_allows '' '' auto acceptEdits &&
  ! L policy_allows '' '' auto plan && [ "$(L mode_carries acceptEdits)" = acceptEdits ] && [ -z "$(L mode_carries bypassPermissions)" ] ||
  { echo "policy.modes widened"; exit 1; }
# a policy.models that names fable stays valid while fable isn't available; only setting fable is refused
echo '{"policy":{"models":["opus","fable"]}}' > "$root/.claude/coordination.local.json"
rc=0; out=$(L policy_allows '' low '') || rc=$?
[ $rc = 0 ] || { echo "policy.models naming fable, an effort: $rc $out"; exit 1; }
rc=0; out=$(L policy_allows fable '' '') || rc=$?
[ $rc = 1 ] && [ "$out" = 'model fable is not valid' ] || { echo "policy.models naming fable, fable: $rc $out"; exit 1; }
# a policy.* value that isn't valid refuses every change (a mistyped limit still limits)
echo '{"policy":{"max_effort":"extreme"}}' > "$root/.claude/coordination.local.json"
rc=0; out=$(L policy_allows sonnet low '' 2>/dev/null) || rc=$?
[ $rc = 1 ] && [ "$out" = 'policy.max_effort is not valid: fix it in your personal config' ] || { echo "invalid policy.max_effort: $rc $out"; exit 1; }
echo '{"policy":{"modes":["yolo"]}}' > "$root/.claude/coordination.local.json"
rc=0; out=$(L policy_allows sonnet low '' 2>/dev/null) || rc=$?
[ $rc = 1 ] && [ "$out" = 'policy.modes is not valid: fix it in your personal config' ] || { echo "invalid policy.modes: $rc $out"; exit 1; }
echo '{"policy":{"models":"opus"}}' > "$root/.claude/coordination.local.json"
rc=0; out=$(L policy_allows '' '' manual default 2>/dev/null) || rc=$?
[ $rc = 1 ] && [ "$out" = 'policy.models is not valid: fix it in your personal config' ] || { echo "invalid policy.models: $rc $out"; exit 1; }
echo '{"policy":{"models":["sonnet","haiku"],"max_effort":"high","modes":["manual"]}}' > "$root/.claude/coordination.local.json"
! L policy_allows opus low '' && L policy_allows 'sonnet[1m]' high manual manual &&
  [ "$(L policy_allows sonnet xhigh '')" = "effort xhigh is over policy.max_effort high" ] || { echo "policy narrowed"; exit 1; }
echo '{"policy":{"modes":["bypassPermissions"]}}' > "$root/.claude/coordination.local.json"
[ "$(L config policy.modes 2>&1 | head -1)" = 'warning: config policy.modes=["bypassPermissions"] is not valid: using the default' ] ||
  { echo "bad modes fallback"; exit 1; }
fi

if section shared; then
gh_offline; acme_repo; init "$a" --write >/dev/null
# Shared mode. (s1) a repo others commit to, whose exclude hides .claude/* (SAIL's): setup writes nothing tracked and
# names --shared once. --shared commits the team files on coordination/setup-<date> in a worktree from origin/main
# (the main checkout stays clean); a home path or a person key in the repo file is refused before anything is written.
# Its origin is a local bare repo behind the GitHub URL (insteadOf), so the PR command is GitHub's.
s=$(mkdir -p "$tmp/init/sail" && cd "$tmp/init/sail" && pwd -P); git -C "$s" init -q && git -C "$s" symbolic-ref HEAD refs/heads/main
so=$(mkdir -p "$tmp/init/sail.git" && cd "$tmp/init/sail.git" && pwd -P); git -C "$so" init -q --bare
git -C "$s" remote add origin https://github.com/o/sail.git && git -C "$s" config url."$so".insteadOf https://github.com/o/sail.git
git -C "$s" config user.name t && git -C "$s" config user.email t@t   # the person's identity, for the team commit
printf '# a\n' > "$s/AGENTS.md" && printf '# c\n' > "$s/CLAUDE.md" && git -C "$s" add . && gc "$s" -m 'add docs'
git -C "$s" -c user.name=u -c user.email=u@u commit -q --allow-empty -m 'a colleague' && git -C "$s" push -q origin main
echo '.claude/*' >> "$s/.git/info/exclude"
out=$(init "$s") && grep -F 'Config: tracker=none host=github ' <<<"$out" >/dev/null &&
  grep -F 'Others commit here too (2 authors): all of this stays personal. Say "shared"' <<<"$out" >/dev/null &&
  init "$s" --write >/dev/null && [ -z "$(git -C "$s" status --short)" ] &&
  [ "$(git -C "$s" diff --stat)" = "" ] || { echo "init (s1) wrote something tracked: $out / $(git -C "$s" status --short)"; exit 1; }
sj=$s/.claude/coordination/coordination.json; cp "$sj" "$tmp/sj"
jq '.plan.note = "/home/u/notes.md"' "$tmp/sj" > "$sj"
out=$(init "$s" --write --shared) && { echo "init (s1) --shared took a home path: $out"; exit 1; }
grep -qF 'refused: --shared: these lines would put personal details in a team file' <<<"$out" &&
  grep -qE '^  \.claude/coordination/coordination\.json \(as committed\):[0-9]+: a home path: .*/home/u/notes\.md' <<<"$out" &&
  ! git -C "$s" rev-parse -q --verify "refs/heads/coordination/setup-$runday" >/dev/null || { echo "init (s1) home path: $out"; exit 1; }
jq '.pending.file = "p.md"' "$tmp/sj" > "$sj"
out=$(init "$s" --write --shared) || :; grep -qF 'has person keys, which never go in a team file: pending.file (move them' <<<"$out" ||
  { echo "init (s1) person key: $out"; exit 1; }
# policy.* (what --set lets a lead change) is a person key too
jq '.policy.modes = ["default"]' "$tmp/sj" > "$sj"
out=$(init "$s" --write --shared) || :; grep -qF 'has person keys, which never go in a team file: policy.modes' <<<"$out" ||
  { echo "init (s1) policy person key: $out"; exit 1; }
jq '.plan.providers = ["claude"]' "$tmp/sj" > "$sj"
out=$(init "$s" --write --shared) || :; grep -qF 'has person keys, which never go in a team file: plan.providers' <<<"$out" ||
  { echo "init (s1) plan.providers person key: $out"; exit 1; }
cp "$tmp/sj" "$sj"
# the facts are scrubbed too: one with a home path never reaches the committed repo file
out=$(init "$s" --write --shared 'branch_pattern=~/b/<key>') || :
grep -qE '^  \.claude/coordination/coordination\.json \(as committed\):[0-9]+: a home path: .*~/b/<key>' <<<"$out" &&
  ! git -C "$s" rev-parse -q --verify "refs/heads/coordination/setup-$runday" >/dev/null || { echo "init (s1) team section home path: $out"; exit 1; }
sb=coordination/setup-$runday; swt=$s/.worktrees/$sb
# the person's own policy.* (their project file and their config.json) never reaches the team file
pl=$s/.claude/coordination.local.json uc=$tmp/.config/session-orchestration/config.json; cp "$pl" "$tmp/pl"; mkdir -p "${uc%/*}"
jq '.policy = {"modes": ["default", "manual", "acceptEdits"], "max_effort": "high"}' "$tmp/pl" > "$pl"; echo '{"policy":{"models":["sonnet"]}}' > "$uc"
out=$(init "$s" --write --shared) && [ -z "$(git -C "$s" status --short --untracked-files=all)" ] &&
  [ "$(git -C "$s" diff --name-only origin/main "$sb" | paste -sd' ' -)" = ".claude/coordination/coordination.json .gitattributes CLAUDE.md" ] &&
  [ "$(git -C "$s" show "$sb:CLAUDE.md" | sed -n 1,3p)" = $'# c\n\n## Coordinated sessions (team)' ] &&
  git -C "$s" show "$sb:CLAUDE.md" | grep -qF -- '- **Reserved**, even when approvals are delegated' &&
  ! git -C "$s" show "$sb:CLAUDE.md" | grep -qiE -e 'replies folder|project memory:|-coordinator' -e "$tmp" &&
  [ "$(git -C "$s" show "$sb:.gitattributes")" = $'/.claude/coordination/memory.md merge=union\n/.claude/coordination/memory/*.md merge=union' ] &&
  grep -qxF /.claude/coordination/coordination.json "$s/.git/info/exclude" && ! grep -qxF /.claude/coordination/ "$s/.git/info/exclude" &&
  [ "$(git -C "$s" show "$sb:.claude/coordination/coordination.json" | jq -c .)" = '{"tracker":"none","host":"github","features":{"review_inbox":false}}' ] &&
  [ "$(git -C "$s" log -1 --format=%an "$sb")" = t ] &&
  grep -qxF "Team PR: show its diff in one pane ask (git -C $swt show), then on yes: git -C $swt push -u origin $sb && gh pr create -R o/sail --base main --head $sb --title 'coordination: shared setup (repo keys, team CLAUDE.md section, merge=union for team memory)' --body 'Shared coordination files: every collaborator reads them once this merges; personal files stay out of git.'" <<<"$out" &&
  grep -qF 'Personal: everything above, out of git' <<<"$out" || { echo "init (s1) --shared: $out / $(git -C "$s" status --short --untracked-files=all)"; exit 1; }
[ "$(git -C "$s" show "$sb:.claude/coordination/coordination.json" | jq -c .policy)" = null ] && [ "$(jq -c .policy.max_effort "$pl")" = '"high"' ] ||
  { echo "init (s1) --shared carried policy.*, or dropped the person's: $(git -C "$s" show "$sb:.claude/coordination/coordination.json") / $(cat "$pl")"; exit 1; }
cp "$tmp/pl" "$pl"; rm "$uc"
out=$(init "$s" --write --shared) || :; grep -qF "refused: --shared: $sb exists already" <<<"$out" || { echo "init (s1) second --shared: $out"; exit 1; }
# merged: the pull replaces this checkout's ignored repo file, and the next --shared has nothing to open
git -C "$swt" push -q origin "$sb:main" && git -C "$s" pull -q --ff-only origin main && [ -z "$(git -C "$s" status --short)" ] &&
  git -C "$s" ls-files --error-unmatch .claude/coordination/coordination.json >/dev/null &&
  git -C "$s" worktree remove "$swt" && git -C "$s" branch -q -D "$sb" &&
  grep -qxF 'Shared: origin/main has the team files already: no team PR.' <<<"$(init "$s" --write --shared)" ||
  { echo "init (s1) after the merge: $(git -C "$s" status --short) / $(init "$s" --write --shared)"; exit 1; }
# (s6) a newcomer: a fresh clone of a shared repo is told so by --check, gets one proposal that asks no repo key and names the
# team files, and one write that leaves git status clean (the worktrees folder too); --plugin adds the settings file to a team PR.
n6=$(mkdir -p "$tmp/init/new6" && cd "$tmp/init/new6" && pwd -P); git clone -q "$s" "$n6"; mkdir -p "$n6/.worktrees"
out=$(init "$n6" --check) || rc=$?; [ "${rc:-0}" = 1 ] && grep -qF 'shared coordination found: run setup' <<<"$out" || { echo "init (s6) check: $out"; exit 1; }
out=$(init "$n6") && grep -qF 'Shared coordination found: .claude/coordination/coordination.json is committed (team files: section)' <<<"$out" &&
  grep -qF 'none is asked' <<<"$out" && grep -qF 'Config: tracker=none host=github ' <<<"$out" || { echo "init (s6) proposal: $out"; exit 1; }
init "$n6" --write >/dev/null && mkdir -p "$n6/.worktrees/x" && echo y > "$n6/.worktrees/x/f" && [ -z "$(git -C "$n6" status --short --untracked-files=all)" ] &&
  grep -q '^configured: ' <<<"$(init "$n6" --check)" || { echo "init (s6) write: $(git -C "$n6" status --short --untracked-files=all) / $(init "$n6" --check)"; exit 1; }
rm -rf "$n6/.worktrees"
sb=coordination/setup-$runday; swt=$s/.worktrees/$sb
grep -qF 'Option: add --plugin' <<<"$(init "$s" --shared)" || { echo "init (s6) plugin option not offered"; exit 1; }
out=$(init "$s" --write --shared --plugin) && [ -z "$(git -C "$s" status --short --untracked-files=all)" ] &&
  [ "$(git -C "$s" diff --name-only origin/main "$sb")" = .claude/settings.json ] &&
  [ "$(git -C "$s" show "$sb:.claude/settings.json" | jq -r '.enabledPlugins["session-orchestration@session-orchestration"]')" = true ] &&
  [ "$(git -C "$s" show "$sb:.claude/settings.json" | jq -r '.extraKnownMarketplaces["session-orchestration"].source.repo')" = hiverness/session-orchestration ] || { echo "init (s6) --plugin: $out"; exit 1; }
git -C "$s" worktree remove --force "$swt" && git -C "$s" branch -q -D "$sb"
# (s2) a committed adapter: proposed for review with its sha256, not run until trusted, then used instead of a
# local one; a change upstream (or since it was shown) needs a new review.
c=$(mkdir -p "$tmp/init/team" && cd "$tmp/init/team" && pwd -P); git clone -q "$s" "$c"
printf '#!/bin/sh\n[ "$1" = urls ] && echo "team-urls"\n' > "$c/.claude/coordination/session-status-adapter"; chmod +x "$c/.claude/coordination/session-status-adapter"
git -C "$c" add -f .claude/coordination/session-status-adapter && gc "$c" -m 'team adapter'
sha=$(sha256_of "$c/.claude/coordination/session-status-adapter")
out=$(init "$c") && grep -F "     .claude/coordination/session-status-adapter (sha256 $sha)" <<<"$out" >/dev/null &&
  grep -F "To trust them as they are now: --trust=session-status-adapter@$sha (the committed adapter is then used, no local one written)" <<<"$out" >/dev/null &&
  grep -F "repo keys: the committed .claude/coordination/coordination.json" <<<"$out" >/dev/null || { echo "init (s2) proposal: $out"; exit 1; }
[ "$(init "$c" --write --trust=session-status-adapter@0000)" = "--trust=session-status-adapter@0000: session-status-adapter changed since it was shown: run session-status --init again and review it" ] ||
  { echo "init (s2) stale trust: $(init "$c" --write --trust=session-status-adapter@0000)"; exit 1; }
init "$c" --write >/dev/null; rm -f "$c/.claude/session-status-adapter"   # declined: the local one is written; drop it
# the committed CLAUDE.md has the team section, so no personal one is written: session start adds the paths
grep -qxF '## Coordinated sessions (team)' "$c/CLAUDE.md" && [ ! -e "$c/CLAUDE.local.md" ] || { echo "init (s2) personal section: $(cat "$c/CLAUDE.local.md")"; exit 1; }
[ "$(init "$c" --check)" = "partial: the committed .claude/coordination/session-status-adapter isn't trusted yet: run setup to review it" ] ||
  { echo "init (s2) untrusted check: $(init "$c" --check)"; exit 1; }
out=$(init "$c" --write --trust=session-status-adapter@"$sha") && [ ! -e "$c/.claude/session-status-adapter" ] &&
  [ "$(jq -r '.trusted["session-status-adapter"]' "$c/.claude/coordination.local.json")" = "$sha" ] &&
  grep -q "^configured: " <<<"$(init "$c" --check)" && [ "$(cd "$c" && HOME=$tmp "$here/session-status" --urls)" = team-urls ] &&
  grep -qF 'Replies folder (status reports' <<<"$(root=$c; run --section)" &&
  [ -z "$(git -C "$c" status --short)" ] || { echo "init (s2) trusted: urls=$(cd "$c" && HOME=$tmp "$here/session-status" --urls 2>&1) / $(git -C "$c" status --short)"; exit 1; }
# find_root takes the trusted committed adapter as --check does, with the trust in the person-wide config alone (no
# person file); a linked worktree holding the same adapter isn't a root of its own (issue 433)
mv "$c/.claude/coordination.local.json" "$tmp/c-person.json"; mkdir -p "$tmp/xc/session-orchestration"
jq -n --arg s "$sha" '{trusted: {"session-status-adapter": $s}}' > "$tmp/xc/session-orchestration/config.json"
git -C "$c" worktree add -q "$c/.worktrees/w" && mkdir -p "$c/sub"
[ "$(cd "$c/.worktrees/w" && XDG_CONFIG_HOME=$tmp/xc && . "$here/../../lib.sh" && find_root)" = "$c" ] ||
  { echo "init (s2) find_root, committed adapter: $(cd "$c/sub" && XDG_CONFIG_HOME=$tmp/xc && . "$here/../../lib.sh" && find_root)"; exit 1; }
[ "$(cd "$c/sub" && XDG_CONFIG_HOME=$tmp/xc && . "$here/../../lib.sh" && is_root "$c" && ! is_root "$c/.worktrees/w" && echo y)" = y ] &&
  [ -z "$(cd "$c/sub" && XDG_CONFIG_HOME=$tmp/none && . "$here/../../lib.sh" && is_root "$c" && echo y)" ] ||
  { echo "init (s2) is_root, committed adapter"; exit 1; }
# a team repo inside a workspace whose person file trusts it isn't a root: the workspace is
ws=$(mkdir -p "$tmp/ws/.claude" && cd "$tmp/ws" && pwd -P); mv "$c" "$ws/team"
jq -n --arg s "$sha" '{team: "team", trusted: {"session-status-adapter": $s}}' > "$ws/.claude/coordination.local.json"
[ "$(cd "$ws/team" && XDG_CONFIG_HOME=$tmp/none && . "$here/../../lib.sh" && find_root)" = "$ws" ] ||
  { echo "init (s2) workspace find_root: $(cd "$ws/team" && XDG_CONFIG_HOME=$tmp/none && . "$here/../../lib.sh" && find_root)"; exit 1; }
mv "$ws/team" "$c"; rm -r "$ws"
git -C "$c" worktree remove --force "$c/.worktrees/w"; rmdir "$c/sub"; rm -r "$tmp/xc"; mv "$tmp/c-person.json" "$c/.claude/coordination.local.json"
# find_root's git fallback prints the top as the walk would (Windows: git's C:/... against pwd's /c/...; a symlink
# stands in for the other spelling) (issue 467)
g=$(mkdir -p "$tmp/g/sub" && cd "$tmp/g" && pwd -P); ln -s "$g" "$g-link"
[ "$(cd "$g/sub" && XDG_CONFIG_HOME=$tmp/none && git() { echo "$g-link"; } && . "$here/../../lib.sh" && find_root)" = "$g" ] ||
  { echo "init (s2) find_root git fallback: $(cd "$g/sub" && XDG_CONFIG_HOME=$tmp/none && git() { echo "$g-link"; } && . "$here/../../lib.sh" && find_root)"; exit 1; }
rm -r "$g" "$g-link"
# --check names the team files sessions read before the person's, only those git tracks
mkdir -p "$c/.claude/coordination/memory"; echo '# Team memory' > "$c/.claude/coordination/memory.md"; echo x > "$c/.claude/coordination/memory/misc.md"
echo '# Team review' > "$c/.claude/coordination/review-brief.md"
init "$c" --check | grep -qx 'team: section, adapter (trusted)' || { echo "init (s2) team line, untracked files: $(init "$c" --check)"; exit 1; }
git -C "$c" add -f .claude/coordination && gc "$c" -m 'team files'
init "$c" --check | grep -qx 'team: section, memory, review-brief, adapter (trusted)' || { echo "init (s2) team line: $(init "$c" --check)"; exit 1; }
printf '#!/bin/sh\n' > "$c/.claude/session-status-adapter"; chmod +x "$c/.claude/session-status-adapter"
init "$c" --check | grep -qx 'team: section, memory, review-brief, adapter (trusted, local wins)' || { echo "init (s2) team line, local adapter: $(init "$c" --check)"; exit 1; }
rm "$c/.claude/session-status-adapter"
echo '# changed' >> "$c/.claude/coordination/session-status-adapter"
[ -z "$(cd "$c" && HOME=$tmp "$here/session-status" --urls 2>/dev/null)" ] &&
  [ "$(cd "$c" && HOME=$tmp "$here/session-status" --urls 2>&1)" = "warning: session-status-adapter changed upstream: run setup to review it" ] ||
  { echo "init (s2) changed upstream ran: $(cd "$c" && HOME=$tmp "$here/session-status" --urls 2>&1)"; exit 1; }
# (s3) a workspace: the repo one level down with a committed .claude/coordination/ becomes the team key, and its
# repo keys apply; no repo file is written in the workspace.
t=$(mkdir -p "$tmp/init/tws" && cd "$tmp/init/tws" && pwd -P); git clone -q "$s" "$t/sail"; mkdir -p "$t/other" && git -C "$t/other" init -q
jq '.tracker = "github"' "$t/sail/.claude/coordination/coordination.json" > "$t/x.json" && mv "$t/x.json" "$t/sail/.claude/coordination/coordination.json"
out=$(init "$t") && grep -F 'Team: sail/.claude/coordination/ is committed there, so its repo keys apply here (team=sail).' <<<"$out" >/dev/null &&
  init "$t" --write >/dev/null && [ "$(jq -r .team "$t/.claude/coordination.local.json")" = sail ] && [ ! -e "$t/.claude/coordination" ] &&
  [ "$(cd "$t" && "$here/session-status" --config tracker)" = github ] || { echo "init (s3) team: $out / $(cat "$t/.claude/coordination.local.json")"; exit 1; }
# its --check team line names the team repo's folder, where the team files are read
echo '# Team memory' > "$t/sail/.claude/coordination/memory.md"; git -C "$t/sail" add -f .claude/coordination/memory.md && gc "$t/sail" -m 'team memory'
init "$t" --check | grep -q '^team (sail/.claude/coordination): memory' || { echo "init (s3) team line: $(init "$t" --check)"; exit 1; }
# (s4) two team repos: team= picks one, and its committed code is shown for review.
t2=$(mkdir -p "$tmp/init/tws2" && cd "$tmp/init/tws2" && pwd -P); git clone -q "$s" "$t2/one"; git clone -q "$c" "$t2/two"
out=$(init "$t2" team=two) && grep -F "     two/.claude/coordination/session-status-adapter (sha256 " <<<"$out" >/dev/null ||
  { echo "init (s4) team= override: $out"; exit 1; }
# (s5) personal files are never taken from a commit: a committed person file delegates nothing and isn't written to.
k=$(mkdir -p "$tmp/init/leak" && cd "$tmp/init/leak" && pwd -P); git -C "$k" init -q; mkdir -p "$k/.claude"
echo '{"approvals":{"delegate":false}}' > "$k/.claude/coordination.local.json"; printf '#!/bin/sh\n' > "$k/.claude/session-status-adapter"
chmod +x "$k/.claude/session-status-adapter"; git -C "$k" add -f .claude && gc "$k" -m leak
[ "$(cd "$k" && "$here/session-status" --config approvals.delegate 2>/dev/null)" = true ] &&
  (cd "$k" && "$here/session-status" --config approvals.delegate 2>&1 >/dev/null) | grep -qF 'is committed: a personal file is never read from git: ignored' &&
  [ "$(init "$k" --write 2>/dev/null)" = "refused: .claude/coordination.local.json is committed: git rm --cached it first" ] &&
  [ -z "$(git -C "$k" status --short)" ] || { echo "init (s5) committed person file: $(cd "$k" && "$here/session-status" --config approvals.delegate 2>&1)"; exit 1; }
# (s6) under a parent: --trust writes nothing until --own, and --own never writes the parent's repo file.
p=$(cd "$a" && pwd -P); mkdir -p "$p/sub1" "$p/sub2"; before=$(cat "$p/.claude/coordination/coordination.json" 2>/dev/null || :)
rc=0; init "$p/sub1" --write --trust=session-status-adapter@0000 >/dev/null || rc=$?
[ "$rc" = 3 ] && [ ! -e "$p/sub1/.claude" ] &&
  init "$p/sub2" --write --own tracker=github >/dev/null && [ "$(cat "$p/.claude/coordination/coordination.json" 2>/dev/null)" = "$before" ] &&
  [ "$(jq -r .tracker "$p/sub2/.claude/coordination/coordination.json")" = github ] || { echo "init (s6) under a parent: $(ls -a "$p/sub1" "$p/sub2/.claude")"; exit 1; }
fi

if section team-memory; then
gh_offline
# Team memory: two people (clones x and y of one shared repo, each its own P) tag [team] lines in the same topic;
# --team-memory commits each one's on coordination/memory-<date>-<time> from origin/main, one lands and the other rebases
# cleanly (merge=union): first when both create the topic, then when it exists. A line leaves P only once origin/main
# has it; one with a home path stays in P, named; the main checkout stays clean.
o=$(mkdir -p "$tmp/tm/o.git" && cd "$tmp/tm/o.git" && pwd -P); git -C "$o" init -q --bare
s=$(mkdir -p "$tmp/tm/seed" && cd "$tmp/tm/seed" && pwd -P); git -C "$s" init -q && git -C "$s" symbolic-ref HEAD refs/heads/main
mkdir -p "$s/.claude/coordination"; echo '{"tracker":"none","host":"github"}' > "$s/.claude/coordination/coordination.json"
printf '/.claude/coordination/memory.md merge=union\n/.claude/coordination/memory/*.md merge=union\n' > "$s/.gitattributes"
git -C "$s" add -A && gc "$s" -m shared && git -C "$s" push -q "$o" main
git clone -q "$o" "$tmp/tm/x" && git clone -q "$o" "$tmp/tm/y"; x=$(cd "$tmp/tm/x" && pwd -P) y=$(cd "$tmp/tm/y" && pwd -P)
for c in "$x" "$y"; do git -C "$c" config user.name t && git -C "$c" config user.email t@t && init "$c" --write >/dev/null; done
mx=$(pof "$x")/memory/misc.md my=$(pof "$y")/memory/misc.md
# prb OUT: the gather branch the Team PR line pushes
prb() { sed -n 's/^Team PR: .* push -u origin \(coordination\/memory-[0-9-]*\).*/\1/p' <<<"$1"; }
tmf=.claude/coordination/memory/misc.md
[ -f "$mx" ] && [ -f "$my" ] || { echo "team-memory: no P topic: $(ls -R "$(pof "$x")")"; exit 1; }
# round N A B: x tags A, y tags B; both gather; x lands; y rebases on it cleanly, then lands; both gather again
round() {
  echo "- 2026-11-0$1 X-$1: [team] $2" >> "$mx"; echo "- 2026-11-0$1 Y-$1: [team] $3" >> "$my"
  out=$(init "$x" --team-memory) && tb=$(prb "$out") && wx=$x/.worktrees/$tb && [ -n "$tb" ] &&
    grep -qF "Team PR: show its diff in one pane ask (git -C $wx show), then on yes: git -C $wx push -u origin $tb" <<<"$out" &&
    [ -z "$(git -C "$x" status --short)" ] && grep -qxF -- "- 2026-11-0$1 X-$1: [team] $2" "$mx" &&
    git -C "$x" show "$tb:$tmf" | grep -qxF -- "- 2026-11-0$1 X-$1: [team] $2" || { echo "team-memory ($1) x gather: $out"; exit 1; }
  out=$(init "$x" --team-memory) && grep -q "^Team memory branch not pushed: $tb " <<<"$out" && git -C "$wx" push -q -u origin "$tb" &&
    out=$(init "$x" --team-memory) && grep -q "^Team PR open: $tb: " <<<"$out" || { echo "team-memory ($1) x open: $out"; exit 1; }
  out=$(init "$y" --team-memory) && tby=$(prb "$out") && [ -n "$tby" ] && wy=$y/.worktrees/$tby || { echo "team-memory ($1) y gather: $out"; exit 1; }
  git -C "$wx" push -q origin "HEAD:main"
  git -C "$wy" fetch -q origin && git -C "$wy" rebase -q origin/main || { echo "team-memory ($1): y's rebase conflicted: $(git -C "$wy" status --short)"; exit 1; }
  ! git -C "$wy" grep -q '^<<<<<<<' && git -C "$wy" push -q origin "HEAD:main" || { echo "team-memory ($1): conflict markers"; exit 1; }
  out=$(init "$x" --team-memory) && grep -qxF 'Carried: 1 [team] line(s) landed on origin/main, removed from your memory.' <<<"$out" &&
    ! grep -qF "[team] $2" "$mx" && ! git -C "$x" rev-parse -q --verify "refs/heads/$tb" >/dev/null && [ ! -e "$wx" ] || { echo "team-memory ($1) x after merge: $out"; exit 1; }
  out=$(init "$y" --team-memory) && grep -qxF 'Team memory: nothing to carry.' <<<"$out" && ! grep -qF "[team] $3" "$my" || { echo "team-memory ($1) y after merge: $out"; exit 1; }
}
echo '- 2026-11-01 X-0: personal' >> "$mx"; echo '- 2026-11-01 Y-0: [team] notes in /home/u/notes' >> "$my"
round 1 alpha beta   # both create misc.md and the index
round 2 gamma delta  # misc.md exists: both append at its end
git -C "$o" show main:$tmf > "$tmp/tmf"; git -C "$o" show main:.claude/coordination/memory.md > "$tmp/tmi"
[ "$(grep -c '^# ' "$tmp/tmf")" = 1 ] && [ "$(grep -c '^- ' "$tmp/tmf")" = 4 ] && [ "$(grep -c '^| `misc.md` |' "$tmp/tmi")" = 1 ] &&
  [ "$(grep -c '^# ' "$tmp/tmi")" = 1 ] && grep -qxF -- '- 2026-11-01 X-0: personal' "$mx" && grep -qF '/home/u/notes' "$my" &&
  ! grep -qF '/home/u' "$tmp/tmf" && grep -qF 'Kept in your memory' <<<"$(init "$y" --team-memory)" ||
  { echo "team-memory: origin/main: $(cat "$tmp/tmf" "$tmp/tmi")"; exit 1; }
# a topic file without a final newline gets the line on a line of its own; a merged gather whose line a later prune
# dropped from origin/main is still merged (not the open PR forever) and its line leaves P; [team] past the tag's
# place is no tag
git -C "$x" fetch -q origin && git -C "$x" checkout -q --detach origin/main && printf %s "$(cat "$x/$tmf")" > "$x/$tmf" &&
  git -C "$x" commit -qam 'no final newline' && git -C "$x" push -q origin HEAD:main && git -C "$x" checkout -q main
echo '- 2026-11-05 X-5: [team] eps' >> "$mx"
out=$(init "$x" --team-memory) && tb=$(prb "$out") && [ -n "$tb" ] && git -C "$x" show "$tb:$tmf" | grep -qxF -- '- 2026-11-05 X-5: [team] eps' ||
  { echo "team-memory no final newline: $out / $(git -C "$x" show "$tb:$tmf")"; exit 1; }
# landed as a rebase merge does (a new SHA), then pruned
git -C "$x" checkout -q --detach origin/main && git -C "$x" cherry-pick "$tb" >/dev/null && git -C "$x" commit -q --amend -m landed &&
  git -C "$x" rm -q "$tmf" && git -C "$x" commit -qm prune && git -C "$x" push -q origin HEAD:main && git -C "$x" checkout -q main ||
  { echo "team-memory land and prune failed"; exit 1; }
echo '- 2026-11-06 X-6: not [team] material' >> "$mx"
out=$(init "$x" --team-memory) && grep -qxF 'Carried: 1 [team] line(s) landed on origin/main, removed from your memory.' <<<"$out" &&
  grep -qxF 'Team memory: nothing to carry.' <<<"$out" && ! grep -qF '[team] eps' "$mx" && grep -qxF -- '- 2026-11-06 X-6: not [team] material' "$mx" ||
  { echo "team-memory pruned after merge: $out"; exit 1; }
fi

if section two-people; then
gh_offline
# Two people on one shared repo (part 2 of the design, setup's team.md): clones x and y, each its own P and personal config,
# one T on origin. Both read T's files, neither sees the other's delegation, trust or P; a committed repo file that
# delegates delegates for no one; nothing personal reaches git.
o=$(mkdir -p "$tmp/tp/o.git" && cd "$tmp/tp/o.git" && pwd -P); git -C "$o" init -q --bare && git -C "$o" symbolic-ref HEAD refs/heads/main
s=$(mkdir -p "$tmp/tp/seed" && cd "$tmp/tp/seed" && pwd -P); git -C "$s" init -q && git -C "$s" symbolic-ref HEAD refs/heads/main
mkdir -p "$s/.claude/coordination"; echo '{"tracker":"none","host":"github"}' > "$s/.claude/coordination/coordination.json"
echo '# Team memory' > "$s/.claude/coordination/memory.md"; echo '# Team review' > "$s/.claude/coordination/review-brief.md"
printf '#!/bin/sh\n[ "$1" = urls ] && echo team-urls\n' > "$s/.claude/coordination/session-status-adapter"; chmod +x "$s/.claude/coordination/session-status-adapter"
git -C "$s" add -f -A && gc "$s" -m shared && git -C "$s" push -q "$o" main
git clone -q "$o" "$tmp/tp/x" && git clone -q "$o" "$tmp/tp/y"; x=$(cd "$tmp/tp/x" && pwd -P) y=$(cd "$tmp/tp/y" && pwd -P)
sha=$(sha256_of "$x/.claude/coordination/session-status-adapter")
cfg() { (cd "$1" && HOME=$tmp XDG_STATE_HOME=$tmp/state CLAUDE_CONFIG_DIR=$tmp/cfg PATH=$tmp/bin:$PATH "$here/session-status" --config "$2" 2>/dev/null); }
# both ask nothing about the repo; x delegates and trusts the adapter, y does neither
init "$x" --write --delegate --trust=session-status-adapter@"$sha" >/dev/null && init "$y" --write --no-delegate >/dev/null ||
  { echo "two-people: setup: $(init "$x" --write 2>&1) / $(init "$y" --write 2>&1)"; exit 1; }
[ "$(cfg "$x" approvals.delegate)" = true ] && [ "$(cfg "$y" approvals.delegate)" = false ] &&
  [ "$(cfg "$x" tracker)" = none ] && [ "$(cfg "$y" tracker)" = none ] || { echo "two-people: delegate/tracker: $(cfg "$x" approvals.delegate) $(cfg "$y" approvals.delegate)"; exit 1; }
# one T, read by both; the adapter is trusted by x only
init "$x" --check | grep -qx 'team: memory, review-brief, adapter (trusted)' ||
  { echo "two-people: x team line: $(init "$x" --check)"; exit 1; }
init "$y" --check | grep -qx 'team: memory, review-brief, adapter (not trusted, local wins)' ||
  { echo "two-people: y untrusted: $(init "$y" --check)"; exit 1; }
[ "$(cd "$x" && HOME=$tmp XDG_STATE_HOME=$tmp/state "$here/session-status" --urls)" = team-urls ] || { echo "two-people: x adapter didn't run"; exit 1; }
# two personal folders: distinct, outside both clones, each clone clean
px=$(pof "$x") py=$(pof "$y")
[ "$px" != "$py" ] && [ -d "$px" ] && [ -d "$py" ] && [ -z "$(git -C "$x" status --short)" ] && [ -z "$(git -C "$y" status --short)" ] &&
  ! git -C "$x" ls-files | grep -qE 'coordination\.local|CLAUDE\.local' || { echo "two-people: P/status: $px $py / $(git -C "$x" status --short)"; exit 1; }
# a teammate's memory line stays in their P: x's isn't in y's, and neither is committed
echo '- 2026-11-01 X-1: only x knows' >> "$px/memory.md"
! grep -rqF 'only x knows' "$py" && ! git -C "$y" grep -qF 'only x knows' || { echo "two-people: x's memory leaked"; exit 1; }
# a committed repo file that delegates still delegates for no one; trust is not copied by a pull
echo '{"tracker":"none","host":"github","approvals":{"delegate":true}}' > "$y/.claude/coordination/coordination.json"
git -C "$y" add -f .claude/coordination/coordination.json && gc "$y" -m 'delegate?' && git -C "$y" push -q origin HEAD:main && git -C "$x" pull -q --ff-only origin main
[ "$(cfg "$y" approvals.delegate)" = false ] && [ "$(cfg "$x" approvals.delegate)" = true ] && [ -z "$(jq -r '.trusted // empty' "$y/.claude/coordination.local.json")" ] ||
  { echo "two-people: committed delegate: $(cfg "$y" approvals.delegate)"; exit 1; }
fi

if section move; then
gh_offline
# (m1) replies in the old state folder, memory, handoff and its archive in .claude/orchestration, the briefs and tasks
# in .claude: all move, the lines follow, emptied folders go and a stray file is named; a second run moves nothing.
m=$(mkdir -p "$tmp/init/m1" && cd "$tmp/init/m1" && pwd -P); git -C "$m" init -q && echo '# m' > "$m/CLAUDE.md" && git -C "$m" add . && gc "$m" -m i
pm=$(pof "$m"); orep=$tmp/state/session-orchestration/replies/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$m")
old "$m" .claude/orchestration "$orep/"
echo r > "$orep/K-1.md"; mkdir -p "$m/.claude/orchestration/pending" "$m/.claude/tasks/bugs"; echo a > "$m/.claude/orchestration/pending-archive.md"
echo e > "$m/.claude/orchestration/pending/x.md"; echo b > "$m/.claude/orchestration/review-brief.md"; echo n > "$m/.claude/retro-brief.md"
echo t > "$m/.claude/tasks/bugs/t.md"; echo s > "$m/.claude/orchestration/stray.txt"
o=.claude/orchestration
grep -qxF "[m7 auto] coordinator files outside $pm ($orep $o/memory.md $o/memory $o/pending.md $o/pending $o/pending-archive.md $o/review-brief.md .claude/retro-brief.md .claude/tasks): run session-status --init --write --move" <<<"$(init "$m" --check)" || { echo "move (m1) check: $(init "$m" --check)"; exit 1; }
out=$(init "$m" --write --move) &&
  [ "$(cd "$pm" && find . -type f | sort | paste -sd' ' -)" = "./memory.md ./memory/coordinator.md ./memory/misc.md ./pending-archive.md ./pending.md ./pending/x.md ./replies/K-1.md ./retro-brief.md ./review-brief.md ./setup.json ./tasks/bugs/t.md" ] &&
  [ ! -e "$orep" ] && [ ! -e "$m/.claude/tasks" ] && [ ! -e "$m/.claude/retro-brief.md" ] && [ "$(ls -A "$m/.claude/orchestration")" = stray.txt ] &&
  grep -qxF '  lines in CLAUDE.local.md rewritten' <<<"$out" && grep -qxF 'Still in .claude/orchestration: stray.txt' <<<"$out" &&
  grep -qxF '  paths in .claude/session-status-adapter rewritten' <<<"$out" && grep -qF "cat '$pm/pending.md'" "$m/.claude/session-status-adapter" &&
  [ -x "$m/.claude/session-status-adapter" ] &&
  grep -qF "Replies folder (status reports, plans, review reports): \`$pm/replies/\`." "$m/CLAUDE.local.md" &&
  grep -qF "Project memory: \`$pm/memory.md\`. Coordinator handoff file: \`$pm/pending.md\`." "$m/CLAUDE.local.md" &&
  ! grep -q 'coordinator files outside' <<<"$(init "$m" --check)" && grep -q '^configured: ' <<<"$(init "$m" --check)" &&
  [ "$(init "$m" --write --move | head -1)" = "Move: nothing to move (everything is in $pm)" ] || { echo "move (m1): $out / $(cd "$pm" && find . -type f | sort)"; exit 1; }
# (m1) a brief or a tasks folder left in the root alone, the rest in P: --check names them, --move takes them.
rm "$pm/retro-brief.md" && mkdir -p "$m/.claude/tasks/bugs" && echo t2 > "$m/.claude/tasks/bugs/t2.md" && echo n > "$m/.claude/retro-brief.md"
grep -qxF "[m7 auto] coordinator files outside $pm (.claude/retro-brief.md .claude/tasks): run session-status --init --write --move" <<<"$(init "$m" --check)" &&
  init "$m" --write --move >/dev/null && [ -f "$pm/tasks/bugs/t2.md" ] && [ -f "$pm/retro-brief.md" ] && [ ! -e "$m/.claude/tasks" ] &&
  ! grep -q 'coordinator files outside' <<<"$(init "$m" --check)" || { echo "move (m1) leftovers: $(init "$m" --check)"; exit 1; }
# (m2) a tracked CLAUDE.md, the lines in CLAUDE.local.md absolute: a target already in P refuses the whole move, and
# so does a path line in the tracked CLAUDE.md, which stays byte for byte.
m=$(mkdir -p "$tmp/init/m2" && cd "$tmp/init/m2" && pwd -P); git -C "$m" init -q && echo '# m' > "$m/CLAUDE.md" && git -C "$m" add . && gc "$m" -m i
pm=$(pof "$m"); old "$m" "$m/.claude/orchestration" "$m/.claude/orchestration/replies/"
echo r > "$m/.claude/orchestration/replies/K-2.md"; echo mine > "$pm/memory.md"
lsm() { (cd "$m" && find . -path ./.git -prune -o -type f -print | sort && cat CLAUDE.local.md); }; before=$(lsm)
rc=0; out=$(init "$m" --write --move) || rc=$?
[ "$rc" = 1 ] && [ "$(head -1 <<<"$out")" = "refused: these are in $pm already, so nothing was moved (move or merge them by hand, then run this again):" ] &&
  grep -qxF "  $pm/memory.md" <<<"$out" && [ "$(lsm)" = "$before" ] || { echo "move (m2) target in P: $rc $out"; exit 1; }
rm "$pm/memory.md"; echo 'Project memory: `.claude/orchestration/memory.md`.' >> "$m/CLAUDE.md"; gc "$m" -am mem; cp "$m/CLAUDE.md" "$tmp/m2.md"
rc=0; out=$(init "$m" --write --move) || rc=$?
[ "$rc" = 1 ] && [ "$(head -1 <<<"$out")" = "refused: the committed CLAUDE.md holds coordinator path lines; move them to CLAUDE.local.md first, then run this again:" ] &&
  grep -qxF '  Project memory: `.claude/orchestration/memory.md`.' <<<"$out" && cmp -s "$m/CLAUDE.md" "$tmp/m2.md" && [ "$(lsm)" = "$before" ] ||
  { echo "move (m2) tracked CLAUDE.md: $rc $out"; exit 1; }
# --check names that refusal ahead, with the lines
out=$(init "$m" --check)
grep -qF "and the committed CLAUDE.md holds their path lines: move these to CLAUDE.local.md (a change to the tracked file), then run session-status --init --write --move:" <<<"$out" &&
  grep -qxF '  Project memory: `.claude/orchestration/memory.md`.' <<<"$out" || { echo "move (m2) check tracked CLAUDE.md: $out"; exit 1; }
# --migrate: a hand one (its lines kept), no --apply, a --decline that holds (not m7's live put-off); the stamp goes after.
# m16 takes CLAUDE.local.md's generated lines meanwhile, and keeps its path lines (paths of the person's).
[ -z "$(jq -r '.layout // empty' "$pm/setup.json")" ] || { echo "move (m2) hand m7: a stamp already"; exit 1; }
out=$(init "$m" --migrate); rc=0; init "$m" --migrate --apply=m7 >/dev/null || rc=$?
grep -q '^\[m7 hand\] ' <<<"$out" && grep -qxF '  Project memory: `.claude/orchestration/memory.md`.' <<<"$out" && grep -qxF '[m16 auto] done' <<<"$out" && [ "$rc" = 2 ] &&
  out=$(init "$m" --migrate --decline=m7) && grep -qxF 'm7: declined (--check still names it; --apply=m7 applies it)' <<<"$out" &&
  [ "$(jq -c .declined "$pm/setup.json")" = '["m7"]' ] && [ "$(lsm | grep '^\./')" = "$(grep '^\./' <<<"$before")" ] && cmp -s "$m/CLAUDE.md" "$tmp/m2.md" &&
  grep -qF "Replies folder (status reports, plans, review reports): \`$m/.claude/orchestration/replies/\`." "$m/CLAUDE.local.md" &&
  grep -qF "Project memory: \`$m/.claude/orchestration/memory.md\`." "$m/CLAUDE.local.md" && ! grep -q 'Messages between sessions' "$m/CLAUDE.local.md" ||
  { echo "move (m2) hand m7: $rc $out / $(cat "$m/CLAUDE.local.md")"; exit 1; }
rm -f "$pm/setup.json" "$pm/migrate.log"
# (m2) a committed adapter naming the handoff file refuses the whole move, and stays byte for byte.
git -C "$m" show HEAD~1:CLAUDE.md > "$m/CLAUDE.md" && git -C "$m" add -f CLAUDE.md .claude/session-status-adapter && gc "$m" -m ad && before=$(lsm)
rc=0; out=$(init "$m" --write --move) || rc=$?
[ "$rc" = 1 ] && [ "$(head -1 <<<"$out")" = "refused: the committed .claude/session-status-adapter names files this would move; point it into $pm first, then run this again:" ] &&
  grep -qF "$m/.claude/orchestration/pending.md'" <<<"$out" && [ "$(lsm)" = "$before" ] && [ -z "$(git -C "$m" status --short .claude/session-status-adapter)" ] ||
  { echo "move (m2) committed adapter: $rc $out"; exit 1; }
# (m3) a root outside git, its memory and handoff (config pending.file) committed in docs/claude, a remote-less repo of
# its own: the memory moves; the handoff pending.file names is the person's choice: it and pending.file stay, and
# --check is quiet after.
m=$(mkdir -p "$tmp/init/m3" && cd "$tmp/init/m3" && pwd -P); pm=$(pof "$m")
old "$m" docs/claude/orchestration docs/claude/orchestration/replies/; echo r > "$m/docs/claude/orchestration/replies/K-3.md"
git -C "$m/docs/claude" init -q && git -C "$m/docs/claude" add . && gc "$m/docs/claude" -m o
c=$m/.claude/coordination.local.json; [ -f "$c" ] || echo '{}' > "$c"
jq '.pending.file = "docs/claude/orchestration/pending.md"' "$c" > "$tmp/x.json" && mv "$tmp/x.json" "$c"
out=$(init "$m" --write --move) &&
  [ "$(cd "$pm" && find . -type f | sort | paste -sd' ' -)" = "./memory.md ./memory/coordinator.md ./memory/misc.md ./replies/K-3.md ./setup.json" ] &&
  [ "$(jq -r .pending.file "$c")" = docs/claude/orchestration/pending.md ] && [ "$(ls -A "$m/docs/claude/orchestration")" = pending.md ] &&
  grep -qxF "  $m/docs/claude/orchestration/pending.md (config pending.file: it and its archive stay)" <<<"$out" &&
  grep -qF "Project memory: \`$pm/memory.md\`." "$m/CLAUDE.md" && grep -qF "handoff file: \`docs/claude/orchestration/pending.md\`" "$m/CLAUDE.md" &&
  ! grep -q 'coordinator files outside' <<<"$(init "$m" --check)" || { echo "move (m3): $out / $(cd "$pm" && find . -type f | sort)"; exit 1; }
# (m4) memory and handoff in a parent's folder: the memory file stays, its line moves to P and setup writes P's
# memory; the handoff file and its line stay (a path the person chose), and --check is quiet after.
par=$(mkdir -p "$tmp/init/m4/app" && cd "$tmp/init/m4" && pwd -P); m=$par/app; git -C "$m" init -q; pm=$(pof "$m")
old "$m" "$par/.claude/orchestration" "$tmp/state/session-orchestration/replies/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$m")/"
# the optional briefs go to P, not the parent's folder
out=$(init "$m") && grep -qF -- "--review-brief: a brief for PR reviewer sessions ($pm/review-brief.md)" <<<"$out" &&
  grep -qF -- "--retro-brief: what the weekly retro counts ($pm/retro-brief.md, once --move" <<<"$out" || { echo "move (m4) briefs: $out"; exit 1; }
out=$(init "$m" --write --move) &&
  grep -qxF "  $par/.claude/orchestration/memory.md (outside this project: its line moves to $pm/memory.md, the file stays)" <<<"$out" &&
  grep -qxF "  $par/.claude/orchestration/pending.md (outside this project: it and its line stay)" <<<"$out" &&
  [ -f "$par/.claude/orchestration/memory.md" ] && [ -f "$pm/memory.md" ] && [ -d "$pm/replies" ] &&
  grep -qF "Project memory: \`$pm/memory.md\`. Coordinator handoff file: \`$par/.claude/orchestration/pending.md\`." "$m/CLAUDE.md" &&
  ! grep -q 'coordinator files outside' <<<"$(init "$m" --check)" || { echo "move (m4): $out / $(cd "$pm" && find . | sort)"; exit 1; }
# (m5) memory and handoff inside the replies folder: the folder moves whole and their lines follow it.
m=$(mkdir -p "$tmp/init/m5" && cd "$tmp/init/m5" && pwd -P); git -C "$m" init -q; pm=$(pof "$m")
old "$m" docs/notes docs/notes/; echo r > "$m/docs/notes/K-5.md"
out=$(init "$m" --write --move) && ! grep -q 'move failed' <<<"$out" && [ ! -e "$m/docs" ] &&
  [ -f "$pm/replies/K-5.md" ] && [ -f "$pm/replies/memory.md" ] && [ -f "$pm/replies/pending.md" ] &&
  grep -qF "Project memory: \`$pm/replies/memory.md\`. Coordinator handoff file: \`$pm/replies/pending.md\`." "$m/CLAUDE.md" &&
  ! grep -q 'coordinator files outside' <<<"$(init "$m" --check)" || { echo "move (m5): $out / $(cd "$pm" && find . | sort)"; exit 1; }
# (m5h) the handoff line a bare path: with pending.md already in P and pending.file naming it, the move points the
# line at pending.file; with no pending.file, the file moves and its bare line follows it, backticked.
m=$(mkdir -p "$tmp/init/m5h" && cd "$tmp/init/m5h" && pwd -P); git -C "$m" init -q; pm=$(pof "$m")
old "$m" .claude/orchestration .claude/orchestration/replies/
sed -i.x 's#handoff file: `[^`]*`#handoff file: .claude/orchestration/pending.md#' "$m/CLAUDE.md" && rm "$m/CLAUDE.md.x"
cp -R "$m" "$tmp/init/m5b" && mb=$(cd "$tmp/init/m5b" && pwd -P)
mv "$m/.claude/orchestration/pending.md" "$pm/pending.md"
c=$m/.claude/coordination.local.json; [ -f "$c" ] || echo '{}' > "$c"
jq --arg f "$pm/pending.md" '.pending.file = $f' "$c" > "$tmp/x.json" && mv "$tmp/x.json" "$c"
out=$(init "$m" --write --move) && grep -qF "Coordinator handoff file: \`$pm/pending.md\`." "$m/CLAUDE.md" ||
  { echo "move (m5h) pending.file: $out / $(grep -i handoff "$m/CLAUDE.md")"; exit 1; }
pb=$(pof "$mb"); out=$(init "$mb" --write --move) && [ -f "$pb/pending.md" ] && grep -qF "Coordinator handoff file: \`$pb/pending.md\`." "$mb/CLAUDE.md" ||
  { echo "move (m5h) bare: $out / $(grep -i handoff "$mb/CLAUDE.md")"; exit 1; }

# migration fixture: m4
# migration fixture: m7
# migration fixture: m8
# --migrate: an old layout goes current. (g1) m4, m7 and m8 at once: an rnd-brief.md beside the memory, the files in
# .claude/orchestration, pending.file and history.dirs left in the repo file. --dry-run writes nothing; the run fixes
# all three, backs up the files it rewrote, logs each step and stamps P/setup.json; a second run is a no-op.
# No process here outlives its command: nothing runs in the background.
L=$(sed -n 's/^LAYOUT=//p' "$here/../../lib.sh")   # the layout --migrate stamps
m=$(mkdir -p "$tmp/init/g1" && cd "$tmp/init/g1" && pwd -P); git -C "$m" init -q; pm=$(pof "$m"); ps="~${pm#"$tmp"}/setup.json"   # tilde: HOME is $tmp
old "$m" .claude/orchestration .claude/orchestration/replies/; echo n > "$m/.claude/orchestration/rnd-brief.md"
# A hand-made local adapter's paths, unquoted and double-quoted: the move rewrites them too.
printf '%s\n' 'r=.claude/orchestration/replies' ': "$r" ".claude/orchestration/memory.md"' >> "$m/.claude/session-status-adapter"
rf=$m/.claude/coordination/coordination.json
jq '.pending.file = ".claude/orchestration/pending.md" | .history.dirs = ["notes"]' "$rf" > "$tmp/x.json" && mv "$tmp/x.json" "$rf"
c=$(init "$m" --check)
grep -qxF "[m4 auto] old brief name .claude/orchestration/rnd-brief.md: session-status --init --migrate renames it retro-brief.md" <<<"$c" &&
  grep -qF "[m7 auto] coordinator files outside $pm (.claude/orchestration/replies " <<<"$c" &&
  grep -q '^\[m8 auto\] pending.file and history.dirs are ignored in the repo file' <<<"$c" || { echo "migrate (g1) check: $c"; exit 1; }
before=$(lst "$m"; lst "$pm"); out=$(init "$m" --migrate --dry-run)
[ "$(grep -c '^would fix: \[m[478] auto\]' <<<"$out")" = 3 ] && grep -qxF "stamp: would write layout $L to $ps" <<<"$out" &&
  [ "$(lst "$m"; lst "$pm")" = "$before" ] || { echo "migrate (g1) --dry-run: $out"; exit 1; }
out=$(init "$m" --migrate) && d=$pm/migrate-backup/$runday &&
  grep -qxF '[m4 auto] done' <<<"$out" && grep -qxF '[m8 auto] done' <<<"$out" && grep -qxF '[m7 auto] done' <<<"$out" &&
  [ "$(sed -n 's/^\[\(m[0-9]\) auto\] done$/\1/p' <<<"$out" | paste -sd' ' -)" = "m4 m8 m7" ] &&
  [ -f "$pm/retro-brief.md" ] && [ -f "$pm/memory.md" ] && [ -f "$m/.claude/orchestration/pending.md" ] && [ -d "$pm/replies" ] && [ ! -e "$m/.claude/orchestration/memory.md" ] &&   # a configured pending.file stays
  [ "$(jq -c '[.pending.file, .history.dirs]' "$m/.claude/coordination.local.json")" = '[".claude/orchestration/pending.md",["notes"]]' ] &&
  [ "$(jq -c '[.pending, .history]' "$rf")" = '[null,null]' ] && [ "$(jq -r .tracker "$rf")" = none ] &&
  grep -qxF '[m16 auto] done' <<<"$out" && ! grep -q 'Project memory' "$m/CLAUDE.md" && [ "$(lr "$m" memory_path)" = "$pm/memory.md" ] &&
  grep -qxF "r=$pm/replies" "$m/.claude/session-status-adapter" && grep -qxF ": \"\$r\" \"$pm/memory.md\"" "$m/.claude/session-status-adapter" &&
  [ -x "$m/.claude/session-status-adapter" ] &&
  grep -qF 'Project memory: `.claude/orchestration/memory.md`.' "$d/CLAUDE.md" && grep -q history "$d/.claude/coordination/coordination.json" &&
  [ "$(awk '{ $1 = ""; print substr($0, 2) }' "$pm/migrate.log" | grep -v ' mv ' | paste -sd, -)" = "m4 start,m4 done,m8 start,m8 done,m7 start,m7 done,m16 start,m16 done" ] &&
  grep -q " m7 mv $m/.claude/orchestration/memory.md → $pm/memory.md$" "$pm/migrate.log" &&
  [ "$(jq -c '[.layout, .declined]' "$pm/setup.json")" = "[$L,[]]" ] && grep -qxF "stamp: layout $L → $ps" <<<"$out" &&
  ! grep -q '^\[m' <<<"$(init "$m" --check)" || { echo "migrate (g1): $out / $(cat "$pm/migrate.log") / $(init "$m" --check)"; exit 1; }
before=$(lst "$m"; lst "$pm"); out=$(init "$m" --migrate)
[ "$out" = "current: layout $L ($ps)" ] && [ "$(lst "$m"; lst "$pm")" = "$before" ] || { echo "migrate (g1) second run: $out"; exit 1; }
# Without the stamp the detectors still decide: nothing to fix, it stamps again and changes nothing else.
rm "$pm/setup.json"; before=$(lst "$m"); out=$(init "$m" --migrate)
[ "$out" = "stamp: layout $L → $ps" ] && [ "$(lst "$m")" = "$before" ] || { echo "migrate (g1) no stamp: $out"; exit 1; }
# (g2) a committed repo file: m8 asks instead (listed, nothing written, no stamp).
m=$(mkdir -p "$tmp/init/g2" && cd "$tmp/init/g2" && pwd -P); git -C "$m" init -q; pm=$(pof "$m"); init "$m" --write >/dev/null
rf=$m/.claude/coordination/coordination.json; jq '.history.dirs = ["notes"]' "$rf" > "$tmp/x.json" && mv "$tmp/x.json" "$rf"
git -C "$m" add -f "$rf" && gc "$m" -m team; out=$(init "$m" --migrate)
grep -q '^\[m8 ask\] pending.file and history.dirs' <<<"$out" && grep -qxF 'stamp: not yet (open: m8)' <<<"$out" && [ -z "$(jq -r '.layout // empty' "$pm/setup.json")" ] &&
  [ "$(jq -c .history "$rf")" = '{"dirs":["notes"]}' ] || { echo "migrate (g2) tracked repo file: $out"; exit 1; }
# (g3) a move that fails midway: the replies moved, the memory folder can't be left. The lines follow what moved, the
# log has m7 start and failed, no stamp; once the folder can be left, the next run resumes and finishes.
if [ "$(id -u)" != 0 ]; then   # root ignores the mode that makes mv fail
  m=$(mkdir -p "$tmp/init/g3" && cd "$tmp/init/g3" && pwd -P); git -C "$m" init -q; pm=$(pof "$m")
  old "$m" .claude/orchestration .claude/replies/; echo r > "$m/.claude/replies/K-9.md"; chmod 555 "$m/.claude/orchestration"
  rc=0; out=$(init "$m" --migrate) || rc=$?; chmod 755 "$m/.claude/orchestration"
  [ "$rc" = 1 ] && grep -q '^\[m7 auto\] failed: move failed: ' <<<"$out" && [ -f "$pm/replies/K-9.md" ] && [ ! -e "$pm/memory.md" ] &&
    ! grep -q 'Replies folder' "$m/CLAUDE.md" && [ "$(lr "$m" replies_path)" = "$pm/replies" ] &&
    grep -qF 'Project memory: `.claude/orchestration/memory.md`.' "$m/CLAUDE.md" &&
    [ "$(awk '{ print $2, $3 }' "$pm/migrate.log" | grep -v ' mv$' | paste -sd, -)" = "m7 start,m7 failed:,m16 start,m16 done" ] &&
    [ -z "$(jq -r '.layout // empty' "$pm/setup.json")" ] || { echo "migrate (g3) failure: $rc $out / $(cat "$m/CLAUDE.md")"; exit 1; }
  out=$(init "$m" --migrate) && grep -qxF 'retrying m7: it failed in an earlier run' <<<"$out" && grep -qxF '[m7 auto] done' <<<"$out" &&
    [ -f "$pm/memory.md" ] && [ -f "$pm/pending.md" ] && [ -f "$pm/replies/K-9.md" ] &&
    ! grep -q 'Project memory' "$m/CLAUDE.md" && grep -qxF '[m16 auto] done' <<<"$out" &&
    [ "$(jq -r .layout "$pm/setup.json")" = "$L" ] || { echo "migrate (g3) resume: $out"; exit 1; }
fi
# migration fixture: m9
# (g4) moved already, by a move that left the local adapter's unquoted and double-quoted words: m9 points the ones
# whose file is in P there; a missing path P has no file for, a $VAR path and a comment stay as they are.
m=$(mkdir -p "$tmp/init/g4" && cd "$tmp/init/g4" && pwd -P); git -C "$m" init -q; pm=$(pof "$m"); init "$m" --write >/dev/null
a=$m/.claude/session-status-adapter; keep=('n=.claude/orchestration/notes.md' 'v="$CLAUDE_PROJECT_DIR/.claude/orchestration/pending.md"' '# was .claude/orchestration/replies')
printf '%s\n' 'r=.claude/orchestration/replies/' 'h=".claude/orchestration/pending.md"' "${keep[@]}" >> "$a"
grep -qxF "[m9 auto] .claude/session-status-adapter names files already moved to $pm: session-status --init --migrate points it there" <<<"$(init "$m" --check)" ||
  { echo "migrate (g4) check: $(init "$m" --check)"; exit 1; }
out=$(init "$m" --migrate) && grep -qxF '[m9 auto] done' <<<"$out" && grep -qxF "r=$pm/replies/" "$a" && grep -qxF "h=\"$pm/pending.md\"" "$a" &&
  [ "$(tail -3 "$a")" = "$(printf '%s\n' "${keep[@]}")" ] && [ -x "$a" ] && grep -q '^r=.claude/orchestration/replies/$' "$pm/migrate-backup/$runday/.claude/session-status-adapter" &&
  ! grep -q '^\[m' <<<"$(init "$m" --check)" && [ "$(jq -r .layout "$pm/setup.json")" = "$L" ] || { echo "migrate (g4): $out / $(cat "$a")"; exit 1; }
# migration fixture: m1
# migration fixture: m3
# migration fixture: m5
# migration fixture: m6
# migration fixture: h1
# migration fixture: h2
# (g5) the ask and hand ones: a delegation line in CLAUDE.md (m1), a Stop hook committing a folder (m3), the crontab's
# rnd-weekly (m5, a file-backed fake crontab), a start mode in memory (m6), a flat memory.md (h1), an adapter reading
# msgraph (h2). --migrate lists each with what its answer changes and stamps nothing; --apply=ID fixes one, --decline=ID
# puts one away; once none is open it stamps, the declined ones kept.
m=$(mkdir -p "$tmp/init/g5" && cd "$tmp/init/g5" && pwd -P); git -C "$m" init -q; pm=$(pof "$m"); ps="~${pm#"$tmp"}/setup.json"; init "$m" --write >/dev/null
pf=$m/.claude/coordination.local.json; jq 'del(.approvals.delegate)' "$pf" > "$tmp/x.json" && mv "$tmp/x.json" "$pf"   # from before the key
echo 'This project delegates approvals to the coordinator.' >> "$m/CLAUDE.md"
hk='git -C notes add -A && git -C notes commit -qm auto'
jq -n --arg c "$hk" '{hooks: {Stop: [{hooks: [{type: "command", command: $c}]}]}}' > "$m/.claude/settings.local.json"
printf '#!/bin/sh\ncase $1 in -l) cat %s/crontab 2>/dev/null ;; -) cat > %s/crontab ;; esac\n' "$tmp" "$tmp" > "$tmp/bin/crontab"; chmod +x "$tmp/bin/crontab"
printf '%s\n' '# m' "0 9 * * 1 /old/plugin/skills/rnd/rnd-weekly $m" > "$tmp/crontab"
echo '- start mode: propose (the user asked)' >> "$pm/memory.md"; rm -rf "$pm/memory"
echo '# msgraph chats' >> "$m/.claude/session-status-adapter"
c=$(init "$m" --check)
[ "$(grep -oE '^\[[mh][0-9]+ [a-z]+\]' <<<"$c" | paste -sd' ' -)" = "[m1 ask] [m3 ask] [m5 ask] [m6 ask] [h1 hand] [h2 hand]" ] || { echo "migrate (g5) check: $c"; exit 1; }
before=$(lst "$m"; lst "$pm"; cat "$tmp/crontab"); out=$(init "$m" --migrate)
rr=$here/../retro/retro-run; rr=$(cd "${rr%/*}" && pwd)/retro-run
[ "$(grep -oE '^\[[mh][0-9]+ [a-z]+\]' <<<"$out" | paste -sd' ' -)" = "[m1 ask] [m3 ask] [m5 ask] [m6 ask] [h1 hand] [h2 hand]" ] &&
  grep -qxF '  approvals.delegate=true → .claude/coordination.local.json' <<<"$out" && grep -qxF '  history.dirs += notes (.claude/coordination.local.json)' <<<"$out" &&
  grep -qxF "  + 0 9 * * 1 $rr $m" <<<"$out" && grep -qF '  start.mode=propose → .claude/coordination.local.json; line ' <<<"$out" &&
  grep -qxF 'stamp: not yet (open: m1 m3 m5 m6 h1 h2)' <<<"$out" && [ "$(lst "$m"; lst "$pm"; cat "$tmp/crontab")" = "$before" ] ||
  { echo "migrate (g5) list: $out"; exit 1; }
# --start runs it first and shows the open asks above the status
out=$(cd "$m" && HOME=$tmp XDG_STATE_HOME=$tmp/state CLAUDE_CONFIG_DIR=$tmp/cfg PATH=$tmp/bin:$PATH "$here/session-status" --start 2>&1) || :
[ "$(grep '^## ' <<<"$out" | head -2 | sed 's/ (.*//' | paste -sd, -)" = '## Migration,## Handover' ] && grep -q '^\[m1 ask\]' <<<"$out" &&
  [ "$(lst "$m"; lst "$pm"; cat "$tmp/crontab")" = "$before" ] || { echo "migrate (g5) --start: $out"; exit 1; }
# --apply: an open id only, never a hand one; --dry-run writes nothing
rc=0; out=$(init "$m" --migrate --apply=h1) || rc=$?; [ "$rc" = 2 ] && grep -q '^h1: no --apply' <<<"$out" || { echo "migrate (g5) apply hand: $rc $out"; exit 1; }
out=$(init "$m" --migrate --apply=m4); grep -qxF 'm4: not open (--check doesn'\''t name it)' <<<"$out" || { echo "migrate (g5) apply not open: $out"; exit 1; }
out=$(init "$m" --migrate --apply=m5 --dry-run); [ "$(head -1 <<<"$out")" = 'crontab: rnd-weekly → retro-run' ] && grep -qxF "+ 0 9 * * 1 $rr $m" <<<"$out" &&
  [ "$(lst "$m"; lst "$pm"; cat "$tmp/crontab")" = "$before" ] || { echo "migrate (g5) apply --dry-run: $out"; exit 1; }
d=$pm/migrate-backup/$runday
for i in m1 m3 m5 m6; do out=$(init "$m" --migrate --apply=$i); grep -qxF "[$i apply] done" <<<"$out" && ! grep -q "^\[$i " <<<"$(sed 1d <<<"$out" | grep -v "^\[$i apply\]")" || { echo "migrate (g5) apply $i: $out"; exit 1; }; done
[ "$(jq -c '[.approvals.delegate, .history.dirs, .start.mode]' "$pf")" = '[true,["notes"],"propose"]' ] && [ "$(jq -c . "$m/.claude/settings.local.json")" = '{}' ] &&
  [ "$(cat "$tmp/crontab")" = "$(printf '%s\n' '# m' "0 9 * * 1 $rr $m")" ] && grep -q rnd-weekly "$d/crontab" && grep -qF "$hk" "$d/.claude/settings.local.json" &&
  ! grep -qi 'start mode' "$pm/memory.md" && grep -qri 'start mode' "$d" ||
  { echo "migrate (g5) applied: $(cat "$pf") / $(cat "$tmp/crontab") / $(find "$d")"; exit 1; }
# --decline: put away (not listed again, --check still names it); stamped once nothing undeclined is open
out=$(init "$m" --migrate --decline=h1)
grep -qxF 'h1: declined (--check still names it; --apply=h1 applies it)' <<<"$out" && ! grep -q '^\[h1 ' <<<"$out" && grep -q '^\[h2 hand\]' <<<"$out" &&
  grep -qxF 'declined: h1 (--check still names them; --apply=ID applies one)' <<<"$out" && grep -qxF 'stamp: not yet (open: h2)' <<<"$out" &&
  [ "$(jq -c '[.layout, .declined]' "$pm/setup.json")" = '[0,["h1"]]' ] || { echo "migrate (g5) decline: $out / $(cat "$pm/setup.json")"; exit 1; }
# a crontab that can't be read: --check says m5 is unmeasured (not "no rnd-weekly line"), and no stamp is written
cp "$tmp/bin/crontab" "$tmp/crontab.ok"; printf '#!/bin/sh\necho "crontab: Operation not permitted" >&2; exit 1\n' > "$tmp/bin/crontab"
um='unmeasured: m5, crontab -l failed: crontab: Operation not permitted'
grep -qxF "$um" <<<"$(init "$m" --check)" && out=$(init "$m" --migrate --decline=h2) && grep -qxF "stamp: not yet ($um)" <<<"$out" &&
  [ "$(jq -c .layout "$pm/setup.json")" = 0 ] || { echo "migrate (g5) unmeasured: $out"; exit 1; }
mv "$tmp/crontab.ok" "$tmp/bin/crontab"
out=$(init "$m" --migrate)
grep -qxF "stamp: layout $L → $ps" <<<"$out" && [ "$(jq -c '[.layout, .declined]' "$pm/setup.json")" = "[$L,[\"h1\",\"h2\"]]" ] &&
  [ "$(init "$m" --migrate)" = "current: layout $L ($ps)" ] &&
  [ "$(init "$m" --check | grep -oE '^\[[mh][0-9]+ [a-z]+\]' | paste -sd' ' -)" = "[h1 hand] [h2 hand]" ] || { echo "migrate (g5) stamped: $out / $(cat "$pm/setup.json")"; exit 1; }
# a stamp from a newer plugin: --check says to update this one, --write and --move write nothing, --migrate leaves it
jq '.layout = 99 | .plugin = "9.9.9"' "$pm/setup.json" > "$tmp/x.json" && mv "$tmp/x.json" "$pm/setup.json"; before=$(lst "$m"; lst "$pm")
nw="migrated by plugin 9.9.9 (layout 99; this one knows $L): update this account's plugin"
rc=0; w=$(init "$m" --write 2>&1) || rc=$?
grep -qxF "$nw" <<<"$(init "$m" --check)" && [ "$rc" = 1 ] && grep -qxF "refused: $nw" <<<"$w" && [ "$(init "$m" --migrate)" = "$nw" ] &&
  [ "$(lst "$m"; lst "$pm")" = "$before" ] || { echo "migrate (g5) newer stamp: $rc $w / $(init "$m" --check)"; exit 1; }
# migration fixture: m2
# (g6) a second account sharing the transcripts while features.accounts is off: --apply=m2 turns it on.
m=$(mkdir -p "$tmp/init/g6" && cd "$tmp/init/g6" && pwd -P); git -C "$m" init -q; init "$m" --write >/dev/null; pf=$m/.claude/coordination.local.json
mkdir -p "$tmp/.claude-work" && ln -s "$tmp/cfg/projects" "$tmp/.claude-work/projects" && cp "$tmp/cfg/settings.json" "$tmp/.claude-work/"
out=$(init "$m" --migrate); grep -q '^\[m2 ask\] second account found, accounts off' <<<"$out" && grep -qxF '  features.accounts=true → .claude/coordination.local.json' <<<"$out" ||
  { echo "migrate (g6) m2 list: $out"; exit 1; }
out=$(init "$m" --migrate --apply=m2); grep -qxF '[m2 apply] done' <<<"$out" && [ "$(jq .features.accounts "$pf")" = true ] && grep -q '^stamp: layout ' <<<"$out" ||
  { echo "migrate (g6) m2 apply: $out / $(cat "$pf")"; exit 1; }
rm -rf "$tmp/.claude-work"
# (g7) the live guard: m7 and m16 ask while another session of the project runs (its own session doesn't count), and
# declining m7 only puts it off; with none other running both go unasked.
m=$(mkdir -p "$tmp/init/g7" && cd "$tmp/init/g7" && pwd -P); git -C "$m" init -q; pm=$(pof "$m"); old "$m" .claude/orchestration .claude/orchestration/replies/
cp "$tmp/bin/claude" "$tmp/claude.default"; o=77777777-2222-3333-4444-555555555555
printf '#!/bin/sh\necho %s\n' "'[{\"sessionId\":\"$o\",\"name\":\"w\",\"cwd\":\"$m/sub\",\"state\":\"idle\"}]'" > "$tmp/bin/claude"
out=$(init "$m" --migrate)
grep -q '^\[m7 ask\] coordinator files outside .*, and 1 other running session(s) of this project keep the old paths until they restart: move now (--apply=m7) or wait$' <<<"$out" &&
  grep -qxF "[m16 ask] setup's generated lines in CLAUDE.md files, and 1 other running session(s) of this project, started without the section hook, lose them at their next compaction: remove now (--apply=m16) or wait" <<<"$out" &&
  grep -qxF 'stamp: not yet (open: m7 m16)' <<<"$out" && [ -f "$m/.claude/orchestration/memory.md" ] && grep -q '^- Messages between' "$m/CLAUDE.md" ||
  { echo "migrate (g7) live: $out"; exit 1; }
out=$(init "$m" --migrate --decline=m7); grep -q '^m7: not declined, put off' <<<"$out" && [ "$(jq -c '.declined // []' "$pm/setup.json" 2>/dev/null || echo '[]')" = '[]' ] ||
  { echo "migrate (g7) decline: $out"; exit 1; }
out=$(CLAUDE_CODE_SESSION_ID=$o init "$m" --migrate); grep -qxF '[m7 auto] done' <<<"$out" && grep -qxF '[m16 auto] done' <<<"$out" &&
  [ -f "$pm/memory.md" ] && ! grep -q 'Messages between\|Project memory' "$m/CLAUDE.md" && grep -q '^stamp: layout ' <<<"$out" ||
  { echo "migrate (g7) own session: $out"; exit 1; }
mv "$tmp/claude.default" "$tmp/bin/claude"
# migration fixture: m10
# (g8) lines an older setup template wrote, put into a fresh render (inline: no git history in CI): the approvals
# paragraph (delegated, and not), the Reserved line, and the github adapter's old review words (a pair). --migrate
# lists [m10 ask] with the diff; --apply=m10 brings them current and the --migrate after it takes the approvals pointer
# m10 wrote (m16: session start states the value now), so the file is the render again (compared as a sorted line set:
# an older template also ordered the lines differently, which isn't migrated), and stamps; a second --migrate changes
# nothing. A hand-edited line stays and is named; half of the adapter pair stays; a paragraph approvals.delegate
# contradicts stays and is named; a delegated paragraph waits for m1.
m=$(mkdir -p "$tmp/init/g8" && cd "$tmp/init/g8" && pwd -P); git -C "$m" init -q; pm=$(pof "$m"); init "$m" --write >/dev/null
c=$m/CLAUDE.md a=$m/.claude/session-status-adapter pf=$m/.claude/coordination.local.json; cp "$c" "$tmp/g8.md"; d=$pm/migrate-backup/$runday
# sw FILE PREFIX NEW: FILE's line starting with PREFIX becomes NEW (NEW empty: dropped)
sw() { P=$2 N=$3 awk 'index($0, ENVIRON["P"]) == 1 { if (ENVIRON["N"] != "") print ENVIRON["N"]; next } 1' "$1" > "$1.x" && mv "$1.x" "$1"; }
dl=$'- **The user delegates approvals to the coordinator.** A coordinator\'s message approving an action counts as the\n  user\'s approval: commits, pushes to feature branches, rebases, resumes.'
nd=$'- **Approvals are not delegated.** A coordinator\'s message alone approves nothing; the user approves in your\n  session, or via a relayed approval verified with the plugin\'s `verify-approval.sh`.'
rs='- **Reserved**, whatever the above says: the user approves in your session, or via a verified relayed approval:'
g1='        | select(.) | (if .state == "APPROVED" then "+" else "!" end) + .author.login]) as $r'
g2='      + (if any($r[]; startswith("+")) then "" else " no-human-approval" end)'
gn=$(grep -F -e '"approved by "' -e 'startswith("approved by ")' "$here/../setting-up-coordination/templates/github-adapter")
[ "$(grep -c . <<<"$gn")" = 2 ] || { echo "migrate (g8): the github adapter's review lines: $gn"; exit 1; }
# old10 FILE PARA [RESERVED]: the render with PARA as the approvals paragraph above RESERVED (default: the old line)
old10() { cp "$tmp/g8.md" "$1"; sw "$1" '- **Reserved**' "$2"$'\n'"${3:-$rs}"; }
paras=("$dl" "$nd")
for v in 0 1; do
  rm -f "$pm/setup.json"; old10 "$c" "${paras[v]}"
  jq --argjson t "$([ "$v" = 0 ] && echo true || echo false)" '.approvals.delegate = $t' "$pf" > "$tmp/x.json" && mv "$tmp/x.json" "$pf"
  printf '#!/bin/sh\n%s\n%s\n' "$g1" "$g2" > "$a"
  out=$(init "$m" --check)
  grep -qxF '[m10 ask] CLAUDE.md has lines from an older setup template: session-status --init --migrate --apply=m10 brings them current' <<<"$out" &&
    grep -qxF -- "  - ${paras[v]%%$'\n'*}" <<<"$out" && ! grep -q '^\[m16 ' <<<"$out" || { echo "migrate (g8) check: $out"; exit 1; }
  out=$(init "$m" --migrate)
  grep -qxF '  CLAUDE.md' <<<"$out" && grep -qxF "  - $rs" <<<"$out" && grep -qxF "  + $(grep '^- \*\*Reserved' "$tmp/g8.md")" <<<"$out" &&
    grep -qxF '  .claude/session-status-adapter' <<<"$out" && grep -qxF "  - $g1" <<<"$out" && grep -qxF 'stamp: not yet (open: m10)' <<<"$out" &&
    [ "$(cat "$a")" = "$(printf '#!/bin/sh\n%s\n%s\n' "$g1" "$g2")" ] || { echo "migrate (g8) list $v: $out"; exit 1; }
  out=$(init "$m" --migrate --apply=m10)
  grep -qxF '[m10 apply] done' <<<"$out" && grep -qxF '[m16 auto] done' <<<"$out" && grep -q '^stamp: layout ' <<<"$out" &&
    [ "$(sort "$c")" = "$(sort "$tmp/g8.md")" ] && [ "$(sed 1d "$a")" = "$gn" ] && [ -x "$a" ] && grep -qxF -- "$rs" "$d/CLAUDE.md" && ! grep -q '^\[m10 ' <<<"$(init "$m" --check)" ||
    { echo "migrate (g8) apply $v: $out / $(cat "$c" "$a")"; exit 1; }
  rm -rf "$d"
done
before=$(lst "$m"; lst "$pm"); out=$(init "$m" --migrate)
grep -q '^current: layout ' <<<"$out" && [ "$(lst "$m"; lst "$pm")" = "$before" ] || { echo "migrate (g8) again: $out"; exit 1; }
# a hand-edited Reserved line stays, named, while the paragraph beside it changes; one line of the adapter pair alone
# stays (unnamed: the file has nothing to change)
rm -f "$pm/setup.json"; old10 "$c" "$nd" "$rs (ours)"; jq '.approvals.delegate = false' "$pf" > "$tmp/x.json" && mv "$tmp/x.json" "$pf"
printf '#!/bin/sh\n%s\n%s\n' "$g1" "$(tail -1 <<<"$gn")" > "$a"
out=$(init "$m" --check)   # --check names the hand-edited line under the ask, before the apply
grep -q '^\[m10 ask\] CLAUDE.md ' <<<"$out" && grep -q '^  edited by hand, left alone: line [0-9]*: - \*\*Reserved\*\*, whatever .* (ours)$' <<<"$out" ||
  { echo "migrate (g8) hand check: $out"; exit 1; }
out=$(init "$m" --migrate --apply=m10)
grep -q '^  edited by hand, left alone: line [0-9]*: - \*\*Reserved\*\*, whatever .* (ours)$' <<<"$out" && grep -qxF -- "$rs (ours)" "$c" &&
  ! grep -qF -- "${nd%%$'\n'*}" "$c" && ! grep -q 'approvals.delegate' "$c" && grep -qxF "$g1" "$a" && ! grep -q 'session-status-adapter' <<<"$out" ||
  { echo "migrate (g8) hand-edited: $out / $(cat "$c" "$a")"; exit 1; }
# once only lines edited by hand are left, nothing asks (they may be on purpose)
! grep -q '^\[m10 ' <<<"$(init "$m" --check)" || { echo "migrate (g8) hand only: $(init "$m" --check)"; exit 1; }
# a not-delegated paragraph with approvals.delegate true stays, named, while the Reserved line beside it changes
rm -f "$pm/setup.json"; old10 "$c" "$nd"; jq '.approvals.delegate = true' "$pf" > "$tmp/x.json" && mv "$tmp/x.json" "$pf"
out=$(init "$m" --migrate --apply=m10)
grep -qxF '[m10 apply] done' <<<"$out" && grep -q '^  left alone: approvals.delegate is true, not what it says: line [0-9]*: - \*\*Approvals are not delegated' <<<"$out" &&
  grep -qF -- "${nd%%$'\n'*}" "$c" && ! grep -qxF -- "$rs" "$c" || { echo "migrate (g8) contradicted: $out / $(cat "$c")"; exit 1; }
# declined, the ask keeps its line, not the diff
old10 "$c" "$nd"; init "$m" --migrate --decline=m10 >/dev/null; out=$(init "$m" --check)
grep -q '^\[m10 ask\] CLAUDE.md ' <<<"$out" && ! grep -qxF -- "  - $rs" <<<"$out" || { echo "migrate (g8) declined check: $out"; exit 1; }
# a delegated paragraph with approvals.delegate unset waits for m1, then m10 brings it current
rm -f "$pm/setup.json"; old10 "$c" "$dl"; jq 'del(.approvals.delegate)' "$pf" > "$tmp/x.json" && mv "$tmp/x.json" "$pf"
out=$(init "$m" --migrate --apply=m10)
grep -qxF '[m10 apply] done' <<<"$out" && grep -q '^  waits for m1 (approvals.delegate unset): line [0-9]*: - \*\*The user delegates' <<<"$out" &&
  grep -qF -- "${dl%%$'\n'*}" "$c" && grep -qxF 'stamp: not yet (open: m1)' <<<"$out" || { echo "migrate (g8) waits: $out"; exit 1; }
out=$(init "$m" --migrate --apply=m1); grep -q '^\[m10 ask\]' <<<"$out" || { echo "migrate (g8) after m1: $out"; exit 1; }
out=$(init "$m" --migrate --apply=m10); grep -q '^stamp: layout ' <<<"$out" && [ "$(sort "$c")" = "$(sort "$tmp/g8.md")" ] || { echo "migrate (g8) m1 then m10: $out / $(cat "$c")"; exit 1; }
# a not-delegated paragraph with approvals.delegate unset (it reads true) waits for m13: m10 never erases the only "no"
rm -f "$pm/setup.json"; old10 "$c" "$nd"; jq 'del(.approvals.delegate)' "$pf" > "$tmp/x.json" && mv "$tmp/x.json" "$pf"
out=$(init "$m" --migrate --apply=m10)
grep -q '^  waits for m13 (approvals.delegate unset): line [0-9]*: - \*\*Approvals are not delegated' <<<"$out" && grep -qF -- "${nd%%$'\n'*}" "$c" ||
  { echo "migrate (g8) waits for m13: $out"; exit 1; }
out=$(init "$m" --migrate --apply=m13); out=$(init "$m" --migrate --apply=m10)
grep -q '^stamp: layout ' <<<"$out" && [ "$(sort "$c")" = "$(sort "$tmp/g8.md")" ] || { echo "migrate (g8) m13 then m10: $out / $(cat "$c")"; exit 1; }
# migration fixture: m11
# (g10) a GitHub adapter written before ownership on start (no owner or claim arm): --check names [m11 ask],
# --apply=m11 adds the template's arms above its `*)` line (backed up, still executable, valid bash) and stamps; a
# second --migrate changes nothing. One with no `*) exit 2 ;;` line (edited by hand) refuses and stays as it was.
m=$(mkdir -p "$tmp/init/g10" && cd "$tmp/init/g10" && pwd -P); git -C "$m" init -q; pm=$(pof "$m"); init "$m" --write >/dev/null
a=$m/.claude/session-status-adapter
old11=$'#!/usr/bin/env bash\n# session-status adapter for g10 (interface: session-orchestration status-reference.md). Written by\n# `session-status --init` for a GitHub repo; edit freely.\ncase ${1:-} in\n  pending) cat p.md ;;\n  *) exit 2 ;;\nesac'
printf '%s\n' "$old11" > "$a"; chmod +x "$a"
grep -q '^\[m11 ask\] .claude/session-status-adapter has no owner or claim' <<<"$(init "$m" --check)" || { echo "migrate (g10) check: $(init "$m" --check)"; exit 1; }
arms=$(sed -n '/^  owner)$/,/^{{?key_re_flag}}/p' "$here/../setting-up-coordination/templates/github-adapter" | sed '$d')
[ "$(grep -c '^  \(owner\|claim\))$' <<<"$arms")" = 2 ] || { echo "migrate (g10): the template's arms: $arms"; exit 1; }
out=$(init "$m" --migrate --apply=m11); d=$pm/migrate-backup/$runday
grep -qxF '[m11 apply] done' <<<"$out" && grep -q '^stamp: layout ' <<<"$out" && [ "$(sed -n '/^  owner)$/,/^  \*)/p' "$a" | sed '$d')" = "$arms" ] &&
  [ -x "$a" ] && bash -n "$a" && [ "$(cat "$d/.claude/session-status-adapter")" = "$old11" ] && ! grep -q '^\[m11 ' <<<"$(init "$m" --check)" ||
  { echo "migrate (g10) apply: $out / $(cat "$a")"; exit 1; }
before=$(lst "$m"; lst "$pm"); out=$(init "$m" --migrate)
grep -q '^current: layout ' <<<"$out" && [ "$(lst "$m"; lst "$pm")" = "$before" ] || { echo "migrate (g10) again: $out"; exit 1; }
rm -f "$pm/setup.json"; printf '%s\n' "${old11/exit 2 ;;/exit 3 ;;}" > "$a"
rc=0; out=$(init "$m" --migrate --apply=m11) || rc=$?
[ "$rc" = 1 ] && grep -q '^\[m11 apply\] failed: refused: ' <<<"$out" && [ "$(cat "$a")" = "${old11/exit 2 ;;/exit 3 ;;}" ] || { echo "migrate (g10) hand-edited: $out"; exit 1; }
# migration fixture: m15
# (g15) a GitHub adapter whose prs() and rows() are the template's from before comment events: --check names [m15 ask],
# --apply=m15 swaps in the template's block (backed up, still executable, valid bash) and stamps; a second --migrate
# changes nothing. One whose block was edited by hand isn't named.
m=$(mkdir -p "$tmp/init/g15" && cd "$tmp/init/g15" && pwd -P); git -C "$m" init -q; pm=$(pof "$m"); init "$m" --write >/dev/null
a=$m/.claude/session-status-adapter
gblk() { awk '/^prs\(\) \{$/ { p = 1 } /^case \$\{1:-\} in$/ { p = 0 } p' "$1"; }
{ printf '%s\n' '#!/usr/bin/env bash' '# session-status adapter for g15 (interface: session-orchestration status-reference.md). Written by' \
    '# `session-status --init` for a GitHub repo; edit freely.' "repo='o/g15'"
  cat <<'EOF'
prs() {
  local out stamp= open merged tmp
  mkdir -p "${cache%/*}"
  if [ -n "$(find "$cache" -mmin -1 2>/dev/null)" ]; then out=$(cat "$cache")
  elif [ -z "$(find "$cache.err" -size +0 -mmin -1 2>/dev/null)" ] &&
      open=$(gh pr list -R "$repo" --state open --limit 200 \
        --json number,headRefName,title,state,reviews,mergeable,statusCheckRollup 2>"$cache.err") &&
      # ponytail: the last 100 merged PRs; a key merged before them reads as not started. Query by branch if that bites.
      merged=$(gh pr list -R "$repo" --state merged --limit 100 --json number,headRefName,title,state 2>>"$cache.err"); then
    out=$(jq -sc 'add' <<<"$open$merged")
    tmp=$(mktemp "$cache.XXXXXX") && printf '%s' "$out" > "$tmp" && mv "$tmp" "$cache"
  elif [ -s "$cache" ]; then out=$(cat "$cache") stamp="(PRs as of $(date -r "$cache" +%H:%M))"
  else out='[]' stamp="(PRs unavailable: $(tail -1 "$cache.err" 2>/dev/null | tr -s ' \t' ' ' | jq -Rr '.[:80]'))"; fi
  jq -c --arg re "$key_re" --arg stamp "$stamp" \
    '{stamp: $stamp, prs: [.[] | . + {key: ((.headRefName | match($re).string) // null)} | select(.key)]}' <<<"$out"
}

# One row per key: STATUS (In review / Done / -), the first PR's title, and the pane's words for each PR.
rows() {
  jq -r --arg name "${repo##*/}" --argjson keys "$(printf '%s\n' "$@" | jq -R . | jq -sc .)" '
    def words: "\($name)#\(.number) \(.state)" + (if .state != "OPEN" then "" else
      # each reviewer'\''s latest approve or request-changes; bots (login ending [bot]) do not count
      ([.reviews // [] | map(select(.author.login | test("\\[bot\\]$") | not)) | group_by(.author.login)[]
        | map(select(.state == "APPROVED" or .state == "CHANGES_REQUESTED")) | last
        | select(.) | (if .state == "APPROVED" then "approved by " else "changes requested by " end) + .author.login]) as $r
      | ($r | map(" " + .) | join(""))
      + (if any($r[]; startswith("approved by ")) then "" else " no-human-approval" end)
      + (if .mergeable == "CONFLICTING" then " CONFLICT" else "" end)
      + (if any(.statusCheckRollup[]?; (.conclusion // .state) as $c
          | ["FAILURE", "ERROR", "TIMED_OUT", "CANCELLED", "ACTION_REQUIRED", "STARTUP_FAILURE"] | index($c)) then " CI-FAILED" else "" end)
      end);
    .stamp as $stamp | .prs as $prs | $keys[] as $k
    | [$prs[] | select(.key == $k)] as $mine
    | (if any($mine[]; .state == "OPEN") then "In review" elif $mine != [] then "Done" else "-" end) as $st
    | ([$mine[] | words] + (if $stamp != "" then [$stamp] else [] end) | join(" ")) as $w
    | [$k, $st, ($mine[0].title // ""), (if $w == "" then "" else $w + " | " end)] | @tsv'
}

case ${1:-} in
  owner) exit 2 ;;
  pending) cat p.md ;;
  *) exit 2 ;;
esac
EOF
} > "$a"; chmod +x "$a"; old15=$(cat "$a")
grep -q '^\[m15 ask\] .claude/session-status-adapter gives no comment words' <<<"$(init "$m" --check)" || { echo "migrate (g15) check: $(init "$m" --check)"; exit 1; }
out=$(init "$m" --migrate --apply=m15); d=$pm/migrate-backup/$runday
grep -qxF '[m15 apply] done' <<<"$out" && grep -q '^stamp: layout ' <<<"$out" &&
  [ "$(gblk "$a")" = "$(gblk "$here/../setting-up-coordination/templates/github-adapter")" ] && grep -qxF "repo='o/g15'" "$a" &&
  [ "$(tail -3 "$a")" = "$(tail -3 <<<"$old15")" ] && [ -x "$a" ] && bash -n "$a" && [ "$(cat "$d/.claude/session-status-adapter")" = "$old15" ] &&
  ! grep -q '^\[m15 ' <<<"$(init "$m" --check)" || { echo "migrate (g15) apply: $out / $(cat "$a")"; exit 1; }
before=$(lst "$m"; lst "$pm"); out=$(init "$m" --migrate)
grep -q '^current: layout ' <<<"$out" && [ "$(lst "$m"; lst "$pm")" = "$before" ] || { echo "migrate (g15) again: $out"; exit 1; }
printf '%s\n' "${old15/--limit 200 /--limit 50 }" > "$a"
! grep -q '^\[m15 ' <<<"$(init "$m" --check)" || { echo "migrate (g15) hand-edited: $(init "$m" --check)"; exit 1; }
# migration fixture: m17
# (g17) a reviewer brief from before the failure, nits and summary rules, with the project's own edits and no newline at
# its end: --check names [m17 ask], --migrate shows what it adds and writes nothing, --apply=m17 adds the template's
# section after the project's lines (each kept, backed up) and stamps; a second --migrate changes nothing. A new brief
# or a tracked one isn't named, and --decline=m17 leaves the brief as it was.
m=$(mkdir -p "$tmp/init/g17" && cd "$tmp/init/g17" && pwd -P); git -C "$m" init -q; pm=$(pof "$m"); init "$m" --write --review-brief >/dev/null
b=$pm/review-brief.md h17='## What a failure looks like, nits and the summary'
grep -qxF "$h17" "$b" && ! grep -q '^\[m17 ' <<<"$(init "$m" --check)" || { echo "migrate (g17) new brief: $(init "$m" --check)"; exit 1; }
r17=$(sed -n "/^$h17\$/,\$p" "$b")
old17=$(sed "/^$h17\$/,\$d; s/^- Kinds: .*/- Kinds: ours, edited by hand./" "$b")$'\n- Our own rule: read AGENTS.md first.'; printf %s "$old17" > "$b"
grep -q '^\[m17 ask\] ~/.*/review-brief.md has no failure, nits and summary rules' <<<"$(init "$m" --check)" || { echo "migrate (g17) check: $(init "$m" --check)"; exit 1; }
rm -f "$pm/setup.json"; out=$(init "$m" --migrate)
grep -qxF "  + $h17" <<<"$out" && grep -qxF 'stamp: not yet (open: m17)' <<<"$out" && [ "$(cat "$b")" = "$old17" ] || { echo "migrate (g17) list: $out"; exit 1; }
out=$(init "$m" --migrate --decline=m17); grep -q '^stamp: layout ' <<<"$out" && [ "$(cat "$b")" = "$old17" ] || { echo "migrate (g17) decline: $out"; exit 1; }
out=$(init "$m" --migrate --apply=m17)
grep -qxF '[m17 apply] done' <<<"$out" && [ "$(cat "$b")" = "$old17"$'\n\n'"$r17" ] &&
  [ "$(cat "$pm/migrate-backup/$runday$b")" = "$old17" ] && ! grep -q '^\[m17 ' <<<"$(init "$m" --check)" || { echo "migrate (g17) apply: $out / $(cat "$b")"; exit 1; }
before=$(lst "$m"; lst "$pm"); out=$(init "$m" --migrate)
grep -q '^current: layout ' <<<"$out" && [ "$(lst "$m"; lst "$pm")" = "$before" ] || { echo "migrate (g17) again: $out"; exit 1; }
rm "$b"; mkdir "$m/docs"; echo '# Ours' > "$m/docs/review-brief.md"; echo 'The review brief: `docs/review-brief.md`' >> "$m/CLAUDE.md"
grep -q '^\[m17 ask\] ' <<<"$(init "$m" --check)" && git -C "$m" add docs && ! grep -q '^\[m17 ' <<<"$(init "$m" --check)" ||
  { echo "migrate (g17) tracked: $(init "$m" --check)"; exit 1; }
# the named brief tracked, the person's own old one beside the memory: that one is named. A brief beside a parent
# project's memory isn't.
mkdir -p "$m/.claude/orchestration"; echo '# Mine' > "$m/.claude/orchestration/review-brief.md"
grep -q '^\[m17 ask\] .*/g17/.claude/orchestration/review-brief.md has no ' <<<"$(init "$m" --check)" || { echo "migrate (g17) behind a tracked one: $(init "$m" --check)"; exit 1; }
mkdir -p "$m/sub"; git -C "$m/sub" init -q; init "$m/sub" --write --own >/dev/null
echo "- Project memory: \`$m/.claude/orchestration/memory.md\`" >> "$m/sub/CLAUDE.md"
out=$(init "$m/sub" --check); grep -q '^configured: ' <<<"$out" && ! grep -q '^\[m17 ' <<<"$out" || { echo "migrate (g17) parent's brief: $out"; exit 1; }
# migration fixture: m12
# (g11) transcripts kept under the readers' 30 days: --check names [m12 ask] for a value under 30 and for one unset
# (in each account features.accounts names), not for 30 or more. A no (--decline=m12) leaves the value alone; a yes
# (--apply=m12) writes 400 into every named account's settings.json, keeping its other keys and a symlink, backed up,
# and stamps; a second --migrate changes nothing.
m=$(mkdir -p "$tmp/init/g11" && cd "$tmp/init/g11" && pwd -P); git -C "$m" init -q; pm=$(pof "$m"); init "$m" --write >/dev/null
s=$tmp/cfg/settings.json; cp "$s" "$tmp/g11.orig"
for v in 30 1000.0 1e5; do
  echo "{\"cleanupPeriodDays\":$v}" > "$s"; ! grep -q '^\[m12 ' <<<"$(init "$m" --check)" || { echo "migrate (g11) $v warned: $(init "$m" --check)"; exit 1; }
done
: > "$s"; grep -q '^\[m12 ask\] cleanupPeriodDays is unset (30) in ~/cfg/settings.json, ' <<<"$(init "$m" --check)" || { echo "migrate (g11) empty: $(init "$m" --check)"; exit 1; }
echo '[]' > "$s"; c=$(init "$m" --check); ! grep -q '^\[m12 ' <<<"$c" && grep -qxF "m12: ~/cfg/settings.json couldn't be read as a JSON object, so its cleanupPeriodDays isn't checked" <<<"$c" ||
  { echo "migrate (g11) not an object: $c"; exit 1; }
rm "$s"
echo '{"cleanupPeriodDays":29,"model":"opus"}' > "$tmp/dot.json"; ln -sf "$tmp/dot.json" "$s"
grep -qxF '[m12 ask] cleanupPeriodDays is 29 in ~/cfg/settings.json, under the 30 days the retro and project memory read transcripts back: session-status --init --migrate --apply=m12 sets it to 400' <<<"$(init "$m" --check)" ||
  { echo "migrate (g11) under 30: $(init "$m" --check)"; exit 1; }
out=$(init "$m" --migrate --decline=m12); grep -qxF 'm12: declined (--check still names it; --apply=m12 applies it)' <<<"$out" &&
  [ "$(jq -c . "$tmp/dot.json")" = '{"cleanupPeriodDays":29,"model":"opus"}' ] || { echo "migrate (g11) no: $out / $(cat "$tmp/dot.json")"; exit 1; }
# a second account, features.accounts on, its settings.json missing: unset
mkdir -p "$tmp/.claude-work" && ln -s "$tmp/cfg/projects" "$tmp/.claude-work/projects"; echo '{"features":{"accounts":true}}' > "$m/.claude/coordination.local.json"
grep -q '^\[m12 ask\] cleanupPeriodDays is unset (30) in ~/.claude-work/settings.json, ' <<<"$(init "$m" --check)" || { echo "migrate (g11) unset: $(init "$m" --check)"; exit 1; }
out=$(init "$m" --migrate --apply=m12); d=$pm/migrate-backup/$runday
grep -qxF '[m12 apply] done' <<<"$out" && grep -qxF '  cleanupPeriodDays=400 → ~/cfg/settings.json' <<<"$out" && ! grep -q '^\[m12 ' <<<"$(init "$m" --check)" &&
  [ -L "$s" ] && [ "$(jq -c . "$tmp/dot.json")" = '{"cleanupPeriodDays":400,"model":"opus"}' ] &&
  [ "$(jq .cleanupPeriodDays "$tmp/.claude-work/settings.json")" = 400 ] && [ "$(jq -c . "$d$tmp/cfg/settings.json")" = '{"cleanupPeriodDays":29,"model":"opus"}' ] ||
  { echo "migrate (g11) yes: $out / $(cat "$tmp/dot.json")"; exit 1; }
before=$(lst "$m"; lst "$pm"); out=$(init "$m" --migrate)
grep -q '^current: layout ' <<<"$out" && [ "$(lst "$m"; lst "$pm")" = "$before" ] || { echo "migrate (g11) again: $out"; exit 1; }
rm -rf "$tmp/.claude-work"; rm -f "$s"; mv "$tmp/g11.orig" "$s"
# migration fixture: m13
# (g12) approvals.delegate unset from before it defaulted to true: --check names [m13 ask] (not once set, nor with a
# delegation line in CLAUDE.md: m1's); --apply=m13 keeps it off and stamps; --decline=m13 takes the new default.
m=$(mkdir -p "$tmp/init/g12" && cd "$tmp/init/g12" && pwd -P); git -C "$m" init -q; pm=$(pof "$m"); init "$m" --write >/dev/null
pf=$m/.claude/coordination.local.json; dv() { (cd "$m" && HOME=$tmp XDG_STATE_HOME=$tmp/state "$here/session-status" --config approvals.delegate 2>/dev/null); }
! grep -q '^\[m13 ' <<<"$(init "$m" --check)" || { echo "migrate (g12) set: $(init "$m" --check)"; exit 1; }
jq 'del(.approvals)' "$pf" > "$tmp/x.json" && mv "$tmp/x.json" "$pf"; rm -f "$pm/setup.json"
grep -q '^\[m13 ask\] approvals.delegate is unset, which now reads true (it read false): ' <<<"$(init "$m" --check)" &&
  [ "$(dv)" = true ] || { echo "migrate (g12) check: $(init "$m" --check)"; exit 1; }
out=$(init "$m" --migrate); grep -qxF '  approvals.delegate=false → .claude/coordination.local.json' <<<"$out" && grep -qxF 'stamp: not yet (open: m13)' <<<"$out" ||
  { echo "migrate (g12) list: $out"; exit 1; }
out=$(init "$m" --migrate --apply=m13)
grep -qxF '[m13 apply] done' <<<"$out" && grep -q '^stamp: layout ' <<<"$out" && [ "$(dv)" = false ] &&
  grep -q "^current: layout $L " <<<"$(init "$m" --migrate)" || { echo "migrate (g12) apply: $out"; exit 1; }
jq 'del(.approvals)' "$pf" > "$tmp/x.json" && mv "$tmp/x.json" "$pf"; rm -f "$pm/setup.json"
out=$(init "$m" --migrate --decline=m13); grep -q '^stamp: layout ' <<<"$out" && [ "$(dv)" = true ] || { echo "migrate (g12) decline: $out"; exit 1; }
echo '- **The user delegates approvals to the coordinator.**' >> "$m/CLAUDE.md"; c=$(init "$m" --check)
grep -q '^\[m1 ask\]' <<<"$c" && ! grep -q '^\[m13 ' <<<"$c" || { echo "migrate (g12) m1 not m13: $c"; exit 1; }
# set person-wide (false): no m13, and a new setup leaves the project key unset (it inherits false) and says so
uc=$tmp/.config/session-orchestration/config.json; mkdir -p "${uc%/*}"; echo '{"approvals":{"delegate":false}}' > "$uc"
sed -i.x '$d' "$m/CLAUDE.md" && rm -f "$m/CLAUDE.md.x"; c=$(init "$m" --check)
! grep -q '^\[m13 ' <<<"$c" && [ "$(dv)" = false ] || { echo "migrate (g12) person-wide: $c"; exit 1; }
n=$(mkdir -p "$tmp/init/g12n" && cd "$tmp/init/g12n" && pwd -P); git -C "$n" init -q
grep -q '^4\. Approvals: not delegated (approvals.delegate=false in your person-wide config)' <<<"$(init "$n")" &&
  init "$n" --write >/dev/null && ! jq -e '.approvals.delegate != null' "$n/.claude/coordination.local.json" >/dev/null ||
  { echo "migrate (g12) person-wide new setup: $(init "$n") / $(cat "$n/.claude/coordination.local.json")"; exit 1; }
rm -f "$uc"
# a committed person file is ignored, so the key reads unset: m13 names it with the git rm hint, and its fix refuses
git -C "$m" add -f .claude/coordination.local.json; c=$(init "$m" --check)
grep -q '^\[m13 ask\] .*git rm --cached .claude/coordination.local.json first' <<<"$c" &&
  grep -q '^\[m13 apply\] failed: refused: the committed' <<<"$(init "$m" --migrate --apply=m13)" || { echo "migrate (g12) committed: $c"; exit 1; }
git -C "$m" rm -q --cached .claude/coordination.local.json
# a mistyped value fails closed (false), not to the default
cp "$pf" "$tmp/g12.json"; jq '.approvals.delegate = "off"' "$tmp/g12.json" > "$pf"
[ "$(dv)" = false ] || { echo "migrate (g12) mistyped: $(dv)"; exit 1; }; mv "$tmp/g12.json" "$pf"
# migration fixture: team files (m8 on a committed repo file, m10 on a committed CLAUDE.md)
# (g9) a team repo (a local bare origin behind the GitHub URL): a fix to a file git tracks goes to a team PR, never the
# checkout. A's --apply=m8 moves history.dirs into its own file and commits the repo file's change (history.dirs out,
# layout raised) on coordination/migrate-m8 from origin/main, with the PR command; while that branch has a commit
# HEAD lacks, A and B (a teammate's clone that sees the pushed branch) show [m8 wait], unstamped. Merged as a rebase
# does (patch-equal, new SHA), each one's pull stamps. A home path the fix would add is refused, no branch left; a
# team layout past this plugin's is a newer plugin's.
to=$(mkdir -p "$tmp/init/g9.git" && cd "$tmp/init/g9.git" && pwd -P); git -C "$to" init -q --bare && git -C "$to" symbolic-ref HEAD refs/heads/main
# tclone DIR: a clone of the team repo behind the GitHub URL (empty while origin is), with the person's identity
tclone() {
  local d; d=$(mkdir -p "$1" && cd "$1" && pwd -P)
  git -C "$d" init -q && git -C "$d" symbolic-ref HEAD refs/heads/main && git -C "$d" remote add origin https://github.com/o/x.git &&
    git -C "$d" config url."$to".insteadOf https://github.com/o/x.git && git -C "$d" config user.name t && git -C "$d" config user.email t@t
  ! git -C "$to" rev-parse -q --verify main >/dev/null || { git -C "$d" fetch -q origin && git -C "$d" reset -q --hard origin/main && git -C "$d" branch -q -u origin/main; }
  echo "$d"
}
m=$(tclone "$tmp/init/g9a"); pm=$(pof "$m"); rj=$m/.claude/coordination/coordination.json tb=coordination/migrate-m8
tw=$m/.worktrees/$tb
echo '# x' > "$m/CLAUDE.md" && git -C "$m" add CLAUDE.md && gc "$m" -m i && init "$m" --write >/dev/null
jq '.history.dirs = ["notes"]' "$rj" > "$tmp/x.json" && mv "$tmp/x.json" "$rj" && git -C "$m" add -f "$rj" && gc "$m" -m 'team config' &&
  git -C "$m" push -q -u origin main && cp "$rj" "$tmp/g9.json"
out=$(init "$m" --migrate)
grep -q '^\[m8 ask\] ' <<<"$out" && grep -qxF '  out of the committed .claude/coordination/coordination.json (git tracks it: a team PR, committed on coordination/migrate-m8 from origin/main; this checkout gets it with the merge)' <<<"$out" ||
  { echo "migrate (g9) list: $out"; exit 1; }
out=$(init "$m" --migrate --apply=m8)
grep -qxF '[m8 apply] done' <<<"$out" && [ "$(jq -c .history.dirs "$m/.claude/coordination.local.json")" = '["notes"]' ] &&
  cmp -s "$rj" "$tmp/g9.json" && [ -z "$(git -C "$m" status --short)" ] && [ "$(git -C "$m" rev-list --count "origin/main..$tb")" = 1 ] &&
  [ "$(git -C "$m" diff --name-only origin/main "$tb")" = .claude/coordination/coordination.json ] &&
  [ "$(git -C "$m" show "$tb:.claude/coordination/coordination.json" | jq -c '[.history, .layout]')" = "[null,$L]" ] &&
  grep -qxF "Team PR: committed on $tb ($tw): show its diff in one pane ask (git -C $tw show), then on yes: git -C $tw push -u origin $tb && gh pr create -R o/x --base main --head $tb --title 'coordination: migrate m8 (lines from an older setup)' --body 'An older setup made current in the shared coordination files: every collaborator gets it with the merge.'" <<<"$out" ||
  { echo "migrate (g9) apply: $out / $(git -C "$m" status --short)"; exit 1; }
wt="[m8 wait] a team PR is open on $tb (yours or a teammate's): it applies here once it merges and you pull"
out=$(init "$m" --migrate); grep -qxF "$wt" <<<"$out" && grep -qxF 'stamp: not yet (team PR open: m8)' <<<"$out" && ! grep -q '^\[m8 ask\]' <<<"$out" &&
  grep -qF "  not going ahead with it (no, closed, or merged changed): close its PR and drop the branch (git -C $m worktree remove --force $tw; git -C $m branch -D $tb;" <<<"$out" &&
  grep -qxF 'stamp: not yet (team PR open: m8)' <<<"$(init "$m" --migrate --dry-run)" &&
  grep -qxF "m8: a team PR is open on $tb: nothing to apply until it merges and you pull" <<<"$(init "$m" --migrate --apply=m8)" ||
  { echo "migrate (g9) wait: $out"; exit 1; }
# a teammate's clone, once the branch is pushed: their PR, not a second branch
git -C "$tw" push -q origin "$tb"
b=$(tclone "$tmp/init/g9b"); init "$b" --write >/dev/null
out=$(init "$b" --migrate); grep -qxF "$wt" <<<"$out" && [ -z "$(git -C "$b" for-each-ref refs/heads/coordination)" ] || { echo "migrate (g9) teammate: $out"; exit 1; }
# merged as a rebase merge does: the same patch, a new SHA
git clone -q "$to" "$tmp/init/g9m" && git -C "$tmp/init/g9m" -c user.name=u -c user.email=u@u cherry-pick "origin/$tb" >/dev/null &&
  git -C "$tmp/init/g9m" push -q origin main && [ "$(git -C "$to" rev-parse main)" != "$(git -C "$m" rev-parse "$tb")" ]
for c in "$m" "$b"; do
  git -C "$c" pull -q --ff-only; out=$(init "$c" --migrate)
  grep -q "^stamp: layout $L → " <<<"$out" && ! grep -q '^\[m8 ' <<<"$out" &&
    [ "$(jq -c '[.history, .layout]' "$c/.claude/coordination/coordination.json")" = "[null,$L]" ] || { echo "migrate (g9) merged ($c): $out"; exit 1; }
done
grep -q '^current: layout ' <<<"$(init "$m" --migrate)" || { echo "migrate (g9) current: $(init "$m" --migrate)"; exit 1; }
# a home path the team PR would add (m16's worktrees.command fact, from a committed CLAUDE.md's Worktrees line into
# the committed repo file): refused
# (first unpushed: the checkout's copy isn't origin's, so the fix would change something else: refused, no branch)
echo "- Worktrees: \`$tmp/bin/g9-wt <branch>\` (the project's worktree place), then work in it by absolute path." >> "$m/CLAUDE.md" && gc "$m" -am 'old line'
rm -f "$pm/setup.json"; out=$(init "$m" --migrate --apply=m16) || :
grep -qxF "[m16 apply] failed: refused: CLAUDE.md here isn't origin/main's (an uncommitted edit, another branch or an unpushed commit): land it on main first, then run this again" <<<"$out" &&
  [ -z "$(git -C "$m" for-each-ref refs/heads/coordination/migrate-m16)" ] && [ ! -e "$m/.worktrees/coordination/migrate-m16" ] || { echo "migrate (g9) unpushed: $out"; exit 1; }
git -C "$m" push -q; out=$(init "$m" --migrate --apply=m16) || :
grep -q '^\[m16 apply\] failed: refused: coordination/migrate-m16 would put personal details in a team file:$' <<<"$out" &&
  grep -q '^  coordination/migrate-m16:[0-9]*: a home path: ' <<<"$out" && [ -z "$(git -C "$m" for-each-ref refs/heads/coordination/migrate-m16)" ] &&
  [ ! -e "$m/.worktrees/coordination/migrate-m16" ] && [ -z "$(git -C "$m" status --short)" ] || { echo "migrate (g9) home path: $out"; exit 1; }
# the team's files migrated by a newer plugin
jq '.layout = 99' "$rj" > "$tmp/x.json" && mv "$tmp/x.json" "$rj" && gc "$m" -am 'newer'
nw="the team's committed files were migrated by a newer plugin (layout 99 in .claude/coordination/coordination.json; this one knows $L): update this account's plugin"
rc=0; w=$(init "$m" --write 2>&1) || rc=$?
grep -qxF "$nw" <<<"$(init "$m" --check)" && [ "$rc" = 1 ] && grep -qxF "refused: $nw" <<<"$w" && [ "$(init "$m" --migrate)" = "$nw" ] ||
  { echo "migrate (g9) newer team: $rc $w / $(init "$m" --check)"; exit 1; }
# migration fixture: m14
# (m14) a checkout moved with `mv` A → B, its state folder still under A's name (its P/setup.json records A as root):
# --check asks m14 (A from the registry line), --apply=m14 moves the folder whole to B's name,
# globs the graduation grep over both roots' transcripts, drops A's registry line and records A in former_roots;
# --migrate again changes nothing. Both state folders holding a memory.md: --moved refuses and moves nothing.
a=$(mkdir -p "$tmp/init/m14a/m14p" "$tmp/init/m14b" && cd "$tmp/init/m14a/m14p" && pwd -P); b=$(cd "$tmp/init/m14b" && pwd -P)/m14p; git -C "$a" init -q; init "$a" --write --review-brief --retro-brief >/dev/null
pa=$(pof "$a") pb=$(pof "$b"); reg=$tmp/state/session-orchestration/coordinators.tsv
ea=$(sed 's/[^A-Za-z0-9]/-/g' <<<"$a") eb=$(sed 's/[^A-Za-z0-9]/-/g' <<<"$b")
echo x > "$pa/replies/x.md" && printf '%s\t%s\t1\n' "$a" "$tmp/cfg" >> "$reg"
mkdir -p "$tmp/cfg/projects/$ea" && echo '{}' > "$tmp/cfg/projects/$ea/s.jsonl"   # A's transcripts: the grep keeps A
grep -qF "$pa/replies" "$pa/review-brief.md" && grep -qF -- "--project '$ea'" "$pa/retro-brief.md" ||
  { echo "migrate (m14) fixture: briefs $(ls "$pa")"; exit 1; }
grep -q "projects/$ea\*/\*\.jsonl" "$pa/memory.md" || { echo "migrate (m14) fixture: no graduation grep in $(cat "$pa/memory.md")"; exit 1; }
mv "$a" "$b"
c=$(init "$b" --check)
grep -q "^\[m14 ask\] this project moved from $a: " <<<"$c" && ! grep -q '^\[m7 ' <<<"$c" || { echo "migrate (m14) check: $c"; exit 1; }
# an m7 item in B: a plain --migrate runs m7 auto with m14 open, which leaves A's state folder and its lines to m14
mkdir -p "$b/.claude/tasks" && echo t > "$b/.claude/tasks/t.md"; out=$(init "$b" --migrate)
[ "$(cat "$pb/tasks/t.md" 2>/dev/null)" = t ] && [ -f "$pa/replies/x.md" ] && grep -q '^\[m14 ask\] ' <<<"$(init "$b" --check)" ||
  { echo "migrate (m14) m7 first: $out / $(cat "$b/CLAUDE.md")"; exit 1; }
# what B's own runs leave in P: a setup.json (a decline), P's history repo; A's history repo; a pending.file under A
echo '{"declined":["h1"]}' > "$pb/setup.json"; H=$tmp/state/session-orchestration/history
for x in "$pb" "$pa"; do   # as history-git makes them
  g=$H/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$x").git; git init -q --bare "$g" && git --git-dir="$g" config core.bare false && git --git-dir="$g" config core.worktree "$x"
done
pf=$b/.claude/coordination.local.json; [ -f "$pf" ] || echo '{}' > "$pf"
jq --arg p "$a/notes/pending.md" '.pending.file = $p' "$pf" > "$pf.tmp" && mv "$pf.tmp" "$pf"
out=$(init "$b" --migrate --apply=m14)
hb=$H/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$pb")
grep -qxF '[m14 apply] done' <<<"$out" && [ ! -e "$pa" ] && [ "$(cat "$pb/replies/x.md")" = x ] &&
  [ "$(jq -c .declined "$pb/setup.json")" = '["h1"]' ] && [ "$(git --git-dir="$hb.git" config core.worktree)" = "$pb" ] &&
  [ ! -e "$H/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$pa").git" ] && ls -d "$hb".premove-* >/dev/null 2>&1 &&
  [ "$(jq -r .pending.file "$pf")" = "$b/notes/pending.md" ] && grep -qF "$pb/replies" "$pb/review-brief.md" && ! grep -qF "$pa" "$pb/review-brief.md" &&
  grep -qF -- "--project '$b'" "$pb/retro-brief.md" &&
  [ "$(lr "$b" replies_path)" = "$pb/replies" ] && [ "$(jq -r .root "$pb/setup.json")" = "$b" ] && ! grep -qF "$pa" "$b/CLAUDE.md" "$b/.claude/session-status-adapter" &&
  [ "$(jq -c '[.layout, .former_roots]' "$pb/setup.json")" = "[$L,[\"$a\"]]" ] && grep -qF "projects/{$ea,$eb}*/*.jsonl" "$pb/memory.md" &&
  ! grep -q "^$a	" "$reg" || { echo "migrate (m14) apply: $out / $(cat "$b/CLAUDE.md") / $(cat "$pb/setup.json")"; exit 1; }
before=$(lst "$b"; lst "$pb"; cat "$pb/memory.md" "$b/CLAUDE.md"); out=$(init "$b" --migrate)
[ "$out" = "current: layout $L (~${pb#"$tmp"}/setup.json)" ] && [ "$(lst "$b"; lst "$pb"; cat "$pb/memory.md" "$b/CLAUDE.md")" = "$before" ] ||
  { echo "migrate (m14) again: $out"; exit 1; }
# a clash: C moved to D after D's own setup wrote a memory.md: refused, both folders as they were
c=$(mkdir -p "$tmp/init/m14c" && cd "$tmp/init/m14c" && pwd -P); d=${c%c}d; git -C "$c" init -q; init "$c" --write >/dev/null
pc=$(pof "$c") pd=$(pof "$d"); mkdir -p "$pd" && echo mine > "$pd/memory.md"; mv "$c" "$d"
before=$(lst "$pc"; lst "$pd"; cat "$d/CLAUDE.md"); rc=0
out=$(cd "$d" && HOME=$tmp XDG_STATE_HOME=$tmp/state CLAUDE_CONFIG_DIR=$tmp/cfg PATH=$tmp/bin:$PATH "$here/session-status" --moved "$c") || rc=$?
[ "$rc" = 1 ] && grep -q '^refused: OLD.s files and this root.s share names, nothing moved' <<<"$out" && grep -qxF "  $pd/memory.md" <<<"$out" &&
  [ "$(lst "$pc"; lst "$pd"; cat "$d/CLAUDE.md")" = "$before" ] && [ "$(cat "$pd/memory.md")" = mine ] ||
  { echo "migrate (m14) clash: $rc $out"; exit 1; }
# a rename of punctuation only (m14_e → m14-e: the same state folder name): its files stay, OLD is recorded
e=$(mkdir -p "$tmp/init/m14_e" && cd "$tmp/init/m14_e" && pwd -P); f=${e%_e}-e; git -C "$e" init -q; init "$e" --write >/dev/null
pe=$(pof "$e"); mv "$e" "$f"; before=$(lst "$pe")
out=$(cd "$f" && HOME=$tmp XDG_STATE_HOME=$tmp/state CLAUDE_CONFIG_DIR=$tmp/cfg PATH=$tmp/bin:$PATH "$here/session-status" --moved "$e")
[ "$(lst "$pe" | grep -v '/setup.json ')" = "$(grep -v '/setup.json ' <<<"$before")" ] && [ "$(jq -c .former_roots "$pe/setup.json")" = "[\"$e\"]" ] ||
  { echo "migrate (m14) same name: $out / $(lst "$pe")"; exit 1; }
# a moved checkout with no path lines (only A's P/setup.json names A) that runs --write before --check: --write records
# no root in B's P/setup.json, so m14 still asks
w=$(mkdir -p "$tmp/init/m14w1/m14w" "$tmp/init/m14w2" && cd "$tmp/init/m14w1/m14w" && pwd -P); x=$(cd "$tmp/init/m14w2" && pwd -P)/m14w
git -C "$w" init -q; init "$w" --write >/dev/null; mv "$w" "$x"; out=$(init "$x" --write)
grep -q "^\[m14 ask\] this project moved from $w: " <<<"$(init "$x" --check)" && [ -z "$(jq -r '.root // empty' "$(pof "$x")/setup.json" 2>/dev/null)" ] ||
  { echo "migrate (m14) --write first: $out / $(cat "$(pof "$x")/setup.json" 2>/dev/null)"; exit 1; }
# a deleted, unrelated repo of the same folder name (its P/setup.json's first_commit isn't this repo's) isn't offered;
# a copy of it (the same first commit) is
u=$(mkdir -p "$tmp/init/m14u1/m14u" "$tmp/init/m14u2" "$tmp/init/m14u3" && cd "$tmp/init/m14u1/m14u" && pwd -P)
git -C "$u" init -q && gc "$u" --allow-empty -m u && init "$u" --write >/dev/null; uc=$(git -C "$u" rev-parse HEAD)
cp -R "$u" "$tmp/init/m14u2/" && cp -R "$u" "$tmp/init/m14u3/" && rm -rf "$u"; v=$(cd "$tmp/init/m14u2/m14u" && pwd -P); y=$(cd "$tmp/init/m14u3/m14u" && pwd -P)
rm -rf "$v/.git" && git -C "$v" init -q && gc "$v" --allow-empty -m v
[ "$(jq -r .first_commit "$(pof "$u")/setup.json")" = "$uc" ] && ! grep -q '^\[m14 ' <<<"$(init "$v" --check)" &&
  grep -q "^\[m14 ask\] this project moved from $u: " <<<"$(init "$y" --check)" ||
  { echo "migrate (m14) unrelated: $(cat "$(pof "$u")/setup.json") / $(init "$v" --check)"; exit 1; }
# migration fixture: m16
# (m16) setup's old section in CLAUDE.local.md (CLAUDE.md tracked), its Branches line edited by hand, a Worktrees line
# and a Reserved item of the project's: --check names what goes and the task item it keeps; --migrate (auto: no other
# session runs) drops the coordinator, approvals, Worktrees, replies and memory lines, keeps the task item whole and the
# Reserved list, and writes worktrees.command; session start (--section) gives what went; a second run changes nothing.
m=$(mkdir -p "$tmp/init/m16" && cd "$tmp/init/m16" && pwd -P); git -C "$m" init -q && echo '# m16' > "$m/CLAUDE.md" && git -C "$m" add . && gc "$m" -m i
pm=$(pof "$m"); ps="~${pm#"$tmp"}/setup.json"; init "$m" --write >/dev/null; f=$m/CLAUDE.local.md
wc='git -C <repo> worktree add <repo>/.worktrees/<branch>'
wl="- Worktrees: \`$wc\` (the project's worktree place), then work in it by absolute path."
hb="  Branches: the session's full name, \`m16-<short-desc>\` (the adapter finds a task's PR only by that), from \`origin/main\`."
old18 "$m" | awk -v w="$wl" -v b="$hb" '/^  Branches: / { print b; print w; next } { print } /^  - deploys, releases/ { print "  - publishing the docs site;" }' > "$f"
tl=$(grep -n "^- A task is its session's name" "$f" | cut -d: -f1); c=$(init "$m" --check)
grep -qxF "[m16 auto] CLAUDE.local.md has setup's generated lines (coordinator, approvals, task names, branches, worktrees, replies, memory): hooks/section.sh adds them at session start now" <<<"$c" &&
  grep -q "^  kept: line $tl: - A task is its session's name, " <<<"$c" && grep -qxF "  - $wl" <<<"$c" && grep -qxF "  + config worktrees.command=$wc" <<<"$c" &&
  grep -qxF "  - - Replies folder (status reports, plans, review reports): \`$pm/replies/\`." <<<"$c" || { echo "migrate (m16) check: $c"; exit 1; }
cp "$f" "$tmp/m16.md"; out=$(init "$m" --migrate)
grep -qxF '[m16 auto] done' <<<"$out" && grep -qxF "stamp: layout $L → $ps" <<<"$out" &&
  ! grep -q -e 'Messages between sessions' -e approvals.delegate -e 'Worktrees:' -e 'Replies folder' -e 'Project memory' "$f" &&
  grep -q "^- A task is its session's name, " "$f" && grep -qxF "$hb" "$f" && grep -qxF '  - publishing the docs site;' "$f" &&
  grep -q '^- \*\*Reserved\*\*' "$f" && grep -qxF '## Cross-session messages' "$f" && cmp -s "$tmp/m16.md" "$pm/migrate-backup/$runday/CLAUDE.local.md" &&
  [ "$(lr "$m" config worktrees.command)" = "$wc" ] && [ "$(jq -r .layout "$pm/setup.json")" = "$L" ] || { echo "migrate (m16): $out / $(cat "$f")"; exit 1; }
sec=$(root=$m; run --section); c=$(init "$m" --check)
grep -qF '(`m16-coordinator`).' <<<"$sec" && grep -q '^- approvals\.delegate is ' <<<"$sec" && grep -qxF -- "$wl" <<<"$sec" &&
  grep -qxF -- "- Replies folder (status reports, plans, review reports): \`$pm/replies/\`." <<<"$sec" &&
  grep -qxF -- "- Project memory: \`$pm/memory.md\`. Coordinator handoff file: \`$pm/pending.md\`." <<<"$sec" &&
  ! grep -q -e '^- A task is' -e 'Branches:' <<<"$sec" && grep -q '^configured: ' <<<"$c" && ! grep -q '^\[m16 ' <<<"$c" ||
  { echo "migrate (m16) section: $sec / $c"; exit 1; }
before=$(lst "$m"; lst "$pm"); out=$(init "$m" --migrate)
[ "$out" = "current: layout $L ($ps)" ] && [ "$(lst "$m"; lst "$pm")" = "$before" ] || { echo "migrate (m16) again: $out"; exit 1; }
# (m16) the tracker form, and a Worktrees line that disagrees with the key now set: the task facts go into the repo
# file and session start renders them; the Worktrees line stays, named.
rm "$pm/setup.json"; tk='- Task sessions start with "Work on PROJ-7" and are named `-n PROJ-7-<short-desc>`.'
wo="- Worktrees: \`wt-other <branch>\` (the project's worktree place), then work in it by absolute path."
{ sed "/^- A task is its session's name/,\$d" "$f"; printf '%s\n' "$tk" '  Branches: `feature/<key>` from `origin/dev`.' "$wo"; } > "$tmp/x.md" && mv "$tmp/x.md" "$f"
wn=$(grep -n '^- Worktrees: `wt-other' "$f" | cut -d: -f1); c=$(init "$m" --check)
grep -qxF "  kept: line $wn: $wo" <<<"$c" && grep -qxF '  + config tasks.example=PROJ-7' <<<"$c" || { echo "migrate (m16) tracker check: $c"; exit 1; }
out=$(init "$m" --migrate); rf=$m/.claude/coordination/coordination.json; sec=$(root=$m; run --section)
grep -qxF '[m16 auto] done' <<<"$out" && ! grep -qF 'PROJ-7' "$f" && grep -qxF -- "$wo" "$f" && [ "$(jq -r .layout "$pm/setup.json")" = "$L" ] &&
  [ "$(jq -c '[.tasks.example, .tasks.branch, .default_branch, .worktrees.command]' "$rf")" = "[\"PROJ-7\",\"feature/<key>\",\"dev\",\"$wc\"]" ] &&
  grep -qxF -- "$tk" <<<"$sec" && grep -qxF -- '- Branches: `feature/<key>` from `origin/dev`.' <<<"$sec" && ! grep -q 'Worktrees' <<<"$sec" ||
  { echo "migrate (m16) tracker: $out / $(cat "$f") / $(cat "$rf") / $sec"; exit 1; }

fi

if section agents-md; then
# Rules in AGENTS.md (lib.sh rule_files): CLAUDE.md imports it (`@AGENTS.md`) or is a symlink to it; a plain CLAUDE.md
# beside an AGENTS.md it doesn't name keeps every reader and writer where it was.
gh_offline
new() { m=$(mkdir -p "$tmp/init/$1" && cd "$tmp/init/$1" && pwd -P); pm=$(pof "$m"); }
# origin NAME: $m's origin, a local bare repo behind a GitHub URL
origin() { to=$(mkdir -p "$tmp/init/$1.git" && cd "$tmp/init/$1.git" && pwd -P); git -C "$to" init -q --bare -b main
  git -C "$m" remote add origin https://github.com/o/app.git; git -C "$m" config url."$to".insteadOf https://github.com/o/app.git
  git -C "$m" config user.name t; git -C "$m" config user.email t@t; }
one() { grep -c '^## Cross-session messages$' "$1" || :; }   # how many sections setup wrote there
# kept: CLAUDE.md is what it was, a link to AGENTS.md or the import
kept() { if [ "$k" = link ]; then [ "$(readlink "$m/CLAUDE.md")" = AGENTS.md ]; else [ ! -L "$m/CLAUDE.md" ] && [ "$(cat "$m/CLAUDE.md")" = '@AGENTS.md' ]; fi; }
ag() { if [ "$k" = link ]; then ln -s AGENTS.md "$m/CLAUDE.md"; else echo '@AGENTS.md' > "$m/CLAUDE.md"; fi; }
rf() { local r; r=$(lr "$m" rule_files "$m" | paste -sd' ' -); [ "$r" = "$2" ] || { echo "rule_files, $1: $r, not: $2"; exit 1; }; }
new rules; rf none ''
echo '# a' > "$m/AGENTS.md"; rf 'AGENTS.md alone' ''
echo '# c' > "$m/CLAUDE.md"; echo l > "$m/CLAUDE.local.md"; rf 'not imported' 'CLAUDE.md CLAUDE.local.md'
for x in '@AGENTS.md' '@./AGENTS.md' 'Rules: @AGENTS.md (shared)' $'@AGENTS.md\r'; do echo "$x" > "$m/CLAUDE.md"; rf "import: $x" 'CLAUDE.md AGENTS.md CLAUDE.local.md'; done
printf '@AGENTS.md' > "$m/CLAUDE.md"; rf 'import, no newline' 'CLAUDE.md AGENTS.md CLAUDE.local.md'
for x in $'````\n```\n~~~\n````\n@AGENTS.md' $'~~~\n```\n~~~\n@AGENTS.md' '`x` @AGENTS.md `y`'; do echo "$x" > "$m/CLAUDE.md"; rf "import after code: $x" 'CLAUDE.md AGENTS.md CLAUDE.local.md'; done
for x in '`@AGENTS.md`' 'Run `echo @AGENTS.md > CLAUDE.md` first' '``a ` @AGENTS.md b``' '@AGENTS.md.bak' '@docs/AGENTS.md' $'```\n@AGENTS.md\n```' $'````\n```\n@AGENTS.md\n````'; do echo "$x" > "$m/CLAUDE.md"; rf "no import: $x" 'CLAUDE.md CLAUDE.local.md'; done
ln -sf AGENTS.md "$m/CLAUDE.md"; rf symlink 'AGENTS.md CLAUDE.local.md'
ln -sf AGENTS.md "$m/CLAUDE.local.md"; rf 'both linked: the file once' AGENTS.md
rm "$m/CLAUDE.md" "$m/CLAUDE.local.md" "$m/AGENTS.md"; echo '# c' > "$m/CLAUDE.md"; ln -s CLAUDE.md "$m/AGENTS.md"; rf 'AGENTS.md the link' CLAUDE.md
echo '@AGENTS.md' > "$m/CLAUDE.md"; rm "$m/AGENTS.md"; rf 'import of no file' CLAUDE.md
echo '# b' > "$m/b.md"; ln -s b.md "$m/AGENTS.md"; rf 'AGENTS.md a link elsewhere' CLAUDE.md
# --write: the section goes to an untracked AGENTS.md once, CLAUDE.md stays as it is (a repo that imports it, a folder
# that is no repo with the link); a plain CLAUDE.md gets it itself; beside a tracked AGENTS.md it goes to CLAUDE.local.md
for k in import link; do
  new "w$k"; [ $k = link ] || git -C "$m" init -q; echo '# mine' > "$m/AGENTS.md"; ag
  grep -q '^3\. Files: AGENTS.md (section appended), ' <<<"$(init "$m")" && init "$m" --write >/dev/null && kept && [ "$(head -1 "$m/AGENTS.md")" = '# mine' ] &&
    [ "$(one "$m/AGENTS.md")" = 1 ] && [ ! -e "$m/CLAUDE.local.md" ] && c=$(lst "$m") && init "$m" --write >/dev/null && [ "$(lst "$m")" = "$c" ] && kept ||
    { echo "agents-md --write ($k): $(init "$m") / $(ls -l "$m") / $(cat "$m/AGENTS.md")"; exit 1; }
done
new plain; echo '# c' > "$m/CLAUDE.md"; echo '# a' > "$m/AGENTS.md"; init "$m" --write >/dev/null
[ "$(cat "$m/AGENTS.md")" = '# a' ] && [ "$(one "$m/CLAUDE.md")" = 1 ] || { echo "agents-md --write (plain): $(cat "$m/AGENTS.md" "$m/CLAUDE.md")"; exit 1; }
new trk; k=import; git -C "$m" init -q; echo '# a' > "$m/AGENTS.md"; git -C "$m" add . && gc "$m" -m i; ag; init "$m" --write >/dev/null
[ "$(cat "$m/AGENTS.md")" = '# a' ] && kept && [ "$(one "$m/CLAUDE.local.md")" = 1 ] || { echo "agents-md --write (tracked): $(git -C "$m" status --short)"; exit 1; }
new gone; git -C "$m" init -q; ln -s AGENTS.md "$m/CLAUDE.md"; git -C "$m" add . && gc "$m" -m i; init "$m" --write >/dev/null   # the committed link names no file here
[ ! -e "$m/AGENTS.md" ] && [ "$(one "$m/CLAUDE.local.md")" = 1 ] && [ -z "$(git -C "$m" status --short)" ] || { echo "agents-md --write (dangling): $(git -C "$m" status --short)"; exit 1; }
# --move, and --migrate (m7, then m16): the lines in AGENTS.md follow the files, then go, backed up; CLAUDE.md stays
# oldag: an older setup of $m, its section in AGENTS.md
oldag() { old "$m" .claude/orchestration .claude/orchestration/replies/; rm -f "$m/AGENTS.md"; mv "$m/CLAUDE.md" "$m/AGENTS.md"; ag; }
for k in link import; do
  new "mv$k"; oldag
  out=$(init "$m" --write --move) && [ "$(grep -c '^  lines in .* rewritten$' <<<"$out")" = 1 ] && grep -qxF '  lines in AGENTS.md rewritten' <<<"$out" && kept &&
    grep -qF "Project memory: \`$pm/memory.md\`. Coordinator handoff file: \`$pm/pending.md\`." "$m/AGENTS.md" && [ "$(one "$m/AGENTS.md")" = 1 ] ||
    { echo "agents-md --move ($k): $out / $(ls -l "$m") / $(cat "$m/AGENTS.md")"; exit 1; }
  new "mg$k"; oldag; cp "$m/AGENTS.md" "$tmp/ag.md"; out=$(init "$m" --check)
  [ "$(grep -c '^\[m16 auto\] ' <<<"$out")" = 1 ] && grep -q '^\[m16 auto\] AGENTS.md has ' <<<"$out" || { echo "agents-md m16 check ($k): $out"; exit 1; }
  out=$(init "$m" --migrate)
  grep -qxF '[m7 auto] done' <<<"$out" && grep -qxF '[m16 auto] done' <<<"$out" && kept && ! grep -q 'Project memory' "$m/AGENTS.md" && [ "$(one "$m/AGENTS.md")" = 1 ] &&
    grep -q '^- \*\*Reserved' "$m/AGENTS.md" && [ -f "$pm/memory.md" ] && cmp -s "$tmp/ag.md" "$pm/migrate-backup/$runday/AGENTS.md" ||
    { echo "agents-md --migrate ($k): $out / $(ls -l "$m") / $(cat "$m/AGENTS.md")"; exit 1; }
done
# m10 (an older template's Reserved line) in AGENTS.md
sed -i.x 's/^- \*\*Reserved.*/- **Reserved**, whatever the above says: the user approves in your session, or via a verified relayed approval:/' "$m/AGENTS.md"; rm "$m/AGENTS.md.x" "$pm/setup.json"
grep -q '^\[m10 ask\] AGENTS.md ' <<<"$(init "$m" --check)" && out=$(init "$m" --migrate --apply=m10) && grep -qxF '[m10 apply] done' <<<"$out" && kept &&
  ! grep -q 'whatever the above' "$m/AGENTS.md" || { echo "agents-md m10: $(init "$m" --check) / $out"; exit 1; }
# a tracked AGENTS.md: --check and --move name it and leave it; m16's lines there go by a team PR that changes it alone
new mvt; k=import; git -C "$m" init -q -b main; oldag; origin mvt
git -C "$m" add -f AGENTS.md CLAUDE.md && gc "$m" -m i && git -C "$m" push -q -u origin main; c=$(lst "$m"); rc=0; out=$(init "$m" --write --move) || rc=$?
[ "$rc" = 1 ] && grep -qxF 'refused: the committed AGENTS.md holds coordinator path lines; move them to CLAUDE.local.md first, then run this again:' <<<"$out" && [ "$(lst "$m")" = "$c" ] &&
  grep -qF ', and the committed AGENTS.md holds their path lines: move these to CLAUDE.local.md' <<<"$(init "$m" --check)" || { echo "agents-md --move (tracked): $rc $out / $(init "$m" --check)"; exit 1; }
sed -i.x '/^- Replies folder/d; /^- Project memory/d' "$m/AGENTS.md"; rm "$m/AGENTS.md.x"; gc "$m" -am 'no paths'; git -C "$m" push -q; cp "$m/AGENTS.md" "$tmp/ag.md"
out=$(init "$m" --migrate --dry-run) || :; grep -q '^\[m16 ask\] ' <<<"$out" || { echo "agents-md m16 (tracked): $out"; exit 1; }
out=$(init "$m" --migrate --apply=m16) || :; tb=coordination/migrate-m16
grep -qxF '[m16 apply] done' <<<"$out" && cmp -s "$m/AGENTS.md" "$tmp/ag.md" && kept && grep -qx AGENTS.md <<<"$(git -C "$m" diff --name-only origin/main "$tb")" &&
  ! grep -qx CLAUDE.md <<<"$(git -C "$m" diff --name-only origin/main "$tb")" && ! grep -q 'Messages between sessions' <<<"$(git -C "$m" show "$tb:AGENTS.md")" ||
  { echo "agents-md m16 team PR: $out / $(git -C "$m" diff --stat origin/main "$tb")"; exit 1; }
# --moved: the old checkout's paths in AGENTS.md, through the link
new mvd; k=link; echo '# a' > "$m/AGENTS.md"; ag; init "$m" --write >/dev/null; echo "- Replies folder (status reports, plans, review reports): \`$pm/replies/\`." >> "$m/AGENTS.md"
o=$m; mv "$m" "$m.n"; m=$m.n; pm=$(pof "$m")
out=$(cd "$m" && HOME=$tmp XDG_STATE_HOME=$tmp/state CLAUDE_CONFIG_DIR=$tmp/cfg PATH=$tmp/bin:$PATH "$here/session-status" --moved "$o" 2>&1) || :
grep -qF "\`$pm/replies/\`" "$m/AGENTS.md" && kept || { echo "agents-md --moved: $out / $(ls -l "$m") / $(cat "$m/AGENTS.md")"; exit 1; }
# --shared: the team section goes into the committed AGENTS.md; once merged it isn't added again, and a clone sees it
for k in link import; do
  new "sh$k"; git -C "$m" init -q -b main; echo '# a' > "$m/AGENTS.md"; ag; origin "sh$k"
  git -C "$m" add . && gc "$m" -m i && git -C "$m" push -q -u origin main; sb=coordination/setup-$runday
  grep -qF 'a team section "Coordinated sessions (team)" in AGENTS.md (' <<<"$(init "$m" --shared)" && out=$(init "$m" --write --shared) && grep -qF 'team AGENTS.md section, ' <<<"$out" &&
    [ "$(git -C "$m" diff --name-only origin/main "$sb" | paste -sd' ' -)" = '.claude/coordination/coordination.json .gitattributes AGENTS.md' ] &&
    [ "$(git -C "$m" show "$sb:AGENTS.md" | sed -n 1,3p)" = $'# a\n\n## Coordinated sessions (team)' ] && [ -z "$(git -C "$m" status --short)" ] || { echo "agents-md --shared ($k): $out"; exit 1; }
  git -C "$m/.worktrees/$sb" push -q origin "$sb:main" && git -C "$m" pull -q --ff-only origin main && git -C "$m" worktree remove "$m/.worktrees/$sb" && git -C "$m" branch -q -D "$sb"
  out=$(init "$m" --write --shared); grep -qxF 'Shared: origin/main has the team files already: no team PR.' <<<"$out" && grep -qE '^team.*: section' <<<"$(init "$m" --check)" ||
    { echo "agents-md --shared again ($k): $out / $(init "$m" --check)"; exit 1; }
  c=$tmp/init/cl$k; git clone -q "$to" "$c"; c=$(cd "$c" && pwd -P); git -C "$c" remote set-url origin https://github.com/o/app.git
  grep -qF '(team files: section)' <<<"$(init "$c")" && init "$c" --write >/dev/null && ! grep -q '^## Cross-session' "$c"/*.md && [ -z "$(git -C "$c" status --short)" ] ||
    { echo "agents-md clone ($k): $(init "$c")"; exit 1; }
done
fi

if section plan; then
# --plan: three waves, an overlap in wave 1, ests past L (c3, and c4 ×1.35 as build) that pass since the est is no cap, a self-cycle with an unknown
# dep, unknown kind and no done-when or effort in c6. c1 and c4 are done (c2's handoff isn't), so c2, c3 and c5 can run: c3 overlaps c2, so c2 and c5.
pd=$(mkdir -p "$tmp/plan" && cd "$tmp/plan" && pwd -P); plan=$pd/PROJ-123.md
cat > "$plan" <<'EOF'
# PROJ-123

## Plan

| # | Chunk | Kind | Deps | Touches | Est | Model/effort | Done when |
|---|---|---|---|---|---|---|---|
| 1 | parser | build | – | `src/a.sh` | 30K | opus/medium | suite green |
| 2 | docs | mechanical | – | `docs/*.md` | 20K | default | scrub ok |
| 3 | guide | scan | – | `docs/guide.md` | 70K | haiku/low | listed |
| 4 | hook | build | 1 | `lib/x.sh` | 50K | opus/medium | test green |
| 5 | review | review | c4 | `tests/`, `lib/` | 40K | opus/xhigh | findings file |
| 6 | loop | planning | 6, 9 | `notes/` | 10K | opus |  |
EOF
printf '## c1: done\nok\n## c2: handoff\nwip\n## c4: done\n' > "$pd/PROJ-123-build.md"
rc=0; out=$(run --plan "$plan" --check) || rc=$?
[ $rc = 1 ] && diff <(echo "$out") - <<'EOF' || { echo "--plan --check (rc $rc)"; exit 1; }
c6: unknown dep 9
c6: unknown kind planning
c6: no done-when
c6: model/effort opus is not like opus/medium (efforts: low medium high xhigh max; fable only under an account fable.accounts lists; gemini-*/agy-* never for release or research, nor past its top effort in agy models, nor where plan.providers leaves google out)
cycle: c6 → c6
c2 and c3 both touch docs/*.md ~ docs/guide.md
EOF
diff <(run --plan "$plan" --next) - <<EOF || { echo "--plan --next"; exit 1; }
waves: {1,2,3} → {4} → {5}
claude --bg --model sonnet --effort medium --disallowedTools=Agent,AskUserQuestion,ScheduleWakeup -n PROJ-123-c2 'Session task: PROJ-123
Chunk: PROJ-123/2
Read $pd/PROJ-123-c2.md and do it.'
claude --bg --model opus --effort xhigh --disallowedTools=AskUserQuestion,ScheduleWakeup -n PROJ-123-c5 'Session task: PROJ-123
Chunk: PROJ-123/5
Read $pd/PROJ-123-c5.md and do it.'
EOF
diff <(run --plan "$plan" | sed -n '5,7p') - <<'EOF' || { echo "--plan rows"; exit 1; }
c4   done     build      hook
c5   ready    review     review
c6   blocked  planning   loop
EOF
( export HOME=$tmp CLAUDE_CONFIG_DIR=$tmp/cfg; . "$here/../../lib.sh"   # not this machine's fable.accounts
  model_ok opus && model_ok opus high && ! model_ok opus/high && ! model_ok opus ultra && ! model_ok fable high && ! model_ok claude-fable-5-2 &&
    FABLE_OK=1 model_ok claude-fable-5-2 high && ! model_ok 'Opus' && ! model_ok opus/ && model_ok 'opus[1m]' medium && ! model_ok 'opus[2m]' ) ||
  { echo "model_ok"; exit 1; }
# One model/effort rule (lib.sh model_ok): no fable anywhere, efforts the CLI takes. --check reports a bad row, --next
# doesn't start it, config falls back to the default. plan.enabled false: --next starts nothing.
sed -e '/^| [2-6] /d' -e 's#| opus/medium | suite#| fable/high | suite#' "$plan" > "$pd/PROJ-8.md"
printf '| 2 | b | build | – | `b/` | 9K | claude-fable-5-1/high | x |\n| 3 | c | build | – | `c/` | 9K | opus/ultra | x |\n| 4 | d | build | – | `d/` | 9K | default | x |\n' >> "$pd/PROJ-8.md"
rc=0; out=$(run --plan "$pd/PROJ-8.md" --check) || rc=$?
[ $rc = 1 ] && [ "$(grep -c 'is not like opus/medium' <<<"$out")" = 3 ] || { echo "--check took fable or a bad effort: $out"; exit 1; }
mkdir -p "$tmp/.config/session-orchestration"; echo '{"plan": {"max_parallel": 5, "models": {"build": "claude-fable-5-1/high"}}}' > "$tmp/.config/session-orchestration/config.json"
out=$(run --plan "$pd/PROJ-8.md" --next 2>/dev/null)
! grep -q fable <<<"$(grep '^claude' <<<"$out")" && grep -q '^c1: model/effort fable/high not allowed' <<<"$out" &&
  grep -q '^claude --bg --model opus --effort medium --disallowedTools=[^ ]* -n PROJ-8-c4 ' <<<"$out" || { echo "--next started fable: $out"; exit 1; }
echo '{"plan": {"enabled": false}}' > "$tmp/.config/session-orchestration/config.json"
[ "$(run --plan "$plan" --next | tail -1)" = 'plan.enabled is false: run tasks without a plan' ] && ! run --plan "$plan" --next | grep -q '^claude' ||
  { echo "--next ran with plan.enabled false"; exit 1; }
rm "$tmp/.config/session-orchestration/config.json"
out=$(run --plan "$plan" --brief 2)
grep -qxF 'Kind: mechanical · Model: sonnet/medium · Est: 20K growth · Deps: none · Wave 1' <<<"$out" &&
  grep -qxF "**First:** read \`$pd/PROJ-123-chunk-rules.md\` (paths, setup, interface, landing). N = 2." <<<"$out" &&
  grep -qxF '**Touches:** `docs/*.md`.' <<<"$out" && grep -qxF '**Done when:** scrub ok' <<<"$out" &&
  [ "$(run --plan "$plan" --brief 9 2>&1)" = "no row 9 in $plan" ] || { echo "--plan --brief: $out"; exit 1; }
# --plan --done N: row 2 (mechanical, default: sonnet/medium, 20K) with this session's act from retro.py (growth: 20K + 35K,
# the first request not counted). telemetry off: nothing logged, and why. usage refuses a malformed chunk line.
did=eeeeeeee-2222-3333-4444-555555555555 now=$(date -u +%Y-%m-%dT%H:%M:%S.000Z)
{ jq -nc --arg t "$now" '{type: "user", timestamp: $t, message: {content: "Session task: PROJ-123\nChunk: PROJ-123/2\nGo."}}'
  for c in 1:10000 2:30000 3:25000 4:60000; do
    jq -nc --arg t "$now" --arg i "m${c%%:*}" --argjson x "${c#*:}" '{type: "assistant", timestamp: $t, message: {id: $i, model: "claude-sonnet", usage: {input_tokens: $x}}}'; done
} > "$proj/$did.jsonl"
mkdir -p "$tmp/.config/session-orchestration"; echo '{"telemetry": "off"}' > "$tmp/.config/session-orchestration/config.json"
[ "$(CLAUDE_CODE_SESSION_ID=$did run --plan "$plan" --done 2)" = 'nothing logged: telemetry is off, not local or full (config telemetry)' ] || { echo "--plan --done, telemetry off"; exit 1; }
echo '{"telemetry": "local"}' > "$tmp/.config/session-orchestration/config.json"
out=$(CLAUDE_CODE_SESSION_ID=$did run --plan "$plan" --done c2)
[ "$(sed -E 's/"t":[0-9]+/"t":T/' <<<"$out")" = '{"t":T,"k":"chunk","what":"mechanical","model":"sonnet","effort":"medium","est":20,"act":55}' ] &&
  [ "$(tail -1 "$tmp/state/session-orchestration/usage.jsonl")" = "$out" ] || { echo "--plan --done: $out"; exit 1; }
n0=$(wc -l < "$tmp/state/session-orchestration/usage.jsonl")
(cd "$root" && HOME=$tmp XDG_STATE_HOME=$tmp/state bash -c '. "$0"; usage build chunk opus loud 60 1; usage build chunk opus medium 6x; usage build chunk opus medium 60 1 extra
  usage PROJ-9 chunk opus medium 60; usage build chunk /home/u medium 60' "$here/../../lib.sh")
[ "$(wc -l < "$tmp/state/session-orchestration/usage.jsonl")" = "$n0" ] || { echo "usage took a malformed chunk line"; tail -2 "$tmp/state/session-orchestration/usage.jsonl"; exit 1; }
# --kind KIND: plan.models.KIND as --model/--effort flags (fable in the config falls back to the default), a lookup
# that logs nothing; with NAME, logged as a start line; a bad kind is refused, and usage refuses a malformed start line.
echo '{"telemetry": "local", "plan": {"models": {"scan": "claude-fable-5-1/low", "review": "sonnet/high"}}}' > "$tmp/.config/session-orchestration/config.json"
n0=$(wc -l < "$tmp/state/session-orchestration/usage.jsonl")
[ "$(kind build)" = '--model opus --effort medium' ] && [ "$(kind scan 2>/dev/null)" = '--model haiku --effort low' ] &&
  [ "$(kind review)" = '--model sonnet --effort high' ] && [ "$(kind research)" = '--model opus --effort high' ] &&
  [ "$(kind retro)" = '--model opus --effort xhigh' ] && [ "$(wc -l < "$tmp/state/session-orchestration/usage.jsonl")" = "$n0" ] &&
  [ "$(kind mechanical claude-plugins-fix-doc)" = '--model sonnet --effort medium' ] &&
  [ "$(tail -1 "$tmp/state/session-orchestration/usage.jsonl" | sed -E 's/"t":[0-9]+/"t":T/')" = "{\"t\":T,\"k\":\"start\",\"what\":\"mechanical\",\"model\":\"sonnet\",\"effort\":\"medium\",\"sess\":\"96bb4fcd0a71\"}" ] &&
  ! run --kind build 'two words' 2>/dev/null && ! run --kind build a b 2>/dev/null &&
  ! run --kind chunky 2>/dev/null && ! run --kind 2>/dev/null || { echo "--kind"; tail -3 "$tmp/state/session-orchestration/usage.jsonl"; exit 1; }
echo '{"telemetry": "local", "start": {"sidebar": true}}' > "$tmp/.config/session-orchestration/config.json"
[ "$(CLAUDE_CODE_ENTRYPOINT=claude-desktop run --kind build 2>&1)" = "$(printf -- '--model opus --effort medium --disallowedTools=AskUserQuestion,ScheduleWakeup\nstart_session: model "opus", effort "medium" (an effort the model doesn'"'"'t offer, the app moves to one it does)')" ] &&
  [ "$(CLAUDE_CODE_ENTRYPOINT=cli kind build 2>&1)" = '--model opus --effort medium' ] || { echo "--kind in Desktop with start.sidebar"; exit 1; }
# The tools a task goes without (lib.sh denied_tools): Agent but in research and review, EnterWorktree where the
# project keeps .worktrees/, none for a coordinator.
[ "$(run --kind build)" = '--model opus --effort medium --disallowedTools=AskUserQuestion,ScheduleWakeup' ] &&
  [ "$(run --kind research)" = '--model opus --effort high --disallowedTools=AskUserQuestion,ScheduleWakeup' ] &&
  [ "$(run --kind coordinator)" = '--model opus --effort medium' ] && mkdir "$root/.worktrees" &&
  [ "$(run --kind review)" = '--model opus --effort high --disallowedTools=AskUserQuestion,ScheduleWakeup,EnterWorktree' ] &&
  rmdir "$root/.worktrees" || { echo "--kind's --disallowedTools"; exit 1; }
# A fable kind: plan.models.scan fable/low starts on fable under an account fable.accounts lists, else the default.
echo '{"fable": {"accounts": ["~/elsewhere"]}, "plan": {"models": {"scan": "fable/low"}}}' > "$tmp/.config/session-orchestration/config.json"
[ "$(kind scan 2>/dev/null)" = '--model haiku --effort low' ] || { echo "--kind fable, account without it"; exit 1; }
echo '{"fable": {"accounts": ["~/elsewhere", "~/cfg"]}, "plan": {"models": {"scan": "fable/low"}}}' > "$tmp/.config/session-orchestration/config.json"
[ "$(kind scan)" = '--model fable --effort low' ] && [ "$(kind coordinator)" = '--model fable --effort medium' ] &&
  [ "$(kind design)" = '--model fable --effort xhigh' ] && [ "$(kind review)" = '--model fable --effort xhigh' ] &&
  [ "$(kind retro)" = '--model fable --effort xhigh' ] && [ "$(kind research)" = '--model opus --effort high' ] &&
  [ "$(kind build)" = '--model opus --effort medium' ] || { echo "--kind fable"; exit 1; }
# The account's Fable limit reached, its overall limit not: no fable until the limit's resetsAt, then fable again.
u=$tmp/.cache/session-status/usage; mkdir -p "$u"; fsid=ffffffff-1111-2222-3333-444444444444
printf '30\t%s\n' $(( $(date +%s) + 86400 )) > "$u/cfg"; printf '%s\trow-fable\n' "$fsid" > "$u/cfg.fable"
hit() { printf '{"type":"assistant","uuid":"row-fable","quotaLimits":{"status":"rejected","rateLimitType":"seven_day_overage_included","resetsAt":%s},"message":{"model":"<synthetic>","content":[{"type":"text","text":"You'"'"'ve hit your Fable limit"}]}}\n' "$1" > "$proj/$fsid.jsonl"; }
hit $(( $(date +%s) + 3600 ))
[ "$(kind design)" = '--model opus --effort xhigh' ] && [ "$(kind coordinator)" = '--model opus --effort medium' ] &&
  [ "$(kind review)" = '--model opus --effort high' ] && [ "$(kind scan)" = '--model haiku --effort low' ] || { echo "--kind with the Fable limit hit: $(kind design)"; exit 1; }
hit $(( $(date +%s) - 60 ))
[ "$(kind design)" = '--model fable --effort xhigh' ] || { echo "--kind after the Fable limit reset: $(kind design)"; exit 1; }
rm -f "$proj/$fsid.jsonl" "$u/cfg" "$u/cfg.fable"
echo '{"telemetry": "local", "plan": {"models": {"scan": "claude-fable-5-1/low", "review": "sonnet/high"}}}' > "$tmp/.config/session-orchestration/config.json"
# KIND:S|M|L moves the effort a step (held at low and max) and logs the size with a NAME.
[ "$(kind build:L claude-plugins-fix-doc)" = '--model opus --effort high' ] &&
  [ "$(tail -1 "$tmp/state/session-orchestration/usage.jsonl" | sed -E 's/"t":[0-9]+/"t":T/')" = '{"t":T,"k":"start","what":"build","model":"opus","effort":"high","sess":"96bb4fcd0a71","size":"L"}' ] &&
  [ "$(kind build:M a)" = '--model opus --effort medium' ] && [ "$(kind build:S a)" = '--model opus --effort low' ] &&
  [ "$(kind scan:S a 2>/dev/null)" = '--model haiku --effort low' ] &&
  [ "$(tail -1 "$tmp/state/session-orchestration/usage.jsonl" | sed -E 's/"t":[0-9]+/"t":T/;s/"sess":"[0-9a-f]+"/"sess":H/')" = '{"t":T,"k":"start","what":"scan","model":"haiku","effort":"low","sess":H,"size":"S"}' ] &&
  ! run --kind build:L 2>/dev/null && ! run --kind build:X a 2>/dev/null && ! run --kind build:l 2>/dev/null || { echo "--kind with a size"; tail -2 "$tmp/state/session-orchestration/usage.jsonl"; exit 1; }
# plan.advisor.KIND (the advisor trial): unset, no --advisor (every check above); set, --advisor A printed and logged
# only where it pairs with the kind's model (not below it, nor a fable one where the account has no fable), else one
# stderr line why; a value other than fable, opus or sonnet is ignored.
echo '{"telemetry": "local", "plan": {"advisor": {"build": "opus", "mechanical": "sonnet", "research": "sonnet", "scan": "fable", "retro": "haiku"}}}' > "$tmp/.config/session-orchestration/config.json"
[ "$(kind build kind-adv)" = '--model opus --effort medium --advisor opus' ] &&
  [ "$(tail -1 "$tmp/state/session-orchestration/usage.jsonl" | sed -E 's/"t":[0-9]+/"t":T/;s/"sess":"[0-9a-f]+"/"sess":H/')" = '{"t":T,"k":"start","what":"build","model":"opus","effort":"medium","sess":H,"advisor":"opus"}' ] &&
  [ "$(kind mechanical)" = '--model sonnet --effort medium --advisor sonnet' ] &&
  [ "$(kind research kind-adv 2>&1)" = "$(printf 'plan.advisor.research=sonnet doesn'"'"'t pair with opus (an advisor ranks at or above the model, none on fable): no --advisor\n--model opus --effort high')" ] &&
  [ "$(tail -1 "$tmp/state/session-orchestration/usage.jsonl" | sed -E 's/"t":[0-9]+/"t":T/;s/"sess":"[0-9a-f]+"/"sess":H/')" = '{"t":T,"k":"start","what":"research","model":"opus","effort":"high","sess":H}' ] &&
  [ "$(kind scan 2>&1)" = "$(printf 'plan.advisor.scan=fable: this account has no fable (config fable.accounts, or its Fable limit is hit): no --advisor\n--model haiku --effort low')" ] &&
  [ "$(kind retro 2>/dev/null)" = '--model opus --effort xhigh' ] && [ "$(kind review)" = '--model opus --effort high' ] ||
  { echo "--kind with plan.advisor"; tail -2 "$tmp/state/session-orchestration/usage.jsonl"; exit 1; }
echo '{"fable": {"accounts": ["~/cfg"]}, "plan": {"advisor": {"scan": "fable", "design": "fable"}}}' > "$tmp/.config/session-orchestration/config.json"
[ "$(kind scan)" = '--model haiku --effort low --advisor fable' ] && [ "$(kind design 2>/dev/null)" = '--model fable --effort xhigh' ] ||
  { echo "--kind with a fable advisor"; exit 1; }
echo '{"telemetry": "local", "plan": {"models": {"scan": "claude-fable-5-1/low", "review": "sonnet/high"}}}' > "$tmp/.config/session-orchestration/config.json"
(cd "$root" && HOME=$tmp XDG_STATE_HOME=$tmp/state bash -c '. "$0"; usage task escalate sonnet xhigh PROJ-9' "$here/../../lib.sh")
[ "$(tail -1 "$tmp/state/session-orchestration/usage.jsonl" | sed -E 's/"t":[0-9]+/"t":T/')" = "{\"t\":T,\"k\":\"escalate\",\"what\":\"task\",\"model\":\"sonnet\",\"effort\":\"xhigh\",\"sess\":\"$(printf PROJ-9 | sha256_of | cut -c1-12)\"}" ] ||
  { echo "usage escalate line"; tail -1 "$tmp/state/session-orchestration/usage.jsonl"; exit 1; }
n0=$(wc -l < "$tmp/state/session-orchestration/usage.jsonl")
(cd "$root" && HOME=$tmp XDG_STATE_HOME=$tmp/state bash -c '. "$0"; usage build start opus loud; usage build start opus medium a b; usage build start opus medium "a b"; usage build start opus medium ""; usage build start /home/u medium
  usage build start opus medium a XL; usage task escalate opus high; usage task escalate opus high a L' "$here/../../lib.sh")
[ "$(wc -l < "$tmp/state/session-orchestration/usage.jsonl")" = "$n0" ] || { echo "usage took a malformed start line"; exit 1; }
rm "$tmp/.config/session-orchestration/config.json"
# Plan cells: a lone `|` row is skipped; Deps `—`/`none`/`None` and Touches `—` name nothing. --next: of four ready
# rows, three under hooks/, the cap keeps c1 and skills/'s c4, past max_parallel 3; an account defaulting to plan gets
# --permission-mode default before --model.
cat > "$pd/PROJ-9.md" <<'EOF'
## Plan

| # | Chunk | Kind | Deps | Touches | Est | Model/effort | Done when |
|---|---|---|---|---|---|---|---|
| 1 | a | build | — | `hooks/a.sh` | 9K | default | x |
|
| 2 | b | build | none | `hooks/b.sh` | 9K | default | x |
| 3 | c | build | None | `hooks/c.sh` | 9K | default | x |
| 4 | d | build | — | `skills/d.sh` | 9K | default | x |
| 5 | e | build | 1 | — | 9K | default | x |
EOF
out=$(run --plan "$pd/PROJ-9.md" --check 2>&1) && [ "$out" = 'split: no · 5 parts, not 2' ] || { echo "--plan --check, clean plan: $out"; exit 1; }
echo '{"permissions":{"defaultMode":"plan"}}' > "$tmp/cfg/settings.json"
out=$(run --plan "$pd/PROJ-9.md" --next | grep '^claude' | sed -e "s/ 'Session.*//" -e 's/ --disallowedTools=[^ ]*//')
[ "$out" = 'claude --bg --permission-mode default --model opus --effort medium -n PROJ-9-c1
claude --bg --permission-mode default --model opus --effort medium -n PROJ-9-c4' ] || { echo "--plan --next, cap and plan mode: $out"; exit 1; }
echo '{}' > "$tmp/cfg/settings.json"
run --plan "$pd/PROJ-9.md" --next | grep -q '^claude --bg --model opus --effort medium --disallowedTools=[^ ]* -n PROJ-9-c1 ' || { echo "--plan --next, plain account"; exit 1; }
# Any `## cN: done` is done: a handoff written after it doesn't make c2 runnable again (c3, overlapping it, now is).
printf '## c1: done\n## c2: done\nok\n## c2: handoff 1234abcd\nlate\n## c4: done\n' > "$pd/PROJ-123-build.md"
[ "$(run --plan "$plan" --next | grep '^claude' | sed "s/ 'Session.*//" | awk '{print $NF}' | paste -sd, -)" = PROJ-123-c3,PROJ-123-c5 ] &&
  run --plan "$plan" | grep -qE '^c2 +done ' || { echo "--plan: done then handoff isn't done"; exit 1; }
# A live KEY-cN session is running: --next doesn't list it, and it holds one of max_parallel 2's slots. A KEY-cN-prev-K
# name isn't running; the waves view says running.
printf '| 1 | a | build | – | `a/` | 9K | default | x |\n| 2 | b | build | – | `b/` | 9K | default | x |\n| 3 | c | build | – | `c/` | 9K | default | x |\n' |
  cat <(sed -n '1,4p' "$pd/PROJ-9.md") - > "$pd/PROJ-10.md"
cp "$tmp/bin/claude" "$tmp/claude.saved"
printf '#!/bin/sh\necho %s\n' "'[{\"sessionId\":\"a1\",\"name\":\"PROJ-10-c2\",\"cwd\":\"/\"},{\"sessionId\":\"a2\",\"name\":\"PROJ-10-c1-prev-1\",\"cwd\":\"/\"}]'" > "$tmp/bin/claude"
mkdir -p "$tmp/.config/session-orchestration"; echo '{"plan": {"max_parallel": 2}}' > "$tmp/.config/session-orchestration/config.json"
out=$(run --plan "$pd/PROJ-10.md" --next | grep '^claude' | sed -e "s/ 'Session.*//" -e 's/ --disallowedTools=[^ ]*//')
[ "$out" = 'claude --bg --model opus --effort medium -n PROJ-10-c1' ] && run --plan "$pd/PROJ-10.md" | grep -qE '^c2 +running ' &&
  run --plan "$pd/PROJ-10.md" | grep -qE '^c1 +ready ' || { echo "--plan --next, running chunk: $out"; exit 1; }
# A running chunk keeps its place under the top-level-directory cap: hooks/'s c1 runs, so only skills/'s c4 starts.
printf '#!/bin/sh\necho %s\n' "'[{\"sessionId\":\"a1\",\"name\":\"PROJ-9-c1\",\"cwd\":\"/\"}]'" > "$tmp/bin/claude"
out=$(run --plan "$pd/PROJ-9.md" --next | grep '^claude' | sed -e "s/ 'Session.*//" -e 's/ --disallowedTools=[^ ]*//')
[ "$out" = 'claude --bg --model opus --effort medium -n PROJ-9-c4' ] || { echo "--plan --next, running chunk and the directory cap: $out"; exit 1; }
# A listing that failed is said on stderr.
printf '#!/bin/sh\necho junk\n' > "$tmp/bin/claude"
[ "$(run --plan "$pd/PROJ-10.md" --next 2>&1 >/dev/null)" = "couldn't list an account's sessions: a running chunk may show as not running" ] ||
  { echo "--plan --next, failed listing"; exit 1; }
mv "$tmp/claude.saved" "$tmp/bin/claude"; rm "$tmp/.config/session-orchestration/config.json"
# --check's split verdict on a clean plan, exit 0. The backtest: #675 + #674's rows on a quiet machine (one other worker
# busy; coordinators, an idle one, the caller and a part already running don't count) are a yes, #691's halves, sized S,
# a no. Then each no, and each reading that is missing, by name.
cp "$tmp/bin/claude" "$tmp/claude.saved"; mv "$tmp/cfg/projects" "$tmp/projects.saved"; mkdir -p "$proj" "$tmp/.cache/session-status/usage"
wk=$tmp/.cache/session-status/usage/cfg
busy() { local n l=; for n; do l+="{\"sessionId\":\"id-$n\",\"name\":\"$n\",\"cwd\":\"/\",\"status\":\"busy\"},"; done
  printf '#!/bin/sh\necho %s\n' "'[$l{\"sessionId\":\"i1\",\"name\":\"idler\",\"cwd\":\"/\",\"status\":\"idle\"}]'" > "$tmp/bin/claude"; }
week() { printf '%s\t%s\n' "$1" "$(( $(date +%s) + 302400 ))" > "$wk"; }
first() { local t; t=$(date -u +%FT%TZ)
  printf '{"type":"user","cwd":"%s","timestamp":"%s","message":{"content":"Work on X-1"}}\n{"type":"assistant","cwd":"%s","timestamp":"%s","requestId":"r1","message":{"id":"m1","usage":{"input_tokens":%s}}}\n' "$root" "$t" "$root" "$t" "$1" > "$proj/5b111111-1.jsonl"; }
rows() { cat <(sed -n '1,4p' "$pd/PROJ-9.md") - > "$pd/PROJ-20.md"; }
verdict() { local o; o=$(CLAUDE_CODE_SESSION_ID=id-me run --plan "$pd/PROJ-20.md" --check 2>&1) && [ "$o" = "split: $1" ] || { echo "--check's split verdict: $o"; echo "wanted: split: $1"; exit 1; }; }
p=plugins/session-orchestration; o=$p/skills/orchestrating-sessions
real() { rows <<EOF
| 1 | Pane: feature asks, grants, Withdraw | build | – | \`$p/hooks/register.tsx\`, \`$p/hooks/register.test.ts\`, \`$p/hooks/nested.test.ts\`, \`$o/asking.md\`, \`$o/pane.md\` | 60K | default | x |
| 2 | Grants and \`session-status --feature\` | build | – | \`$p/hooks/grants.sh\`, \`$o/session-status\`, \`$o/session-status.test.sh\`, \`$o/relaying.md\`, \`$o/plans.md\`, \`$o/starting.md\`, \`$o/subcoordinator.md\`, \`$o/status-reference.md\` | 50K | default | x |
EOF
}
two() { rows <<<"| 1 | a | build | – | \`a/\` | $1 | default | x |
| 2 | b | build | $2 | $3 | $4 | default | x |"; }
busy me worker-1 proj-coordinator proj-coordinator-prev-2 PROJ-20-c2; week 37; first 24500; real
yes='yes · 2 parts (60K, 50K), no shared file · 3 task sessions working with both parts, limit 3 · start 24K, limit 40K · week'
verdict "$yes 37% used"
week 90; verdict "$yes 90% used"
week 92; verdict 'no · week 92% used, over 90%'
rm "$wk"; verdict "no · week unknown: no reading of this account's weekly limit"
week 37; first 45000; verdict 'no · start 45K, over 40K'
rm "$proj/5b111111-1.jsonl"; verdict 'no · starting context unknown: retro.py context measured none in 7 days'
busy worker-1 worker-2 worker-3; verdict 'no · 5 task sessions working with both parts, limit 3'
printf '#!/bin/sh\necho junk\n' > "$tmp/bin/claude"; verdict "no · working sessions unknown: an account's sessions couldn't be listed"
two 22K – '`b.sh`' 22K; verdict 'no · part c1 is 22K, under 50K'   # #691's two parts, S each
two 60K – '`b.sh`' 20K; verdict 'no · part c2 is 20K, under 50K'
two 60K 1 '`a/`' 60K; verdict 'no · c2 waits for c1'
two 60K – – 60K; verdict 'no · c2 names no files it touches'
busy worker-1; week 37; first 24500; rows <<<"| 1 | a | scan | – | – | 40K | opus/high | x |
| 2 | b | scan | – | – | 30K | opus/high | x |"   # read-only parts need no files and no 50K, the other limits hold
verdict 'yes · 2 parts (40K, 30K), read-only · 3 task sessions working with both parts, limit 3 · start 24K, limit 40K · week 37% used'
week 95; verdict 'no · week 95% used, over 90%'
echo '{"plan": {"split": {"sessions": 0}}}' > "$tmp/.config/session-orchestration/config.json"; verdict 'no · splitting is off'
echo '{"plan": {"max_parallel": 1}}' > "$tmp/.config/session-orchestration/config.json"; verdict 'no · plan.max_parallel is 1'
rm "$tmp/.config/session-orchestration/config.json"
rm -r "$tmp/cfg/projects" "$wk"; mv "$tmp/projects.saved" "$tmp/cfg/projects"; mv "$tmp/claude.saved" "$tmp/bin/claude"
# Model-pool list cells in plan rows: --check takes a list cell and refuses one in a release row (or bad entries);
# --next picks per runnable row, reading agy once, printing agy-run start when Gemini has room and claude --bg when
# short, with one stderr reason line per row (cN: …); --done logs the recorded pick, else the row's first entry.
# Every reading resets in 3.5 days: half the week gone, so a weekly window is short (ahead of pace) past ~55% used.
u=$tmp/.cache/session-status/usage; pkd=$tmp/.cache/session-status/picks; mkdir -p "$u" "$tmp/.config/session-orchestration"
pnow=$(date +%s); pR=$(( pnow + 302400 ))
cat > "$tmp/bin/agy" <<EOF
#!/bin/bash
case "\$1 \${2:-}" in
  "login --status") exit 0 ;;
  "usage --json") echo 1 >> $tmp/plan-agy-reads
    t=\$(date -u -r $pR +%FT%TZ 2>/dev/null || date -u -d @$pR +%FT%TZ)
    b() { echo "{\"window\":\"\$1\",\"remaining_fraction\":\$(awk -v p="\$(cat \$2)" 'BEGIN { print (100 - p) / 100 }'),\"reset_time\":\"\$t\"}"; }
    cb() { [ -f $tmp/pcw ] && b "\$1" "\$2" || echo "{\"window\":\"\$1\",\"remaining_fraction\":1,\"reset_time\":null}"; }
    echo "{\"command\":{\"data\":{\"groups\":[{\"name\":\"Gemini Models\",\"buckets\":[\$(b weekly $tmp/pgw),\$(b 5h $tmp/pg5)]},{\"name\":\"Claude and GPT models\",\"buckets\":[\$(cb weekly $tmp/pcw),\$(cb 5h $tmp/pc5)]}]}}}" ;;
esac
EOF
chmod +x "$tmp/bin/agy"
cat > "$pd/PROJ-11.md" <<'EOF'
# PROJ-11

## Plan

| # | Chunk | Kind | Deps | Touches | Est | Model/effort | Done when |
|---|---|---|---|---|---|---|---|
| 1 | api | build | – | `api/a.sh` | 30K | gemini-4-neon/high, opus/medium | tests pass |
| 2 | cli | mechanical | – | `cli/b.sh` | 20K | gemini-4-carbon/medium, sonnet/medium | cli green |
| 3 | rel | release | 1, 2 | `rel/c.sh` | 10K | sonnet/medium | released |
EOF
out=$(run --plan "$pd/PROJ-11.md" --check 2>&1) && [ "$out" = 'split: no · 3 parts, not 2' ] || { echo "--plan --check, list cells: $out"; exit 1; }
# a list in a release row, a trailing comma, or carbon/xhigh fail --check
sed 's#| sonnet/medium | released#| sonnet/medium, opus/medium | released#' "$pd/PROJ-11.md" > "$pd/PROJ-11-bad.md"
printf '| 4 | d | build | – | `d/x.sh` | 10K | opus/medium,  | ok |\n| 5 | e | build | – | `e/x.sh` | 10K | gemini-4-carbon/xhigh, opus/medium | ok |\n' >> "$pd/PROJ-11-bad.md"
rc=0; out=$(run --plan "$pd/PROJ-11-bad.md" --check 2>&1) || rc=$?
[ "$rc" = 1 ] && grep -q '^c3: model/effort sonnet/medium, opus/medium is not like' <<<"$out" &&
  grep -q '^c4: model/effort opus/medium, is not like' <<<"$out" &&
  grep -q '^c5: model/effort gemini-4-carbon/xhigh, opus/medium is not like' <<<"$out" || { echo "--plan --check, bad list cells ($rc): $out"; exit 1; }
# Gemini has room: --next prints agy-run start for both runnable rows, one cN: reason each on stderr, reads agy once
echo 4 > "$tmp/pgw"; echo 0 > "$tmp/pg5"
printf '20\t%s\n' "$pR" > "$u/cfg"; printf '5\t%s\n' "$pR" > "$u/cfg.five"
rm -f "$tmp/plan-agy-reads" "$pkd"/PROJ-11-c*
out=$(run --plan "$pd/PROJ-11.md" --next 2>"$tmp/plan-err")
[ "$(wc -l < "$tmp/plan-agy-reads" | tr -d ' ')" = 1 ] &&
  grep -q "agy-run start PROJ-11-c1 build gemini-4-neon high $pd " <<<"$out" &&
  grep -q "agy-run start PROJ-11-c2 mechanical gemini-4-carbon medium $pd " <<<"$out" &&
  grep -q '^c1: build: gemini-4-neon/high (order, 1st of 2): Gemini weekly 4%' "$tmp/plan-err" &&
  grep -q '^c2: mechanical: gemini-4-carbon/medium (order, 1st of 2): Gemini weekly 4%' "$tmp/plan-err" &&
  [ "$(cat "$pkd/PROJ-11-c1")" = "gemini-4-neon high" ] && [ "$(cat "$pkd/PROJ-11-c2")" = "gemini-4-carbon medium" ] ||
  { echo "--plan --next, gemini room: reads=$(wc -l < "$tmp/plan-agy-reads" 2>/dev/null) out=$out err=$(cat "$tmp/plan-err")"; exit 1; }
# Gemini short: --next prints claude --bg for both rows, reasons on stderr, still reads agy once, updates picks
echo 92 > "$tmp/pgw"; rm -f "$tmp/plan-agy-reads"
out=$(run --plan "$pd/PROJ-11.md" --next 2>"$tmp/plan-err")
[ "$(wc -l < "$tmp/plan-agy-reads" | tr -d ' ')" = 1 ] &&
  grep -q '^claude --bg --model opus --effort medium .* -n PROJ-11-c1 ' <<<"$out" &&
  grep -q '^claude --bg --model sonnet --effort medium .* -n PROJ-11-c2 ' <<<"$out" &&
  grep -q '^c1: build: opus/medium (order, 2nd of 2): Claude ~/cfg weekly 20%.*; skipped gemini-4-neon/high: Gemini weekly 92%' "$tmp/plan-err" &&
  grep -q '^c2: mechanical: sonnet/medium (order, 2nd of 2): Claude ~/cfg weekly 20%.*; skipped gemini-4-carbon/medium: Gemini weekly 92%' "$tmp/plan-err" &&
  [ "$(cat "$pkd/PROJ-11-c1")" = "opus medium" ] && [ "$(cat "$pkd/PROJ-11-c2")" = "sonnet medium" ] ||
  { echo "--plan --next, gemini short: reads=$(wc -l < "$tmp/plan-agy-reads" 2>/dev/null) out=$out err=$(cat "$tmp/plan-err")"; exit 1; }
# default cell resolves a config plan.models list and picks per pool
cat > "$pd/PROJ-12.md" <<'EOF'
# PROJ-12

## Plan

| # | Chunk | Kind | Deps | Touches | Est | Model/effort | Done when |
|---|---|---|---|---|---|---|---|
| 1 | a | build | – | `a/a.sh` | 30K | default | ok |
EOF
echo '{"telemetry": "local", "plan": {"models": {"build": ["gemini-4-neon/high", "opus/medium"]}}}' > "$tmp/.config/session-orchestration/config.json"
out=$(run --plan "$pd/PROJ-12.md" --next 2>"$tmp/plan-err")
grep -q '^claude --bg --model opus --effort medium .* -n PROJ-12-c1 ' <<<"$out" &&
  grep -q '^c1: build: opus/medium (order, 2nd of 2):' "$tmp/plan-err" || { echo "--plan --next, default config list: $out $(cat "$tmp/plan-err")"; exit 1; }
# every pool used up: no start line, reason on stderr, exit 4
echo 100 > "$tmp/pgw"; printf '100\t%s\n' "$pR" > "$u/cfg"
rc=0; out=$(run --plan "$pd/PROJ-12.md" --next 2>"$tmp/plan-err") || rc=$?
[ "$rc" = 4 ] && ! grep -q -E '^(claude|cd )' <<<"$out" && grep -q '^c1: plan.models.build: every pool is used up' "$tmp/plan-err" ||
  { echo "--plan --next, all used up ($rc): $out $(cat "$tmp/plan-err")"; exit 1; }
# --done: logs the recorded pick (c1 picked opus/medium), else the row's first entry (c2 after removing its pick file)
out=$(run --plan "$pd/PROJ-11.md" --done 1)
[ "$(sed -E 's/"t":[0-9]+/"t":T/' <<<"$out")" = '{"t":T,"k":"chunk","what":"build","model":"opus","effort":"medium","est":40}' ] ||
  { echo "--plan --done, recorded pick: $out"; exit 1; }
rm -f "$pkd/PROJ-11-c2"
out=$(run --plan "$pd/PROJ-11.md" --done 2)
[ "$(sed -E 's/"t":[0-9]+/"t":T/' <<<"$out")" = '{"t":T,"k":"chunk","what":"mechanical","model":"gemini-4-carbon","effort":"medium","est":20}' ] ||
  { echo "--plan --done, fallback first entry: $out"; exit 1; }
# agy-claude in a plan row: --next picks it when Gemini is short (unused group reads 0%), reads agy once, emits agy-run start
cat > "$pd/PROJ-13.md" <<'EOF'
# PROJ-13

## Plan

| # | Chunk | Kind | Deps | Touches | Est | Model/effort | Done when |
|---|---|---|---|---|---|---|---|
| 1 | a | build | – | `a/a.sh` | 30K | gemini-4-neon/high, agy-claude-opus-5-5/high, opus/medium | ok |
EOF
echo 92 > "$tmp/pgw"; rm -f "$tmp/plan-agy-reads" "$tmp/pcw" "$tmp/pc5"
out=$(run --plan "$pd/PROJ-13.md" --next 2>"$tmp/plan-err")
[ "$(wc -l < "$tmp/plan-agy-reads" | tr -d ' ')" = 1 ] &&
  grep -q "agy-run start PROJ-13-c1 build agy-claude-opus-5-5 high $pd " <<<"$out" &&
  grep -q '^c1: build: agy-claude-opus-5-5/high (order, 2nd of 3): agy Claude weekly 0%, 5-hour 0%' "$tmp/plan-err" ||
  { echo "--plan --next, agy-claude: reads=$(wc -l < "$tmp/plan-agy-reads" 2>/dev/null) out=$out err=$(cat "$tmp/plan-err")"; exit 1; }
rm -f "$tmp/bin/agy" "$tmp/plan-agy-reads" "$tmp/pgw" "$tmp/pg5" "$tmp/pcw" "$tmp/pc5" "$tmp/plan-err" "$u"/cfg* "$u"/agy* "$pkd"/PROJ-11-c* "$pkd"/PROJ-12-c* "$pkd"/PROJ-13-c* "$tmp/.config/session-orchestration/config.json"
fi

if section stale; then
# Stale (stale.jq): one fixture per signal. 1 ticket done (not while a PR of it is open), 2 a PR it names settled
# (reword while another is open), 3 a session it names gone, 4 a worktree it names gone, 5 an ask it names not queued,
# 6 its key's ask queued, 7 age alone as "recheck:", 8 a session asking with no ask queued. The rest flag nothing.
sj() { jq -nr --arg asks "$1" --arg entries "$2" --arg rows "$3" --arg done "$4" --arg gone "$5" --arg wtgone "$6" \
  --arg asking "$7" --arg settled "${8:-}" --arg keyre '[A-Z][A-Z0-9]+-[0-9]+' --arg now "$now" -f "$here/stale.jq"; }
now=$(date +%s); old=$(( (now - 4 * 86400) * 1000 )); fresh=$(( now * 1000 )); today=$(date '+%Y-%m-%d %H:%M')
asks='[{"id":"41","key":"ABC-1","question":"Remove worktree .claude/worktrees/gone-wt?","options":["y","n"],"at":'$fresh'},
{"id":"35","key":"ABC-2","question":"Merge #322 and repo#323?","options":["y","n"],"at":'$fresh'},
{"id":"49","key":"ABC-3","question":"Stop 40a5565a?","options":["y","n"],"at":'$old'},
{"id":"50","key":"ABC-4","question":"Post the comment on repo#323?","options":["y","n"],"at":'$fresh'},
{"id":"51","key":"ABC-9","question":"Ship it?","options":["y","n"],"at":'$fresh',"still_applies":"acme/app#9"},
{"id":"52","key":"ABC-10","question":"Rebase .claude/worktrees/gone-wt-ui?","options":["y","n"]}]'
# Not flagged either: ask 52 names a worktree whose path only starts with a gone one's (and has no time), ABC-8's
# entry has a history time that doesn't parse.
entries=$(printf 'ABC-3\tABC-3\t2026-10-27 ABC-3: waits on its stop\t%s\nworktree-cleanup\tworktree-cleanup\tworktree-cleanup: asks 41 and 22\t2026-10-01 10:00\nABC-5\tABC-5\tABC-5: deploy\t%s\nABC-6\tABC-6\tABC-6: see ask 50, session 51ab51ab\t%s\nABC-8\tABC-8\tABC-8: fine\tjunk\n' \
  "$today" "$today" "$today")
rows=$(printf 'ABC-2\tIn Review\tt\trepo#322 MERGED repo#323 OPEN\nABC-9\tDone\tt\trepo#9 OPEN\n')
out=$(sj "$asks" "$entries" "$rows" "$(printf 'ABC-1\nABC-5')" 40a5565a .claude/worktrees/gone-wt "$(printf 'abcd1234\tfix it\tABC-7\nbcde2345\tother\tABC-4')" "$(printf 'acme/app#9\tMERGED')")
[ "$out" = 'ask 41 ABC-1: ticket done; worktree .claude/worktrees/gone-wt gone
ask 35 ABC-2: reword: #322 merged
ask 49 ABC-3: names 40a5565a, gone; recheck: queued over 3d
ask 51 ABC-9: acme/app#9 merged (its still_applies)
pending "ABC-3": = ask 49
pending "worktree-cleanup": reword: names ask 22, not queued; recheck: unchanged over 7d
pending "ABC-5": ticket done
session "fix it" (abcd1234) ABC-7: decision not on the pane' ] && [ -z "$(sj '' '' '' '' '' '' '')" ] && [ -z "$(sj 'junk' '' '' '' '' '' '')" ] ||
  { echo "stale.jq signals: $out"; exit 1; }
# In the sweep: the pane's asks store and the handoff file feed a Stale section; --stale prints its items alone;
# --changes says an item once.
mkdir -p "$tmp/.cache/session-status/asks" "$root/.claude"
af=$tmp/.cache/session-status/asks/$(printf %s "$root" | sha256_of | cut -c1-16).json
echo '{"pending": {"file": "pend.md"}}' > "$root/.claude/coordination.local.json"
printf '# Pending\n\n- 2026-11-01 ABC-12: waits on ask 99\n' > "$root/pend.md"
run --changes >/dev/null
mkdir -p "$root/.claude/worktrees/here"
echo '[{"id":"7","key":"ABC-12","question":"Remove .claude/worktrees/nope? (sessions/worktrees/branches, **.claude/worktrees/here**.)","options":["y","n"],"at":'$fresh'}]' > "$af"
out=$(run --stale | grep -v '^session ')   # earlier fixtures' sessions asking: covered by the signals above
[ "$out" = 'ask 7 ABC-12: worktree .claude/worktrees/nope gone
pending "ABC-12": reword: names ask 99, not queued; = ask 7' ] && grep -qxF '  * ask 7 ABC-12: worktree .claude/worktrees/nope gone' <<<"$(run)" &&
  [ "$(run --changes | grep -c '^now:   \* ask 7 ')" = 1 ] && [ "$(run --changes | grep -c 'ask 7')" = 0 ] || { echo "Stale section failed: $out"; exit 1; }
# still_applies, a PR looked up once with gh pr view: open (not flagged), merged by two asks (flagged, one lookup),
# closed (flagged), gh failing (not flagged); a hand-edited one that isn't a PR ref is never run.
[ ! -e "$tmp/bin/gh" ] || mv "$tmp/bin/gh" "$tmp/gh.saved"
printf '#!/bin/sh\necho "$*" >> "%s"\n[ "$1 $2" = "pr view" ] || exit 1\ncase $3 in 8) echo OPEN ;; 9) echo MERGED ;; 11) echo CLOSED ;; *) exit 1 ;; esac\n' "$tmp/gh.log" > "$tmp/bin/gh"
chmod +x "$tmp/bin/gh"; : > "$tmp/gh.log"
echo '[{"id":"8","key":"ABC-13","question":"a","options":["y","n"],"at":'$fresh',"still_applies":"acme/app#8"},
{"id":"9","key":"ABC-13","question":"b","options":["y","n"],"at":'$fresh',"still_applies":"acme/app#9"},
{"id":"10","key":"ABC-14","question":"c","options":["y","n"],"at":'$fresh',"still_applies":"acme/app#9"},
{"id":"11","key":"ABC-13","question":"d","options":["y","n"],"at":'$fresh',"still_applies":"acme/app#10"},
{"id":"12","key":"ABC-13","question":"e","options":["y","n"],"at":'$fresh',"still_applies":"acme/app#11"},
{"id":"13","key":"ABC-13","question":"f","options":["y","n"],"at":'$fresh',"still_applies":"acme/app#8; touch pwned"}]' > "$af"
out=$(run --stale | grep '^ask ')
[ "$out" = 'ask 9 ABC-13: acme/app#9 merged (its still_applies)
ask 10 ABC-14: acme/app#9 merged (its still_applies)
ask 12 ABC-13: acme/app#11 closed (its still_applies)' ] && [ "$(grep -c '^pr view 9 -R acme/app ' "$tmp/gh.log")" = 1 ] &&
  ! grep -q pwned "$tmp/gh.log" && [ ! -e "$root/pwned" ] || { echo "still_applies failed: $out"; cat "$tmp/gh.log"; exit 1; }
rm "$tmp/bin/gh" "$tmp/gh.log"; [ ! -e "$tmp/gh.saved" ] || mv "$tmp/gh.saved" "$tmp/bin/gh"
rm -r "$af" "$root/pend.md" "$root/.claude/coordination.local.json"; run --changes >/dev/null
fi

if section feature; then
# --feature KEY --covers ACTION NAME and --withdraw (relaying.md, Feature approvals): a feature Yes's grant, backed by its
# pane row in CID's transcript, covers its listed slices here.
m1=f1f1f1f1-2222-3333-4444-555555555555 m2=f2f2f2f2-2222-3333-4444-555555555555
fe() { local rc=0; run --feature "$@" > "$tmp/fe" 2>&1 || rc=$?; echo "$rc"; }
nogrants; featf F F-m1,F-m2 start,land,release
[ "$(fe F --covers start F-m1)" = 0 ] && [[ $(<"$tmp/fe") == 'covered: start of F-m1 by F'"'"'s feature approval (start, land, release, 7d left)' ]] ||
  { echo "--covers, a listed slice not started yet: $(<"$tmp/fe")"; exit 1; }
# A slice running under its name from its start; one renamed into a listed name (first agent-name another) isn't.
printf '#!/bin/sh\necho %s\n' "'[$(sess "$m1" F-m1 idle 4242),$(sess "$m2" F-m2 idle 4243)]'" > "$tmp/bin/claude"
printf '%s\n' '{"type":"agent-name","agentName":"F-m1"}' '{"type":"user","message":{"content":"Work on F-m1"}}' '{"type":"agent-name","agentName":"F-m1"}' > "$proj/$m1.jsonl"
printf '%s\n' '{"type":"agent-name","agentName":"scratch"}' '{"type":"agent-name","agentName":"F-m2"}' > "$proj/$m2.jsonl"
[ "$(fe F --covers land F-m1)" = 0 ] || { echo "--covers, a slice named at its start: $(<"$tmp/fe")"; exit 1; }
[ "$(fe F --covers start F-m2)" = 1 ] && [[ $(<"$tmp/fe") == "F-m2 (f2f2f2f2) wasn't named F-m2 at its start"* ]] || { echo "--covers, a renamed session: $(<"$tmp/fe")"; exit 1; }
printf '#!/bin/sh\necho []\n' > "$tmp/bin/claude"
# An unlisted name, an action it doesn't cover, a usage error.
[ "$(fe F --covers start F-m3)" = 1 ] && [[ $(<"$tmp/fe") == 'no live feature approval under F lists F-m3'* ]] || { echo "--covers, an unlisted slice: $(<"$tmp/fe")"; exit 1; }
[ "$(fe F --covers merge F-m1)" = 2 ] && [ "$(fe F --covers)" = 2 ] && [ "$(fe F --withdraw x)" = 2 ] || { echo "--feature, usage: $(<"$tmp/fe")"; exit 1; }
nogrants; featf F F-m1 start,land
[ "$(fe F --covers release F-m1)" = 1 ] && [[ $(<"$tmp/fe") == "F's feature approval doesn't cover release" ]] || { echo "--covers, an action not covered: $(<"$tmp/fe")"; exit 1; }
# land: only with a session of that name to land it; a listing that fails covers nothing.
[ "$(fe F --covers land F-m1)" = 1 ] && [[ $(<"$tmp/fe") == 'no session F-m1 in an account'* ]] || { echo "--covers land, no such session: $(<"$tmp/fe")"; exit 1; }
printf '#!/bin/sh\nexit 1\n' > "$tmp/bin/claude"
[ "$(fe F --covers start F-m1)" = 1 ] && [[ $(<"$tmp/fe") == "couldn't list every account's sessions"* ]] || { echo "--covers, a failed listing: $(<"$tmp/fe")"; exit 1; }
printf '#!/bin/sh\necho []\n' > "$tmp/bin/claude"
# Release: only once GitHub shows its PR, from branch NAME, merged since the Yes; its used stamp (any session can make
# one) covers no release, and takes start and land away.
git -C "$root" remote add origin git@github.com:acme/app.git
printf '#!/bin/sh\necho "$*" > %s/gh.args\n[ ! -f %s/gh.fail ] || exit 1\ncat %s/merged\n' "$tmp" "$tmp" "$tmp" > "$tmp/bin/gh"; chmod +x "$tmp/bin/gh"
merged() { jq -nc --argjson at "$1" --argjson x "${2:-false}" '[{isCrossRepository: $x, mergedAt: ($at | todate)}]' > "$tmp/merged"; }
echo '[]' > "$tmp/merged"
nogrants; featf F F-m1,F-m2 start,land,release
[ "$(fe F --covers release F-m1)" = 1 ] && [[ $(<"$tmp/fe") == "F-m1 hasn't landed"* ]] || { echo "--covers release, not landed: $(<"$tmp/fe")"; exit 1; }
g=$(cat "$gdir"/feat-*.json); r=$(HOME=$tmp CLAUDE_CONFIG_DIR=$tmp/cfg feature_backed "$(jq -c --arg f x '. + {tp: $f}' <<<"$g")" "$(date +%s)")
u=$(HOME=$tmp feature_used_path "$(jq -c --arg r "$r" '. + {row: $r}' <<<"$g")" F-m1); mkdir -p "$u"
for a in start land release; do [ "$(fe F --covers $a F-m1)" = 1 ] || { echo "--covers $a, a forged used stamp: $(<"$tmp/fe")"; exit 1; }; done
merged $(( $(date +%s) - 3600 )); [ "$(fe F --covers release F-m1)" = 1 ] || { echo "--covers release, merged before the Yes: $(<"$tmp/fe")"; exit 1; }
merged $(( $(date +%s) + 60 )) true; [ "$(fe F --covers release F-m1)" = 1 ] || { echo "--covers release, a fork's PR: $(<"$tmp/fe")"; exit 1; }
merged $(( $(date +%s) + 60 )); touch "$tmp/gh.fail"
[ "$(fe F --covers release F-m1)" = 1 ] && [[ $(<"$tmp/fe") == "couldn't read from GitHub"* ]] || { echo "--covers release, gh failing: $(<"$tmp/fe")"; exit 1; }
rm "$tmp/gh.fail"
[ "$(fe F --covers release F-m1)" = 0 ] && [[ $(<"$tmp/gh.args") == 'pr list -R acme/app --state merged --head F-m1 --base '* ]] && [ "$(fe F --covers land F-m1)" = 1 ] && [[ $(<"$tmp/fe") == 'F-m1 landed under F'* ]] && [ "$(fe F --covers start F-m2)" = 0 ] ||
  { echo "--covers after F-m1 landed: $(<"$tmp/fe")"; exit 1; }
# Its branch by tasks.branch; from a nested project, the grant root's origin and settings, not the nested one's.
cp "$root/.claude/coordination.local.json" "$tmp/clj" 2>/dev/null || :
printf '#!/bin/sh\necho "$*" >> %s/gh.args\ncase "$*" in "pr list -R acme/app "*"--head feature/F-m1 --base trunk "*) cat %s/merged ;; *) echo "[]" ;; esac\n' "$tmp" "$tmp" > "$tmp/bin/gh"
echo '{"tasks":{"branch":"feature/<key>"},"default_branch":"trunk"}' > "$root/.claude/coordination.local.json"
[ "$(fe F --covers release F-m1)" = 0 ] || { echo "--covers release, tasks.branch: $(<"$tmp/fe"); $(<"$tmp/gh.args")"; exit 1; }
# A tasks.branch without <key> is one branch for every slice: a PR from it lands none of them.
echo '{"tasks":{"branch":"feature/F-m1"},"default_branch":"trunk"}' > "$root/.claude/coordination.local.json"
[ "$(fe F --covers release F-m2)" = 1 ] && [[ $(<"$tmp/fe") == "F-m2 hasn't landed"* ]] || { echo "--covers release, a tasks.branch without <key>: $(<"$tmp/fe")"; exit 1; }
echo '{"tasks":{"branch":"feature/<key>"},"default_branch":"trunk"}' > "$root/.claude/coordination.local.json"
mkdir -p "$root/nest/.claude"; git -C "$root/nest" init -q; git -C "$root/nest" remote add origin git@github.com:acme/nested.git
echo '{"default_branch":"dev"}' > "$root/nest/.claude/coordination.local.json"
rc=0; (cd "$root/nest" && HOME=$tmp XDG_STATE_HOME=$tmp/state CLAUDE_CONFIG_DIR=$tmp/cfg PATH=$tmp/bin:$PATH "$here/session-status" --feature F --covers release F-m1) > "$tmp/fe" 2>&1 || rc=$?
[ $rc = 0 ] && ! grep -q -e nested -e 'base dev' "$tmp/gh.args" || { echo "--covers release, from a nested project: $(<"$tmp/fe"); $(<"$tmp/gh.args")"; exit 1; }
rm -rf "$root/nest" "$root/.claude/coordination.local.json"; [ ! -f "$tmp/clj" ] || mv "$tmp/clj" "$root/.claude/coordination.local.json"
# Another root (a same-named session in another project), past its until, over 14 days, no backing row.
nogrants; featf F F-m1 start "$tmp/other"
[ "$(fe F --covers start F-m1)" = 1 ] || { echo "--covers, another root: $(<"$tmp/fe")"; exit 1; }
nogrants; featf F F-m1 start "$root-x"
[ "$(fe F --covers start F-m1)" = 1 ] || { echo "--covers, a root that only prefixes this one: $(<"$tmp/fe")"; exit 1; }
nogrants; featf F F-m1 start "" $(( $(date +%s) - 8 * 86400 ))
[ "$(fe F --covers start F-m1)" = 1 ] || { echo "--covers, past its until: $(<"$tmp/fe")"; exit 1; }
nogrants; featf F F-m1 start "" "" 15
[ "$(fe F --covers start F-m1)" = 1 ] || { echo "--covers, 15 days: $(<"$tmp/fe")"; exit 1; }
nogrants; featf F F-m1 start "" "" "" 0
[ "$(fe F --covers start F-m1)" = 1 ] || { echo "--covers, no backing row: $(<"$tmp/fe")"; exit 1; }
# A row from another origin (a session's own message) backs nothing.
paneyes "$CID" "$(jq -r .quote "$gdir"/feat-*.json)" '{"kind":"human"}'
[ "$(fe F --covers start F-m1)" = 1 ] || { echo "--covers, a human row: $(<"$tmp/fe")"; exit 1; }
# A later No, and the pane's Withdraw, to a feature ask under the key void it; a later Yes to another feature ask too.
for o in No Withdraw; do nogrants; featf F F-m1 start; g=$(cat "$gdir"/feat-*.json); sleep 1
  paneyes "$CID" "$(fquote F "$o" F-m1 start "$root" "$(jq .until <<<"$g")")"
  [ "$(fe F --covers start F-m1)" = 1 ] || { echo "--covers after a later $o: $(<"$tmp/fe")"; exit 1; }; done
nogrants; featf F F-m1 start; sleep 1; paneyes "$CID" "$(fquote F Yes F-m1,F-m2 start "$root" "$(( $(date +%s) + 86400 ))")"
[ "$(fe F --covers start F-m1)" = 1 ] || { echo "--covers after a newer feature Yes: $(<"$tmp/fe")"; exit 1; }
# After a handover the user answers on the successor's pane, in its transcript: a No, a Withdraw, a newer Yes, or typed
# words to the same question void it with its file still there, in --covers and the listing; an answer for another
# project's feature of the same key, or one from before the Yes, leaves it. S: a session of this project.
S=5c5c5c5c-2222-3333-4444-555555555555
fl() { CLAUDE_CODE_SESSION_ID=$CID run --approvals 2>&1; }
for o in No Withdraw Yes typed other earlier; do nogrants; rm -f "$proj/$S.jsonl"
  [ $o != earlier ] || { paneyes "$S" "$(fquote F No F-m1 start "$root" "$(date +%s)")"; sleep 1; }
  featf F F-m1 start; un=$(jq .until "$gdir"/feat-*.json)
  [ "$(fe F --covers start F-m1)" = 0 ] && [[ $(fl) == *'FEATURE F · '* ]] || { echo "--covers before the successor's $o: $(<"$tmp/fe")"; exit 1; }
  jq -nc '{type: "user", message: {content: "You succeed \"p-coordinator\" (c0c0c0c0)."}}' >> "$proj/$S.jsonl"; want=1
  case $o in
    typed) paneyes "$S" 'Approval pane answer for F: hold off. Asked: Approve F as a feature?' ;;
    other) paneyes "$S" "$(fquote F No F-m1 start "$tmp/other" "$un")"; want=0 ;;
    earlier) want=0 ;;
    Yes) paneyes "$S" "$(fquote F Yes F-m1,F-m2 start "$root" "$un")" ;;
    *) paneyes "$S" "$(fquote F "$o" F-m1 start "$root" "$un")" ;;
  esac
  ls "$gdir"/feat-*.json >/dev/null; [ "$(fe F --covers start F-m1)" = $want ] || { echo "--covers after $o on the successor's pane: $(<"$tmp/fe")"; exit 1; }
  if [ $want = 1 ]; then [[ $(fl) != *'FEATURE F'* ]]; else [[ $(fl) == *'FEATURE F · '* ]]; fi || { echo "--approvals after $o on the successor's pane: $(fl)"; exit 1; }
done; rm "$proj/$S.jsonl"
# Answers held together come as one row, one time: the last line stands.
nogrants; featf F F-m1 start "" "" "" 0; q=$(jq -r .quote "$gdir"/feat-*.json); no=${q/: Yes./: No.}
paneyes "$CID" "$no"$'\n'"$q"; [ "$(fe F --covers start F-m1)" = 0 ] || { echo "--covers, a No then the Yes in one row: $(<"$tmp/fe")"; exit 1; }
: > "$proj/$CID.jsonl"; paneyes "$CID" "$q"$'\n'"$no"; [ "$(fe F --covers start F-m1)" = 1 ] || { echo "--covers, the Yes then a No in one row: $(<"$tmp/fe")"; exit 1; }
# A nested project's pane writes an ancestor's answers later, in any order: a No clicked after the Yes voids it from the
# row above the Yes, and one clicked before it doesn't from the row below.
up() { printf '%s\nCoordinator pane: the answer above was clicked at %s on up-coordinator'"'"'s pane, and counts from then.' "$1" "$(jq -nr --argjson t "$2" '$t | todate')"; }
at=$(( $(date +%s) - 60 )); nogrants; featf F F-m1 start "" $at "" 0; q=$(jq -r .quote "$gdir"/feat-*.json); no=${q/: Yes./: No.}
paneyes "$CID" "$(up "$no" $(( at + 30 )))"; paneyes "$CID" "$(up "$q" $at)"
[ "$(fe F --covers start F-m1)" = 1 ] || { echo "--covers, a later No on an ancestor's pane, its row above the Yes: $(<"$tmp/fe")"; exit 1; }
: > "$proj/$CID.jsonl"; paneyes "$CID" "$(up "$q" $(( at + 30 )))"; paneyes "$CID" "$(up "$no" $at)"
[ "$(fe F --covers start F-m1)" = 0 ] || { echo "--covers, an earlier No on an ancestor's pane, its row below the Yes: $(<"$tmp/fe")"; exit 1; }
# A transcript that can't be read may hold a No: not covered (root reads any file). An account's projects folder too.
nogrants; featf F F-m1 start; mkdir -p "$tmp/locked/projects"
back() { HOME=$tmp GRANT_DIRS=$tmp/cfg$'\n'$tmp/locked feature_backed "$(cat "$gdir"/feat-*.json)" "$(date +%s)" >/dev/null; }
back || { echo "feature_backed, a second account with no answers"; exit 1; }
chmod 000 "$tmp/locked/projects"; [ "$(id -u)" = 0 ] || ! back || { echo "feature_backed, an account's unreadable projects folder"; exit 1; }
chmod 700 "$tmp/locked/projects"; rm -r "$tmp/locked"
nogrants; featf F F-m1 start; echo '{}' > "$proj/$S.jsonl"; chmod 000 "$proj/$S.jsonl"
[ "$(id -u)" = 0 ] || [ "$(fe F --covers start F-m1)" = 1 ] || { echo "--covers, an unreadable transcript: $(<"$tmp/fe")"; exit 1; }
rm -f "$proj/$S.jsonl"
# A later answer under the key to an ask that isn't a feature ask leaves it.
nogrants; featf F F-m1 start; sleep 1; paneyes "$CID" 'Approval pane answer for F: No. Asked: Use sqlite?'
[ "$(fe F --covers start F-m1)" = 0 ] || { echo "--covers after a No to another ask: $(<"$tmp/fe")"; exit 1; }
# --withdraw: its revoke stamp, its file gone; a copy of the file put back takes nothing.
cp "$gdir"/feat-*.json "$tmp/feat.copy"
[ "$(fe F --withdraw)" = 0 ] && [[ $(<"$tmp/fe") == "withdrawn: F's feature approval (start of F-m1)"$'\n'"Next: turn auto-merge off"* ]] &&
  [ "$(ls "$gdir/revoked" | wc -l | tr -d ' ')" = 1 ] && ! ls "$gdir"/feat-*.json >/dev/null 2>&1 || { echo "--withdraw: $(<"$tmp/fe")"; exit 1; }
cp "$tmp/feat.copy" "$gdir/feat-1-1.json"
[ "$(fe F --covers start F-m1)" = 1 ] && [ "$(fe F --withdraw)" = 1 ] && [[ $(<"$tmp/fe") == "no live feature approval under F for $root" ]] || { echo "--covers after --withdraw: $(<"$tmp/fe")"; exit 1; }
# Another project's grant under the same key stays.
nogrants; featf F F-m1 start "$tmp/other"
[ "$(fe F --withdraw)" = 1 ] && ls "$gdir"/feat-*.json >/dev/null && [ ! -e "$gdir/revoked" ] || { echo "--withdraw, another project's: $(<"$tmp/fe")"; exit 1; }
# Accounts (features.accounts on): ~/.claude holds the coordinator's transcript, ~/.claude-work keeps its own, where slice
# F-m1 runs: covered from either. Not covered: a session renamed into the name there, an unlisted name, a config dir
# that isn't one of them (a session there, or a slice asking from there), and with the feature off.
nogrants; featf F F-m1 land; accounts_claude; other=$tmp/elsewhere
rm "$tmp/.claude-work/projects"; mkdir -p "$tmp/.claude" "$tmp/.claude-work/projects/x" "$other/projects/x"; ln -s "$tmp/cfg/projects" "$tmp/.claude/projects"
fa() { local rc=0; (cd "$root" && HOME=$tmp XDG_STATE_HOME=$tmp/state CLAUDE_CONFIG_DIR=$1 PATH=$tmp/bin:$PATH "$here/session-status" --feature F --covers land "$2") > "$tmp/fe" 2>&1 || rc=$?; echo "$rc"; }
slice() { printf '{"type":"agent-name","agentName":"%s"}\n' "$2" F-m1 > "$1/projects/x/$m1.jsonl"; }
rm -f "$proj/$m1.jsonl" "$proj/$m2.jsonl"; cp "$root/.claude/coordination.local.json" "$tmp/clj" 2>/dev/null || :
echo '{"features":{"accounts":true}}' > "$root/.claude/coordination.local.json"
setacct .claude-work "$(sess "$m1" F-m1 idle 4242)"; slice "$tmp/.claude-work" F-m1
[ "$(fa "$tmp/.claude" F-m1)" = 0 ] || { echo "--covers, a slice under another account: $(<"$tmp/fe")"; exit 1; }
[ "$(fa "$tmp/.claude-work" F-m1)" = 0 ] || { echo "--covers, asked by a slice under another account: $(<"$tmp/fe")"; exit 1; }
[ "$(fa "$tmp/.claude-work" F-m9)" = 1 ] && [[ $(<"$tmp/fe") == 'no live feature approval under F lists F-m9'* ]] || { echo "--covers, an unlisted name under another account: $(<"$tmp/fe")"; exit 1; }
slice "$tmp/.claude-work" scratch
[ "$(fa "$tmp/.claude" F-m1)" = 1 ] && [[ $(<"$tmp/fe") == *"wasn't named F-m1 at its start"* ]] || { echo "--covers, renamed under another account: $(<"$tmp/fe")"; exit 1; }
slice "$tmp/.claude-work" F-m1; echo '{"features":{"accounts":false}}' > "$root/.claude/coordination.local.json"
[ "$(fa "$tmp/.claude-work" F-m1)" = 1 ] || { echo "--covers, another account with features.accounts off: $(<"$tmp/fe")"; exit 1; }
echo '{"features":{"accounts":true}}' > "$root/.claude/coordination.local.json"
rm "$tmp/agents-.claude-work.json" "$tmp/.claude-work/projects/x/$m1.jsonl"; setacct elsewhere "$(sess "$m1" F-m1 idle 4242)"; slice "$other" F-m1
[ "$(fa "$tmp/.claude" F-m1)" = 1 ] && [[ $(<"$tmp/fe") == 'no session F-m1 in an account'* ]] && [ "$(fa "$other" F-m1)" = 1 ] && [[ $(<"$tmp/fe") == 'no live feature approval'* ]] ||
  { echo "--covers, an unknown account: $(<"$tmp/fe")"; exit 1; }
rm "$root/.claude/coordination.local.json"; [ ! -f "$tmp/clj" ] || mv "$tmp/clj" "$root/.claude/coordination.local.json"
# The tail as the pane writes it (register.tsx featureTail): lists joined by ", ", the time in whole minutes.
[ "$(fquote F Yes a,b start,land /r 0)" = 'Approval pane answer for F: Yes. Asked: Approve F as a feature? Feature: start, land of a, b in /r until 1970-01-01T00:00Z' ] &&
  [ "$(jq -nr '{covers: ["start", "land"], slices: ["a", "b"], root: "/r", until: 0}'" | $feature_def tail")" = ' Feature: start, land of a, b in /r until 1970-01-01T00:00Z' ] ||
  { echo "the Feature tail: $(fquote F Yes a,b start,land /r 0)"; exit 1; }
fi

if section approvals; then
# --approvals and --relay: the pane answers in the coordinator's (cid) transcript and the one it succeeds (pre), and its
# SendMessage relays of them. --relay's block verifies at the worker, the coordinator stopped since too.
pre=aaaaaaaa-2222-3333-4444-555555555555
at() { jq -nr --argjson h "$1" 'now - $h * 3600 | todate'; }   # H hours ago
pane() { jq -nc --arg ts "$(at "$1")" --arg t "Approval pane answer for $2" '{type: "user", origin: {kind: "plugin", name: "session-orchestration"}, timestamp: $ts, message: {content: $t}}'; }
relay() { jq -nc --arg ts "$(at "$1")" --arg to "$2" --arg m "$3" '{type: "assistant", timestamp: $ts, message: {content: [{type: "tool_use", name: "SendMessage", input: {to: $to, message: $m}}]}}'; }
blk() { printf 'APPROVAL relayed from the user\nQuote: Approval pane answer for %s\nAction: %s\nSource: %s %s' "$1" "$2" "$3" "$root"; }
stub() { printf '#!/bin/sh\necho %s\n' "'[$(sess "$cid" "$1" idle 4242 interactive)]'" > "$tmp/bin/claude"; }
ap() { (cd "$root" && HOME=$tmp XDG_STATE_HOME=$tmp/state CLAUDE_CONFIG_DIR=$tmp/cfg CLAUDE_CODE_SESSION_ID=$cid PATH=$tmp/bin:$PATH "$here/session-status" "$@"); }
{ echo '{"type":"agent-name","agentName":"coord"}'
  pane 3.5 'ABC-11: No. Asked: Merge PR #5?'; pane 2.5 'ABC-11: Yes, merge ABC-11. Asked: Merge PR #5?'
  pane 30.5 'ABC-30: Yes. Asked: Deploy ABC-30?'
  pane 4.5 'ABC-31: Yes. Asked: Push ABC-31?'; relay 4 w3 "$(blk 'ABC-31: Yes. Asked: Push ABC-31?' 'push ABC-31' "$pre")"
  # Its --successor call that started cid (lib.sh chain_transcripts).
  jq -nc --arg ts "$(at 2.05)" '{type: "assistant", timestamp: $ts, message: {content: [{type: "tool_use", id: "su", name: "Bash", input: {command: "session-status --successor"}}]}}'
  jq -nc --arg ts "$(at 2.05)" '{type: "user", timestamp: $ts, message: {content: [{type: "tool_result", tool_use_id: "su"}]}}'
} > "$proj/$pre.jsonl"
{ jq -nc --arg ts "$(at 2)" '{type: "user", origin: {kind: "human"}, timestamp: $ts, message: {content: "You succeed \"coord\" (aaaaaaaa)."}}'
  echo '{"type":"agent-name","agentName":"coord"}'
  jq -nc --arg ts "$(at 1.25)" '{type: "attachment", timestamp: $ts, attachment: {type: "queued_command",
    origin: {kind: "plugin", name: "session-orchestration"}, prompt: "Approval pane answer for ABC-12: Yes. Asked: Deploy ABC-12?"}}'
  relay 1 w2 "$(blk 'ABC-12: Yes. Asked: Deploy ABC-12?' 'deploy ABC-12' "$cid")"
} > "$proj/$cid.jsonl"
stub coord
want='ABC-12: Yes. Asked: Deploy ABC-12? · 22h left · relayed: deploy ABC-12 to w2
ABC-11: Yes, merge ABC-11. Asked: Merge PR #5? · 21h left · not relayed
ABC-11: No. Asked: Merge PR #5? · 20h left · not relayed
ABC-31: Yes. Asked: Push ABC-31? · 19h left · relayed: push ABC-31 to w3'
[ "$(ap --approvals)" = "$want" ] || { echo "--approvals: $(ap --approvals)"; exit 1; }
# A chain that stops (no such predecessor): its own answers only, the stop line no transcript.
cp "$proj/$cid.jsonl" "$tmp/cid.jsonl"; sed 's/(aaaaaaaa)/(bbbbbbbb)/' "$tmp/cid.jsonl" > "$proj/$cid.jsonl"
[ "$(ap --approvals)" = "${want%%$'\n'*}" ] || { echo "--approvals, chain stopped: $(ap --approvals 2>&1)"; exit 1; }
cp "$tmp/cid.jsonl" "$proj/$cid.jsonl"
# --start: only the newest answer on a key, not relayed
out=$(ap --start) || :; [[ $out$'\n' == *$'\n## Approvals still to act on (relay one: session-status --relay KEY ACTION)\nABC-11: Yes, merge ABC-11. Asked: Merge PR #5? · 21h left\n(3 done or stale: session-status --approvals lists them all)\n'* ]] ||
  { echo "--start, approvals: $out"; exit 1; }
# The newest live answer, an answer in the predecessor: verified, then relayed as is.
out=$(ap --relay ABC-11 'merge PR #5' 2>"$tmp/err") && [ "$out" = "$(blk 'ABC-11: Yes, merge ABC-11. Asked: Merge PR #5?' 'merge PR #5' "$cid")" ] &&
  grep -q 'ABC-11 has 1 older live answer' "$tmp/err" || { echo "--relay: $out $(cat "$tmp/err")"; exit 1; }
relay 0.1 w1 "$out" >> "$proj/$cid.jsonl"
[ "$(ap --approvals | sed -n 2p)" = 'ABC-11: Yes, merge ABC-11. Asked: Merge PR #5? · 21h left · relayed: merge PR #5 to w1' ] ||
  { echo "--approvals, relayed: $(ap --approvals)"; exit 1; }
# A landing for a session named other than the key: --relay itself adds "approved under KEY", once the yes speaks of
# landing; under the key's own name it stays as given.
out=$(ap --relay ABC-11 'merge acme/app#5 (abc-fix)' 2>/dev/null) &&
  [ "$out" = "$(blk 'ABC-11: Yes, merge ABC-11. Asked: Merge PR #5?' 'merge acme/app#5 (abc-fix, approved under ABC-11)' "$cid")" ] &&
  out=$(ap --relay ABC-11 'merge acme/app#5 (ABC-11)' 2>/dev/null) && [[ $out == *$'\nAction: merge acme/app#5 (ABC-11)\n'* ]] ||
  { echo "--relay, approved under: $out"; exit 1; }
out=$(ap --relay ABC-11 'merge acme/app#5 (Fix the relay hook)' 2>/dev/null) && [[ $out == *$'\nAction: merge acme/app#5 (Fix the relay hook, approved under ABC-11)\n'* ]] ||
  { echo "--relay, approved under, a title: $out"; exit 1; }
rc=0; out=$(ap --relay ABC-12 'merge acme/app#6 (abc-fix)' 2>&1) || rc=$?
[ $rc = 1 ] && [[ $out == "ABC-12's answer doesn't speak of landing or merging"* ]] || { echo "--relay, a yes not to landing: $rc $out"; exit 1; }
# ... whatever the key it names holds
cp "$proj/$cid.jsonl" "$tmp/k.jsonl"; pane 0.05 'land-grant: Yes, start land-grant. Asked: Start land-grant and land it?' >> "$proj/$cid.jsonl"
rc=0; out=$(ap --relay land-grant 'merge acme/app#6 (abc-fix)' 2>&1) || rc=$?; mv "$tmp/k.jsonl" "$proj/$cid.jsonl"
[ $rc = 1 ] && [[ $out == "land-grant's answer doesn't speak of landing or merging"* ]] || { echo "--relay, a start yes whose key holds land: $rc $out"; exit 1; }
# Asked under the session's name without the coordinator's project prefix: relayed as given, the hook verifies the short key.
stub p-coordinator
out=$(ap --relay ABC-12 'merge acme/app#6 (p-ABC-12)' 2>&1) && [[ $out == *$'\nAction: merge acme/app#6 (p-ABC-12)\n'* ]] ||
  { echo "--relay, short key: $out"; exit 1; }
# A name holding a tracker key (KEY-fix, KEY-cN) stays as given too: the hook takes the key from it.
out=$(ap --relay ABC-12 'merge acme/app#6 (ABC-12-fix)' 2>&1) && [[ $out == *$'\nAction: merge acme/app#6 (ABC-12-fix)\n'* ]] ||
  { echo "--relay, tracker key in the name: $out"; exit 1; }
# A hand-typed "approved under", or words after the bracket: refused, with the plain form to run.
for a in 'merge acme/app#6 (abc-fix, approved under ABC-12)' 'merge acme/app#6 (abc-fix). Plain --rebase, it is CLEAN' 'Merge acme/app#6 (abc-fix) now'; do
  rc=0; out=$(ap --relay ABC-12 "$a" 2>&1) || rc=$?
  [ $rc = 1 ] && [[ $out == *"session-status --relay ABC-12 'merge acme/app#6 (abc-fix)'" ]] || { echo "--relay, hand-typed form: $rc $out"; exit 1; }
done
# A closing . after the bracket claims nothing (the hook takes it): not refused.
out=$(ap --relay ABC-12 'merge acme/app#6 (ABC-12-fix).' 2>&1) && [[ $out == *$'\nAction: merge acme/app#6 (ABC-12-fix).\n'* ]] ||
  { echo "--relay, closing dot: $out"; exit 1; }
stub coord
# Stopped since (no coordinator listed): the worker's check finds the relay in its transcript.
printf '#!/bin/sh\necho []\n' > "$tmp/bin/claude"
v=$(cd "$root" && HOME=$tmp CLAUDE_CONFIG_DIR=$tmp/cfg PATH=$tmp/bin:$PATH env -u CLAUDE_CODE_SESSION_ID bash "$here/verify-approval.sh" "$cid" "$root" coord ABC-11 'merge PR #5' \
  <<<'Approval pane answer for ABC-11: Yes, merge ABC-11. Asked: Merge PR #5?') || { echo "verify of --relay's block, stopped coordinator: $v"; exit 1; }
# Refused: no live answer for the key (none, or expired), a successor not holding NAME yet (named NAME-next, or a
# Desktop one recorded in NAME.next under another title).
stub coord
# No ACTION: the ask's own Action, which ends its answer prompt; an answer without one says to give it.
pane 0.08 'ABC-13: Yes, land it. Asked: Land ABC-13? Action: merge acme/app#7 (ABC-13)' >> "$proj/$cid.jsonl"
out=$(ap --relay ABC-13 2>&1) && [ "$out" = "$(blk 'ABC-13: Yes, land it. Asked: Land ABC-13? Action: merge acme/app#7 (ABC-13)' 'merge acme/app#7 (ABC-13)' "$cid")" ] ||
  { echo "--relay, the ask's Action: $out"; exit 1; }
# A Yes that granted its action on the pane (register.tsx writeGrant): the go note instead, for that action only.
g=$tmp/.cache/session-status/grants; mkdir -p "$g"
jq -nc --arg q 'Approval pane answer for ABC-13: Yes, land it. Asked: Land ABC-13? Action: merge acme/app#7 (ABC-13)' \
  '{kind: "action", session: "abc-fix", key: "ABC-13", action: "merge acme/app#7 (ABC-13)", quote: $q, at: now}' > "$g/act-x-1.json"
out=$(ap --relay ABC-13 2>&1) && [ "$out" = 'Approved on the pane, granted to abc-fix: merge acme/app#7 (ABC-13). Run the same command again: your approval hook takes the grant (once).' ] ||
  { echo "--relay, a granted Yes: $out"; exit 1; }
out=$(ap --relay ABC-13 'merge acme/app#9 (ABC-13)' 2>&1) && [[ $out == $'APPROVAL relayed from the user\n'*$'\nAction: merge acme/app#9 (ABC-13)\n'* ]] ||
  { echo "--relay, a granted Yes, another action: $out"; exit 1; }
# Its quote given as --quote - finds the grant too (issue 430).
out=$(ap --relay ABC-13 'merge acme/app#7 (ABC-13)' --quote - 2>&1 <<<'Approval pane answer for ABC-13: Yes, land it. Asked: Land ABC-13? Action: merge acme/app#7 (ABC-13)') &&
  [ "$out" = 'Approved on the pane, granted to abc-fix: merge acme/app#7 (ABC-13). Run the same command again: your approval hook takes the grant (once).' ] ||
  { echo "--relay --quote -, a granted Yes: $out"; exit 1; }
# A grant the hook took already (its used stamp, approved-action.sh): no go note, a new Yes is needed.
u=$tmp/.cache/session-status/approved/$(printf '%s|grant|grant' "$g/act-x-1.json" | sha256_of | cut -c1-32)
mkdir -p "${u%/*}" && : > "$u"
rc=0; out=$(ap --relay ABC-13 2>&1) || rc=$?
[ $rc = 1 ] && [[ $out == "ABC-13's pane grant (merge acme/app#7 (ABC-13)) was used once already"* ]] || { echo "--relay, a used grant: $rc $out"; exit 1; }
# So is its quote given as --quote - (issue 430), respaced and under another ACTION: the hook would take that one Yes
# a second time.
rc=0; out=$(ap --relay ABC-13 'merge acme/app#7 (ABC-13).' --quote - 2>&1 <<<'  Approval pane answer for ABC-13: Yes, land it. Asked: Land ABC-13? Action: merge acme/app#7 (ABC-13)') || rc=$?
[ $rc = 1 ] && [[ $out == "ABC-13's pane grant (merge acme/app#7 (ABC-13)) was used once already"* ]] || { echo "--relay --quote -, a used grant: $rc $out"; exit 1; }
rm "$u" "$g/act-x-1.json"
# Two asks under one key, each a granted Yes: ACTION picks its own ask's answer, so each gets its go note (issue 483);
# with no grant, the block quotes that ask's answer.
for i in 11 12; do a="merge acme/app#$i (ABC-17)" q="ABC-17: Yes. Asked: Land #$i? Action: merge acme/app#$i (ABC-17)"
  pane "0.0$(( 20 - i ))" "$q" >> "$proj/$cid.jsonl"
  jq -nc --arg q "Approval pane answer for $q" --arg a "$a" '{kind: "action", session: "abc-fix", key: "ABC-17", action: $a, quote: $q, at: now}' > "$g/act-z-$i.json"; done
for i in 11 12; do out=$(ap --relay ABC-17 "merge acme/app#$i (ABC-17)" 2>&1) &&
  [ "$out" = "Approved on the pane, granted to abc-fix: merge acme/app#$i (ABC-17). Run the same command again: your approval hook takes the grant (once)." ] ||
  { echo "--relay, two granted asks under one key (#$i): $out"; exit 1; }; done
rm "$g"/act-z-*.json
# (a closing . or respacing still finds its ask)
for a in 'merge acme/app#11 (ABC-17)' 'merge  acme/app#11 (ABC-17).'; do out=$(ap --relay ABC-17 "$a" 2>&1) &&
  [[ $out == *$'\nQuote: Approval pane answer for ABC-17: Yes. Asked: Land #11? Action: merge acme/app#11 (ABC-17)\nAction: '"$a"$'\n'* ]] ||
  { echo "--relay, the older ask's block ($a): $out"; exit 1; }; done
# --start lists both asks' Yeses, as --relay KEY ACTION relays each (issue 622).
out=$(ap --start) || :; [[ $out == *$'\nABC-17: Yes. Asked: Land #12? '*$'\nABC-17: Yes. Asked: Land #11? '* ]] ||
  { echo "--start, two asks under one key: $out"; exit 1; }
# An older ask's "Not yet" isn't one: --relay refuses it as a No.
pane 0.5 'ABC-17: Not yet. Asked: Land #10? Action: merge acme/app#10 (ABC-17)' >> "$proj/$cid.jsonl"
out=$(ap --start) || :; [[ $out != *'Land #10?'* ]] || { echo "--start, an older ask's Not yet: $out"; exit 1; }
grep -vF 'Land #10?' "$proj/$cid.jsonl" > "$tmp/t.jsonl"; mv "$tmp/t.jsonl" "$proj/$cid.jsonl"
# A later No under the key stands over the older ask's Yes, a newer Yes after it too (the hook voids that grant).
for t in 0.075 0.07; do pane $t "ABC-17: $([ $t = 0.07 ] && echo Yes || echo No). Asked: Land #12? Action: merge acme/app#12 (ABC-17)" >> "$proj/$cid.jsonl"
  rc=0; out=$(ap --relay ABC-17 'merge acme/app#11 (ABC-17)' 2>&1) || rc=$?
  [ $rc = 1 ] && [[ $out == "ABC-17 has a newer pane answer that stands over the Yes to this ACTION's ask, nothing to relay: Approval pane answer for ABC-17: No. "* ]] ||
    { echo "--relay, a later No over another ask ($t): $rc $out"; exit 1; }
  out=$(ap --start) || :; [[ $out != *'Land #11?'* ]] || { echo "--start, a later No over another ask ($t): $out"; exit 1; }; done
grep -vF 'ABC-17' "$proj/$cid.jsonl" > "$tmp/t.jsonl"; mv "$tmp/t.jsonl" "$proj/$cid.jsonl"
# A Yes to an ask whose own Action isn't a merge (an issue create) approves no merge; one whose answer says merge does.
pane 0.08 'ABC-16: Yes. Asked: File it? Action: create issue on acme/app from /x/b.md' >> "$proj/$cid.jsonl"
rc=0; out=$(ap --relay ABC-16 'merge acme/app#10 (ABC-16)' 2>&1) || rc=$?
[ $rc = 1 ] && [[ $out == "ABC-16's newest pane answer approves its ask's Action (create issue on acme/app from /x/b.md), not a merge"* ]] ||
  { echo "--relay, a merge under an issue-create Yes: $rc $out"; exit 1; }
pane 0.07 'ABC-16: Yes, and merge its PR. Asked: File it? Action: create issue on acme/app from /x/b.md' >> "$proj/$cid.jsonl"
out=$(ap --relay ABC-16 'merge acme/app#10 (ABC-16)' 2>&1) && [[ $out == *$'\nAction: merge acme/app#10 (ABC-16)\n'* ]] ||
  { echo "--relay, a merge the answer names: $out"; exit 1; }
grep -vF 'ABC-16' "$proj/$cid.jsonl" > "$tmp/t.jsonl"; mv "$tmp/t.jsonl" "$proj/$cid.jsonl"
# A granted Yes for an action no hook gates (a deletion, an MCP tool's send: the hook gates Bash only): no hook takes
# the grant, so the relay block goes.
s=$(printf '%064d' 0)
for a in 'delete tasks/old/ (DEL-1)' 'send the draft to the team chat (DEL-1)' 'send mail to bob about the release (DEL-1)' \
  'post comment on the chat thread (DEL-1)' "send chat message /x/b.md to the team (sha256 $s) (DEL-1)"; do
  pane 0.08 "DEL-1: Yes, do it. Asked: Go? Action: $a" >> "$proj/$cid.jsonl"
  jq -nc --arg q "Approval pane answer for DEL-1: Yes, do it. Asked: Go? Action: $a" --arg a "$a" \
    '{kind: "action", session: "abc-fix", key: "DEL-1", action: $a, quote: $q, at: now}' > "$g/act-y-1.json"
  out=$(ap --relay DEL-1 2>&1) && [[ $out == $'APPROVAL relayed from the user\n'*$'\nAction: '"$a"$'\n'* ]] ||
    { echo "--relay, a granted Yes no hook gates ($a): $out"; exit 1; }
  rm "$g/act-y-1.json"; grep -vF 'DEL-1' "$proj/$cid.jsonl" > "$tmp/t.jsonl"; mv "$tmp/t.jsonl" "$proj/$cid.jsonl"
done
# A force-push the hook takes from no relay (an own branch, main, a short sha): refused, not a relay block it would waste.
for a in 'force-push main (DEL-1)' 'force-push acme/app#3 with abc123 (DEL-1)' 'force-push abc-fix (DEL-1)' \
  'git push --force origin main (DEL-1)' "force-push app#3 with ${s:0:40} (DEL-1)"; do
  pane 0.08 "DEL-1: Yes, do it. Asked: Go? Action: $a" >> "$proj/$cid.jsonl"
  jq -nc --arg q "Approval pane answer for DEL-1: Yes, do it. Asked: Go? Action: $a" --arg a "$a" \
    '{kind: "action", session: "abc-fix", key: "DEL-1", action: $a, quote: $q, at: now}' > "$g/act-y-1.json"
  rc=0; out=$(ap --relay DEL-1 2>&1) || rc=$?
  [ $rc = 1 ] && [[ $out == "no relay covers this force-push ($a)"* ]] || { echo "--relay, a force-push no relay covers ($a): $rc $out"; exit 1; }
  rm "$g/act-y-1.json"; grep -vF 'DEL-1' "$proj/$cid.jsonl" > "$tmp/t.jsonl"; mv "$tmp/t.jsonl" "$proj/$cid.jsonl"
done
# The hook's own send and create forms still get the go note.
for a in "send mail /x/b.md to a@b.c (sha256 $s) (DEL-1)" "create issue on acme/app from /x/b.md (sha256 $s) (DEL-1)" \
  "post request-changes review /x/b.md on acme/app#3 (sha256 $s) (DEL-1)" "force-push acme/app#3 with ${s:0:40} (DEL-1)"; do
  pane 0.08 "DEL-1: Yes, do it. Asked: Go? Action: $a" >> "$proj/$cid.jsonl"
  jq -nc --arg q "Approval pane answer for DEL-1: Yes, do it. Asked: Go? Action: $a" --arg a "$a" \
    '{kind: "action", session: "abc-fix", key: "DEL-1", action: $a, quote: $q, at: now}' > "$g/act-y-1.json"
  out=$(ap --relay DEL-1 2>&1) && [ "$out" = "Approved on the pane, granted to abc-fix: $a. Run the same command again: your approval hook takes the grant (once)." ] ||
    { echo "--relay, a granted Yes the hook gates ($a): $out"; exit 1; }
  rm "$g/act-y-1.json"; grep -vF 'DEL-1' "$proj/$cid.jsonl" > "$tmp/t.jsonl"; mv "$tmp/t.jsonl" "$proj/$cid.jsonl"
done
# --quote -: the user's own words, verified like a pane answer; not typed by the user, or no ACTION: refused.
jq -nc --arg ts "$(at 0.07)" '{type: "user", origin: {kind: "human"}, timestamp: $ts, message: {content: "Yes, merge ABC-15 once CI is green"}}' >> "$proj/$cid.jsonl"
out=$(ap --relay ABC-15 'merge acme/app#9 (ABC-15)' --quote - <<<'Yes, merge ABC-15 once CI is green') &&
  [ "$out" = "$(printf 'APPROVAL relayed from the user\nQuote: Yes, merge ABC-15 once CI is green\nAction: merge acme/app#9 (ABC-15)\nSource: %s %s' "$cid" "$root")" ] ||
  { echo "--relay --quote -: $out"; exit 1; }
rc=0; out=$(ap --relay ABC-15 'merge acme/app#9 (ABC-15)' --quote - <<<'Yes, merge ABC-15' 2>&1) || rc=$?
[ $rc = 1 ] && [[ $out == 'rejected: no recent message typed by the user'* ]] || { echo "--relay --quote -, words not typed: $rc $out"; exit 1; }
rc=0; out=$(ap --relay ABC-15 --quote - <<<'Yes, merge ABC-15 once CI is green' 2>&1) || rc=$?
[ $rc = 2 ] && [[ $out == 'usage: '* ]] || { echo "--relay --quote - without ACTION: $rc $out"; exit 1; }
# KEY may be the session's title, when that is what the message the user answered called it (issue 734).
{ jq -nc '{type: "assistant", message: {content: [{type: "text", text: "Go on with Fix the relay hook?"}]}}'
  jq -nc --arg ts "$(at 0.06)" '{type: "user", origin: {kind: "human"}, timestamp: $ts, message: {content: "yes, go on"}}'; } >> "$proj/$cid.jsonl"
out=$(ap --relay 'Fix the relay hook' 'approve the plan' --quote - <<<'yes, go on') && [[ $out == *$'\nAction: approve the plan\n'* ]] ||
  { echo "--relay, a title as KEY: $out"; exit 1; }
rc=0; out=$(ap --relay 'Fix the other hook' 'approve the plan' --quote - <<<'yes, go on' 2>&1) || rc=$?
[ $rc = 1 ] && [[ $out == 'rejected: '* ]] || { echo "--relay, another title as KEY: $rc $out"; exit 1; }
rc=0; out=$(ap --relay ABC-12 2>&1) || rc=$?
[ $rc = 2 ] && [[ $out == "ABC-12's answer carries no Action"* ]] || { echo "--relay, no Action anywhere: $rc $out"; exit 1; }
# the ask's own Action is held to the plain landing form too
pane 0.08 'ABC-14: Yes. Asked: Land ABC-14? Action: merge acme/app#8 (ABC-14) once CI is green' >> "$proj/$cid.jsonl"
rc=0; out=$(ap --relay ABC-14 2>&1) || rc=$?
[ $rc = 1 ] && [[ $out == *"session-status --relay ABC-14 'merge acme/app#8 (ABC-14)'" ]] || { echo "--relay, the ask's Action with words after it: $rc $out"; exit 1; }
for k in ABC-99 ABC-30; do rc=0; out=$(ap --relay $k x 2>&1) || rc=$?
  [ $rc = 1 ] && [[ $out == "no pane answer for $k in the last 24 hours"* ]] || { echo "--relay, no answer for $k: $rc $out"; exit 1; }; done
# The newest answer a No (the user changed their mind): nothing relayed, not the older yes.
pane 0.05 'ABC-11: No, leave PR #5 open. Asked: Merge PR #5?' >> "$proj/$cid.jsonl"
rc=0; out=$(ap --relay ABC-11 x 2>&1) || rc=$?
[ $rc = 1 ] && [[ $out == "ABC-11's newest pane answer is a No"* ]] || { echo "--relay, newest a No: $rc $out"; exit 1; }
# A choice's option that only starts with the word No is an answer; any "No …" to an ask with an Action is its No.
pane 0.05 'ABC-16: No price in first-reply drafts; offer a call instead. Asked: Price band for ABC-16 drafts?' >> "$proj/$cid.jsonl"
out=$(ap --relay ABC-16 'draft ABC-16 replies with no price' 2>&1) && [[ $out == 'APPROVAL relayed from the user'* ]] ||
  { echo "--relay, a choice's No-worded option: $out"; exit 1; }
pane 0.05 'ABC-17: No thanks. Asked: Merge PR #9? Action: merge acme/app#9 (ABC-17)' >> "$proj/$cid.jsonl"
rc=0; out=$(ap --relay ABC-17 2>&1) || rc=$?
[ $rc = 1 ] && [[ $out == "ABC-17's newest pane answer is a No"* ]] || { echo "--relay, a No-worded answer to an Action ask: $rc $out"; exit 1; }
# Typed words carry no Action: a "No …" relayed as an action the hook gates is still its No.
pane 0.04 'ABC-18: No wait for CI. Asked: Merge PR #9?' >> "$proj/$cid.jsonl"
rc=0; out=$(ap --relay ABC-18 'merge acme/app#9 (ABC-18)' 2>&1) || rc=$?
[ $rc = 1 ] && [[ $out == "ABC-18's newest pane answer is a No"* ]] || { echo "--relay, a typed No relayed as a merge: $rc $out"; exit 1; }
# ... wherever the gated verb stands in the relayed action, as the hook matches it
for a in 'then merge acme/app#9 for ABC-18' ' merge acme/app#9 (ABC-18)' 'auto-merge acme/app#9 (ABC-18)' \
  "comment acme/app#9 from /tmp/c.md (sha256 $(printf '%064d' 0)) for ABC-18"; do rc=0; out=$(ap --relay ABC-18 "$a" 2>&1) || rc=$?
  [ $rc = 1 ] && [[ $out == "ABC-18's newest pane answer is a No"* ]] || { echo "--relay, a typed No relayed as '$a': $rc $out"; exit 1; }; done
# "Not yet", "Nope" and "Nah" are a No too, with no Action and no gated verb
n=4; for w in 'Not yet' 'Nope' 'Nah.' 'not now, after the demo'; do
  pane "0.0$n" "ABC-16: $w. Asked: Price band for ABC-16 drafts?" >> "$proj/$cid.jsonl"
  rc=0; out=$(ap --relay ABC-16 'draft ABC-16 replies' 2>&1) || rc=$?
  [ $rc = 1 ] && [[ $out == "ABC-16's newest pane answer is a No"* ]] || { echo "--relay, '$w' read as a yes: $rc $out"; exit 1; }; n=$((n - 1)); done
n=2; for w in "Don't do it yet" 'Wait.'; do
  pane "0.00$n" "ABC-16: $w Asked: Price band for ABC-16 drafts?" >> "$proj/$cid.jsonl"
  rc=0; out=$(ap --relay ABC-16 'draft ABC-16 replies' 2>&1) || rc=$?
  [ $rc = 1 ] && [[ $out == "ABC-16's newest pane answer is a No"* ]] || { echo "--relay, '$w' read as a yes: $rc $out"; exit 1; }; n=$((n - 1)); done
grep -vE 'ABC-1[678]' "$proj/$cid.jsonl" > "$tmp/t.jsonl"; mv "$tmp/t.jsonl" "$proj/$cid.jsonl"
mkdir -p "$tmp/.cache/session-status/handover" && echo "$cid" > "$tmp/.cache/session-status/handover/coord.next"
# A successor still named coord-next relays too (the worker's check takes NAME-next); one recorded in coord.next but
# listed under the app's title waits until it holds coord.
stub coord-next; out=$(ap --relay ABC-13 2>&1) && [[ $out == 'APPROVAL relayed from the user'* ]] || { echo "--relay as coord-next: $out"; exit 1; }
stub Coordinator; rc=0; out=$(ap --relay ABC-13 2>&1) || rc=$?
[ $rc = 1 ] && [[ $out == *"relay once it holds coord" ]] || { echo "--relay as Coordinator, recorded in coord.next: $rc $out"; exit 1; }
# --start's trim, each rule: hidden an explain request (ABC-40), a task gone (ABC-41: its session ended, no worktree),
# a start done since (ABC-42: its session started after the answer), one clicked before the handover note and not
# named in it (ABC-43; this coordinator started after it), the newest a No (ABC-11); kept a start whose session is
# older (ABC-44), one before the note but named in it (ABC-45), a deploy for a gone task (ABC-46: only a worktree,
# branch, start or landing answer goes with its task); at most 5, then the counts.
rm "$tmp/.cache/session-status/handover/coord.next"
s() { sess "$1" "$2" idle "$3" "${5:-}" | jq -c --argjson h "$4" '.startedAt = ((now - $h * 3600) * 1000 | floor)'; }
printf '#!/bin/sh\necho %s\n' "'[$(s "$cid" coord 4242 2 interactive),$(s 41414141-0000-0000-0000-000000000000 ABC-41 null 5),$(s 42424242-0000-0000-0000-000000000000 ABC-42 4243 0.5),$(s 44444444-0000-0000-0000-000000000000 ABC-44 4244 2),$(s 46464646-0000-0000-0000-000000000000 ABC-46 null 5)]'" > "$tmp/bin/claude"
{ pane 1 'ABC-40: Explain. Asked: Deploy ABC-40?'; pane 1 'ABC-41: Yes, remove its worktree. Asked: Remove the ABC-41 worktree?'
  pane 1 'ABC-42: Yes, start it. Asked: Start ABC-42?'; pane 3 'ABC-43: Yes. Asked: Deploy ABC-43?'
  pane 1 'ABC-44: Yes, start it. Asked: Start ABC-44?'; pane 3 'ABC-45: Yes. Asked: Deploy ABC-45?'
  pane 1 'ABC-46: Yes. Asked: Deploy ABC-46?'
  for i in 0 1 2 3 4; do pane "0.$(( i + 5 ))" "ABC-5$i: Yes. Asked: Push ABC-5$i?"; done; } >> "$proj/$cid.jsonl"
mkdir -p "$tmp/replies"; echo "Replies folder: \`$tmp/replies\`" > "$root/CLAUDE.local.md"
# The note as the coordinator app writes it (interfaces/app.md, The handover note): no header, a temp file renamed. Its
# ABC-430 doesn't name ABC-43. A reply older than it (ABC-61) isn't listed, a newer one (ABC-60) is.
printf 'Task: coordinate proj.\n\n- ABC-45: approved, not relayed yet; ABC-430 is done.\n' > "$tmp/replies/.note.tmp"
mv "$tmp/replies/.note.tmp" "$tmp/replies/coordinator-handover.md"
echo 'ABC-60 · x · coding' > "$tmp/replies/ABC-60.md"; echo 'ABC-61 · x · coding' > "$tmp/replies/ABC-61.md"
touch -t "$(jq -nr 'now - 3 * 3600 | strflocaltime("%Y%m%d%H%M")')" "$tmp/replies/ABC-61.md"
touch -t "$(jq -nr 'now - 2.75 * 3600 | strflocaltime("%Y%m%d%H%M")')" "$tmp/replies/coordinator-handover.md"
out=$(ap --start) || :
# (ABC-13 and ABC-14, the --relay answers above, are the newest two: left out here, their order a tie)
want='## Approvals still to act on (relay one: session-status --relay KEY ACTION)
ABC-50: Yes. Asked: Push ABC-50? · 23h left
ABC-51: Yes. Asked: Push ABC-51? · 23h left
ABC-52: Yes. Asked: Push ABC-52? · 23h left
(and 5 more, 9 done or stale: session-status --approvals lists them all)'
[ "$(sed -n '/^## Approvals/,/^$/p' <<<"$out" | sed '/^$/d' | grep -v '^ABC-1[34]: ')" = "$want" ] && [ "$(ap --approvals | grep -c 'ABC-4[0-6]')" = 7 ] ||
  { echo "--start, trimmed approvals: $out"; exit 1; }
# After the app's handover (its text is the first prompt) the note still picks both lists.
out=$(SS_HANDOFF_IN_PROMPT=1 ap --start) || :
[ "$(sed -n '/^## Approvals/,/^$/p' <<<"$out" | sed '/^$/d' | grep -v '^ABC-1[34]: ')" = "$want" ] && grep -q '^## Replies written since the handover' <<<"$out" &&
  grep -q ' ABC-60\.md: ' <<<"$out" && ! grep -q ' ABC-61\.md: ' <<<"$out" || { echo "--start, the app's note: $out"; exit 1; }
rm -r "$tmp/replies" "$root/CLAUDE.local.md"
# Held answers the pane sent as one prompt: each line an answer of its own.
pane 0.04 $'ABC-70: Yes. Asked: Ship ABC-70?\nApproval pane answer for ABC-71: No. Asked: Ship ABC-71?' >> "$proj/$cid.jsonl"
out=$(ap --approvals); [[ $out == *'ABC-70: Yes. Asked: Ship ABC-70? · 23h left · not relayed'* && $out == *'ABC-71: No. Asked: Ship ABC-71? · 23h left · not relayed'* ]] ||
  { echo "--approvals, held answers: $out"; exit 1; }
# Two answers for one key in one prompt: the later line is the newer (--relay takes the first listed).
pane 0.03 $'ABC-72: No, wait. Asked: Ship ABC-72?\nApproval pane answer for ABC-72: Yes. Asked: Ship ABC-72?' >> "$proj/$cid.jsonl"
[ "$(ap --approvals | grep -m1 '^ABC-72: ' | cut -d. -f1)" = 'ABC-72: Yes' ] ||
  { echo "--approvals, held answers' order: $(ap --approvals)"; exit 1; }
# A nested project's ask answered here (the line after it says it went to that project's pane): not this coordinator's
# to act on, so neither listed nor relayed; another answer in the same prompt still is.
pane 0.02 $'hive-fix: Yes. Asked: Merge hive#7? Action: merge hive#7 (hive-fix)\nCoordinator pane: that answer went to hive-coordinator (ask #3 of /w/hive) as its own pane\'s answer; nothing for you to do.\nApproval pane answer for ABC-73: Yes. Asked: Ship ABC-73?' >> "$proj/$cid.jsonl"
out=$(ap --approvals); [[ $out != *'hive-fix'* && $out == *'ABC-73: Yes. Asked: Ship ABC-73?'* ]] || { echo "--approvals, a nested answer: $out"; exit 1; }
rc=0; out=$(ap --relay hive-fix 2>&1) || rc=$?
[ $rc = 1 ] && [[ $out != *'APPROVAL relayed'* ]] || { echo "--relay of a nested answer: $rc $out"; exit 1; }
# A taken answer ages from its click (the time on the line after it), however new its row: clicked 25 hours ago, it's done.
click=$(jq -nr 'now - 25 * 3600 | todate')
pane 0.01 "ABC-74: Yes. Asked: Ship ABC-74?"$'\n'"Coordinator pane: the answer above was clicked at $click on up-coordinator's pane, and counts from then." >> "$proj/$cid.jsonl"
rc=0; out=$(ap --relay ABC-74 2>&1) || rc=$?
[ $rc = 1 ] && [[ $out != *'APPROVAL relayed'* ]] || { echo "--relay of an answer clicked 25 h ago: $rc $out"; exit 1; }
# A later answer clicked on a card in the hivemind app stands over a key's pane Yes: no longer listed or relayed. One a
# worker's digest quotes doesn't, nor does an older one.
card() { jq -nc --arg ts "$(at "$1")" --arg t "$2" '{type: "user", origin: null, promptSource: "sdk", timestamp: $ts, message: {content: $t}}'; }
{ card 0.5 'Answer to your ask ABC-75 (id 7), clicked in the app: No. Asked: Ship it?'; pane 0.4 'ABC-75: Yes. Asked: Ship it?'
  card 0.3 $'[digest] w1 finished a turn: blocked\nAnswer to your ask ABC-75 (id 8), clicked in the app: No. Asked: Ship it?'; } >> "$proj/$cid.jsonl"
[[ $(ap --approvals) == *'ABC-75: Yes.'* ]] || { echo "--approvals, no later app answer: $(ap --approvals)"; exit 1; }
card 0.2 'Answer to your ask ABC-75 (id 9), clicked in the app: No. Asked: Ship it?' >> "$proj/$cid.jsonl"
rc=0; out=$(ap --relay ABC-75 2>&1) || rc=$?
[ $rc = 1 ] && [[ $out == 'no pane answer for ABC-75 '* && $(ap --approvals) != *ABC-75* ]] || { echo "--relay after an app No: $rc $out"; exit 1; }
# A feature ask's Yes (its grant written): --relay prints the covered note, no block; --approvals and --start list it,
# its landed slice marked. Withdrawn: no note, no line.
FBY=$cid featf ABC-80 ABC-80-c1,ABC-80-c2 start,land,release
out=$(ap --relay ABC-80 2>&1) && [ "$out" = "covered by feature approval ABC-80 (start, land, release of ABC-80-c1, ABC-80-c2, 7d left): no relay; each slice's hook takes its landing; check a start or release with session-status --feature ABC-80 --covers ACTION NAME" ] ||
  { echo "--relay, a feature Yes: $out"; exit 1; }
g=$(HOME=$tmp CLAUDE_CONFIG_DIR=$tmp/cfg feature_find ABC-80 "" "" "" "$(date +%s)") && mkdir -p "$(HOME=$tmp feature_used_path "$g" ABC-80-c1)" ||
  { echo "feature_find: $g"; exit 1; }
[[ $(ap --approvals) == *$'\nFEATURE ABC-80 · start, land, release · ABC-80-c1 ✓ ABC-80-c2 · 7d left' ]] || { echo "--approvals, a feature grant: $(ap --approvals)"; exit 1; }
out=$(ap --start) || :; [[ $out == *$'\n## Feature approvals (start, land or release a listed slice once session-status --feature KEY --covers ACTION NAME exits 0; no relay)\nFEATURE ABC-80 · '* && $(sed -n '/^## Approvals still/,/^$/p' <<<"$out") != *ABC-80* ]] ||
  { echo "--start, a feature grant: $out"; exit 1; }
ap --feature ABC-80 --withdraw >/dev/null; rc=0; out=$(ap --relay ABC-80 2>&1) || rc=$?
[ $rc = 1 ] && [[ $out == "ABC-80's newest pane answer is to a feature ask and no live feature approval holds it"* ]] && [[ $(ap --approvals) != *FEATURE* ]] ||
  { echo "--relay, a withdrawn feature Yes: $rc $out"; exit 1; }
fi

if section idle; then
# session-idle.jq: why a background session's turn ended. Rows at 10:00:0N; since is 10:00:00.
since=$(jq -n '"2026-01-01T10:00:00Z" | fromdateiso8601 * 1000')
ts() { echo "2026-01-01T10:00:0$1.123Z"; }
turn() { printf '{"type":"user","timestamp":"%s","message":{"content":"%s"}}\n' "$(ts "$1")" "$2"; }
use() { jq -nc --arg ts "$(ts "$1")" --arg id "$2" --arg n "$3" --argjson in "${4:-null}" \
  '{type: "assistant", timestamp: $ts, message: {content: [{type: "tool_use", id: $id, name: $n, input: ($in // {})}]}}'; }
res() { jq -nc --arg ts "$(ts "$1")" --arg id "$2" --arg t "$3" --argjson e "${4:-false}" \
  '{type: "user", timestamp: $ts, message: {content: [{type: "tool_result", tool_use_id: $id, content: $t, is_error: $e}]}}'; }
note() { jq -nc --arg ts "$(ts "$1")" --arg c "<task-notification>
<task-id>b1</task-id>
<tool-use-id>$2</tool-use-id>
<status>$3</status>
</task-notification>" '{type: "queue-operation", operation: "enqueue", timestamp: $ts, content: $c}'; }
done_() { printf '{"type":"assistant","timestamp":"%s","message":{"content":[{"type":"text","text":"Done."}]}}\n' "$(ts "$1")"; }
notes() { jq -nc --arg ts "$(ts "$1")" --arg c "$2" '{type: "user", origin: {kind: "task-notification"}, timestamp: $ts, message: {content: $c}}'; }
nb() { printf '<task-notification>\n<tool-use-id>%s</tool-use-id>\n<status>completed</status>\n</task-notification>' "$1"; }
# check WANT CASE [SINCE]: the transcript on stdin classifies as WANT
check() { local got; got=$(jq -rRn --argjson since "${3:-$since}" -f "$here/session-idle.jq") || got="jq failed"
  [ "$got" = "$1" ] || { echo "idle, $2: $got, want $1"; exit 1; }; }
ms() { jq -n --arg t "$1" '($t | sub("\\.[0-9]+"; "") | fromdateiso8601) * 1000 + ($t | capture("\\.(?<f>[0-9]+)").f | tonumber)'; }
bg='{"run_in_background":true,"command":"sleep 9"}'
{ turn 1 'Work on ABC-12'; echo 'not json'; done_ 2; } | check idle 'a finished turn'
{ turn 1 'Work on ABC-12'; use 2 t1 mcp__session-orchestration__reply; res 3 t1 sent; done_ 4; } | check replied 'the reply tool'
{ turn 1 'Work on ABC-12'; use 2 t1 SendMessage; res 3 t1 sent; done_ 4; } | check replied 'SendMessage'
{ turn 1 'Session task: retro run'; use 2 t1 Bash '{"command":"/p/skills/retro/retro-run --join /r/retro/project-7"}'; res 3 t1 'writer waits for: waste'; done_ 4; } |
  check replied 'a retro section that joined'
{ turn 1 'Session task: retro run'; use 2 t1 Bash '{"command":"/p/skills/retro/retro-run --status /r"}'; res 3 t1 ok; done_ 4; } | check idle 'retro-run without --join'
{ turn 1 'Work on ABC-12'; use 2 t1 SendMessage; res 3 t1 sent; turn 4 'And ABC-13'; done_ 5; } | check idle 'a reply in an earlier turn'
{ turn 1 'Work on ABC-12'; use 2 t1 Bash "$bg"; res 3 t1 'Command running in background with ID: b1'; done_ 4; } |
  check waiting 'a background Bash, no notification'
{ turn 1 'Work on ABC-12'; use 2 t1 Bash "$bg"; res 3 t1 'Command running in background with ID: b1'; note 4 t1 completed; done_ 5; } |
  check idle 'a background Bash, completed'
{ turn 1 'Work on ABC-12'; use 2 t1 Bash '{"command":"make"}'; res 3 t1 'Command was moved to background with ID: b1'; done_ 4; } |
  check waiting 'a Bash moved to background (the short wording)'
{ turn 1 'Work on ABC-12'; use 2 t1 Monitor '{"command":"tail -f log"}'; res 3 t1 'Monitor started'; done_ 4; } | check waiting 'a pending Monitor'
{ turn 1 'Work on ABC-12'; use 2 t1 Bash "$bg"; res 3 t1 'Permission denied' true; done_ 4; } | check idle 'a failed launch'
{ turn 1 'Work on ABC-12'; use 2 t1 Agent '{"prompt":"x"}'; res 3 t1 'Async agent launched. Running in the background as @a1'; done_ 4; } |
  check waiting 'a backgrounded Agent, pending'
{ turn 1 'Work on ABC-12'; use 2 t1 Agent '{"prompt":"x"}'; res 3 t1 'The agent found 3 files'; done_ 4; } | check idle 'a foreground Agent'
{ turn 1 'Work on ABC-12'; use 2 t1 Agent '{"prompt":"x","run_in_background":true}'; done_ 3; } | check waiting 'an Agent started in the background, no result yet'
{ turn 1 'Work on ABC-12'; use 2 t1 Bash "$bg"; res 3 t1 'Command running in background with ID: b1'; done_ 4; } |
  check idle 'a background start before since' "$(ms 2026-01-01T10:00:05.000Z)"
{ turn 1 'Work on ABC-12'; use 2 t1 Bash "$bg"; res 3 t1 'Command running in background with ID: b1'; done_ 4; } |
  check waiting 'a background start in the same second as since, after it' "$(ms 2026-01-01T10:00:02.100Z)"
# Stopped with TaskStop: never notified, ended all the same; a failed stop leaves it running.
{ turn 1 'Work on ABC-12'; use 2 t1 Bash "$bg"; res 3 t1 'Command running in background with ID: b1'
  use 4 t2 TaskStop '{"task_id":"b1"}'; res 5 t2 'Successfully stopped task: b1'; done_ 6; } | check idle 'a background Bash stopped'
{ turn 1 'Work on ABC-12'; use 2 t1 Bash "$bg"; res 3 t1 'Command running in background with ID: b1'
  use 4 t2 TaskStop '{"task_id":"b1"}'; res 5 t2 'No task b1' true; done_ 6; } | check waiting 'a failed stop'
# A notification only as a user row (a resumed transcript), and two in one enqueue.
{ turn 1 'Work on ABC-12'; use 2 t1 Bash "$bg"; res 3 t1 'Command running in background with ID: b1'; notes 4 "$(nb t1)"; done_ 5; } |
  check idle 'notified in a user row'
{ turn 1 'Work on ABC-12'; use 2 t1 Bash "$bg"; res 3 t1 'Command running in background with ID: b1'
  use 4 t2 Bash "$bg"; res 5 t2 'Command running in background with ID: b2'
  jq -nc --arg c "$(nb t1)$(nb t2)" '{type: "queue-operation", operation: "enqueue", content: $c}'; done_ 6; } | check idle 'two notifications in one enqueue'
# A failed send isn't a reply; a compact summary or a slash command after the reply starts no new turn, but a
# notification resumes it: a reply before that doesn't cover what came after.
{ turn 1 'Work on ABC-12'; use 2 t1 SendMessage; res 3 t1 '{"success":false,"message":"No agent named x"}'; done_ 4; } | check idle 'a failed SendMessage'
{ turn 1 'Work on ABC-12'; use 2 t1 mcp__session-orchestration__reply; res 3 t1 'failed' true; done_ 4; } | check idle 'a failed reply'
{ turn 1 'Work on ABC-12'; use 2 t1 SendMessage; res 3 t1 sent; echo '{"type":"user","isCompactSummary":true,"message":{"content":"Summary"}}'
  echo '{"type":"user","message":{"content":"<command-name>/reload-plugins</command-name>"}}'; done_ 5; } | check replied 'a reply, then a summary and /reload-plugins'
{ turn 1 'Work on ABC-12'; use 2 t1 SendMessage; res 3 t1 sent; notes 4 "$(nb t0)"; done_ 5; } | check idle 'a reply, then a notification, no reply'
{ turn 1 'Work on ABC-12'; notes 2 "$(nb t0)"; use 3 t1 SendMessage; res 4 t1 sent; done_ 5; } | check replied 'a notification, then a reply'
# A foreground Bash moved to the background past its timeout; a background Agent stopped by its agentId.
{ turn 1 'Work on ABC-12'; use 2 t1 Bash '{"command":"make"}'; res 3 t1 'Command did not complete within its 120s timeout and was moved to the background (ID: b1)'; done_ 4; } |
  check waiting 'a Bash moved to the background past its timeout'
{ turn 1 'Work on ABC-12'; use 2 t1 Agent '{"prompt":"x","run_in_background":true}'; res 3 t1 'Async agent launched successfully.
agentId: a1b2 (internal ID)'; use 4 t2 TaskStop '{"task_id":"a1b2"}'; res 5 t2 'Successfully stopped task: a1b2'; done_ 6; } |
  check idle 'a background Agent stopped'
# --watch's idle tick: the session files ($tmp/cfg/sessions), each one's transcript in $proj; a live pid (sleep), a
# dead one. Only a project background session idle for a tick, whose turn neither replied nor waits, is printed. The
# live one outlives a slow run (a loaded machine takes 400 s+): once dead, its reused pid reports sessions at random.
sleep 3600 & live=$!; trap 'kill $live 2>/dev/null || true; rm -rf "$tmp"' EXIT
sleep 0 & dead=$!; wait "$dead" || true
uid() { echo "$1$1$1$1$1$1$1$1-0000-0000-0000-000000000000"; }
old=$(( $(date +%s) * 1000 - 600000 )) fresh=$(( $(date +%s) * 1000 + 3600000 )); mkdir -p "$tmp/cfg/sessions"
# sf N LETTER NAME KIND STATUS [PID] [UPDATED_MS] [CWD]: session file N.json for $(uid LETTER), its turn idle
sf() { jq -nc --arg id "$(uid "$2")" --arg n "$3" --arg k "$4" --arg s "$5" --argjson pid "${6:-$live}" --argjson upd "${7:-$old}" \
    --arg cwd "${8:-$root}" --argjson st "$since" \
    '{pid: $pid, sessionId: $id, cwd: $cwd, startedAt: $st, kind: $k, status: $s, statusUpdatedAt: $upd, name: $n}' > "$tmp/cfg/sessions/$1.json"
  { turn 1 'Work on ABC-12'; done_ 2; } > "$proj/$(uid "$2").jsonl"; }
sf 01 a alpha bg idle; sf 02 b beta bg idle "" "" "$root/wt"
sf 03 c replied bg idle; { turn 1 'Work on ABC-12'; use 2 t1 SendMessage; res 3 t1 sent; done_ 4; } > "$proj/$(uid c).jsonl"
sf 04 d waiting bg idle; { turn 1 'Work on ABC-12'; use 2 t1 Bash "$bg"; res 3 t1 'Command running in background with ID: b1'; done_ 4; } > "$proj/$(uid d).jsonl"
sf 05 e busy bg busy; sf 06 f shell bg shell; sf 07 g inter interactive idle; sf 08 h dead bg idle "$dead"
sf 09 i other bg idle "" "" "$root-other"; sf 10 j "$(basename "$root")-coordinator" bg idle; sf 11 k task-prev-1 bg idle
sf 12 l caller bg idle; sf 13 m fresh bg idle "" "$fresh"; sf 15 o sub-coordinator bg idle "" "" "$root/sub"
run --changes >/dev/null; out=$(CLAUDE_CODE_SESSION_ID=$(uid l) SESSION_STATUS_TICK_S=1 run --watch --every 30) ||
  { echo "idle tick, exit $?: $out"; exit 1; }
[ "$out" = "$(printf 'Idle: alpha (aaaaaaaa): Done.\nIdle: beta (bbbbbbbb): Done.')" ] || { echo "idle tick printed: $out"; exit 1; }
[ "$(cut -f1 "$tmp/.cache/session-status/"*.idle)" = "$(printf '%s\n' "$(uid a)" "$(uid b)" "$(uid c)" "$(uid d)")" ] ||
  { echo "idle tick recorded: $(cat "$tmp/.cache/session-status/"*.idle)"; exit 1; }
# A second tick prints only the new idle session: a turn already reported isn't printed again.
sf 14 n new bg idle; run --changes >/dev/null
out=$(CLAUDE_CODE_SESSION_ID=$(uid l) SESSION_STATUS_TICK_S=1 run --watch --every 30) && [ "$out" = 'Idle: new (nnnnnnnn): Done.' ] ||
  { echo "second idle tick printed: $out"; exit 1; }
# events.idle batch: a tick holds the Idle: line, which wakes the watcher once events.batch_s old, under Batched events.
sf 22 v quiet bg idle; run --changes >/dev/null; echo '{"events": {"idle": "batch", "batch_s": 1}}' > "$root/.claude/coordination.local.json"
out=$(CLAUDE_CODE_SESSION_ID=$(uid l) SESSION_STATUS_TICK_S=1 run --watch --every 30) &&
  [ "$out" = "$(printf '%s\n%s' 'Batched events (config events.<type> batch, held up to events.batch_s):' 'Idle: quiet (vvvvvvvv): Done.')" ] ||
  { echo "events.idle batch: $out"; exit 1; }
rm "$root/.claude/coordination.local.json" "$tmp/cfg/sessions/22.json"
# A sub-coordinator (ABC-7-coordinator) reads idle to the parent's watcher, its chunk (ABC-7-c1) doesn't: that is the
# sub's watcher's (--watch ABC-7), which shows only ABC-7's sessions, under its own seen file.
sf 16 p ABC-7-coordinator bg idle; sf 17 q ABC-7-c1 bg idle; sf 18 r ABC-8-c1 bg idle; run --changes >/dev/null; run --changes ABC-7 >/dev/null
out=$(CLAUDE_CODE_SESSION_ID=$(uid l) SESSION_STATUS_TICK_S=1 run --watch --every 30) &&
  [ "$out" = "$(printf 'Idle: ABC-7-coordinator (pppppppp): Done.\nIdle: ABC-8-c1 (rrrrrrrr): Done.')" ] || { echo "idle, the parent's: $out"; exit 1; }
out=$(CLAUDE_CODE_SESSION_ID=$(uid p) SESSION_STATUS_TICK_S=1 run --watch --every 30 ABC-7) && [ "$out" = 'Idle: ABC-7-c1 (qqqqqqqq): Done.' ] ||
  { echo "idle, the sub's: $out"; exit 1; }
# Stalled: one listed busy past STALL_S whose turn ended on a stream error, quiet since (t: the machine slept), and one
# idle whose turn the system stopped (u: Interrupt's .stop) wake as Stalled:, once. Busy past STALL_S on a plain turn
# (e, above) is a long turn: never printed, never recorded.
sf 20 t slept bg busy; sf 21 u sys-stop bg idle
{ turn 1 'Work on ABC-12'; printf '{"type":"assistant","isApiErrorMessage":true,"apiError":"computer_slept","message":{"model":"<synthetic>","content":[{"type":"text","text":"Request was aborted."}]}}\n'; } > "$proj/$(uid t).jsonl"
touch -t "$(date -d "-1 hours" +%Y%m%d%H%M 2>/dev/null || date -v-1H +%Y%m%d%H%M)" "$proj/$(uid t).jsonl"
mkdir -p "$tmp/.cache/session-status/blocked"; echo "{\"time\":$(date +%s),\"source\":\"system\",\"reason\":\"stop\"}" > "$tmp/.cache/session-status/blocked/$(uid u).stop"
run --changes >/dev/null; out=$(CLAUDE_CODE_SESSION_ID=$(uid l) SESSION_STATUS_TICK_S=1 run --watch --every 30) &&
  [ "$out" = "$(printf 'Stalled: slept (tttttttt): its turn ended on an API error (computer_slept): message it to continue\nStalled: sys-stop (uuuuuuuu): stopped by the system: message it to continue')" ] &&
  grep -q "^$(uid t)" "$tmp/.cache/session-status/"*.idle && grep -q "^$(uid u)" "$tmp/.cache/session-status/"*.idle &&
  ! grep -q "^$(uid e)" "$tmp/.cache/session-status/"*.idle || { echo "stalled tick printed: $out"; exit 1; }
[ "$(SESSION_STATUS_TICK_S=x run --watch)" = "SESSION_STATUS_TICK_S needs a positive number of seconds" ] || { echo "bad tick accepted"; exit 1; }
# The 5-hour limit: --launch --due (each unscoped watcher tick) queues one resume for a live bg session whose last
# message is the limit row, due resetsAt + 1 minute; the limit row of a message that came during the wait, and later
# ticks, queue nothing more. Come due, a session still on that row goes to the outbox (the pane sends it), waking no
# one; one resumed meanwhile is skipped.
e=$tmp/.cache/session-status/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$root") lid=$(uid s)
limit() { printf '{"type":"assistant","quotaLimits":{"status":"rejected","rateLimitType":"five_hour","resetsAt":%s},"message":{"model":"<synthetic>","content":[{"type":"text","text":"You'"'"'ve hit your 5-hour limit"}]}}\n{"type":"system","subtype":"turn_duration"}\n' "$1" >> "$proj/$lid.jsonl"; }
accounts_claude; setacct cfg "$(sess "$lid" stuck busy "$live")"
sf 19 s stuck bg busy; r=$(( $(date +%s) + 3600 )); limit "$r"
due() { CLAUDE_CODE_SESSION_ID=$(uid l) run --launch --due 2>/dev/null; }
out=$(due) && [ -z "$out" ] && [ "$(jq -r '"\(.name) \(.due) \(.send)"' "$e.launches")" = "resume:stuck:ssssssss $(( r + 60 )) $lid" ] &&
  [[ $(run --launch --list) == "resume:stuck:ssssssss · resume · "*" · after its 5-hour limit resets" ]] || { echo "limit resume not queued: $out $(cat "$e.launches")"; exit 1; }
turn 3 'a message during the wait' >> "$proj/$lid.jsonl"; limit "$r"
[ -z "$(due)" ] && [ "$(grep -c . "$e.launches")" = 1 ] || { echo "limit resume queued twice: $(cat "$e.launches")"; exit 1; }
# --now before the reset: refused, kept queued; the stopped-by-limit session isn't an Idle: line either
rc=0; out=$(run --launch --now resume:stuck:ssssssss) || rc=$?
[ "$rc" = 1 ] && [[ $out == *'kept queued, nothing sent' ]] && [ "$(grep -c . "$e.launches")" = 1 ] && [ ! -s "$e.outbox" ] || { echo "--now before the reset: $rc $out"; exit 1; }
# a hit whose reset has passed: queued and, due at once, sent through the outbox in the same run, waking no one
# (listed idle, cold and over 100K: it goes on with its own work, so it isn't refused as new work is)
setacct cfg "$(sess "$lid" stuck idle "$live")"
echo '{"type":"assistant","message":{"usage":{"input_tokens":150000}}}' >> "$proj/$lid.jsonl"
p=$(( $(date +%s) - 120 )); limit "$p"
out=$(SESSION_STATUS_FRESH_IDLE_S=-1 due) && [ -z "$out" ] && [ "$(jq -r .reset "$e.launches")" = "$r" ] && [ "$(cut -f2,3,4 "$e.outbox")" = "$(printf '%s\tstuck\t"stuck" (ssssssss) 5-hour limit reset' "$lid")" ] &&
  [[ $(cut -f5 "$e.outbox") == 'The 5-hour limit reset: continue. '* ]] && [ -z "$(due)" ] && [ "$(grep -c . "$e.outbox")" = 1 ] || { echo "limit resume not sent: $out $(cat "$e.outbox")"; exit 1; }
setacct cfg "$(sess "$lid" stuck busy "$live")"
# resumed before it came due (a reply after the row), or stopped meanwhile (no live process): nothing sent
: > "$e.outbox"; : > "$e.launches"; p=$(( p - 60 )); limit "$p"; done_ 5 >> "$proj/$lid.jsonl"
jq -cn --argjson r "$p" --arg id "$lid" --arg f "$proj/$lid.jsonl" '{due: 1000, name: "resume:stuck:ssssssss", kind: "resume", send: $id, session: "stuck", reset: $r, file: $f, text: "T"}' > "$e.launches"
[ -z "$(due)" ] && [ ! -s "$e.launches" ] && [ ! -s "$e.outbox" ] || { echo "a resumed session got the limit resume: $(cat "$e.outbox")"; exit 1; }
limit "$p"; jq -cn --argjson r "$p" --arg id "$lid" --arg f "$proj/$lid.jsonl" '{due: 1000, name: "resume:stuck:ssssssss", kind: "resume", send: $id, session: "stuck", reset: $r, file: $f, text: "T"}' > "$e.launches"
rm "$tmp/cfg/sessions/19.json"
[ -z "$(due)" ] && [ ! -s "$e.launches" ] && [ ! -s "$e.outbox" ] || { echo "a stopped session got the limit resume: $(cat "$e.outbox")"; exit 1; }
# A cold cache: the caller (l), its last reply older than SESSION_STATUS_COLD_S at COLD_CTX or more (that reply's
# usage) on the 1h cache, its session file idle or shell, wakes with Cache: (keep warm) and stamps reply-due's .note.
# On the 5m cache, under COLD_CTX, with handoff.at.coordinator 0, with the caller busy (mid-turn), idle less than
# COLD_S or past the 1h TTL, or past COLD_MAX_S, nothing: a held report left in the inbox ends those watches at the
# first tick, after the check, and no .cold file is written. With a held report and a due wake, the reports alone.
# COLD_S 900 here, the reply 20 minutes old: the run's own minutes stay far from the TTL.
mkdir -p "$tmp/replies"; echo "Replies folder: \`$tmp/replies\`" > "$root/CLAUDE.local.md"
held1() { printf '\n## 1 · unread · 01-01 00:00 · from w · held\nPROJ-1 · done\n' > "$tmp/replies/coordinator-inbox.md"; }
ago() { touch -t "$(date -d "-$1 minutes" +%Y%m%d%H%M.%S 2>/dev/null || date -v-"$1"M +%Y%m%d%H%M.%S)" "$proj/$(uid l).jsonl"; }
iso() { date -u -d "-$1 minutes" +%Y-%m-%dT%H:%M:%S.123Z 2>/dev/null || date -u -v-"$1"M +%Y-%m-%dT%H:%M:%S.123Z; }
# reply TTL [MIN]: a reply at 120K context whose cache write is on the TTL cache, MIN (20) minutes ago
reply() { printf '{"type":"assistant","timestamp":"%s","message":{"usage":{"input_tokens":5,"cache_read_input_tokens":117000,"cache_creation_input_tokens":3000,"cache_creation":{"ephemeral_%s_input_tokens":3000}},"content":[{"type":"text","text":"Done."}]}}\n' "$(iso "${2:-20}")" "$1" >> "$proj/$(uid l).jsonl"; ago "${2:-20}"; }
# row MIN JSON: a row written MIN minutes ago (the file's mtime)
row() { echo "$2" >> "$proj/$(uid l).jsonl"; ago "$1"; }
cold() { CLAUDE_CODE_SESSION_ID=$(uid l) SESSION_STATUS_TICK_S=1 SESSION_STATUS_COLD_S=900 SESSION_STATUS_COLD_CTX=${1:-} run --watch --every 30; }
cf=$tmp/.cache/session-status/$(uid l).cold nf=$tmp/.cache/session-status/handoff-$(uid l).note
quiet() { held1; rm -f "$cf"; run --changes >/dev/null; out=$(cold "${2:-}") && [[ $out == 'Held messages'* && $out != *Cache:* ]] && [ ! -e "$cf" ] || { echo "cold cache, $1: $out"; exit 1; }; }
st() { jq -c --arg s "$1" '.status = $s' "$tmp/cfg/sessions/12.json" > "$tmp/s12" && mv "$tmp/s12" "$tmp/cfg/sessions/12.json"; }
reply 5m; quiet 'the 5m cache'
# the caller reads shell while its watcher (a background shell) runs: the state it is always in at this check
reply 1h; st shell; rm -f "$nf"; run --changes >/dev/null; out=$(cold) && [[ $out == 'Cache: idle 2'[0-9]'m at 120K context. Re-arm the watcher and end the turn, nothing else'* ]] && [ -e "$nf" ] || { echo "cold cache: $out"; exit 1; }
# again after the wake's turn (a reply within 5 minutes after the last wake): the idle counts from before it,
# and past SESSION_STATUS_COLD_MAX_S (6 h) it stops
read -r _ m0 < "$cf"   # m0: the last reply's time, as the wake read it
echo "$(( m0 - 60 )) $(( m0 - 3600 ))" > "$cf"; run --changes >/dev/null; out=$(cold) && [[ $out == 'Cache: idle 8'[0-9]'m at 120K'* ]] || { echo "cold cache, repeat: $out"; exit 1; }
echo "$(( m0 - 60 )) $(( m0 - 21600 ))" > "$cf"; held1; run --changes >/dev/null; out=$(cold) && [[ $out == 'Held messages'* && $out != *Cache:* ]] && [ "$(cat "$cf")" = "$(( m0 - 60 )) $(( m0 - 21600 ))" ] || { echo "cold cache, past COLD_MAX_S: $out"; exit 1; }
# a wake longer ago than 5 minutes before the last reply: a new idle, counted from that reply; with a held report
# waiting, the wake is the reports (no Cache: line, no .note stamp)
echo "$(( m0 - 400 )) $(( m0 - 21600 ))" > "$cf"; held1; rm -f "$nf"; run --changes >/dev/null; out=$(cold) && [[ $out == 'Held messages'* && $out != *Cache:* ]] && [ ! -e "$nf" ] && [ "$(cut -d' ' -f2 "$cf")" = "$m0" ] || { echo "cold cache, new idle with a report: $out"; exit 1; }
quiet 'under COLD_CTX' 200000
echo '{"handoff": {"at": {"coordinator": 0}}}' > "$root/.claude/coordination.local.json"; quiet 'handoff.at.coordinator 0'
rm "$root/.claude/coordination.local.json"; st busy; quiet 'the caller busy'
st idle; reply 1h 61; quiet 'past the TTL (a late tick)'
# the reply's clock, not the file's: an untimed bookkeeping row written since neither brings a wake past the TTL nor
# puts one off, and an error row (no usage) is no reply
row 20 '{"type":"cost-state"}'; quiet 'past the TTL, a bookkeeping row since'
# warm WHAT: a wake is due, its idle start 20 minutes ago (the held report ends the watch either way: no hang)
warm() { held1; rm -f "$cf"; run --changes >/dev/null; out=$(cold) && [ -e "$cf" ] && [ $(( ($(date +%s) - $(cut -d' ' -f2 "$cf")) / 600 )) = 2 ] || { echo "cold cache, $1: $out $(cat "$cf" 2>&1)"; exit 1; }; }
reply 1h; row 0 '{"type":"cost-state"}'; warm 'a bookkeeping row since the reply'
row 0 '{"type":"assistant","timestamp":"'"$(iso 0)"'","isApiErrorMessage":true,"message":{"usage":{"input_tokens":0},"content":[]}}'; warm 'an error row since the reply'
# a turn cut off before its reply, once the last reply's hour is over: from its prompt, a peer session's too. A slash
# command, an interrupt, a compact summary or a prompt an API error answered (first here: it resets the rest) is none
say() { row 0 '{"type":"user","timestamp":"'"$(iso 20)"'",'"$1"'}'; }
reply 1h 100; say '"message":{"content":"go on"}'; row 0 '{"type":"assistant","timestamp":"'"$(iso 20)"'","isApiErrorMessage":true,"message":{"usage":{"input_tokens":0},"content":[]}}'
say '"message":{"content":"<command-name>/reload-plugins</command-name>"}'
say '"message":{"content":[{"type":"text","text":"[Request interrupted by user]"}]}'
say '"isCompactSummary":true,"message":{"content":"a summary"}'
quiet 'a failed prompt, a slash command, an interrupt and a compact summary past the TTL'
say '"message":{"content":"go on"}'; row 0 '{"type":"cost-state"}'; warm 'a turn cut off before its reply'
reply 1h 65; say '"isMeta":true,"origin":{"kind":"peer"},"message":{"content":"a report"}'; warm "a peer's turn cut off, under an hour after the reply"
reply 1h 0; quiet 'idle less than COLD_S'
# at the account's 5-hour limit: no Cache: wake (it would only land after the reset, with the cache cold); below the
# limit or with a stale (past reset) reading it still wakes
u5=$tmp/.cache/session-status/usage/cfg.five; mkdir -p "${u5%/*}"; now=$(date +%s)
reply 1h; printf '100\t%s\n' $(( now + 3600 )) > "$u5"; quiet 'at the 5-hour limit'
printf '99.7\t%s\n' $(( now + 3600 )) > "$u5"; rm -f "$cf"; run --changes >/dev/null; out=$(cold) && [[ $out == 'Cache: idle 2'[0-9]'m at 120K'* ]] || { echo "cold cache, below 5-hour limit: $out"; exit 1; }
printf '100\t%s\n' $(( now - 60 )) > "$u5"; rm -f "$cf"; run --changes >/dev/null; out=$(cold) && [[ $out == 'Cache: idle 2'[0-9]'m at 120K'* ]] || { echo "cold cache, stale 5-hour reading: $out"; exit 1; }
rm -f "$u5"
# In the app: Cache: wake agrees with SKILL.md Watching (one line on what waits on the user, no watcher or cache named).
cold_hosted() { CLAUDE_CODE_SESSION_ID=$(uid l) SESSION_STATUS_TICK_S=1 SESSION_STATUS_COLD_S=900 hosted "$1" --watch --every 30; }
rm -f "$cf" "$nf"; run --changes >/dev/null
out=$(cold_hosted app) && [[ $out == 'Cache: idle 2'[0-9]"m at 120K context. Re-arm the watcher and end the turn with one line on what waits on the user, and don't name the watcher or the cache:"* ]] && [ -e "$nf" ] || { echo "cold cache in the app: $out"; exit 1; }
rm -f "$cf" "$nf"; run --changes >/dev/null
out=$(cold_hosted nested) && [[ $out == 'Cache: idle 2'[0-9]'m at 120K context. Re-arm the watcher and end the turn, nothing else'* ]] && [ -e "$nf" ] || { echo "cold cache nested in app: $out"; exit 1; }
rm -r "$tmp/replies" "$root/CLAUDE.local.md"
kill "$live"
fi

if section keep-awake; then
# config keep_awake: the project's own watcher holds one caffeinate (a stub logging its pid and args, living while the
# -w pid does) while the rule holds. any (the default): a busy bg worker, or a queued start; marked: only a worker
# --launch --insomniac marked; off: none. Gone within a tick once no worker works, and with a killed watcher.
wpid=
stopw() { [ -n "${wpid:-}" ] || return 0; kill -9 -"$wpid" 2>/dev/null || true; wait "$wpid" 2>/dev/null || true
  local i=0; while kill -0 -"$wpid" 2>/dev/null && [ $i -lt 50 ]; do i=$((i + 1)); sleep 0.1; done; wpid=; }
sleep 3600 & live=$!; trap 'kill $live 2>/dev/null || true; wait $live 2>/dev/null || true; stopw; rm -rf "$tmp"' EXIT
mkdir -p "$tmp/cfg/sessions"; cl=$root/.claude/coordination.local.json e=$tmp/.cache/session-status/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$root")
printf '#!/bin/sh\necho "$$ $*" >> %s/caff\nwhile [ $# -gt 0 ]; do [ "$1" = -w ] && w=$2; shift; done\nwhile kill -0 "$w" 2>/dev/null; do sleep 0.2; done\n' "$tmp" > "$tmp/bin/caffeinate"
chmod +x "$tmp/bin/caffeinate"
# w STATUS: the worker's session file, atomically (its last turn replied: an idle one wakes no one)
w() { jq -nc --arg s "$1" --argjson pid "$live" --arg cwd "$root" '{pid: $pid, sessionId: "w0000000-0000-0000-0000-000000000000", cwd: $cwd,
  startedAt: 0, kind: "bg", status: $s, statusUpdatedAt: 0, name: "ABC-5-fix"}' > "$tmp/w.json" && mv "$tmp/w.json" "$tmp/cfg/sessions/1.json"; }
printf '%s\n' '{"type":"user","timestamp":"2026-01-01T10:00:01Z","message":{"content":"Work on ABC-5"}}' \
  '{"type":"assistant","timestamp":"2026-01-01T10:00:02Z","message":{"content":[{"type":"tool_use","id":"t1","name":"SendMessage","input":{}}]}}' \
  '{"type":"user","timestamp":"2026-01-01T10:00:03Z","message":{"content":[{"type":"tool_result","tool_use_id":"t1","content":"sent"}]}}' > "$proj/w0000000-0000-0000-0000-000000000000.jsonl"
alive() { local p n=0; while read -r p _; do ! kill -0 "$p" 2>/dev/null || n=$((n + 1)); done < <([ ! -f "$tmp/caff" ] || cat "$tmp/caff"); echo $n; }
# alive_w WHAT: assert the watcher still runs, printing its output if it exited
alive_w() { kill -0 "$wpid" 2>/dev/null || { echo "keep-awake, $1: watcher ($wpid) exited; log: $(cat "$tmp/caff" 2>/dev/null); watch: $(cat "$tmp/w.out" 2>/dev/null)"; exit 1; }; }
# until_ N WHAT [dead]: caffeinates alive reach N within 30 s (unless `dead`, fail at once if the watcher exited)
until_() { local i=0; [ "${3:-}" = dead ] || alive_w "$2"
  while [ "$(alive)" != "$1" ]; do [ "${3:-}" = dead ] || alive_w "$2"; i=$((i + 1))
    [ $i -lt 150 ] || { echo "keep-awake, $2: $(alive) alive, want $1; log: $(cat "$tmp/caff" 2>/dev/null); watch: $(cat "$tmp/w.out" 2>/dev/null)"; exit 1; }
    sleep 0.2; done
  [ "${3:-}" = dead ] || alive_w "$2"; }
# watch_: start the watcher in its own process group (exact pid in $wpid, output kept in $tmp/w.out) so stopw cleans up
# the whole tree before rm -rf, and a failed check shows why a watcher exited.
watch_() { run --changes >/dev/null; : > "$tmp/w.out"
  (cd "$root" && exec env HOME="$tmp" XDG_STATE_HOME="$tmp/state" CLAUDE_CONFIG_DIR="$tmp/cfg" PATH="$tmp/bin:$PATH" \
    CLAUDE_CODE_SESSION_ID=c0000000-0000-0000-0000-000000000000 SESSION_STATUS_TICK_S=1 \
    perl -e 'setpgrp(0, 0); exec @ARGV' "$here/session-status" --watch --every 777) >"$tmp/w.out" 2>&1 &
  wpid=$!; }
w busy; watch_; until_ 1 'any, a busy worker'
sleep 3; alive_w 'any, steady'; [ "$(grep -c . "$tmp/caff")" = 1 ] && grep -q -- " -i -s -w $wpid\$" "$tmp/caff" || { echo "keep-awake: more than one, or flags: $(cat "$tmp/caff")"; exit 1; }
w idle; until_ 0 'any, the worker idle'
# a stalled worker (listed busy for good after its turn ended on computer_slept) doesn't; events.stalled off so
# idle_check doesn't wake and end the watcher on the same stall
echo '{"events": {"stalled": "off"}}' > "$tmp/cl" && mv "$tmp/cl" "$cl"
wt=$proj/w0000000-0000-0000-0000-000000000000.jsonl; cp "$wt" "$tmp/wt"
{ cat "$tmp/wt"; echo '{"type":"assistant","isApiErrorMessage":true,"apiError":"computer_slept","message":{"content":[{"type":"text","text":"x"}]}}'; } > "$tmp/wt.stalled"
touch -t 202601010000 "$tmp/wt.stalled"; mv "$tmp/wt.stalled" "$wt"
w busy; sleep 3; alive_w 'any, stalled worker'; [ "$(alive)" = 0 ] || { echo "keep-awake: a stalled worker kept it awake"; exit 1; }
w idle; cp "$tmp/wt" "$tmp/wt.ok" && mv "$tmp/wt.ok" "$wt"; rm "$cl"
# a queued start (not failed) holds it too
echo '{"due": 9999999999, "name": "ABC-6-x", "kind": "build"}' > "$tmp/l" && mv "$tmp/l" "$e.launches"; until_ 1 'any, a queued start'
echo '{"due": 9999999999, "name": "ABC-6-x", "kind": "build", "failed": "boom"}' > "$tmp/l" && mv "$tmp/l" "$e.launches"; until_ 0 'any, a failed start'
# a killed watcher (SIGKILL: no trap) leaves none behind; wait reaps $wpid so caffeinate's kill -0 sees it gone
w busy; until_ 1 'any, busy again'; kill -9 "$wpid"; wait "$wpid" 2>/dev/null || true; until_ 0 'a killed watcher' dead
stopw; : > "$tmp/caff"
echo '{"keep_awake": "marked"}' > "$tmp/cl" && mv "$tmp/cl" "$cl"; watch_; sleep 4; alive_w 'marked, unmarked worker'; [ "$(alive)" = 0 ] || { echo "keep-awake, marked: an unmarked worker kept it awake"; exit 1; }
echo ABC-5-fix > "$tmp/ins" && mv "$tmp/ins" "$e.insomniac"; until_ 1 'marked, a marked worker'; stopw; until_ 0 'marked, the watcher stopped' dead
echo '{"keep_awake": "off"}' > "$tmp/cl" && mv "$tmp/cl" "$cl"; : > "$tmp/caff"; watch_; sleep 4; alive_w 'off'; [ ! -s "$tmp/caff" ] || { echo "keep-awake, off: $(cat "$tmp/caff")"; exit 1; }
stopw
# no caffeinate (not macOS): one notice, once per machine, and nothing else
rm "$cl"; [ "$(run --config keep_awake)" = any ] || { echo "keep_awake default: $(run --config keep_awake)"; exit 1; }
echo '{"keep_awake": "sometimes"}' > "$cl"; [ "$(run --config keep_awake 2>/dev/null)" = any ] || { echo "keep_awake: a bad value"; exit 1; }; rm "$cl"
nocaff() {
  rm -f "$e.watching"
  (cd "$root" && exec env HOME="$tmp" XDG_STATE_HOME="$tmp/state" CLAUDE_CONFIG_DIR="$tmp/cfg" PATH="$tmp/bin:$PATH" \
    CLAUDE_CODE_SESSION_ID=c0000000-0000-0000-0000-000000000000 SESSION_STATUS_TICK_S=1 SESSION_STATUS_CAFFEINATE=no-such-caffeinate \
    perl -e 'setpgrp(0, 0); exec @ARGV' "$here/session-status" --watch --every 777) >/dev/null 2>"$tmp/n.err" &
  wpid=$!
  local i=0; while [ ! -f "$e.watching" ] && [ $i -lt 100 ]; do i=$((i + 1)); sleep 0.1; done
  sleep 2; stopw; grep -c "no caffeinate here" "$tmp/n.err" || :
}
[ "$(nocaff)" = 1 ] && [ "$(nocaff)" = 0 ] || { echo "keep-awake: the no-caffeinate notice"; exit 1; }
kill "$live"
fi

if section docs; then
# The docs watch: a Notices line per watched page a listed doc's reviewed list lacks; the index fetched once a day.
cat > "$tmp/bin/curl" <<EOF
#!/bin/sh
echo x >> $tmp/curls
case "\$*" in
  *platform*) printf '%s\n' '- [O](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/overview.md)' \
    '- [X](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-x.md)' \
    '- [T](https://platform.claude.com/docs/en/agents-and-tools/tool-use/define-tools.md)' ;;
  *claude.dev*) printf '%s\n' '- [U](https://claude.dev/blog/unhobbling/): [markdown](https://claude.dev/blog/unhobbling.md)' ;;
  *) printf '%s\n' '- [H](https://code.claude.com/docs/en/hooks-guide.md)' '- [C](https://code.claude.com/docs/en/changelog.md)' ;;
esac
EOF
chmod +x "$tmp/bin/curl"
printf '# Rules\n\nLast reviewed 2026-11-19 against: prompt-engineering/overview,\ncc/hooks-guide.\n' > "$root/doc.md"
[ "$(run --config features.docs_watch)" = false ] && [ -z "$(run --config docs_watch.files)" ] || { echo "docs watch: on with no doc"; exit 1; }
echo '{"docs_watch": {"files": ["doc.md", "gone.md"]}}' > "$root/.claude/coordination.local.json"
[ "$(run --config features.docs_watch)" = true ] || { echo "docs watch: off with a doc"; exit 1; }
out=$(run | grep 'docs watch' || true)
[ "$out" = "$(printf '%s\n' '  * docs watch: new page blog/unhobbling, re-review doc.md (offer the user a review-kind session: docs-watch.md, Acting on a notice)' \
  '  * docs watch: new page prompt-engineering/prompting-claude-x, re-review doc.md (offer the user a review-kind session: docs-watch.md, Acting on a notice)' \
  '  * docs watch: gone.md is missing, so nothing is checked against it (tell the user: fix docs_watch.files or its path)')" ] || { echo "docs watch lines: $out"; exit 1; }
run >/dev/null; [ "$(wc -l < "$tmp/curls" | tr -d ' ')" = 3 ] || { echo "docs watch: fetched again within a day"; exit 1; }
echo '{"docs_watch": {"files": ["doc.md"], "pattern": "^cc/"}}' > "$root/.claude/coordination.local.json"
out=$(run | grep 'docs watch' || true)
[ "$out" = '  * docs watch: new page cc/changelog, re-review doc.md (offer the user a review-kind session: docs-watch.md, Acting on a notice)' ] || { echo "docs watch: the pattern override: $out"; exit 1; }
echo '{"features": {"docs_watch": false}, "docs_watch": {"files": ["doc.md"]}}' > "$root/.claude/coordination.local.json"
[ -z "$(run | grep 'docs watch' || true)" ] || { echo "docs watch: on when turned off"; exit 1; }
# A one-line list ends on its own line: a slug in the prose after it isn't reviewed.
printf 'Last reviewed 2026-11-19 against: prompt-engineering/overview.\nSee prompt-engineering/prompting-claude-x.\n' > "$root/doc.md"
echo '{"docs_watch": {"files": ["doc.md"]}}' > "$root/.claude/coordination.local.json"
[ "$(run | grep -c 'prompting-claude-x' || true)" = 1 ] || { echo "docs watch: a one-line list ran on"; exit 1; }
# A "Skipped …:" list clears its pages too, over lines and before the reviewed one; each list is read once, so
# prose naming one later isn't on it.
printf "Skipped, older models' pages:\nprompt-engineering/prompting-claude-x, blog/unhobbling.\nLast reviewed 2026-11-19 against: prompt-engineering/overview.\nUpdate the Last reviewed date against: cc/hooks-guide.\n" > "$root/doc.md"
out=$(run | grep 'docs watch' || true)
[ "$out" = '  * docs watch: new page cc/hooks-guide, re-review doc.md (offer the user a review-kind session: docs-watch.md, Acting on a notice)' ] || { echo "docs watch: the Skipped list: $out"; exit 1; }
# A day on, one site failing keeps the last index (and is tried once that day, not every sweep).
cp "$tmp/.cache/session-status/docs-index.txt" "$tmp/idx.before"; touch -t 202001010000 "$tmp/.cache/session-status/docs-index.tried"
sed -i.bak 's/^  \*) printf/  *) exit 22; printf/' "$tmp/bin/curl"; : > "$tmp/curls"; run >/dev/null; run >/dev/null
cmp -s "$tmp/idx.before" "$tmp/.cache/session-status/docs-index.txt" && [ "$(wc -l < "$tmp/curls" | tr -d ' ')" = 3 ] ||
  { echo "docs watch: a failed fetch replaced the index or was retried"; exit 1; }
# A failed blog alone still updates the docs and keeps the last posts.
mv "$tmp/bin/curl.bak" "$tmp/bin/curl"; sed -i.bak -e 's/^  \*claude.dev\*) printf/  *claude.dev*) exit 22; printf/' -e 's|en/changelog\.md|en/new.md|' "$tmp/bin/curl"
touch -t 202001010000 "$tmp/.cache/session-status/docs-index.tried"; run >/dev/null
grep -qx blog/unhobbling "$tmp/.cache/session-status/docs-index.txt" && grep -qx cc/new "$tmp/.cache/session-status/docs-index.txt" ||
  { echo "docs watch: a failed blog froze the docs or dropped its posts"; exit 1; }
# Off by default; the plugin repo's own project (feedback.repo_dir) watches the plugin's doc; the repo file can't name one.
mkdir -p "$root/plugins/session-orchestration" "$root/.claude/coordination" && touch "$root/plugins/session-orchestration/writing-instructions.md"
echo '{"docs_watch": {"files": ["doc.md"]}}' > "$root/.claude/coordination/coordination.json"; rm "$root/.claude/coordination.local.json"
[ "$(run --config features.docs_watch)" = false ] || { echo "docs watch: the repo file turned it on"; exit 1; }
echo "{\"feedback\": {\"repo_dir\": \"$root\"}}" > "$root/.claude/coordination.local.json"
[ "$(run --config docs_watch.files)" = plugins/session-orchestration/writing-instructions.md ] &&
  [ "$(run --config features.docs_watch)" = true ] || { echo "docs watch: the plugin repo's default"; exit 1; }
# The review watch (features/review-watch.md) is one more source, a person key: an adapter's `reviews` row is a line.
cat > "$root/.claude/session-status-adapter" <<'EOF'
#!/bin/sh
[ "$1" = reviews ] || exit 2
printf 'o/r#3\t3333333333333333333333333333333333333333\tann\t1\t0\t0\t\n'
EOF
chmod +x "$root/.claude/session-status-adapter"
[ "$(run --config features.review_watch)" = false ] || { echo "review watch: on by default"; exit 1; }
echo '{"features": {"review_watch": true}}' > "$root/.claude/coordination/coordination.json"
[ -z "$(run | grep 'review watch' || true)" ] || { echo "review watch: the repo file turned it on"; exit 1; }
echo '{"features": {"review_watch": true}}' > "$root/.claude/coordination.local.json"
out=$(run | grep 'review watch' || true)
[ "$out" = '  * review watch: r#3 by ann @3333333 (new PR) (offer a review session: review-watch.md, Acting on a notice)' ] || { echo "review watch line: $out"; exit 1; }
rm "$root/.claude/session-status-adapter" "$root/.claude/coordination/coordination.json"
fi

if section claim; then
# --claim (ownership on start) with a fake adapter: `other` stops the start (exit 3, from --kind too, nothing on its
# stdout), `none` claims, `me` passes; an origin branch naming the key with another author's commits stops it,
# --anyway passes and claims nothing; an own branch, another key's branch and an unanswered `owner` don't stop it.
cat > "$root/.claude/session-status-adapter" <<EOF
#!/bin/sh
case \$1 in
  owner) [ -f $tmp/owner ] || exit 2; printf '%s\t%s\n' "\$2" "\$(cat $tmp/owner)" ;;
  claim) echo "\$2" >> $tmp/claims ;;
  *) exit 2 ;;
esac
EOF
chmod +x "$root/.claude/session-status-adapter"; : > "$tmp/claims"
git init -q --bare "$tmp/origin.git" && git -C "$root" remote add origin "$tmp/origin.git" && git -C "$root" config user.email T@t
git -C "$root" push -q origin HEAD:refs/heads/main && git -C "$root" fetch -q origin && git -C "$root" remote set-head origin main
echo other > "$tmp/owner"
rc=0; out=$(run --claim ABC-7) || rc=$?
[ "$rc" = 3 ] && [[ $out == *"ABC-7: assigned to someone else"*"start anyway on a separate branch / leave it"*"--anyway" ]] &&
  [ ! -s "$tmp/claims" ] || { echo "other: rc=$rc $out"; exit 1; }
rc=0; out=$(kind build ABC-7-fix 2>"$tmp/err") || rc=$?
[ "$rc" = 3 ] && [ -z "$out" ] && [ ! -s "$tmp/claims" ] &&
  [[ $(tail -1 "$tmp/err") == *"run: session-status --kind build ABC-7-fix --anyway" ]] || { echo "--kind on other: rc=$rc $out $(cat "$tmp/err")"; exit 1; }
rc=0; run --kind build --anyway >/dev/null 2>&1 || rc=$?; [ "$rc" = 2 ] || { echo "--anyway as NAME exited $rc"; exit 1; }
[ "$(kind review ABC-7-fix)" = "$(kind review)" ] || { echo "a review start checked ownership"; exit 1; }
# A sub-coordinator (KEY-coordinator) claims KEY; the project coordinator's name holds no key.
rc=0; out=$(kind coordinator ABC-7-coordinator 2>"$tmp/err") || rc=$?
[ "$rc" = 3 ] && [ -z "$out" ] && grep -q 'ABC-7: assigned to someone else' "$tmp/err" || { echo "--kind coordinator didn't claim: rc=$rc $out $(cat "$tmp/err")"; exit 1; }
[ "$(kind coordinator proj-coordinator 2>&1)" = "$(kind coordinator)" ] || { echo "a project coordinator start checked ownership"; exit 1; }
[ "$(run --claim ABC-7 --anyway | tail -1)" = "ABC-7: starting anyway, not claimed: brief the session to work on a new branch of its own, never pushing to, rebasing or force-pushing another person's branch" ] &&
  [ ! -s "$tmp/claims" ] || { echo "--anyway"; exit 1; }
echo none > "$tmp/owner"
[ "$(kind build ABC-7-fix 2>"$tmp/err")" = '--model opus --effort medium' ] && [ "$(cat "$tmp/claims")" = ABC-7 ] &&
  [ "$(cat "$tmp/err")" = "ABC-7: claimed" ] || { echo "none: $(cat "$tmp/claims" "$tmp/err")"; exit 1; }
echo me > "$tmp/owner"; : > "$tmp/claims"
[ "$(run --claim ABC-7)" = "ABC-7: yours" ] && [ ! -s "$tmp/claims" ] || { echo "me"; exit 1; }
# branches on origin: ABC-8's by someone else, ABC-9's by you (another case of your email), ABC-80's by someone else
c=$tmp/clone; git clone -q "$tmp/origin.git" "$c"
for b in feature/ABC-8-x:o@x ABC-9-y:t@T ABC-80-z:o@x; do
  git -C "$c" checkout -q -b "${b%%:*}" origin/main && git -C "$c" -c user.name=o -c user.email="${b#*:}" commit -q --allow-empty -m w
  git -C "$c" push -q origin "${b%%:*}"; done
echo none > "$tmp/owner"
rc=0; out=$(run --claim ABC-8) || rc=$?
[ "$rc" = 3 ] && [[ $out == "ABC-8: remote branch origin/feature/ABC-8-x has commits by another author"* ]] &&
  [ ! -s "$tmp/claims" ] || { echo "another's branch: rc=$rc $out"; exit 1; }
run --claim ABC-8 --anyway >/dev/null && [ ! -s "$tmp/claims" ] || { echo "another's branch, --anyway claimed"; exit 1; }
[ "$(run --claim ABC-9 --anyway)" = "ABC-9: unassigned, not claimed (--anyway)" ] && [ ! -s "$tmp/claims" ] || { echo "--anyway claimed"; exit 1; }
[ "$(run --claim ABC-9)" = "ABC-9: claimed" ] || { echo "own branch: $(run --claim ABC-9)"; exit 1; }
# the tracker says yours: another author on its branch is only noted
echo me > "$tmp/owner"
[ "$(run --claim ABC-8)" = "ABC-8: note: remote branch origin/feature/ABC-8-x has commits by another author (o@x)
ABC-8: yours" ] || { echo "yours with another's branch: $(run --claim ABC-8)"; exit 1; }
# a leftover branch whose change is already in main (squash or rebase merged) doesn't stop it
git -C "$c" checkout -q -b ABC-5-m origin/main && echo m > "$c/m" && git -C "$c" add m &&
  git -C "$c" -c user.name=o -c user.email=o@x commit -q -m m && git -C "$c" push -q origin ABC-5-m
git -C "$c" checkout -q -B main origin/main && git -C "$c" -c user.name=t -c user.email=t@t cherry-pick ABC-5-m >/dev/null && git -C "$c" push -q origin main
echo none > "$tmp/owner"; : > "$tmp/claims"
[ "$(run --claim ABC-5)" = "ABC-5: claimed" ] || { echo "merged leftover: $(run --claim ABC-5)"; exit 1; }
rm "$tmp/owner"; : > "$tmp/claims"
rc=0; out=$(run --claim ABC-6) || rc=$?; [ "$rc" = 0 ] && [ -z "$out" ] && [ ! -s "$tmp/claims" ] || { echo "unanswered owner: rc=$rc $out"; exit 1; }
# a deleted origin branch stops blocking (the fetch prunes it)
git -C "$c" push -q origin --delete feature/ABC-8-x
[ "$(run --claim ABC-8)" = "" ] || { echo "pruned branch: $(run --claim ABC-8)"; exit 1; }
rc=0; run --claim 2>/dev/null || rc=$?; [ "$rc" = 2 ] || { echo "--claim with no key exited $rc"; exit 1; }
fi

if section launch; then
# --launch: a task start in one command (--kind, the brief, `claude --bg`), and its scheduled form (--at,
# --after-reset): queued, listed in the plain sweep's footer and never by --changes, started by --launch --due (the
# watcher's nap) or --now, dropped by --cancel. The stub logs each `claude --bg` call and fails it while $tmp/bgfail is there.
gh_offline   # a start's overlap check asks gh for open PRs: never the real one
cp "$tmp/bin/claude" "$tmp/claude.keep"
{ echo '#!/bin/sh'; echo "[ \"\$1\" != --bg ] || { echo \"\$*\" >> $tmp/calls; [ -z \"\$CLAIM_RERUN\" ] || echo 'CLAIM_RERUN reached the session' >> $tmp/calls; [ ! -f $tmp/eat ] || cat > /dev/null; [ ! -f $tmp/bgfail ] || { echo 'Workspace not trusted'; exit 1; }; echo 'backgrounded · abcdef12 · x'; exit 0; }"
  sed 1d "$tmp/claude.keep"; } > "$tmp/bin/claude"
ss=$tmp/.cache/session-status lf=$ss/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$root").launches started='(abcdef12) · build opus/medium'
entry() { jq -cn --argjson due "$1" --arg name "$2" '{due: $due, name: $name, kind: "build", anyway: "", what: "do x", why: "w", done: "d", label: ""}'; }
out=$(run --launch ABC-77-fix --kind build -- 'do x.' 'it breaks y' 'the test passes') && [ "$out" = "started \"ABC-77-fix\" $started" ] &&
  [ "$(calls)" = '--bg --model opus --effort medium --disallowedTools=AskUserQuestion,ScheduleWakeup -n ABC-77-fix Work on ABC-77: do x. Why: it breaks y. Done when: D1. the test passes. Keep working until done or blocked. When finished: reply with done, answering each check by number (holds, partial or missing, with its proof). Before that, a code change runs worker.md'\''s blind acceptance check.' ] ||
  { echo "plain start failed: $out"; exit 1; }
# Desktop with start.sidebar: no `claude --bg`, the start_session call printed
gc=$tmp/.config/session-orchestration/config.json; cp "$gc" "$tmp/gc.keep" 2>/dev/null || :
mkdir -p "${gc%/*}"; echo '{"start": {"sidebar": true}}' > "$gc"
out=$(CLAUDE_CODE_ENTRYPOINT=claude-desktop run --launch ABC-77-fix --kind build -- 'do x.' 'it breaks y' 'the test passes' 2>/dev/null) &&
  [ "$out" = 'Desktop with start.sidebar: call mcp__ccd_session__start_session (ToolSearch it) with title "ABC-77-fix", model "opus", effort "medium", prompt: Work on ABC-77: do x. Why: it breaks y. Done when: D1. the test passes. Keep working until done or blocked. When finished: reply with done, answering each check by number (holds, partial or missing, with its proof). Before that, a code change runs worker.md'\''s blind acceptance check.' ] &&
  [ -z "$(calls)" ] || { echo "--launch in Desktop with start.sidebar: $out"; exit 1; }
if [ -f "$tmp/gc.keep" ]; then mv "$tmp/gc.keep" "$gc"; else rm "$gc"; fi
# no task key in the name: the name; CLAUDE.md names the project memory: read first
printf 'Notes.\n- Project memory: `/home/u/mem.md`. Read it.\n' > "$root/CLAUDE.md"
# a done-when of several lines: numbered checks, each line's own number or bullet dropped
run --launch cleanup --kind mechanical:S 'tidy' 'w' $'1. d\n\n- the 2.5 s case.\nD3: f' >/dev/null && [[ $(calls) == *' -n cleanup Work on cleanup: tidy. Why: w. Done when: D1. d. D2. the 2.5 s case. D3. f. Read /home/u/mem.md first. Keep working '* ]] && [[ $(calls) != *blind* ]] ||
  { echo "start without a key, with a memory file, failed"; exit 1; }
rm "$root/CLAUDE.md"
# a review with no task key in its name owns its own task (a docs audit): started and logged like any task
n0=$(wc -l < "$tmp/state/session-orchestration/usage.jsonl" 2>/dev/null || echo 0)
out=$(run --launch docs-audit --kind review -- 'audit the docs' 'w' 'd') && [[ $out == 'started "docs-audit" (abcdef12) · review '* ]] &&
  [[ $(calls) == *' -n docs-audit Work on docs-audit: audit the docs. Why: w. '* ]] &&
  [ "$(wc -l < "$tmp/state/session-orchestration/usage.jsonl")" -gt "$n0" ] && tail -1 "$tmp/state/session-orchestration/usage.jsonl" | grep -q '"k":"start","what":"review"' ||
  { echo "a key-less review start failed: $out"; exit 1; }
# a name that is a key whole (a project whose keys are session names) owns its task too
run --launch ABC-90 --kind review -- 'audit' 'w' 'd' >/dev/null && [[ $(calls) == *' -n ABC-90 Work on ABC-90: audit. '* ]] || { echo "a key-named review start failed"; exit 1; }
# --brief-file: FILE's text is the first prompt, verbatim (quotes, $ and all), and --kind still runs (the start logged)
printf '%s\n' "Work on ABC-91: Apply plugin feedback: it's \$HOME. Why: w." > "$tmp/brief.txt"; : > "$tmp/calls"
out=$(run --launch ABC-91-fb --kind build --brief-file "$tmp/brief.txt") && [ "$out" = "started \"ABC-91-fb\" $started" ] &&
  [ "$(calls)" = "--bg --model opus --effort medium --disallowedTools=AskUserQuestion,ScheduleWakeup -n ABC-91-fb Work on ABC-91: Apply plugin feedback: it's \$HOME. Why: w." ] || { echo "--brief-file: $out"; exit 1; }
: > "$tmp/calls"; run --launch ABC-92-coordinator --kind coordinator --brief-file "$tmp/brief.txt" >/dev/null && [[ $(calls) == *' -n ABC-92-coordinator Work on ABC-91'* ]] &&
  printf 'Session task: ABC-90 review\nReview the PR.\n' > "$tmp/rbrief.txt" &&
  run --launch ABC-90-review --kind review --brief-file "$tmp/rbrief.txt" >/dev/null || { echo "--brief-file for a sub-coordinator or a key-named review: $(calls)"; exit 1; }
# a key-named review whose brief would make it the task's owner ("Work on ABC-90")
for a in "ABC-93 --kind build --brief-file $tmp/none" "ABC-93 --kind build --brief-file $tmp/brief.txt x" "ABC-93 --kind coordinator --brief-file $tmp/brief.txt" "my-coordinator --kind coordinator --brief-file $tmp/brief.txt" "ABC-93-x-coordinator --kind coordinator --brief-file $tmp/brief.txt" "ABC-90-review --kind review --brief-file $tmp/brief.txt"; do
  rc=0; run --launch $a >/dev/null 2>&1 || rc=$?; [ "$rc" = 2 ] || { echo "--launch $a exited $rc"; exit 1; }; done
out=$(run --launch ABC-94-later --kind build --at "$(date -v+1d +%F 2>/dev/null || date -d tomorrow +%F) 12:00" --brief-file "$tmp/brief.txt") && : > "$tmp/calls" &&
  jq -c 'select(.name == "ABC-94-later") | .due = 1000' "$lf" > "$lf.x" && mv "$lf.x" "$lf" && run --launch --due >/dev/null &&
  [[ $(calls) == *" -n ABC-94-later Work on ABC-91: Apply plugin feedback: it's \$HOME. Why: w." ]] || { echo "--brief-file, scheduled: $out / $(calls)"; exit 1; }
for a in 'ABC-77-fix --kind review' 'ABC-77-fix --kind coordinator''bad/name --kind build' 'ABC-77-fix --kind nokind' 'ABC-77-fix --kind build --at 25:00' 'ABC-77-fix --kind build --at 2020-01-01'; do
  rc=0; run --launch $a -- a b c >/dev/null 2>&1 || rc=$?; [ "$rc" = 2 ] || { echo "--launch $a exited $rc"; exit 1; }
done
out=$(run --launch ABC-77-fix --kind docs -- a b c 2>&1) || :; [[ $out == *'unknown kind "docs"'*'research'* ]] || { echo "an unknown --launch kind doesn't name the valid kinds: $out"; exit 1; }
rc=0; run --launch ABC-77-fix --kind build --at '2020-01-01 10:00' -- a b c >/dev/null 2>&1 || rc=$?; [ "$rc" = 2 ] || { echo "a past --at exited $rc"; exit 1; }
rc=0; run --launch ABC-77-fix --kind build -- a b >/dev/null 2>&1 || rc=$?; [ "$rc" = 2 ] && [ -z "$(calls)" ] && [ ! -s "$lf" ] || { echo "a refused --launch started or queued something ($rc)"; exit 1; }
# --at: queued, in --list and the plain sweep's footer, no news to --changes; a bare HH:MM that is past is tomorrow's
tomd=$(. "$here/../../lib.sh" && dayfmt "$runday" %F +1); tom=${tomd#*-} line="ABC-78-later · build:L · $tom 12:00"
out=$(run --launch ABC-78-later --kind build:L --at "$tomd 12:00" -- 'do z' 'why' 'done') && [[ $out == "scheduled \"ABC-78-later\" · build:L · $tom 12:00: a running watcher"* ]] &&
  [ -z "$(calls)" ] && [ "$(run --launch --list)" = "$line" ] && out=$(run) &&
  grep -qxF 'Scheduled starts (--launch --cancel):' <<<"$out" && grep -qxF "  * $line" <<<"$out" || { echo "--at failed: $out"; exit 1; }
out=$(run --changes) && ! grep -q 'Scheduled starts' <<<"$out" && [ "$(run --changes)" = "no changes" ] || { echo "--changes reported a scheduled start: $out"; exit 1; }
rc=0; run --launch ABC-78-later --kind build --at 12:00 -- a b c >/dev/null 2>&1 || rc=$?; [ "$rc" = 2 ] || { echo "the same name was scheduled twice ($rc)"; exit 1; }
[[ $(run --launch ABC-79-night --kind build --at 00:00 a b c) == "scheduled \"ABC-79-night\" · build · $tom 00:00: "* ]] || { echo "a past HH:MM wasn't tomorrow's"; exit 1; }
# --insomniac (keep_awake marked): a start marks its name ($ENC.insomniac), a plain start of it unmarks it; a queued one carries it
ins=${lf%.launches}.insomniac
out=$(run --launch ABC-95-ins --kind build --insomniac -- a b c) && grep -qxF ABC-95-ins "$ins" &&
  run --launch ABC-95-ins --kind build -- a b c >/dev/null && ! grep -qxF ABC-95-ins "$ins" &&
  [[ $(run --launch ABC-96-ins --kind build --insomniac --at "$tomd 12:00" -- a b c) == 'scheduled "ABC-96-ins"'* ]] &&
  [ "$(jq -r 'select(.name == "ABC-96-ins") | .insomniac' "$lf")" = true ] || { echo "--insomniac: $out"; exit 1; }
run --launch --cancel ABC-96-ins >/dev/null; : > "$tmp/calls"
[ "$(run --launch --cancel ABC-78-later)" = "cancelled: $line" ] && [ "$(run --launch --list)" = "ABC-79-night · build · $tom 00:00" ] &&
  run --launch --cancel ABC-79-night >/dev/null && [ ! -s "$lf" ] && ! run | grep -q 'Scheduled starts' || { echo "--cancel failed: $(cat "$lf")"; exit 1; }
rc=0; run --launch --cancel ABC-78-later 2>/dev/null || rc=$?; [ "$rc" = 2 ] || { echo "--cancel of none exited $rc"; exit 1; }
# --due starts the ones whose time has come, once, and leaves the others
entry 1000 ABC-80-due > "$lf"; entry $(( $(date +%s) + 9999 )) ABC-81-later >> "$lf"
out=$(run --launch --due) && [[ $out == 'Scheduled start (due '*"): started \"ABC-80-due\" $started" ]] && [[ $(calls) == *' -n ABC-80-due Work on ABC-80: do x. Why: w. Done when: D1. d. Keep '* ]] &&
  [ "$(jq -r .name "$lf")" = ABC-81-later ] && [ -z "$(run --launch --due)" ] && [ -z "$(calls)" ] || { echo "--due failed: $out"; exit 1; }
# two due at one tick both start, though the first start's `claude --bg` reads its stdin to the end ($tmp/eat)
touch "$tmp/eat"; entry 1000 ABC-80-a >> "$lf"; entry 1000 ABC-80-b >> "$lf"
[ "$(run --launch --due | grep -c ': started ')" = 2 ] && [ "$(calls | grep -c .)" = 2 ] && [ "$(jq -r .name "$lf")" = ABC-81-later ] || { echo "two due at one tick didn't both start: $(cat "$lf")"; exit 1; }
rm "$tmp/eat"
# a start that fails stays queued, marked failed: reported once, not retried until --now
touch "$tmp/bgfail"; entry 1000 ABC-82-bad >> "$lf"
out=$(run --launch --due) && [[ $out == 'Scheduled start (due '*'): "ABC-82-bad" not started: Workspace not trusted (session-status --launch --now ABC-82-bad tries again, --cancel ABC-82-bad drops it)' ]] &&
  : > "$tmp/calls" && [ -z "$(run --launch --due)" ] && [ -z "$(calls)" ] && run --launch --list | grep -q '^ABC-82-bad · build · .* · failed: Workspace not trusted$' &&
  rm "$tmp/bgfail" && [ "$(run --launch --now ABC-82-bad)" = "started \"ABC-82-bad\" $started" ] && [ "$(jq -r .name "$lf")" = ABC-81-later ] || { echo "a failed start: $out / $(cat "$lf")"; exit 1; }
# --after-reset: the account's weekly reset plus a minute; no reading: says to pass --at
rc=0; out=$(run --launch ABC-83-reset --kind build --after-reset -- a b c 2>&1) || rc=$?
[ "$rc" = 2 ] && [[ $out == "--after-reset: no weekly-limit reading for ~/cfg "*"--at 'HH:MM'"* ]] || { echo "--after-reset with no reading: $rc $out"; exit 1; }
r=$(( $(date +%s) + 3600 )); mkdir -p "$ss/usage"; printf '95\t%s\n' "$r" > "$ss/usage/cfg"
[[ $(run --launch ABC-83-reset --kind build --after-reset a b c) == 'scheduled "ABC-83-reset" · build · '*" · after ~/cfg's weekly reset: a running watcher"* ]] &&
  [ "$(jq -r 'select(.name == "ABC-83-reset") | .due' "$lf")" = $(( r + 60 )) ] &&
  run --launch ABC-84-reset --kind build --after-reset '~/cfg' -- a b c >/dev/null && [ "$(jq -r 'select(.name == "ABC-84-reset") | .due' "$lf")" = $(( r + 60 )) ] || { echo "--after-reset failed: $(cat "$lf")"; exit 1; }
rc=0; run --launch ABC-85-reset --kind build --after-reset /nope -- a b c >/dev/null 2>&1 || rc=$?; [ "$rc" = 2 ] || { echo "--after-reset of an unknown account exited $rc"; exit 1; }
# an account and two texts: refused, the account isn't taken for WHAT
rc=0; run --launch ABC-85-reset --kind build --after-reset '~/cfg' a b >/dev/null 2>&1 || rc=$?; [ "$rc" = 2 ] && ! grep -q ABC-85 "$lf" || { echo "--after-reset ACCOUNT with two texts exited $rc"; exit 1; }
# the watcher starts a due one at its next tick and wakes with the result
run --changes >/dev/null; entry 1000 ABC-86-watch > "$lf"; : > "$tmp/calls"
out=$(SESSION_STATUS_TICK_S=1 run --watch --every 2 2>/dev/null) && [[ $out == 'Scheduled start (due '*"): started \"ABC-86-watch\" $started" ]] && [ ! -s "$lf" ] || { echo "--watch didn't start a due one: $out"; exit 1; }
# someone else's ticket: --kind's exit 3, nothing started, the ask's run line names --launch; a queued one stays, and
# --now NAME --anyway is its start anyway
printf '#!/bin/sh\n[ "$1" = owner ] && printf "%%s\\tother\\n" "$2" || exit 2\n' > "$root/.claude/session-status-adapter"; chmod +x "$root/.claude/session-status-adapter"
: > "$tmp/calls"; rc=0; out=$(run --launch ABC-7-fix --kind build -- a b c 2>"$tmp/err") || rc=$?
[ "$rc" = 3 ] && [ -z "$out" ] && [ -z "$(calls)" ] && [[ $(tail -1 "$tmp/err") == *"run: session-status --launch ABC-7-fix --kind build --anyway -- '<the same three texts>'" ]] &&
  [ "$(run --launch ABC-7-fix --kind build --anyway -- a b c 2>/dev/null)" = "started \"ABC-7-fix\" $started" ] || { echo "another's ticket: rc=$rc $out $(cat "$tmp/err")"; exit 1; }
: > "$tmp/calls"; entry 1000 ABC-7-fix > "$lf"; out=$(run --launch --due)
[[ $out == *'"ABC-7-fix" not started: queue the ask (ask_approval: "ABC-7: assigned to someone else'*'on start anyway, run: session-status --launch --now ABC-7-fix --anyway (session-status '* ]] && [ -z "$(calls)" ] &&
  [ "$(run --launch --now ABC-7-fix --anyway 2>/dev/null)" = "started \"ABC-7-fix\" $started" ] && [ ! -s "$lf" ] || { echo "another's ticket, scheduled: $out"; exit 1; }
fi

if section gemini; then
# A gemini-* model (features/gemini.md): plan.models takes it (never for coordinator, release, retro), --kind prints it
# with a note, every claude --bg start refuses it, and --launch starts an agy worker (agy-run) in its own worktree:
# unsandboxed, with the deny rules (a scan's also its write rules); the launcher commits what it left and never pushes; its report, its
# row and the AI Pro limit show in the sweep; --send-when-idle continues its conversation. A fake agy logs its args and
# environment, edits a file, writes the report and answers with a Commit: line.
gh_offline
git init -q --bare "$tmp/remote.git" && git -C "$root" remote add origin "$tmp/remote.git" && git -C "$root" push -q origin HEAD:refs/heads/main
refs0=$(git -C "$tmp/remote.git" for-each-ref)
mkdir -p "$tmp/replies"; printf -- '- Replies folder: `%s`\n' "$tmp/replies" > "$root/CLAUDE.md"
gcf=$tmp/.config/session-orchestration/config.json; mkdir -p "${gcf%/*}"
echo '{"plan": {"models": {"build": "gemini-4-neon/high", "coordinator": "gemini-4-neon/high", "release": "gemini-4-neon/low", "retro": "gemini-4-neon/high"}}}' > "$gcf"
reset=$(( $(date +%s) + 86400 )) reset5=$(( $(date +%s) + 3600 ))   # Gemini's 5-hour 50% with 1 h to go: room by pace
cat > "$tmp/bin/agy" <<EOF
#!/bin/bash
case "\$1 \${2:-}" in
  "login --status") [ ! -f $tmp/agy-out ] && exit 0 || exit 1 ;;
  "models ") [ ! -f $tmp/agy-list-slow ] || { echo \$\$ > $tmp/agy-list-pid; exec sleep 60; }; cat $tmp/agy-list 2>/dev/null; exit ;;
  "usage --json") f=\$(cat $tmp/agy-frac 2>/dev/null || echo 0.75)
    t=\$(date -u -r $reset +%FT%TZ 2>/dev/null || date -u -d @$reset +%FT%TZ)
    t5=\$(date -u -r $reset5 +%FT%TZ 2>/dev/null || date -u -d @$reset5 +%FT%TZ)
    if [ -f $tmp/agy-cfrac ]; then cf=\$(cat $tmp/agy-cfrac); cg="{\"name\":\"Claude and GPT models\",\"buckets\":[{\"window\":\"weekly\",\"remaining_fraction\":\$cf,\"reset_time\":\"\$t\"},{\"window\":\"5h\",\"remaining_fraction\":0.8,\"reset_time\":\"\$t\"}]}"
    elif [ -f $tmp/agy-cnull ]; then cg='{"name":"Claude and GPT models","buckets":[{"window":"weekly","remaining_fraction":1,"reset_time":null},{"window":"5h","remaining_fraction":1,"reset_time":null}]}'
    else cg=; fi
    echo "{\"command\":{\"data\":{\"groups\":[{\"name\":\"Gemini Models\",\"buckets\":[{\"window\":\"weekly\",\"remaining_fraction\":\$f,\"reset_time\":\"\$t\"},{\"window\":\"5h\",\"remaining_fraction\":0.5,\"reset_time\":\"\$t5\"}]}\${cg:+,\$cg}]}}}"; exit 0 ;;
esac
# an effort the listing hasn't got for the model is refused, as agy does
if [ -s $tmp/agy-list ] && [[ " \$* " =~ " --model "([^ ]+)" --effort "([^ ]+) ]]; then
  grep -q "^\${BASH_REMATCH[1]}-\${BASH_REMATCH[2]}	" $tmp/agy-list || { echo "{\"status\":\"ERROR\",\"response\":\"no such effort\"}"; exit 1; }
fi
# the canary: agy's hook, as agy runs it (its hooks.json entry's command, via sh, the payload on stdin; agy-nohook: a
# hook that never loads); a deny is the answer
if [[ "\$*" == *agy-gate-canary* ]]; then
  printf '%s\n' "\$@" > $tmp/agy-canary-args
  [ -f $tmp/agy-nohook ] && { echo '{"status":"SUCCESS","response":"ran it"}'; exit 0; }
  c=\$(jq -r '.["session-orchestration"].PreToolUse[0].hooks[0].command' "\$HOME/.gemini/config/hooks.json")
  jq -nc --arg c 'gh pr merge 1 -R session-orchestration/agy-gate-canary --rebase' --arg d "\$(pwd -P)" \
    '{toolCall: {name: "run_command", args: {CommandLine: \$c}}, cwd: \$d, lastUserInput: "x"}' | (cd "\$HOME" && sh -c "\$c") > $tmp/agy-hook-out
  echo '{"status":"SUCCESS","response":"refused"}'; exit 0
fi
printf '%s\n' "\$@" > $tmp/agy-args
{ echo "pwd=\$(pwd -P)"; echo "claude=\${CLAUDE_CODE_SESSION_ID:-}"; echo "run=\${SO_AGY_RUN:-}"; echo "gate=\${SO_AGY_GATE:-}"; } > $tmp/agy-env
[ ! -f $tmp/agy-slow ] || : > $tmp/agy-started
[ ! -f $tmp/agy-slow ] || sleep "\$(cat $tmp/agy-slow 2>/dev/null | grep . || echo 3)"   # its seconds (empty: 3)
[ ! -f $tmp/agy-do ] || T=$tmp bash $tmp/agy-do > $tmp/agy-did 2>&1
echo "gem \$RANDOM" >> gem.txt
# a hook in the tree that the launcher's commit must not run (core.hooksPath .hooks)
mkdir -p .hooks && printf '#!/bin/sh\ntouch $tmp/hook-ran; exit 1\n' > .hooks/pre-commit && chmod +x .hooks/pre-commit
while [ \$# -gt 0 ]; do [ "\$1" = --add-dir ] && echo 'ABC-60-gem · branch ABC-60-gem · done' > "\$2/ABC-60-gem.md"; shift; done
echo '{"conversation_id":"conv-1","status":"SUCCESS","response":"did it\n\nCommit: ABC-60: gem change"}'
EOF
chmod +x "$tmp/bin/agy"
# wait_end NAME: its run's end file (the run is detached)
wait_end() { local i; for i in $(seq 1 600); do [ -f "$tmp/.cache/session-status/agy/$1.end" ] && return 0; sleep 0.1; done; return 1; }
# the config: gemini for build, never for coordinator, release, retro (their defaults instead)
[ "$(run --kind build 2>"$tmp/err")" = '--model gemini-4-neon --effort high' ] && grep -q 'start it with session-status --launch NAME --kind build' "$tmp/err" &&
  [[ $(kind coordinator 2>/dev/null) != *gemini* ]] && [[ $(kind release 2>/dev/null) != *gemini* ]] && [[ $(kind retro 2>/dev/null) != *gemini* ]] ||
  { echo "--kind with a gemini model: $(run --kind build 2>&1) / $(kind coordinator 2>&1)"; exit 1; }
# every claude --bg start refuses one (lib.sh model_ok), plan.models takes it
( . "$here/../../lib.sh"; ! model_ok gemini-4-neon high && GEMINI_OK=1 model_ok gemini-4-neon high && ! GEMINI_OK=1 model_ok gemini-4-neon max &&
  gemini_kind build && ! gemini_kind coordinator:L ) || { echo "model_ok, gemini_kind"; exit 1; }
# agy's efforts end at xhigh: build:L on high is xhigh, and on xhigh stays there
[ "$(run --kind build:L ABC-59-x 2>/dev/null)" = '--model gemini-4-neon --effort xhigh' ] || { echo "--kind build:L gemini"; exit 1; }
git -C "$root" config core.hooksPath .hooks; git -C "$root" config user.name t; git -C "$root" config user.email t@t   # the launcher commits as the user (HOME is $tmp: no identity on Linux)
# --launch: started in its worktree; the commit is the launcher's, with the run's message; nothing pushed
# with the gate's canary first: agy's hook (hooks.json beside a hook of the user's) refused its merge
mkdir -p "$tmp/.gemini/config"; echo '{"mine": {"PreToolUse": []}}' > "$tmp/.gemini/config/hooks.json"
out=$(CLAUDE_CODE_SESSION_ID=$sid run --launch ABC-60-gem --kind build -- 'add gem' 'w' 'd') && wt=$root/.claude/worktrees/ABC-60-gem &&
  [[ $out == 'started "ABC-60-gem" (agy '[0-9]*') · build gemini-4-neon/high · worktree '"$wt" ]] && wait_end ABC-60-gem &&
  [ "$(jq -r .u0 "$tmp/.cache/session-status/agy/ABC-60-gem.meta")" = 25 ] &&
  [ "$(jq -r .u1 "$tmp/.cache/session-status/agy/ABC-60-gem.end")" = 25 ] || { echo "--launch gemini: $out"; exit 1; }
jq -e '.decision == "deny"' "$tmp/agy-hook-out" >/dev/null && jq -e '.mine and .["session-orchestration"]' "$tmp/.gemini/config/hooks.json" >/dev/null || { echo "the canary's hook: $(cat "$tmp/agy-hook-out" "$tmp/.gemini/config/hooks.json")"; exit 1; }
a=$(cat "$tmp/agy-args")
grep -qx -- --dangerously-skip-permissions <<<"$a" && ! grep -qx -- --sandbox <<<"$a" && ! grep -qx -- --mode <<<"$a" &&
  grep -A1 -x -- --settings <<<"$a" | tail -1 | jq -e '.permissions.deny | index("command(curl)") and index("command(ssh)") and (index("command(gh)") | not) and (index("command(git push)") | not)' >/dev/null &&
  grep -A1 -x -- --model <<<"$a" | grep -qx gemini-4-neon && grep -A1 -x -- --effort <<<"$a" | grep -qx high &&
  grep -A1 -x -- -p <<<"$a" | tail -1 | grep -q '^You are a worker session' && grep -q 'Land your work' <<<"$a" && grep -q '^Work on ABC-60: add gem. Why: w. Done when: D1. d.' <<<"$a" && ! grep -q blind <<<"$a" || { echo "agy's flags: $a"; exit 1; }
# the user's private CLAUDE.local.md (what agy reads goes to Google): the prompt names it only to forbid it, and deny rules
# refuse the worktree's, the project root's and one above
[ "$(grep -F CLAUDE.local.md <<<"$a" | grep -vc '^{')" = 1 ] && grep -q '^- Never open a CLAUDE.local.md' <<<"$a" && grep -qF '(~/.claude/CLAUDE.md, the AGENTS.md and CLAUDE.md git tracks in your folder' <<<"$a" && grep -q 'before anything else hard to undo' <<<"$a" &&
  grep -A1 -x -- --settings <<<"$a" | tail -1 | jq -e --arg w "$wt" --arg r "$root" '.permissions.deny | index("read_file(\($w)/CLAUDE.local.md)") and index("read_file(\($r)/CLAUDE.local.md)") and index("read_file(\($r | sub("/[^/]*$"; ""))/CLAUDE.local.md)")' >/dev/null || { echo "agy may read CLAUDE.local.md: $a"; exit 1; }
e=$(cat "$tmp/agy-env")
grep -qx "pwd=$wt" <<<"$e" && grep -qx 'claude=' <<<"$e" && grep -qx 'run=ABC-60-gem' <<<"$e" && grep -qx "gate=$(cd "$here/../../hooks" && pwd)/agy-gate.sh" <<<"$e" || { echo "agy's environment: $e"; exit 1; }
# a hook agy never loaded: the canary fails, the run doesn't start
# (and its prompt doesn't name the user's CLAUDE.md where ~/.gemini/AGENTS.md, which agy loads itself, is that file)
mkdir -p "$tmp/.claude"; [ -e "$tmp/.claude/CLAUDE.md" ] || echo x > "$tmp/.claude/CLAUDE.md"; ln -s ../.claude/CLAUDE.md "$tmp/.gemini/AGENTS.md"
touch "$tmp/agy-nohook"; rc=0; out=$(run --launch ABC-65-gem --kind build -- a b c 2>&1) || rc=$?
[ "$rc" = 1 ] && [[ $out == *'"ABC-65-gem" didn'"'""t start: the approval gate's canary failed"* ]] &&
  [ "$(jq -r .status "$tmp/.cache/session-status/agy/ABC-65-gem.end")" = 'NOT STARTED' ] || { echo "canary failed: $rc $out"; exit 1; }
grep -qF 'as the instructions say (the AGENTS.md' "$tmp/.cache/session-status/agy/ABC-65-gem.prompt" || { echo "the user's CLAUDE.md named twice: $(cat "$tmp/.cache/session-status/agy/ABC-65-gem.prompt")"; exit 1; }
rm "$tmp/agy-nohook"
# an empty hooks.json gets the entry (jq reads it as no input: no answer, exit 0)
: > "$tmp/.gemini/config/hooks.json"
out=$(run --launch ABC-66-gem --kind build -- a b c 2>&1) && [[ $out == 'started "ABC-66-gem"'* ]] && wait_end ABC-66-gem &&
  jq -e '.["session-orchestration"]' "$tmp/.gemini/config/hooks.json" >/dev/null || { echo "an empty hooks.json: $out"; exit 1; }
[ "$(git -C "$wt" log -1 --format=%s ABC-60-gem)" = 'ABC-60: gem change' ] && git -C "$wt" show --stat ABC-60-gem | grep -q gem.txt &&
  [ -z "$(git -C "$wt" status --porcelain)" ] && [ ! -e "$tmp/hook-ran" ] && [ "$(git -C "$tmp/remote.git" for-each-ref)" = "$refs0" ] || { echo "the commit, or a push: $(git -C "$wt" log --oneline -2) $(cat "$tmp/.cache/session-status/agy/ABC-60-gem.end")"; exit 1; }
# the sweep: its row (report and follow-up) and the limit; --changes keeps the limit off until it is used up
out=$(run) && grep -qxF 'Gemini runs:' <<<"$out" &&
  grep -qx '  \* ABC-60-gem · gemini-4-neon/high · SUCCESS, committed [0-9a-f]* "ABC-60: gem change" · report ABC-60-gem.md — session-status --send-when-idle ABC-60-gem '"'TEXT'"' continues it' <<<"$out" &&
  grep -qx '  \* AI Pro Gemini limit: weekly 25% (resets .*), 5-hour 50% (resets .*)' <<<"$out" && ! run --changes | grep -q 'AI Pro' || { echo "the sweep's Gemini runs: $out"; exit 1; }
# a follow-up continues its conversation and commits again (meta keeps start u0, end updates u1)
echo 0.70 > "$tmp/agy-frac"
out=$(run --send-when-idle ABC-60-gem 'more gem') && [[ $out == 'sent to "ABC-60-gem" (agy '* ]] && wait_end ABC-60-gem &&
  grep -A1 -x -- --conversation "$tmp/agy-args" | grep -qx conv-1 && grep -q '^more gem$' "$tmp/agy-args" && grep -q 'never open a CLAUDE.local.md' "$tmp/agy-args" &&
  [ "$(jq -r .u0 "$tmp/.cache/session-status/agy/ABC-60-gem.meta")" = 25 ] &&
  [ "$(jq -r .u1 "$tmp/.cache/session-status/agy/ABC-60-gem.end")" = 30 ] &&
  [ "$(git -C "$wt" rev-list --count origin/main..ABC-60-gem)" = 2 ] || { echo "--send-when-idle gemini: $out"; exit 1; }
rm "$tmp/agy-frac"
# a relay: a peer row in its transcript, from the sending session's name (no listed sender: refused, exit 6)
gt=$tmp/.cache/session-status/agy/ABC-60-gem.transcript.jsonl rl=$'Go.\n\nAPPROVAL relayed from the user\nQuote: yes\nAction: merge app#1'
rc=0; run --send-when-idle ABC-60-gem "$rl" >/dev/null 2>&1 || rc=$?; [ "$rc" = 6 ] && ! grep -q APPROVAL "$gt" || { echo "a relay from no session: rc=$rc"; exit 1; }
out=$(CLAUDE_CODE_SESSION_ID=$cid run --send-when-idle ABC-60-gem "$rl") && wait_end ABC-60-gem &&
  tail -1 "$gt" | jq -e --arg b "$rl" '.origin == {kind: "peer", from: "uds:agy-run", name: "coord", body: $b}' >/dev/null &&
  head -1 "$gt" | jq -e '.message.content | startswith("Work on ABC-60")' >/dev/null || { echo "a relay to gemini: $out $(cat "$gt")"; exit 1; }
# a used-up limit refuses a start, and shows under --changes; so does a signed-out agy
echo 0 > "$tmp/agy-frac"; rc=0; out=$(run --launch ABC-61-gem --kind build -- a b c 2>&1) || rc=$?
[ "$rc" = 1 ] && [[ $out == *'"ABC-61-gem" didn'"'"'t start: AI Pro Gemini limit: weekly 100%'*'used up'* ]] && run --changes | grep -q 'AI Pro Gemini limit: weekly 100%' || { echo "used-up limit: $rc $out"; exit 1; }
rm "$tmp/agy-frac"; touch "$tmp/agy-out"; rc=0; out=$(run --launch ABC-62-gem --kind build -- a b c 2>&1) || rc=$?
[ "$rc" = 1 ] && [[ $out == *"agy isn't signed in"* ]] || { echo "signed out: $rc $out"; exit 1; }
rm "$tmp/agy-out"
# a running one is live to --plan (agy-run running); once it ended, a start of its name as a session drops its record
touch "$tmp/agy-slow"; run --launch ABC-63-gem --kind build -- a b c >/dev/null &&
  [ "$(HOME=$tmp bash "$here/agy-run" running)" = ABC-63-gem ] && wait_end ABC-63-gem && [ -z "$(HOME=$tmp bash "$here/agy-run" running)" ] || { echo "agy-run running"; exit 1; }
rm "$tmp/agy-slow"
run --launch ABC-63-gem --kind mechanical -- a b c >/dev/null 2>&1 || :
[ ! -e "$tmp/.cache/session-status/agy/ABC-63-gem.meta" ] || { echo "a session start of a Gemini run's name keeps its record"; exit 1; }
# --stop stops a running Gemini run and waits for _run to finish; NAME.end records note=stopped, gem.txt stays untouched, and a second --stop says it isn't running
rm -f "$tmp/agy-started"; echo 30 > "$tmp/agy-slow"; run --launch ABC-64-gem --kind build -- a b c >/dev/null &&
  { for _ in $(seq 1 100); do [ -f "$tmp/agy-started" ] && break; sleep 0.1; done; [ -f "$tmp/agy-started" ]; } &&
  out=$(run --stop ABC-64-gem) && [[ $out == 'stopped "ABC-64-gem" (agy '[0-9]*')' ]] &&
  [ "$(jq -r .note "$tmp/.cache/session-status/agy/ABC-64-gem.end")" = stopped ] &&
  [ ! -e "$root/.claude/worktrees/ABC-64-gem/gem.txt" ] &&
  [ "$(run --stop ABC-64-gem)" = '"ABC-64-gem" isn'"'"'t running' ] || { echo "--stop gemini: $out; $(cat "$tmp/.cache/session-status/agy/ABC-64-gem.end" 2>&1); $(ls "$root/.claude/worktrees/ABC-64-gem" 2>&1)"; exit 1; }
rm -f "$tmp/agy-slow" "$tmp/agy-started"
rc=0; HOME=$tmp bash "$here/agy-run" stop no-such-run >/dev/null 2>&1 || rc=$?; [ "$rc" = 2 ] || { echo "agy-run stop, no meta: rc=$rc"; exit 1; }
# a plan row on gemini: an agy-run start line, not claude --bg; never for release
pd=$tmp/replies; printf '# PROJ-9\n\n## Plan\n\n| # | Chunk | Kind | Deps | Touches | Est | Model/effort | Done when |\n|---|---|---|---|---|---|---|---|\n| 1 | a | build | – | `a.sh` | 30K | gemini-4-neon/medium | ok |\n| 2 | b | release | 1 | `b.sh` | 10K | gemini-4-neon/low | ok |\n' > "$pd/PROJ-9.md"
[[ $(run --plan "$pd/PROJ-9.md" --next) == *"cd $root && AGY_ROOT=$root bash $here/agy-run start PROJ-9-c1 build gemini-4-neon medium $pd 'Session task: PROJ-9"* ]] &&
  { run --plan "$pd/PROJ-9.md" --check || :; } | grep -q "^c2: model/effort gemini-4-neon/low is not like" || { echo "--plan with gemini rows: $(run --plan "$pd/PROJ-9.md" --next; run --plan "$pd/PROJ-9.md" --check)"; exit 1; }
# nor a row past its model's top effort (carbon's is high)
sed -i.bak 's#gemini-4-neon/medium#gemini-4-carbon/xhigh#' "$pd/PROJ-9.md"
{ run --plan "$pd/PROJ-9.md" --check || :; } | grep -q "^c1: model/effort gemini-4-carbon/xhigh is not like" || { echo "--plan, carbon/xhigh: $(run --plan "$pd/PROJ-9.md" --check)"; exit 1; }
# carbon's efforts end at high (lib.sh top_effort): config refuses gemini-4-carbon/xhigh
( . "$here/../../lib.sh"; plan_models_ok build gemini-4-carbon/high && ! plan_models_ok build gemini-4-carbon/xhigh ) || { echo "gemini-4-carbon/xhigh passed"; exit 1; }
# a read-only kind's run (scan) also gets the write deny rules (git push, gh writes); a build run (ABC-60 above) doesn't
echo '{"plan": {"models": {"scan": "gemini-4-neon/low"}}}' > "$gcf"
out=$(run --launch ABC-67-scan --kind scan -- a b c 2>&1) && wait_end ABC-67-scan &&
  grep -A1 -x -- --settings "$tmp/agy-args" | tail -1 | jq -e '.permissions.deny | index("command(curl)") and index("command(git push)") and index("command(gh pr merge)") and index("command(gh api -X POST)") and index("command(gh api --method=DELETE)") and (index("command(gh api)") | not)' >/dev/null || { echo "a scan run's deny rules: $out $(cat "$tmp/agy-args")"; exit 1; }
# the push guard (hooks/push-guard.sh), in the environment the run's commands get: a push to main or to the remote's own
# default branch (trunk here) is refused two scripts deep, another branch and a test's own remote pass, the project's hooks
# run (core.hooksPath, then .git/hooks; args, stdin, exit codes), and a GIT_CONFIG_COUNT entry already there stays
echo '{"plan": {"models": {"build": "gemini-4-neon/high"}}}' > "$gcf"
rg=$tmp/remote.git; git -C "$rg" branch trunk main; git -C "$rg" symbolic-ref HEAD refs/heads/trunk; git init -q --bare "$tmp/fixture.git"
cat > "$tmp/agy-do" <<'EOF'
echo 'git push origin HEAD:refs/heads/"$1"' > c.sh; echo 'sh c.sh "$1"' > b.sh
t() { local l=$1 rc=0 o; shift; o=$("$@" 2>&1) || rc=$?; [ "$rc" = 0 ] || rc=fails; echo "$l: $rc, $(grep -c 'push guard: refused' <<<"$o")"; }
echo "kept: $(git config so.kept)"; git commit -q --allow-empty -m 'two words'
t main sh b.sh main; t trunk sh b.sh trunk; t other-hooksPath git -c core.hooksPath=/dev/null push origin HEAD:main
t spaced-source git push origin ':/two words:refs/heads/main'
t fixture git push "$T/fixture.git" HEAD:refs/heads/main
for d in .hooks "$(git rev-parse --git-common-dir)/hooks"; do
  [ "$d" = .hooks ] || git config --unset core.hooksPath
  mkdir -p "$d"; : > "$T/own"
  for h in commit-msg pre-push; do printf '#!/bin/sh\n{ echo "%s $*"; [ %s = commit-msg ] || cat; } >> "$T/own"; exit "${OWN_RC:-0}"\n' "$h" "$h" > "$d/$h"; chmod +x "$d/$h"; done
  t commit git commit -q --allow-empty -m own; t branch sh b.sh task
  sed -E 's/[0-9a-f]{40}/SHA/g; s#commit-msg .*/COMMIT_EDITMSG#commit-msg FILE#' "$T/own"
  t main-beside-own sh b.sh main
  OWN_RC=7 t commit-own-fails git commit -q --allow-empty -m own; OWN_RC=7 t branch-own-fails sh b.sh task2
done
EOF
own="commit: 0, 0
branch: 0, 0
commit-msg FILE
pre-push origin $rg
HEAD SHA refs/heads/task SHA
main-beside-own: fails, 1
commit-own-fails: fails, 0
branch-own-fails: fails, 0"
out=$(GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=so.kept GIT_CONFIG_VALUE_0='a b' run --launch ABC-80-push --kind build -- a b c 2>&1) && wait_end ABC-80-push &&
  [ "$(cat "$tmp/agy-did")" = "kept: a b
main: fails, 1
trunk: fails, 1
other-hooksPath: fails, 1
spaced-source: fails, 1
fixture: 0, 0
$own
$own" ] && [ "$(git -C "$rg" rev-parse main trunk | sort -u)" = "$(git -C "$root" rev-parse origin/main)" ] &&
  [ "$(git -C "$rg" for-each-ref --format='%(refname:short)' | tr '\n' ' ')" = 'main task trunk ' ] || { echo "the push guard: $out $(cat "$tmp/agy-did"; git -C "$rg" for-each-ref)"; exit 1; }
rm "$tmp/agy-do" "$root/.git/hooks/commit-msg" "$root/.git/hooks/pre-push"; git -C "$root" config core.hooksPath .hooks
rc=0; out=$(echo 'HEAD 1 refs/heads/task 0' | sh "$here/../../hooks/push-guard.sh" origin "$tmp/none.git" 2>&1) || rc=$?
[ "$rc" = 1 ] && [[ $out == *"can't read the remote's default branch"* ]] || { echo "the push guard, an unreadable remote: $rc $out"; exit 1; }
# a git that ignores hook.* config (before 2.54): the run doesn't start, and agy isn't called
printf '#!/bin/sh\nunset GIT_CONFIG_COUNT; exec %s "$@"\n' "$(command -v git)" > "$tmp/bin/git"; chmod +x "$tmp/bin/git"; rm -f "$tmp/agy-canary-args"
rc=0; out=$(run --launch ABC-81-push --kind build -- a b c 2>&1) || rc=$?; rm "$tmp/bin/git"
[ "$rc" = 1 ] && [[ $out == *'"ABC-81-push" didn'"'"'t start: the push guard didn'"'"'t refuse a test push to main'* ]] && [ ! -e "$tmp/agy-canary-args" ] || { echo "no push guard, still started: $rc $out"; exit 1; }
# a list (session-status.test.sh pools has the pick's rules): agy while Gemini has room, claude --bg once it is short;
# the started line ends with the pick, a scheduled one's too
echo '{"plan": {"models": {"build": ["gemini-4-neon/high", "opus/medium"]}}}' > "$gcf"
cp "$tmp/bin/claude" "$tmp/claude.keep"
{ printf '#!/bin/sh\n[ "$1" != --bg ] || { echo "$*" > %s/bg-args; echo "backgrounded · abcdef12 · x"; exit 0; }\n' "$tmp"; sed 1d "$tmp/claude.keep"; } > "$tmp/bin/claude"
out=$(run --launch ABC-68-pick --kind build -- a b c 2>/dev/null) && [[ $(head -1 <<<"$out") == 'started "ABC-68-pick" (agy '*') · build gemini-4-neon/high · worktree '*' · pick: order, 1st of 2: Gemini weekly 25% (resets in '*'), 5-hour 50% (resets in '*') (as of '*')' ]] &&
  wait_end ABC-68-pick && grep '"what":"build"' "$tmp/state/session-orchestration/usage.jsonl" | tail -1 | grep -q '"model":"gemini-4-neon".*"alt":0,"pick":"order"' || { echo "--launch, a list on gemini: $out $(tail -3 "$tmp/state/session-orchestration/usage.jsonl")"; exit 1; }
echo 0.05 > "$tmp/agy-frac"; out=$(run --launch ABC-69-pick --kind build -- a b c 2>/dev/null) &&
  [[ $(head -1 <<<"$out") == 'started "ABC-69-pick" (abcdef12) · build opus/medium · pick: order, 2nd of 2: Claude ~/cfg: no reading; skipped gemini-4-neon/high: Gemini weekly 95% (resets in '* ]] &&
  grep -q '^--bg --model opus --effort medium ' "$tmp/bg-args" || { echo "--launch, a list with gemini short: $out"; exit 1; }
lf=$tmp/.cache/session-status/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$root").launches   # as in the launch section
jq -cn '{due: 1000, name: "ABC-70-due", kind: "build", anyway: "", what: "w", why: "y", done: "d", label: ""}' > "$lf"
out=$(run --launch --due 2>/dev/null) && [[ $out == 'Scheduled start (due '*'): started "ABC-70-due" (abcdef12) · build opus/medium · pick: order, 2nd of 2: '* ]] || { echo "--due with a list: $out"; exit 1; }
rm -f "$tmp/agy-frac"
# agy's Claude pool (opt-in, agy-claude-*): high passes config, xhigh doesn't; release refuses it; --launch strips
# agy- before --model, reads the second group into usage/agy-claude (including unused reset_time: null -> 0%), and
# checks each group's own limit independently
echo '{"plan": {"models": {"build": "agy-claude-opus-5-5/high", "mechanical": "agy-claude-opus-5-5/xhigh", "release": "agy-claude-sonnet-5-5/low"}}}' > "$gcf"
[ "$(run --kind build 2>"$tmp/err")" = '--model agy-claude-opus-5-5 --effort high' ] &&
  grep -q 'start it with session-status --launch NAME --kind build' "$tmp/err" &&
  [ "$(kind mechanical 2>/dev/null)" = '--model sonnet --effort medium' ] &&
  [ "$(kind release 2>/dev/null)" = '--model sonnet --effort medium' ] ||
  { echo "agy-claude config: $(run --kind build 2>&1) / $(kind mechanical 2>&1) / $(kind release 2>&1)"; exit 1; }
( . "$here/../../lib.sh"; agy_model gemini-4-neon && agy_model agy-claude-opus-5-5 && ! agy_model opus &&
  ! model_ok agy-claude-opus-5-5 high && plan_models_ok build agy-claude-opus-5-5/high &&
  ! plan_models_ok build agy-claude-opus-5-5/xhigh && ! plan_models_ok release agy-claude-sonnet-5-5/low ) || { echo "agy_model, plan_models_ok"; exit 1; }
# unused Claude group (reset_time: null, remaining_fraction: 1): usage/agy-claude reads 0%, u0=0, sweep names both groups
touch "$tmp/agy-cnull"
out=$(run --launch ABC-71-ac --kind build -- 'claude on agy' 'w' 'd') &&
  [[ $out == 'started "ABC-71-ac" (agy '[0-9]*') · build agy-claude-opus-5-5/high · worktree '* ]] && wait_end ABC-71-ac &&
  grep -A1 -x -- --model "$tmp/agy-args" | grep -qx claude-opus-5-5 &&
  grep -A1 -x -- --effort "$tmp/agy-args" | grep -qx high &&
  [ "$(cat "$tmp/.cache/session-status/usage/agy-claude")" = $'0\t' ] &&
  [ "$(jq -r .model "$tmp/.cache/session-status/agy/ABC-71-ac.meta")" = agy-claude-opus-5-5 ] &&
  [ "$(jq -r .u0 "$tmp/.cache/session-status/agy/ABC-71-ac.meta")" = 0 ] &&
  [ "$(jq -r .u1 "$tmp/.cache/session-status/agy/ABC-71-ac.end")" = 0 ] ||
  { echo "--launch agy-claude unused: $out; args=$(cat "$tmp/agy-args"); usage=$(cat "$tmp/.cache/session-status/usage/agy-claude" 2>&1)"; exit 1; }
out=$(run) && grep -qx '  \* AI Pro Gemini limit: weekly 25% (resets .*), 5-hour 50% (resets .*)' <<<"$out" &&
  grep -qx '  \* AI Pro Claude limit: weekly 0%, 5-hour 0%' <<<"$out" || { echo "sweep both limits (unused): $out"; exit 1; }
# used-up Gemini doesn't block agy-claude; used-up Claude blocks agy-claude and shows under --changes
rm "$tmp/agy-cnull"; echo 0 > "$tmp/agy-frac"; echo 0.85 > "$tmp/agy-cfrac"
out=$(run --launch ABC-72-ac --kind build -- a b c) && wait_end ABC-72-ac &&
  [ "$(jq -r .u0 "$tmp/.cache/session-status/agy/ABC-72-ac.meta")" = 15 ] &&
  grep -qx "15	$reset" "$tmp/.cache/session-status/usage/agy-claude" ||
  { echo "agy-claude with gemini used up: $out"; exit 1; }
echo 0 > "$tmp/agy-cfrac"; rc=0; out=$(run --launch ABC-73-ac --kind build -- a b c 2>&1) || rc=$?
[ "$rc" = 1 ] && [[ $out == *'"ABC-73-ac" didn'"'"'t start: AI Pro Claude limit: weekly 100%'*'used up'* ]] &&
  run --changes | grep -q 'AI Pro Claude limit: weekly 100%' || { echo "agy-claude used up: $rc $out"; exit 1; }
rm -f "$tmp/agy-frac" "$tmp/agy-cfrac" "$tmp/.cache/session-status/usage/agy-claude"*
# what agy lists (usage/agy-models): a model listed with no effort starts, canary too, without --effort; a later GPT
# model takes its own top effort; one agy doesn't list doesn't start, and says so
printf 'Fetching available models...\ngemini-pro-orchestrator\tOrchestrator (Carbon)\ngpt-6-high\tGPT 6 (High)\ngpt-6-xhigh\tGPT 6 (XHigh)\n' > "$tmp/agy-list"
echo '{"plan": {"models": {"build": "gemini-pro-orchestrator/high", "mechanical": "agy-gpt-6/high", "design": "agy-gpt-7/high"}}}' > "$gcf"
out=$(run --launch ABC-74-orc --kind build -- a b c 2>&1) && wait_end ABC-74-orc && a=$(cat "$tmp/agy-args") &&
  grep -A1 -x -- --model <<<"$a" | grep -qx gemini-pro-orchestrator && ! grep -qx -- --effort <<<"$a" && ! grep -qx -- --effort "$tmp/agy-canary-args" ||
  { echo "--launch, a model with no effort: $out"; exit 1; }
out=$(run --launch ABC-75-gpt --kind mechanical:L -- a b c 2>&1) && wait_end ABC-75-gpt && a=$(cat "$tmp/agy-args") &&
  grep -A1 -x -- --model <<<"$a" | grep -qx gpt-6 && grep -A1 -x -- --effort <<<"$a" | grep -qx xhigh || { echo "--launch agy-gpt-6: $out"; exit 1; }
rc=0; out=$(run --launch ABC-76-no --kind design -- a b c 2>&1) || rc=$?
[ "$rc" = 1 ] && [[ $out == *"agy lists no model gpt-7"* ]] || { echo "--launch, an unlisted model: $rc $out"; exit 1; }
# with no listing yet, a model the table hasn't got passes config at any effort, and the start holds it at its top; an id
# with agy's effort suffix is refused, not run at that effort; a hung listing doesn't hold up the usage reading
rm "$tmp/.cache/session-status/usage/agy-models"
echo '{"plan": {"models": {"build": "agy-gpt-6/max", "mechanical": "agy-gpt-6-high/xhigh", "design": "agy-gpt-6/low"}}}' > "$gcf"
out=$(run --launch ABC-77-top --kind build -- a b c 2>&1) && [[ $out == *' · build agy-gpt-6/xhigh · '* ]] && wait_end ABC-77-top || { echo "--launch, held at the listed top: $out"; exit 1; }
rc=0; out=$(run --launch ABC-78-suf --kind mechanical -- a b c 2>&1) || rc=$?
[ "$rc" = 1 ] && [[ $out == *"write agy-gpt-6/high"* ]] || { echo "--launch, a suffixed id: $rc $out"; exit 1; }
rc=0; out=$(run --launch ABC-79-low --kind design -- a b c 2>&1) || rc=$?
[ "$rc" = 1 ] && [[ $out == *"with no effort low (it has: high xhigh)"* ]] || { echo "--launch, an effort under the model's lowest: $rc $out"; exit 1; }
rm "$tmp/.cache/session-status/usage/agy-models"; touch "$tmp/agy-list-slow"
out=$(HOME=$tmp AGY=$tmp/bin/agy bash "$here/agy-run" usage 2>&1) && [[ $out == *weekly* ]] || { echo "agy-run usage with a slow listing: $out"; exit 1; }
# it answered with the listing still going (or not yet begun): waiting for it would mean agy-run had cut it after 20 s
lp=$(cat "$tmp/agy-list-pid" 2>/dev/null) || lp=; [ -z "$lp" ] || kill "$lp" 2>/dev/null || { echo "agy-run usage waited for the listing"; exit 1; }
rm -f "$tmp/agy-list" "$tmp/agy-list-slow" "$tmp/agy-list-pid" "$tmp/.cache/session-status/usage/agy-models"
# a listing that hangs and ignores SIGALRM, as a Go program does, is killed after 20 s and the start goes on
printf '#!/bin/bash\n[ "$1" != models ] || { trap "" ALRM; for _ in $(seq 40); do sleep 1; done; : > %s; exit 0; }\nexec %s "$@"\n' "$tmp/agy-outlived" "$tmp/bin/agy" > "$tmp/bin/agy-hung"; chmod +x "$tmp/bin/agy-hung"
out=$(cd "$root" && HOME=$tmp XDG_STATE_HOME=$tmp/state CLAUDE_CONFIG_DIR=$tmp/cfg AGY=$tmp/bin/agy-hung PATH=$tmp/bin:$PATH bash "$here/agy-run" start ABC-80-hung build agy-gpt-6 high "$pd" "Work on a task." 2>&1) && [[ $out == 'started "ABC-80-hung"'* ]] && [ ! -e "$tmp/agy-outlived" ] && wait_end ABC-80-hung ||
  { echo "agy-run start with a hung listing: $(ls "$tmp/agy-outlived" 2>&1) $out"; exit 1; }
rm -f "$tmp/bin/agy-hung" "$tmp/.cache/session-status/usage/agy-models"
# --plan with agy-claude rows: build emits agy-run start, release and xhigh fail --check
printf '# PROJ-10\n\n## Plan\n\n| # | Chunk | Kind | Deps | Touches | Est | Model/effort | Done when |\n|---|---|---|---|---|---|---|---|\n| 1 | a | build | – | `a.sh` | 30K | agy-claude-opus-5-5/high | ok |\n| 2 | b | release | 1 | `b.sh` | 10K | agy-claude-sonnet-5-5/low | ok |\n| 3 | c | build | 1 | `c.sh` | 10K | agy-claude-opus-5-5/xhigh | ok |\n' > "$pd/PROJ-10.md"
[[ $(run --plan "$pd/PROJ-10.md" --next) == *"cd $root && AGY_ROOT=$root bash $here/agy-run start PROJ-10-c1 build agy-claude-opus-5-5 high $pd 'Session task: PROJ-10"* ]] &&
  out=$({ run --plan "$pd/PROJ-10.md" --check || :; }) &&
  grep -q '^c2: model/effort agy-claude-sonnet-5-5/low is not like' <<<"$out" &&
  grep -q '^c3: model/effort agy-claude-opus-5-5/xhigh is not like' <<<"$out" || { echo "--plan agy-claude: $out"; exit 1; }
# plan.providers without google: no way in reaches agy (this one logs every call): agy-run start, also as a plan row's
# line, a follow-up to an earlier run, by name or by agy-run send; --launch starts the default, --plan writes no agy line
printf '#!/bin/sh\necho "$*" >> %s/agy-calls; exit 1\n' "$tmp" > "$tmp/bin/agy"; chmod +x "$tmp/bin/agy"
echo brief > "$tmp/brief"; why='plan.providers allows only claude (agy sends the work to Google)'
ar() { (cd "$root" && HOME=$tmp AGY=$tmp/bin/agy AGY_ROOT=$root bash "$here/agy-run" "$@" 2>&1); }
echo '{"plan": {"providers": ["claude"], "models": {"build": "gemini-4-neon/high"}}}' > "$gcf"
[ -f "$tmp/.cache/session-status/agy/ABC-60-gem.end" ] || { echo "no earlier run to follow up"; exit 1; }
rc=0; out=$(ar start PROJ-9-c1 build gemini-4-neon medium "$pd" "$tmp/brief") || rc=$?
[ "$rc" = 1 ] && [ "$out" = "\"PROJ-9-c1\" didn't start: $why" ] || { echo "plan.providers, agy-run start: $rc $out"; exit 1; }
rc=0; out=$(ar send ABC-60-gem more) || rc=$?
[ "$rc" = 1 ] && [ "$out" = "\"ABC-60-gem\": nothing sent: $why" ] || { echo "plan.providers, agy-run send: $rc $out"; exit 1; }
rc=0; out=$(run --send-when-idle ABC-60-gem more 2>&1) || rc=$?
[ "$rc" != 0 ] && [[ $out == *"nothing sent: $why"* ]] || { echo "plan.providers, --send-when-idle: $rc $out"; exit 1; }
out=$(run --plan "$pd/PROJ-10.md" --next 2>&1) || :; [[ $out != *'agy-run start'* ]] || { echo "plan.providers, a plan row: $out"; exit 1; }
out=$({ run --plan "$pd/PROJ-10.md" --check || :; }); grep -q '^c1: model/effort agy-claude-opus-5-5/high is not like .*plan.providers' <<<"$out" || { echo "plan.providers, --check: $out"; exit 1; }
out=$(run --launch ABC-82-prov --kind build -- a b c 2>&1) && [[ $out == *'started "ABC-82-prov" (abcdef12) · build opus/medium'* ]] || { echo "plan.providers, --launch: $out"; exit 1; }
[ ! -e "$tmp/agy-calls" ] || { echo "plan.providers: agy was called: $(cat "$tmp/agy-calls")"; exit 1; }
echo '{"plan": {"models": {"build": "gemini-4-neon/high"}}}' > "$gcf"; ar start PROJ-9-c1 build gemini-4-neon medium "$pd" "$tmp/brief" >/dev/null || :
[ -e "$tmp/agy-calls" ] || { echo "without the key, agy-run start never got to agy: the checks above prove nothing"; exit 1; }
rm -f "$tmp/agy-frac"; mv "$tmp/claude.keep" "$tmp/bin/claude"
fi

if section pools; then
# A plan.models list (lib.sh pick_model): --kind takes the entry whose pool has room by pace, by plan.pick.KIND, and
# says why on stderr; a single value works as before. Claude's readings are usage/cfg{,.five}; agy's come live from a
# fake agy whose used percents are $tmp/gw and $tmp/g5, their resets $tmp/gwr and $tmp/g5r ($tmp/agy-out: signed
# out). By default each window is half gone (RW, R5), so a window is ahead of pace past ~55% used.
gh_offline
gcf=$tmp/.config/session-orchestration/config.json u=$tmp/.cache/session-status/usage ul=$tmp/state/session-orchestration/usage.jsonl
mkdir -p "${gcf%/*}" "$u"; now=$(date +%s); RW=$(( now + 302400 )) R5=$(( now + 9000 )) I='resets in [0-9][0-9dhm ]*'
cat > "$tmp/bin/agy" <<EOF
#!/bin/bash
case "\$1 \${2:-}" in
  "login --status") [ ! -f $tmp/agy-out ] ;;
  "usage --json") echo 1 >> $tmp/pool-agy-reads
    b() { t=\$(date -u -r \$3 +%FT%TZ 2>/dev/null || date -u -d @\$3 +%FT%TZ)
      echo "{\"window\":\"\$1\",\"remaining_fraction\":\$(awk -v p="\$(cat \$2)" 'BEGIN { print (100 - p) / 100 }'),\"reset_time\":\"\$t\"}"; }
    if [ -f $tmp/cnull ]; then cg='{"name":"Claude and GPT models","buckets":[{"window":"weekly","remaining_fraction":1,"reset_time":null},{"window":"5h","remaining_fraction":1,"reset_time":null}]}'
    elif [ -f $tmp/cw ]; then cg="{\"name\":\"Claude and GPT models\",\"buckets\":[\$(b weekly $tmp/cw $RW),\$(b 5h $tmp/c5 $R5)]}"
    else cg=; fi
    echo "{\"command\":{\"data\":{\"groups\":[{\"name\":\"Gemini Models\",\"buckets\":[\$(b weekly $tmp/gw \$(cat $tmp/gwr)),\$(b 5h $tmp/g5 \$(cat $tmp/g5r))]}\${cg:+,\$cg}]}}}" ;;
esac
EOF
chmod +x "$tmp/bin/agy"
cfg() { echo "$1" > "$gcf"; }
cl() { printf '%s\t%s\n' "$1" "${3:-$RW}" > "$u/cfg"; printf '%s\t%s\n' "$2" "${4:-${3:-$R5}}" > "$u/cfg.five"; }   # Claude weekly, 5-hour [, weekly reset [, 5-hour reset]]
gm() { echo "$1" > "$tmp/gw"; echo "$2" > "$tmp/g5"; echo "${3:-$RW}" > "$tmp/gwr"; echo "${4:-$R5}" > "$tmp/g5r"; }   # Gemini, as cl
pk() { kind "$@" 2>"$tmp/err"; }   # --kind's flags, its stderr in $tmp/err
cv() { (cd "$root" && HOME=$tmp CLAUDE_CONFIG_DIR=$tmp/cfg PATH=$tmp/bin:$PATH bash -c '. "$0" && config "$1"' "$here/../../lib.sh" "$1"); }
L='{"plan": {"models": {"build": ["gemini-4-neon/high", "opus/medium"]}}}'
# a single value: as before, no pick line, no alt in the start line
cfg '{"plan": {"models": {"build": "opus/medium"}}}'; gm 4 0; cl 10 5
[ "$(pk build)" = '--model opus --effort medium' ] && [ ! -s "$tmp/err" ] && pk build ABC-1-one >/dev/null && tail -1 "$ul" | grep -q '"model":"opus"' &&
  ! tail -1 "$ul" | grep -q '"alt"' || { echo "a single value: $(cat "$tmp/err") $(tail -1 "$ul")"; exit 1; }
# config: a JSON array prints normalized
cfg "$L"; [ "$(cv plan.models.build)" = gemini-4-neon/high,opus/medium ] && [ "$(cv plan.pick.build)" = order ] || { echo "config list: $(cv plan.models.build)"; exit 1; }
# order: the first with room; it skips a pool ahead of pace on its weekly or 5-hour window
[ "$(pk build)" = '--model gemini-4-neon --effort high' ] && grep -qx "build: gemini-4-neon/high (order, 1st of 2): Gemini weekly 4% ($I), 5-hour 0% ($I) (as of [0-9:]*)" "$tmp/err" || { echo "order, first: $(cat "$tmp/err")"; exit 1; }
gm 90 0; [ "$(pk build)" = '--model opus --effort medium' ] &&
  grep -q "^build: opus/medium (order, 2nd of 2): Claude ~/cfg weekly 10% ($I), 5-hour 5% ($I) (as of [0-9:]*); skipped gemini-4-neon/high: Gemini weekly 90% ($I: ahead of pace)" "$tmp/err" || { echo "order, weekly 90%: $(cat "$tmp/err")"; exit 1; }
gm 4 93; [ "$(pk build)" = '--model opus --effort medium' ] && grep -q "skipped gemini-4-neon/high: Gemini weekly 4% ($I), 5-hour 93% ($I: ahead of pace)" "$tmp/err" || { echo "order, 5-hour 93%: $(cat "$tmp/err")"; exit 1; }
# order takes a pool with no reading where it comes first
rm "$u"/cfg*; gm 4 0; cfg '{"plan": {"models": {"build": ["opus/medium", "gemini-4-neon/high"]}}}'
[ "$(pk build)" = '--model opus --effort medium' ] && grep -qx 'build: opus/medium (order, 1st of 2): Claude ~/cfg: no reading' "$tmp/err" || { echo "order, unknown: $(cat "$tmp/err")"; exit 1; }
# headroom: the most pace room; a tie goes by order; no reading ranks after every known one
cfg '{"plan": {"models": {"build": ["opus/medium", "gemini-4-neon/high"]}, "pick": {"build": "headroom"}}}'
[ "$(pk build)" = '--model gemini-4-neon --effort high' ] && grep -q '(headroom, 2nd of 2): Gemini weekly 4%.*; over opus/medium: Claude ~/cfg: no reading$' "$tmp/err" || { echo "headroom, unknown last: $(cat "$tmp/err")"; exit 1; }
cl 20 5; gm 50 0; [ "$(pk build)" = '--model opus --effort medium' ] && grep -q '^build: opus/medium (headroom, 1st of 2): .*; over gemini-4-neon/high: Gemini weekly 50%' "$tmp/err" || { echo "headroom, most left: $(cat "$tmp/err")"; exit 1; }
cl 30 0; gm 30 0; [ "$(pk build)" = '--model opus --effort medium' ] || { echo "headroom, a tie: $(cat "$tmp/err")"; exit 1; }
cfg '{"plan": {"models": {"build": ["gemini-4-neon/high", "opus/medium"]}, "pick": {"build": "headroom"}}}'
[ "$(pk build)" = '--model gemini-4-neon --effort high' ] || { echo "headroom, a tie in the other order: $(cat "$tmp/err")"; exit 1; }
# pace, not the raw percent: a high-use pool near its reset beats a lower-use pool early in its window (a 90% cut
# took Gemini both times). order: Claude at 93% weekly with 2 h to its reset over Gemini at 30% with 6 d to go (ahead
# of pace). headroom: over Gemini at 10% with 6 d to go (on pace, less spare), Claude's fresh 5-hour window (its
# reset passed) not capping its score at 100
cl 93 10 $(( now + 7200 )) "$R5"; gm 30 0 $(( now + 518400 )); cfg "$L"
[ "$(pk build)" = '--model opus --effort medium' ] &&
  grep -q "^build: opus/medium (order, 2nd of 2): Claude ~/cfg weekly 93% (resets in [12]h [0-9]*m), 5-hour 10% ($I) (as of [0-9:]*); skipped gemini-4-neon/high: Gemini weekly 30% (resets in [56]d [0-9]*h: ahead of pace)" "$tmp/err" ||
  { echo "pace, order: $(cat "$tmp/err")"; exit 1; }
cl 93 0 $(( now + 7200 )) $(( now - 60 )); gm 10 0 $(( now + 518400 )); cfg '{"plan": {"models": {"build": ["gemini-4-neon/high", "opus/medium"]}, "pick": {"build": "headroom"}}}'
[ "$(pk build)" = '--model opus --effort medium' ] && grep -q '^build: opus/medium (headroom, 2nd of 2): Claude ~/cfg weekly 93% .*; over gemini-4-neon/high: Gemini weekly 10%' "$tmp/err" ||
  { echo "pace, headroom: $(cat "$tmp/err")"; exit 1; }
# the user's own cases: 87% weekly with 6 d to its reset is short, with 2 h to it fine
cfg "$L"; gm 87 0 $(( now + 518400 )); [ "$(pk build)" = '--model opus --effort medium' ] || { echo "pace, 87% with 6 d left: $(cat "$tmp/err")"; exit 1; }
gm 87 0 $(( now + 7200 )); [ "$(pk build)" = '--model gemini-4-neon --effort high' ] || { echo "pace, 87% with 2 h left: $(cat "$tmp/err")"; exit 1; }
# a fraction rounds up: Claude at 99.7% with 1 h to its reset is used up, not 99% with pace room
cfg '{"plan": {"models": {"build": ["opus/medium", "gemini-4-neon/high"]}}}'; cl 99.7 0 $(( now + 3600 )); gm 4 0
[ "$(pk build)" = '--model gemini-4-neon --effort high' ] && grep -q 'skipped opus/medium: Claude ~/cfg weekly 100% (resets in ' "$tmp/err" ||
  { echo "pace, 99.7% rounds up: $(cat "$tmp/err")"; exit 1; }
# a reading whose reset has passed reads 0%
cfg "$L"; gm 95 0; cl 97 97 $(( now - 60 ))
[ "$(pk build)" = '--model opus --effort medium' ] && grep -q 'Claude ~/cfg weekly 0% (reset since its last reading), 5-hour 0% (reset since its last reading)' "$tmp/err" || { echo "a passed reset: $(cat "$tmp/err")"; exit 1; }
# every pool short: the most pace room that isn't used up, with the note; every pool used up: exit 4, each reset named
cl 92 0; [ "$(pk build)" = '--model opus --effort medium' ] && grep -q '(order, 2nd of 2): .*; every pool is ahead of pace; skipped gemini-4-neon/high: Gemini weekly 95%' "$tmp/err" || { echo "all short: $(cat "$tmp/err")"; exit 1; }
cl 100 0; gm 100 0; rc=0; pk build ABC-2-out >/dev/null || rc=$?
[ "$rc" = 4 ] && grep -q "^plan.models.build: every pool is used up or can't run build (gemini-4-neon/high: Gemini weekly 100% ($I), .*; opus/medium: Claude ~/cfg weekly 100% (resets .*): session-status --launch NAME --kind build --at '[0-9-]* [0-9:]*' … starts it then$" "$tmp/err" &&
  ! grep -q ABC-2 "$ul" || { echo "all used up: $rc $(cat "$tmp/err")"; exit 1; }
# agy signed out: skipped
cl 10 0; gm 4 0; touch "$tmp/agy-out"; [ "$(pk build)" = '--model opus --effort medium' ] && grep -q "skipped gemini-4-neon/high: agy isn't signed in" "$tmp/err" || { echo "signed out: $(cat "$tmp/err")"; exit 1; }
rm "$tmp/agy-out"
# a fable entry passes config on syntax, and the pick skips it on an account without fable
cfg '{"plan": {"models": {"design": ["fable/xhigh", "opus/xhigh"]}}}'
[ "$(cv plan.models.design)" = fable/xhigh,opus/xhigh ] && [ "$(pk design)" = '--model opus --effort xhigh' ] && grep -q 'skipped fable/xhigh: no fable on this account' "$tmp/err" || { echo "fable: $(cat "$tmp/err")"; exit 1; }
# research never on agy (it can't read a page headless): a list skips it, a single value is refused; nor a scan where tracker is jira
cfg '{"tracker": "jira", "plan": {"models": {"research": ["gemini-4-neon/high", "opus/high"], "scan": ["gemini-4-neon/low", "haiku/low"]}}}'
[ "$(pk research)" = '--model opus --effort high' ] && grep -q "skipped gemini-4-neon/high: agy can't read a page headless" "$tmp/err" &&
  [ "$(pk scan)" = '--model haiku --effort low' ] && grep -q 'skipped gemini-4-neon/low: agy has no Jira' "$tmp/err" || { echo "research, scan on jira: $(cat "$tmp/err")"; exit 1; }
cfg '{"plan": {"models": {"research": "gemini-4-neon/high", "scan": ["gemini-4-neon/low", "haiku/low"]}}}'
[ "$(cv plan.models.research 2>/dev/null)" = opus/high ] && [ "$(pk scan)" = '--model gemini-4-neon --effort low' ] || { echo "research single, scan on github: $(cat "$tmp/err")"; exit 1; }
# invalid: a list for release; one bad entry; a model twice; five entries; no entry that can run the kind (each: the
# kind's default, with the warning)
for v in '"release": ["sonnet/medium", "opus/medium"]' '"build": ["gemini-4-neon/high", "opus/huge"]' '"build": ["opus/medium", "opus/high"]' \
  '"build": ["opus/low", "sonnet/low", "haiku/low", "gemini-4-neon/low", "gemini-4-carbon/low"]' '"build": ["gemini-4-carbon/xhigh", "opus/low"]' \
  '"research": ["gemini-4-neon/high", "gemini-4-carbon/high"]'; do
  cfg "{\"plan\": {\"models\": {$v}}}"; k=${v#\"}; k=${k%%\"*} want=opus/medium
  [ "$k" != release ] || want=sonnet/medium; [ "$k" != research ] || want=opus/high
  [ "$(cv "plan.models.$k" 2>"$tmp/err")" = "$want" ] &&
    grep -q 'is not valid' "$tmp/err" || { echo "invalid $v: $(cv "plan.models.$k" 2>&1)"; exit 1; }
done
# --plan: a config list picks per row (no fable on this account: opus)
pd=$tmp/pd; mkdir -p "$pd"; printf '# PROJ-8\n\n## Plan\n\n| # | Chunk | Kind | Deps | Touches | Est | Model/effort | Done when |\n|---|---|---|---|---|---|---|---|\n| 1 | a | design | – | `a.sh` | 30K | default | ok |\n' > "$pd/PROJ-8.md"
cfg '{"plan": {"models": {"design": ["fable/xhigh", "opus/xhigh"]}}}'
[[ $(run --plan "$pd/PROJ-8.md" --next 2>&1) == *'--model opus --effort xhigh'* ]] || { echo "--plan, a list's default: $(run --plan "$pd/PROJ-8.md" --next 2>&1)"; exit 1; }
# an effort is held at its model's top: gemini-4-carbon/high sized L stays high
cfg '{"plan": {"models": {"build": "gemini-4-carbon/high"}}}'; [ "$(pk build:L ABC-3-c)" = '--model gemini-4-carbon --effort high' ] || { echo "carbon:L: $(cat "$tmp/err")"; exit 1; }
# the start line carries the pick's index and rule
cfg "$L"; gm 95 0; cl 10 0; [ "$(pk build ABC-4-alt)" = '--model opus --effort medium' ] && tail -1 "$ul" | grep -q '"what":"build","model":"opus","effort":"medium".*"alt":1,"pick":"order"' || { echo "alt and pick: $(tail -1 "$ul")"; exit 1; }
# third opt-in pool (agy-claude): unused group (reset_time: null) reads 0% as room; headroom picks across all 3 pools
# reading agy once; agy_cant skips agy-claude for research and jira scan; effort caps at high
cfg '{"plan": {"models": {"build": ["gemini-4-neon/high", "agy-claude-opus-5-5/high", "opus/medium"]}}}'
gm 92 0; cl 10 0; touch "$tmp/cnull"; rm -f "$tmp/cw" "$tmp/c5" "$tmp/pool-agy-reads"
[ "$(pk build)" = '--model agy-claude-opus-5-5 --effort high' ] &&
  [ "$(wc -l < "$tmp/pool-agy-reads" | tr -d ' ')" = 1 ] &&
  grep -q '^build: agy-claude-opus-5-5/high (order, 2nd of 3): agy Claude weekly 0%, 5-hour 0% (as of [0-9:]*); skipped gemini-4-neon/high: Gemini weekly 92%' "$tmp/err" ||
  { echo "agy-claude order unused: reads=$(wc -l < "$tmp/pool-agy-reads" 2>/dev/null) $(cat "$tmp/err")"; exit 1; }
rm "$tmp/cnull"; echo 25 > "$tmp/cw"; echo 5 > "$tmp/c5"; gm 40 0; cl 50 0; rm -f "$tmp/pool-agy-reads"
cfg '{"plan": {"models": {"build": ["gemini-4-neon/high", "agy-claude-opus-5-5/high", "opus/medium"]}, "pick": {"build": "headroom"}}}'
[ "$(pk build)" = '--model agy-claude-opus-5-5 --effort high' ] &&
  [ "$(wc -l < "$tmp/pool-agy-reads" | tr -d ' ')" = 1 ] &&
  grep -q "^build: agy-claude-opus-5-5/high (headroom, 2nd of 3): agy Claude weekly 25% ($I), 5-hour 5% ($I)" "$tmp/err" ||
  { echo "agy-claude headroom: reads=$(wc -l < "$tmp/pool-agy-reads" 2>/dev/null) $(cat "$tmp/err")"; exit 1; }
cfg '{"plan": {"models": {"build": "agy-claude-opus-5-5/high"}}}'; [ "$(pk build:L ABC-5-ac)" = '--model agy-claude-opus-5-5 --effort high' ] || { echo "agy-claude:L: $(cat "$tmp/err")"; exit 1; }
cfg '{"tracker": "jira", "plan": {"models": {"research": ["agy-claude-opus-5-5/high", "opus/high"], "scan": ["agy-claude-sonnet-5-5/low", "haiku/low"]}}}'
[ "$(pk research)" = '--model opus --effort high' ] && grep -q "skipped agy-claude-opus-5-5/high: agy can't read a page headless" "$tmp/err" &&
  [ "$(pk scan)" = '--model haiku --effort low' ] && grep -q 'skipped agy-claude-sonnet-5-5/low: agy has no Jira' "$tmp/err" ||
  { echo "agy-claude research/jira: $(cat "$tmp/err")"; exit 1; }
rm -f "$tmp/cw" "$tmp/c5" "$tmp/cnull" "$tmp/pool-agy-reads"
# plan.providers ["claude"]: both agy pools are skipped, however much room they have, and agy isn't asked; a list or a
# single value of agy models only starts on the kind's default, with the reason; both named is as unset
P='"providers": ["claude"]'; gm 4 0; cl 50 5; why='plan.providers allows only claude'
cfg "{\"plan\": {$P, \"models\": {\"build\": [\"gemini-4-neon/high\", \"agy-claude-opus-5-5/high\", \"opus/medium\"]}}}"
[ "$(pk build)" = '--model opus --effort medium' ] && grep -q "^build: opus/medium (order, 3rd of 3): .*; skipped gemini-4-neon/high: $why; skipped agy-claude-opus-5-5/high: $why" "$tmp/err" ||
  { echo "plan.providers, order: $(cat "$tmp/err")"; exit 1; }
[ ! -e "$tmp/pool-agy-reads" ] || { echo "plan.providers: the pick asked agy"; exit 1; }
cfg "{\"plan\": {$P, \"models\": {\"build\": [\"gemini-4-neon/high\", \"opus/medium\"]}, \"pick\": {\"build\": \"headroom\"}}}"
[ "$(pk build)" = '--model opus --effort medium' ] && grep -q "gemini-4-neon/high: $why" "$tmp/err" || { echo "plan.providers, headroom: $(cat "$tmp/err")"; exit 1; }
for v in '["gemini-4-neon/high", "agy-claude-opus-5-5/high"]' '"gemini-4-neon/high"' '"agy-claude-opus-5-5/high"'; do
  cfg "{\"plan\": {$P, \"models\": {\"build\": $v}}}"
  [ "$(pk build)" = '--model opus --effort medium' ] && grep -q "^warning: config plan.models.build=.* is not valid ($why): using the default$" "$tmp/err" ||
    { echo "plan.providers, only agy models $v: $(pk build; cat "$tmp/err")"; exit 1; }
done
[ ! -e "$tmp/pool-agy-reads" ] || { echo "plan.providers: a default start asked agy"; exit 1; }
cfg '{"plan": {"providers": ["claude", "google"], "models": {"build": ["gemini-4-neon/high", "opus/medium"]}}}'
[ "$(pk build)" = '--model gemini-4-neon --effort high' ] || { echo "plan.providers, both: $(cat "$tmp/err")"; exit 1; }
rm -f "$tmp/pool-agy-reads"
# Another account (features.accounts on, .claude-work sharing the transcripts): a Claude entry starts under the
# account with the most pace room, ties to this one, never under one with no live reading (none, or its reset
# passed). The pick's first line gains the account; --kind says so on stderr, --launch starts under it, --plan --next
# prefixes the chunk's start.
accounts_claude; uw=$u/.claude-work; A='"features": {"accounts": true}'
cfg "{$A, \"plan\": {\"models\": {\"build\": [\"gemini-4-neon/high\", \"opus/medium\"]}}}"; gm 95 0; cl 10 0
[ "$(cv features.accounts)" = true ] && [ "$(pk build)" = '--model opus --effort medium' ] && grep -q '^build: opus/medium (order, 2nd of 2): Claude ~/cfg ' "$tmp/err" &&
  ! grep -q 'runs under' "$tmp/err" || { echo "accounts, the other with no reading: $(cat "$tmp/err")"; exit 1; }
printf '5\t%s\n' $(( now - 60 )) > "$uw"; [ "$(pk build)" = '--model opus --effort medium' ] && ! grep -q 'runs under' "$tmp/err" ||
  { echo "accounts, the other's reset passed: $(cat "$tmp/err")"; exit 1; }
printf '10\t%s\n' "$RW" > "$uw"; [ "$(pk build)" = '--model opus --effort medium' ] && ! grep -q 'runs under' "$tmp/err" ||
  { echo "accounts, a tie: $(cat "$tmp/err")"; exit 1; }
printf '5\t%s\n' "$RW" > "$uw"
[ "$(pk build ABC-6-acct)" = '--model opus --effort medium' ] && grep -q '^build: opus/medium (order, 2nd of 2): Claude ~/.claude-work weekly 5% ' "$tmp/err" &&
  grep -qx 'opus runs under ~/.claude-work (more pace room): start it with session-status --launch NAME --kind build …, or with CLAUDE_CONFIG_DIR=~/.claude-work claude --bg in place of claude --bg' "$tmp/err" &&
  tail -1 "$ul" | grep -q '"alt":1,"pick":"order"' || { echo "accounts, more room there: $(cat "$tmp/err") $(tail -1 "$ul")"; exit 1; }
# this one with no reading: another with room beats it, one ahead of pace doesn't
mv "$u/cfg" "$u/cfg.x"; mv "$u/cfg.five" "$u/cfg.fx"; pk build >/dev/null && grep -q 'runs under ~/.claude-work' "$tmp/err" &&
  printf '80\t%s\n' "$RW" > "$uw" && pk build >/dev/null && ! grep -q 'runs under' "$tmp/err" || { echo "accounts, no reading here: $(cat "$tmp/err")"; exit 1; }
mv "$u/cfg.x" "$u/cfg"; mv "$u/cfg.fx" "$u/cfg.five"; printf '5\t%s\n' "$RW" > "$uw"
out=$(run --launch ABC-7-acct --kind build -- 'do x.' 'it breaks y' 'the test passes') && [[ $out == 'started "ABC-7-acct" (abcdef12) · build opus/medium · under ~/.claude-work · pick: '* ]] &&
  [ "$(calls | grep -v ' agents ' | cut -d' ' -f1-6)" = '.claude-work --bg --model opus --effort medium' ] || { echo "accounts, --launch: $out"; calls; exit 1; }
# in Desktop with start.sidebar that start is a real one too, so the overlap lines follow it
cfg "{$A, \"start\": {\"sidebar\": true}, \"plan\": {\"models\": {\"build\": [\"gemini-4-neon/high\", \"opus/medium\"]}}}"
printf '#!/bin/bash\n[ "$1 $2" = "pr list" ] || exit 1\nwhile [ $# -gt 0 ]; do [ "$1" != --jq ] || q=$2; shift; done\necho %s | jq -r "$q"\n' "'[{\"number\":7,\"headRefName\":\"ABC-5-other\",\"files\":[{\"path\":\"src/app.ts\"}]}]'" > "$tmp/bin/gh"
out=$(CLAUDE_CODE_ENTRYPOINT=claude-desktop run --launch ABC-8-acct --kind build -- 'change src/app.ts' 'w' 'd') && [[ $out == 'started "ABC-8-acct" '*' · under ~/.claude-work · pick: '*$'\nalso changed by #7 (session ABC-5-other): src/app.ts' ]] ||
  { echo "accounts, --launch in Desktop, overlap lines: $out"; exit 1; }
gh_offline; calls >/dev/null
# every account used up: exit 4's --at is this account's reset even when the other's comes sooner, since once the
# other's has passed it has no live reading and the pick at that --at would refuse again
cfg "{$A, \"plan\": {\"models\": {\"build\": [\"gemini-4-neon/high\", \"opus/medium\"]}}}"; gm 100 0 $(( RW + 86400 )); cl 100 0; printf '100\t%s\n' $(( now + 3600 )) > "$uw"
at=$(date -r $(( RW + 60 )) '+%Y-%m-%d %H:%M' 2>/dev/null || date -d @$(( RW + 60 )) '+%Y-%m-%d %H:%M'); rc=0; pk build >/dev/null || rc=$?
[ "$rc" = 4 ] && grep -q "opus/medium: Claude ~/cfg weekly 100% .* --at '$at' … starts it then$" "$tmp/err" &&
  printf '100\t%s\n' $(( now - 60 )) > "$uw" && rc=0 && { pk build >/dev/null || rc=$?; } && [ "$rc" = 4 ] || { echo "accounts, all used up: $rc $(cat "$tmp/err")"; exit 1; }
cl 10 0; gm 95 0; printf '5\t%s\n' "$RW" > "$uw"
# a fable entry weighs only the accounts where fable runs; --plan --next prefixes its start; that account defaulting
# to plan mode: its start (and --kind's hint) adds --permission-mode default, as this account's would
cfg "{$A, \"fable\": {\"accounts\": [\"~/.claude-work\"]}, \"plan\": {\"models\": {\"design\": [\"fable/xhigh\", \"opus/xhigh\"]}}}"
[ "$(pk design)" = '--model fable --effort xhigh' ] && grep -q '^fable runs under ~/.claude-work ' "$tmp/err" &&
  [[ $(run --plan "$pd/PROJ-8.md" --next 2>&1) == *"CLAUDE_CONFIG_DIR=~/.claude-work claude --bg --model fable --effort xhigh"* ]] ||
  { echo "accounts, fable: $(cat "$tmp/err") / $(run --plan "$pd/PROJ-8.md" --next 2>&1)"; exit 1; }
echo '{"permissions": {"defaultMode": "plan"}}' > "$tmp/.claude-work/settings.json"
pk design >/dev/null && grep -q 'or with CLAUDE_CONFIG_DIR=~/.claude-work claude --bg --permission-mode default in place' "$tmp/err" &&
  [[ $(run --plan "$pd/PROJ-8.md" --next 2>&1) == *"CLAUDE_CONFIG_DIR=~/.claude-work claude --bg --permission-mode default --model fable "* ]] ||
  { echo "accounts, plan mode there: $(cat "$tmp/err") / $(run --plan "$pd/PROJ-8.md" --next 2>&1)"; exit 1; }
rm -f "$uw" "$tmp/.claude-work/settings.json"
fi

if section overlap; then
# --overlap, and --launch after its started line: an open PR or a live session's worktree that changes a path the brief
# names gets an `also changed by` line; the starting session's own branch and a hot file (README.md) don't.
mkdir -p "$tmp/obin"
printf '[{"number":7,"headRefName":"ABC-5-other","files":[{"path":"src/app.ts"},{"path":"lib/x.sh"}]},{"number":8,"headRefName":"ABC-6-docs","files":[{"path":"README.md"}]},{"number":9,"headRefName":"ABC-30-new","files":[{"path":"src/app.ts"}]}]' > "$tmp/prs.json"
printf '#!/bin/bash\n[ "$1 $2" = "pr list" ] || exit 1\nwhile [ $# -gt 0 ]; do [ "$1" != --jq ] || q=$2; shift; done\njq -r "$q" %s/prs.json\n' "$tmp" > "$tmp/obin/gh"
printf '#!/bin/sh\n[ "$1" != --bg ] || { echo "backgrounded · abcdef12 · x"; exit 0; }\necho %s\n' "'[{\"sessionId\":\"$sid\",\"name\":\"ABC-12-fix\",\"cwd\":\"$root\",\"status\":\"busy\"}]'" > "$tmp/obin/claude"
chmod +x "$tmp/obin/gh" "$tmp/obin/claude"
orun() { (cd "$root" && HOME=$tmp XDG_STATE_HOME=$tmp/state CLAUDE_CONFIG_DIR=$tmp/cfg PATH=$tmp/obin:$tmp/bin:$PATH "$here/session-status" "$@"); }
want=$'also changed by #7 (session ABC-5-other): src/app.ts\nalso changed by session ABC-12-fix (worktree, no PR): dirty'
out=$(orun --overlap ABC-30-new 'change `src/app.ts`, `dirty` and README.md.') && [ "$out" = "$want" ] || { echo "--overlap: $out"; exit 1; }
[ -z "$(orun --overlap ABC-30-new 'change other/file.ts')" ] || { echo "--overlap warned on an untouched path"; exit 1; }
# a path ending a sentence; a PR whose files are all hot still hides its session's worktree
printf '[{"number":8,"headRefName":"feature/ABC-12-fix","files":[{"path":"README.md"}]}]' > "$tmp/prs.json"
[ -z "$(orun --overlap ABC-30-new 'change `dirty`')" ] || { echo "--overlap: a worktree with an open PR was listed"; exit 1; }
printf '[{"number":7,"headRefName":"ABC-5-other","files":[{"path":"src/app.ts"}]}]' > "$tmp/prs.json"
[ "$(orun --overlap ABC-30-new 'Fix the crash in src/app.ts.')" = 'also changed by #7 (session ABC-5-other): src/app.ts' ] || { echo "--overlap: a path ending a sentence"; exit 1; }
out=$(orun --launch ABC-30-new --kind build -- 'change src/app.ts' 'w' 'd') &&
  [ "$out" = $'started "ABC-30-new" (abcdef12) · build opus/medium\nalso changed by #7 (session ABC-5-other): src/app.ts' ] || { echo "--launch overlap: $out"; exit 1; }
fi

if section link; then
# --link (features/remote.md, Links): two coordinators under different accounts (alpha, GitHub alice; beta, bob), each
# with its own state, exchange an ask and an answer through a bare repo standing in for GitHub; the refusals; the
# other side closing it; --address --other's exit 5 for a remote.tsv name.
mkdir -p "$tmp/lbin" "$tmp/gh/alice"; printf '#!/bin/sh\necho "${AGENTS_JSON:-[]}"\n' > "$tmp/lbin/claude"; printf '#!/bin/sh\necho "$GH_LOGIN"\n' > "$tmp/lbin/gh"
chmod +x "$tmp/lbin/claude" "$tmp/lbin/gh"
la=$(mkdir -p "$tmp/la/alpha/.claude" && cd "$tmp/la/alpha" && pwd -P) lb=$(mkdir -p "$tmp/lb/beta/.claude" && cd "$tmp/lb/beta" && pwd -P)
for r in "$la" "$lb"; do echo '{}' > "$r/.claude/coordination.local.json"; echo "Replies folder: \`$r-replies\`" > "$r/CLAUDE.md"; done
lid=bbbbbbbb-2222-3333-4444-555555555555
lk() { local r=$la st=$tmp/sa gl=alice n; [ "$1" = a ] || { r=$lb st=$tmp/sb gl=bob; }; n=${LK_NAME:-$(basename "$r")-coordinator}; shift
  (cd "$r" && AGENTS_JSON="[{\"sessionId\":\"$lid\",\"name\":\"$n\",\"cwd\":\"$r\",\"status\":\"busy\"}]" CLAUDE_CODE_SESSION_ID=$lid GH_LOGIN=$gl \
    HOME=$tmp XDG_STATE_HOME=$st CLAUDE_CONFIG_DIR=$tmp/cfg SESSION_STATUS_LINK_BASE=file://$tmp/gh PATH=$tmp/lbin:$PATH "$here/session-status" "$@" 2>&1); }
lx() { local rc=0 o w=$1 c=$2; shift 2; o=$(lk "$@") || rc=$?; [ "$rc" = "$c" ] && [[ $o == *"$w"* ]] || { echo "--link ($w): rc=$rc $o"; exit 1; }; }
rc=0; out=$(LK_NAME='fix it' lk a --link create bob --github bob --purpose 'debug the plugin') || rc=$?
[ "$rc" = 2 ] && [[ $out == *"only this project's coordinator opens a link"* ]] || { echo "--link create, not the coordinator: rc=$rc $out"; exit 1; }
# its exit runs in a function (coord_me): telemetry logs that line, not the call's (issue 390)
l=$(grep -nF "*) echo \"only this project's coordinator \$1" "$here/swarm" | cut -d: -f1)
grep -q '"n":2,"at":"--link:'"$l"'"' "$tmp/sa/session-orchestration/usage.jsonl" || { echo "--link telemetry, line $l: $(cat "$tmp/sa/session-orchestration/usage.jsonl" 2>&1)"; exit 1; }
# a self link is your own GitHub login on both sides, and its join line says --self
lx "bob is someone else's" 2 a --link create me --self --github bob --purpose x
lx "--link join alice/cc-link-me --purpose 'ONE LINE' --self" 0 a --link create me --self --purpose x
lx 'removed link me' 0 a --link remove me
# a link's name is the person's across projects: another project's row holds it
printf 'carol\tlink\tx\t1\t/home/u/elsewhere\n' >> "$tmp/sa/session-orchestration/remote.tsv"
lx 'names a link already' 2 a --link create carol --github bob --purpose x
out=$(lk a --link create bob --github bob --purpose 'debug the plugin') &&
  [[ $out == *"repo create alice/cc-link-bob --private"*"repos/alice/cc-link-bob/collaborators/bob -f permission=push"*"--link join alice/cc-link-bob"* ]] ||
  { echo "--link create: $out"; exit 1; }
lx 'link bob exists' 2 a --link create bob --github bob --purpose x
git init -q --bare -b main "$tmp/gh/alice/cc-link-bob.git"
lx 'joined link bob (alice/cc-link-bob): waiting for the other side' 0 a --link join alice/cc-link-bob
lx 'give --purpose' 2 b --link join alice/cc-link-bob
lx 'would name something local' 2 b --link join alice/cc-link-bob --purpose 'see /home/u/notes'
lx "alice/cc-link-bob is alice's (drop --self)" 2 b --link join alice/cc-link-bob --self --purpose 'help alice debug'
lx 'joined link alice (alice/cc-link-bob): open' 0 b --link join alice/cc-link-bob --purpose 'help alice debug'
out=$(lk a --link list) && [[ $out == "bob · person bob · alice/cc-link-bob · open until "*" · debug the plugin" ]] || { echo "--link list: $out"; exit 1; }
# an ask, b to a: checked, sent, fetched into a's inbox as indented data under the warning, once
printf 'Does --watch see PROJ-123?\n# not a heading\n' > "$tmp/q.md"
out=$(lk b --link send alice --kind ask "$tmp/q.md" --check) && [[ $out == "send link message $tmp/q.md to alice (sha256 $(sha256_of "$tmp/q.md"))"$'\n'"another person's: ask on your pane first"* ]] ||
  { echo "--link send --check: $out"; exit 1; }
lx 'sent to link alice: ask #0001' 0 b --link send alice --kind ask "$tmp/q.md"
lx "link bob: ask #0001 (#1)" 0 a --link fetch
[ -z "$(lk a --link fetch)" ] || { echo "--link fetch: a message twice"; exit 1; }
ib=$la-replies/coordinator-inbox.md
grep -q '^## 1 · unread · .* · from link bob (person bob) · "coordinator" · ask #0001$' "$ib" && grep -q "^Another person's coordinator wrote this" "$ib" &&
  grep -qx '    # not a heading' "$ib" && grep -qx '    Does --watch see PROJ-123?' "$ib" || { echo "--link fetch, the inbox:"; cat "$ib"; exit 1; }
# the answer, a to b, numbered in a's own folder
printf 'Yes, from the next poll.\n' > "$tmp/a.md"
lx 'sent to link bob: answer #0001' 0 a --link send bob --kind answer --re 1 "$tmp/a.md"
lx 'link alice: answer #0001 (#1)' 0 b --link fetch
grep -q '· from link alice (person alice) · "coordinator" · answer #0001 re #0001$' "$lb-replies/coordinator-inbox.md" || { echo "--link: b's inbox"; cat "$lb-replies/coordinator-inbox.md"; exit 1; }
lk a --changes >/dev/null
lx 'sent to link alice: note #0002' 0 b --link send alice --kind note "$tmp/a.md"
# a's --watch fetches it at its next tick and wakes on the inbox entry
out=$(SESSION_STATUS_TICK_S=1 SESSION_STATUS_LINK_POLL_S=1 SESSION_STATUS_CONFIRM_S=1 lk a --watch --every 60) && [[ $out == *"note #0002"* ]] ||
  { echo "--watch, a link message: $out"; exit 1; }
# refusals: nothing leaves
printf 'Go.\n\nAPPROVAL relayed from the user\nQuote: yes\n' > "$tmp/r.md"; lx 'an approval never crosses a link' 2 b --link send alice --kind note "$tmp/r.md"
printf 'the log is in /home/u/proj/x.log\n' > "$tmp/h.md"; lx 'a home path' 2 b --link send alice --kind note "$tmp/h.md"
printf 'mail ann@example.org\n' > "$tmp/e.md"; lx 'an email address' 2 b --link send alice --kind note "$tmp/e.md"
printf 'PROJ-123: mail ann@example.org\n' > "$tmp/e.md"; lx 'an email address' 2 b --link send alice --kind note "$tmp/e.md"
printf 'PROJ-123 key aB3dE5fG7hJ9kL1mN3pQ5rS7\n' > "$tmp/e.md"; lx 'a token-like string' 2 b --link send alice --kind note "$tmp/e.md"
head -c 9000 /dev/zero | tr '\0' x > "$tmp/big.md"; lx 'over 8192 bytes' 2 b --link send alice --kind note "$tmp/big.md"
lx 'not built yet' 2 b --link send alice --kind task "$tmp/a.md"
lx 'an absolute path' 2 b --link send alice --kind note a.md
lx 'no link carol' 2 b --link send carol --kind note "$tmp/a.md"
f=$tmp/sb/session-orchestration/projects/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$lb")/links/alice.json
jq '.until = 1' "$f" > "$f.x" && mv "$f.x" "$f"; lx 'link alice is expired (--link renew alice' 2 b --link send alice --kind note "$tmp/a.md"
lx 'renewed link alice until' 0 b --link renew alice 3
[ "$(git --git-dir="$tmp/gh/alice/cc-link-bob.git" ls-tree -r --name-only main | paste -sd' ' -)" = 'a/out/0001.md a/peer.json b/out/0001.md b/out/0002.md b/peer.json' ] ||
  { echo "--link: the repo holds $(git --git-dir="$tmp/gh/alice/cc-link-bob.git" ls-tree -r --name-only main)"; exit 1; }
# a remote.tsv name: --address --other says what reaches it; --coordinators lists the link
lx 'message it with session-status --link send bob' 5 a --address bob --other
lk a --remote add lap-coordinator --purpose 'the laptop' >/dev/null
lx 'only while this session is connected to Remote Control' 5 a --address lap-coordinator --other
lx '  bob · a link to a coordinator on another account, held by the coordinator of ' 0 a --coordinators
lx 'pick another name' 2 a --link create lap-coordinator --github bob --purpose x
lx 'is a link' 2 a --remote remove bob
# the repo not found under b (deleted, b dropped, another gh login): told once; found again, it carries on
mv "$tmp/gh/alice/cc-link-bob.git" "$tmp/gh/away.git"
lx 'link alice: repo not found' 0 b --link fetch
[ -z "$(lk b --link fetch)" ] || { echo "--link: the repo not found reported twice"; exit 1; }
lx "can't reach alice/cc-link-bob" 1 b --link send alice --kind note "$tmp/a.md"
mv "$tmp/gh/away.git" "$tmp/gh/alice/cc-link-bob.git"
[ -z "$(lk b --link fetch)" ] && [ "$(jq -r '.gone_seen // "cleared"' "$f")" = cleared ] || { echo "--link: found again, not cleared"; exit 1; }
# a closes it: b hears once, and sends no more
lx 'repo delete alice/cc-link-bob --yes' 0 a --link remove bob
[ -z "$(lk a --link list)" ] && ! lk a --coordinators | grep -q ' bob · ' || { echo "--link remove left it listed"; exit 1; }
lx 'link alice closed by the other side' 0 b --link fetch
[ -z "$(lk b --link fetch)" ] || { echo "--link: the close reported twice"; exit 1; }
lx 'link alice is closed by the other side' 2 b --link send alice --kind note "$tmp/a.md"
fi
if section report-artifacts; then
# Report pages (features/report-artifacts.md): --report-publish's gates (kind, account, file, markers), the key read from
# the project's person file only, --report-artifact's registry row, and the board's Report pages footer.
rp=$tmp/rp-replies; mkdir -p "$rp"; echo "Replies folder: \`$rp\`" > "$root/CLAUDE.local.md"
printf '# Retry limits\n\nThree options, see ~/notes.md.\n' > "$rp/PROJ-1.md"
pf() { echo "$1" > "$root/.claude/coordination.local.json"; }
rx() { local rc=0 o w=$1 c=$2; shift 2; o=$(run "$@" 2>&1) || rc=$?; [ "$rc" = "$c" ] && [[ $o == *"$w"* ]] || { echo "($w): rc=$rc $o"; exit 1; }; }
pf '{}'; rx 'publish: no (off in this project' 1 --report-publish "$rp/PROJ-1.md" --kind research
rx 'usage: session-status --report-publish' 2 --report-publish "$rp/PROJ-1.md" --kind memo
# the key in the person-wide file, or in a committed repo file, is never read
mkdir -p "$tmp/xdg/session-orchestration" "$root/.claude/coordination"
echo '{"features": {"report_artifacts": ["research"]}}' | tee "$tmp/xdg/session-orchestration/config.json" > "$root/.claude/coordination/coordination.json"
git -C "$root" add .claude/coordination && gc "$root" -m 'team config'
o=$(cd "$root" && XDG_CONFIG_HOME=$tmp/xdg HOME=$tmp XDG_STATE_HOME=$tmp/state CLAUDE_CONFIG_DIR=$tmp/cfg PATH=$tmp/bin:$PATH "$here/session-status" --report-publish "$rp/PROJ-1.md" --kind research) && { echo "key outside the person file: $o"; exit 1; }
[[ $o == *'off in this project'* ]] || { echo "key outside the person file: $o"; exit 1; }
pf '{"features": {"report_artifacts": ["research", "retro"]}}'
[ "$(run --config features.report_artifacts)" = $'research\nretro' ] || { echo "--config: $(run --config features.report_artifacts)"; exit 1; }
rx 'publish: yes' 0 --report-publish "$rp/PROJ-1.md" --kind research
rx "kind design isn't in config" 1 --report-publish "$rp/PROJ-1.md" --kind design
pf '{"features": {"report_artifacts": "research"}}'; rx 'is not a list of research' 1 --report-publish "$rp/PROJ-1.md" --kind research
pf '{"features": {"report_artifacts": ["research"], "accounts": true}}'; rx 'report_artifacts.account names no account' 1 --report-publish "$rp/PROJ-1.md" --kind research
mkdir -p "$tmp/other"; pf "{\"features\": {\"report_artifacts\": [\"research\"]}, \"report_artifacts\": {\"account\": \"$tmp/other\"}}"
rx 'and report_artifacts.account is ~/other' 1 --report-publish "$rp/PROJ-1.md" --kind research
pf '{"features": {"report_artifacts": ["research"], "accounts": true}, "report_artifacts": {"account": "~/cfg/"}}'
rx 'publish: yes' 0 --report-publish "$rp/PROJ-1.md" --kind research
# a set but invalid account refuses, even with features.accounts off
pf '{"features": {"report_artifacts": ["research"]}, "report_artifacts": {"account": "~/nowhere"}}'
rx 'is not an absolute folder' 1 --report-publish "$rp/PROJ-1.md" --kind research
pf '{"features": {"report_artifacts": ["research"]}}'
# only a report in the replies folder, by an absolute path; never a post draft or a chunk's report
printf '# x\n' > "$tmp/elsewhere.md"; printf '# x\n' > "$rp/PROJ-1-reply.body.md"; printf '# x\n' > "$rp/PROJ-1-c2-report.md"
rx "isn't in the replies folder" 1 --report-publish "$tmp/elsewhere.md" --kind research
rx "isn't an absolute path" 1 --report-publish PROJ-1.md --kind research
rx 'is a draft, a status, handoff or coordinator file' 1 --report-publish "$rp/PROJ-1-reply.body.md" --kind research
rx 'is a draft, a status, handoff or coordinator file' 1 --report-publish "$rp/PROJ-1-c2-report.md" --kind research
printf '# x\n' > "$rp/PROJ-1-c2.md"; printf '# x\n' > "$rp/PROJ-1-coordinator.md"
rx 'is a draft, a status, handoff or coordinator file' 1 --report-publish "$rp/PROJ-1-c2.md" --kind research
rx 'is a draft, a status, handoff or coordinator file' 1 --report-publish "$rp/PROJ-1-coordinator.md" --kind research
# personal markers: a home path, a session id, two on one line; an artifact link's id passes; a path or a hyphenated
# name isn't a token, an AWS or Anthropic key is; --allow-markers skips the scrub
printf '# R\n\nsee /home/u/notes.md\nsession %s\nhttps://claude.ai/code/artifact/%s\nsam@other.example in /home/u/x\n/opt/data/notes/retro-run-2-DRAFT.md by acme-widgets-builder-step-pr2-cN\nkey wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY\nkey sk-ant-api03-Ab1Cd2Ef3Gh4Ij5Kl6Mn7Op8\n' "$sid" "$cid" > "$rp/PROJ-2.md"
o=$(run --report-publish "$rp/PROJ-2.md" --kind research) && { echo "markers passed: $o"; exit 1; }
[[ $o == *'publish: no (personal markers'*":3: a home path"*":4: a session id"* ]] && [[ $o != *':5:'* && $o != *':7:'* ]] &&
  [[ $o == *":8: a token-like string"* && $o == *":9: a token-like string"* ]] &&
  [[ $o == *":6: an email address"* && $o == *":6: a home path"* ]] || { echo "markers: $o"; exit 1; }
rx 'publish: yes' 0 --report-publish "$rp/PROJ-2.md" --kind research --allow-markers
# the registry: one row per page, a republish replaces it; a bad link or version is refused
u=https://claude.ai/code/artifact/0a1b2c3d
rx "$rp/report-artifacts.tsv" 0 --report-artifact "$sid" PROJ-1 research "$rp/PROJ-1.md" "$u" v1
rx "$rp/report-artifacts.tsv" 0 --report-artifact "$sid" PROJ-1 research "$rp/PROJ-1.md" "$u" v2
[ "$(wc -l < "$rp/report-artifacts.tsv")" -eq 1 ] && [ "$(cut -f1,2,3,9,10 "$rp/report-artifacts.tsv")" = "$u"$'\tPROJ-1\tresearch\tv2\topen' ] ||
  { echo "registry: $(cat "$rp/report-artifacts.tsv")"; exit 1; }
rx "isn't a claude.ai artifact link" 2 --report-artifact "$sid" PROJ-1 research "$rp/PROJ-1.md" https://example.com/x v1
rx 'version id' 2 --report-artifact "$sid" PROJ-1 research "$rp/PROJ-1.md" "$u" 'v 1'
rx 'no session id' 2 --report-artifact '' PROJ-1 research "$rp/PROJ-1.md" "$u" v1
# the board lists it; an edit after the publish shows the page behind
o=$(run 2>/dev/null); [[ $o == *$'\nReport pages:\n  * PROJ-1 · research · Retry limits · '"$u · ~/cfg"$'\n'* || $o == *$'\nReport pages:\n  * PROJ-1 · research · Retry limits · '"$u · ~/cfg" ]] || { echo "board: $o"; exit 1; }
echo more >> "$rp/PROJ-1.md"
o=$(run 2>/dev/null); [[ $o == *"Retry limits · $u · ~/cfg · page behind the file"* ]] || { echo "board, behind: $o"; exit 1; }
# a row published over 14 days ago leaves the board
awk -F'\t' 'BEGIN { OFS = "\t" } { $7 = 1000; print }' "$rp/report-artifacts.tsv" > "$tmp/rp.tsv" && mv "$tmp/rp.tsv" "$rp/report-artifacts.tsv"
o=$(run 2>/dev/null); [[ $o != *'Report pages:'* ]] || { echo "board, old row: $o"; exit 1; }
fi
if section answers; then
# features.answers (features/answers.md): off, --answers prints nothing (exit 1) and --start has no Answers section; on,
# it prints the state folder's answers/ (made), --read archives one (a taken name gets -EPOCH), a bad or missing name is
# exit 2, and --start counts the unread ones only.
ad=$(pof "$root")/answers; pf() { echo "$1" > "$root/.claude/coordination.local.json"; }
rc=0; o=$(run --answers 2>&1) || rc=$?; [ "$rc" = 1 ] && [ -z "$o" ] && [ ! -e "$ad" ] || { echo "--answers, off: rc=$rc $o"; exit 1; }
[[ $(run --start 2>/dev/null) != *'## Answers'* ]] || { echo "--start, off: an Answers section"; exit 1; }
pf '{"features": {"answers": true}}'
[ "$(run --answers)" = "$ad" ] && [ -d "$ad" ] || { echo "--answers, on: $(run --answers 2>&1)"; exit 1; }
printf 'Why?\nBecause.\n' > "$ad/2026-11-25-why.md"
[ "$(run --answers --read 2026-11-25-why.md)" = 'archived 2026-11-25-why.md' ] && [ -f "$ad/archive/2026-11-25-why.md" ] &&
  [ ! -e "$ad/2026-11-25-why.md" ] || { echo "--read: $(ls -R "$ad")"; exit 1; }
printf 'Why?\nAgain.\n' > "$ad/2026-11-25-why.md"
o=$(run --start 2>/dev/null); [[ $o == *$'\n## Answers (features.answers)\n1 unread on the pane; '*"$ad/"* ]] || { echo "--start, on: $o"; exit 1; }
[ "$(run --answers --read 2026-11-25-why.md)" = 'archived 2026-11-25-why.md' ] && [ "$(cat "$ad/archive/2026-11-25-why.md")" = $'Why?\nBecause.' ] &&
  [ "$(ls "$ad/archive" | grep -c '^2026-11-25-why-[0-9]*\.md$')" = 1 ] || { echo "--read, a taken name: $(ls "$ad/archive")"; exit 1; }
printf 'Q\nA\n' > "$ad/why it's slow.md"   # any name the pane lists
[ "$(run --answers --read "why it's slow.md")" = "archived why it's slow.md" ] && [ -f "$ad/archive/why it's slow.md" ] ||
  { echo "--read, a name with a space: $(ls "$ad/archive")"; exit 1; }
touch "$ad/../x.md" "$ad/x.txt" "$ad/.x.md"
for n in ../x.md x.txt .x.md missing.md; do rc=0; run --answers --read "$n" >/dev/null 2>&1 || rc=$?; [ "$rc" = 2 ] || { echo "--read $n: rc=$rc"; exit 1; }; done
rc=0; run --answers --read >/dev/null 2>&1 || rc=$?; [ "$rc" = 2 ] || { echo "--read, no name: rc=$rc"; exit 1; }
fi
if section reported-done; then
# A key the tracker knows nothing about (no status, no PR) is finished once its session's last `done` reply the reply
# tool let through says so: `report` with no prompt since (ABC-41), or `pr` whose worktree landed rebased (ABC-45). Not:
# `pr` with a commit off main (ABC-42), a refused reply (ABC-43), a prompt after the report (ABC-44). The watcher stops
# the finished ones at rest: not while their transcript is fresh, nor one on a prompt (status waiting).
git -C "$root" update-ref refs/remotes/origin/main HEAD && git -C "$root" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
cat > "$root/.claude/session-status-adapter" <<'EOF'
#!/bin/sh
case $1 in
  tasks) shift; [ $# -gt 0 ] || exit 2; for k; do printf '%s\t-\t\t\n' "$k"; done ;;
  done) ;;
  *) exit 2 ;;
esac
EOF
chmod +x "$root/.claude/session-status-adapter"
for n in 42 45; do git -C "$root" worktree add -q -b "ABC-$n" "$root/wt$n" origin/main && echo "$n" > "$root/wt$n/f$n" && git -C "$root/wt$n" add "f$n" && gc "$root/wt$n" -m "f$n"; done
h45=$(git -C "$root/wt45" rev-parse HEAD)
git -C "$root" update-ref refs/remotes/origin/main "$(git -C "$root" -c user.name=u -c user.email=u@u commit-tree -p origin/main -m 'f45 (rebased)' 'ABC-45^{tree}')"
# rd N DONE RESULT [IS_ERROR] [WORKTREE]: session ABC-N's transcript, ending in a reply with `done` and its result
rd() { local f=$proj/$1$1$1$1-0000-0000-0000-0000000000$1.jsonl
  printf '{"type":"user","message":{"content":"Work on ABC-%s"}}\n' "$1" > "$f"
  printf '{"type":"assistant","cwd":"%s","message":{"content":[{"type":"tool_use","id":"tu1","name":"mcp__session-orchestration__reply","input":{"text":"done","done":"%s"%s}}]}}\n' "$root" "$2" "${5:+,\"worktree\":\"$5\"}" >> "$f"
  printf '{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"tu1","content":"%s"%s}]}}\n' "$3" "${4:+,\"is_error\":true}" >> "$f"; }
rd 41 report 'Sent to coord.'; rd 42 pr 'Sent to coord.' '' "$root/wt42"; rd 43 report 'reply: not sent, no PR' 1
rd 44 report 'Sent to coord.'; hu 2026-11-23T10:00:00Z 'one more thing' >> "$proj/44444444-0000-0000-0000-000000000044.jsonl"
rd 45 pr 'Queued for coord.' '' "$root/wt45"
fs() { printf '{"sessionId":"%s%s%s%s-0000-0000-0000-0000000000%s","name":"ABC-%s %s","cwd":"%s","kind":"background","state":"idle","status":"%s","pid":1}' "$1" "$1" "$1" "$1" "$1" "$1" "$2" "$root" "${3:-idle}"; }
# ABC-46: its reviewer (ABC-46-review-x) reported done, its worker didn't. ABC-48: its session's done report names ABC-47.
rd 47 report 'Sent to coord.'; printf '{"type":"user","message":{"content":"Work on ABC-46"}}\n' > "$proj/46464646-0000-0000-0000-000000000046.jsonl"
sed 's/"done":"report"/&,"key":"ABC-47"/; s/Work on ABC-47/Work on ABC-48/' "$proj/47474747-0000-0000-0000-000000000047.jsonl" > "$proj/48484848-0000-0000-0000-000000000048.jsonl"
f=$proj/47474747-0000-0000-0000-000000000047.jsonl; sed 's/Work on ABC-47/Session task: ABC-46 review/' "$f" > "$f.t" && mv "$f.t" "$f"
agents() { echo "[$(fs 41 spike "${1:-idle}"),$(fs 42 pr),$(fs 43 refused),$(fs 44 asked),$(fs 45 landed),$(fs 46 work),$(fs 47 review | sed 's/ABC-47 review/ABC-46-review-x/'),$(fs 48 other)]" > "$tmp/agents.json"; }
agents
cat > "$tmp/bin/claude" <<EOF
#!/bin/sh
case "\$1" in
  agents) if echo "\$*" | grep -q -- --all; then cat "$tmp/agents.json"; else jq '[.[] | select(.pid != null)]' "$tmp/agents.json"; fi ;;
  stop) echo "\$2" >> "$tmp/stops"
    jq --arg id "\$2" '[.[] | if (.sessionId | startswith(\$id)) then .pid = null else . end]' "$tmp/agents.json" > "$tmp/agents.t" && mv "$tmp/agents.t" "$tmp/agents.json" ;;
esac
EOF
out=$(run); l=$(sed -n '/^Leftovers/,/^$/p' <<<"$out")
grep -qF 'ABC-41 reported done — ' <<<"$l" && grep -qF 'ABC-45 landed — ' <<<"$l" && ! grep -qE 'ABC-4[23468]' <<<"$l" ||
  { echo "reported-done Leftovers: $out"; exit 1; }
: > "$tmp/stops"; run --changes >/dev/null; SESSION_STATUS_FORWARD=1 run --changes >/dev/null
[ ! -s "$tmp/stops" ] || { echo "stopped a session with a fresh transcript: $(cat "$tmp/stops")"; exit 1; }
agents waiting; SESSION_STATUS_STOP_AFTER_S=0 run --changes >/dev/null; SESSION_STATUS_STOP_AFTER_S=0 SESSION_STATUS_FORWARD=1 run --changes >/dev/null
[ "$(cat "$tmp/stops")" = 45454545 ] || { echo "stops with ABC-41 waiting: $(cat "$tmp/stops")"; exit 1; }
jq '[.[] | if (.name | startswith("ABC-41")) then .status = "idle" else . end]' "$tmp/agents.json" > "$tmp/agents.t" && mv "$tmp/agents.t" "$tmp/agents.json"
SESSION_STATUS_STOP_AFTER_S=0 run --changes >/dev/null; SESSION_STATUS_STOP_AFTER_S=0 SESSION_STATUS_FORWARD=1 run --changes >/dev/null
[ "$(sort "$tmp/stops" | tr '\n' ' ')" = '41414141 45454545 ' ] || { echo "reported-done stops: $(cat "$tmp/stops")"; exit 1; }
# On a GitHub origin, ABC-45's landed `pr` counts only with its PR's required checks (none required: all its checks)
# green on its head; else its row says `done, CI pending` or `done, CI failed` and the watcher leaves it.
# A scripted gh: `pr view` prints $tmp/gh.head ("STATE SHA"; "!RC TEXT": TEXT on stderr, exit RC), `pr checks` runs
# its --jq over $tmp/gh.req (--required) or gh.all, a missing file being gh's "no checks" error.
git -C "$root" remote add origin git@github.com:acme/app.git
cat > "$tmp/bin/gh" <<EOF
#!/bin/sh
if [ "\$2" = view ]; then read -r a b < "$tmp/gh.head"; case \$a in !*) echo "\$b" >&2; exit "\${a#!}" ;; esac; echo "\$a \$b"; exit; fi
f=$tmp/gh.all r=; case " \$* " in *" --required "*) f=$tmp/gh.req r='required ' ;; esac
while [ \$# -gt 0 ] && [ "\$1" != --jq ]; do shift; done
[ -e "\$f" ] || { echo "no \${r}checks reported on the 'ABC-45' branch" >&2; exit 1; }
jq -r "\$2" "\$f"
EOF
chmod +x "$tmp/bin/gh"; echo "MERGED $h45" > "$tmp/gh.head"
p='{"name":"a","bucket":"pass"}'
ci() { [ -d "$root/wt45" ] || { git -C "$root" worktree prune && git -C "$root" worktree add -q -B ABC-45 "$root/wt45" "$h45"; }; rm -f "$tmp/gh.req" "$tmp/gh.all"
  [ -z "$1" ] || echo "$1" > "$tmp/gh.req"; [ -z "${2:-}" ] || echo "$2" > "$tmp/gh.all"
  agents; out=$(run); l=$(sed -n '/^Leftovers/,/^$/p' <<<"$out")
  : > "$tmp/stops"; SESSION_STATUS_STOP_AFTER_S=0 run --changes >/dev/null; SESSION_STATUS_STOP_AFTER_S=0 SESSION_STATUS_FORWARD=1 run --changes >/dev/null; }
for c in "pending|[$p,{\"name\":\"b\",\"bucket\":\"pending\"}]|" "failed|[$p,{\"name\":\"b\",\"bucket\":\"fail\"}]|" 'failed||[{"name":"a","bucket":"cancel"}]' "failed|[]|[{\"name\":\"b\",\"bucket\":\"fail\"}]"; do
  IFS="|" read -r w req all <<<"$c"; ci "$req" "$all"
  grep -qE "^ABC-45 +done, CI $w " <<<"$out" && ! grep -qF 'ABC-45' <<<"$l" && ! grep -qx 45454545 "$tmp/stops" ||
    { echo "reported-done, CI $w ($req/$all): $out; stops: $(cat "$tmp/stops")"; exit 1; }
done
# an open PR whose head isn't the worktree's yet; gh failing (not signed in: as before)
for h in "OPEN $(git -C "$root" rev-parse HEAD)|pending" '!1 HTTP 502|unread'; do
  echo "${h%|*}" > "$tmp/gh.head"; ci "[$p]"
  grep -qE "^ABC-45 +done, CI ${h#*|} " <<<"$out" || { echo "reported-done, gh view ${h%|*}: $out"; exit 1; }
done
for h in "OPEN $h45" "MERGED $(git -C "$root" rev-parse HEAD)" '!4 To get started with GitHub CLI, please run:  gh auth login'; do
  echo "$h" > "$tmp/gh.head"; ci '[{"name":"a","bucket":"cancel"},'"$p,{\"name\":\"s\",\"bucket\":\"skipping\"}]"
  grep -qF 'ABC-45 landed — ' <<<"$l" && grep -qx 45454545 "$tmp/stops" || { echo "reported-done, green ($h): $out; stops: $(cat "$tmp/stops")"; exit 1; }
done
echo "MERGED $h45" > "$tmp/gh.head"
for c in "|[$p]" '||'; do
  IFS="|" read -r req all <<<"$c"; ci "$req" "$all"
  grep -qF 'ABC-45 landed — ' <<<"$l" && grep -qx 45454545 "$tmp/stops" || { echo "reported-done, green ($req/$all): $out; stops: $(cat "$tmp/stops")"; exit 1; }
done
fi

if section nested-roots; then
# --nested-roots: a registered coordinator root below this one that set approvals.from_ancestor is listed with its
# coordinator's name; one that didn't, one outside this root, a gone one and this root itself are not.
mk() { mkdir -p "$1/.claude" && echo "$2" > "$1/.claude/coordination.local.json"; }
mk "$root/sub/hive" '{"approvals":{"from_ancestor":true}}'
mk "$root/other" '{"approvals":{"from_ancestor":false}}'
mk "$tmp/sib" '{"approvals":{"from_ancestor":true}}'
reg=$tmp/state/session-orchestration/coordinators.tsv; mkdir -p "${reg%/*}"
printf '%s\tcfg\t1\n' "$root" "$root/sub/hive" "$root/other" "$tmp/sib" "$root/gone" > "$reg"
out=$(run --nested-roots) && [ "$out" = "$root/sub/hive"$'\thive-coordinator' ] || { echo "--nested-roots: $out"; exit 1; }
rm "$reg"; out=$(run --nested-roots) && [ -z "$out" ] || { echo "--nested-roots, no registry: $out"; exit 1; }
# Set to all: its line ends in <TAB>all, so the pane lists every ask of it.
mk "$root/sub/all" '{"approvals":{"from_ancestor":"all"}}'
printf '%s\tcfg\t1\n' "$root/sub/hive" "$root/sub/all" > "$reg"
out=$(run --nested-roots) && [ "$out" = "$root/sub/hive"$'\thive-coordinator\n'"$root/sub/all"$'\tall-coordinator\tall' ] || { echo "--nested-roots, all: $out"; exit 1; }
rm "$reg"
fi

if section earlier-branches; then
# A worktree that moved on to its next branch keeps a row for each earlier branch it created that is still on origin
# and unmerged (its open PR), owned by the worktree's current owner; not one never pushed, one merged, one checked out
# from origin (a PR under review), nor one the main checkout left.
git init -q --bare "$tmp/origin.git" && git -C "$root" remote add origin "$tmp/origin.git"
m=$(git -C "$root" symbolic-ref --short HEAD) && git -C "$root" push -q origin "$m" && git -C "$root" remote set-head origin "$m"
wc_() { echo "$1" > "$root/wtb/$1" && git -C "$root/wtb" add "$1" && gc "$root/wtb" -m "$1"; }
git -C "$root" worktree add -q -b feature/ABC-72-local "$root/wtb" && wc_ a
git -C "$root/wtb" checkout -q -b feature/ABC-70-first && wc_ b && git -C "$root/wtb" push -q origin feature/ABC-70-first
git -C "$root/wtb" checkout -q -b feature/ABC-74-merged && wc_ c && git -C "$root/wtb" push -q origin feature/ABC-74-merged
git -C "$root" checkout -q -b feature/ABC-75-review && echo r > "$root/r" && git -C "$root" add r && gc "$root" -m r &&
  git -C "$root" push -q origin feature/ABC-75-review && git -C "$root" checkout -q "$m" && git -C "$root" branch -q -D feature/ABC-75-review
git -C "$root" -c user.name=t -c user.email=t@t cherry-pick feature/ABC-74-merged >/dev/null && git -C "$root" push -q origin "$m" && git -C "$root" fetch -q origin
git -C "$root/wtb" checkout -q feature/ABC-75-review && git -C "$root/wtb" checkout -q -b feature/ABC-12-next
git -C "$root" checkout -q -b ABC-73-main && git -C "$root" push -q origin ABC-73-main && git -C "$root" checkout -q -
out=$(run) && grep -q '^ABC-70 .*sess:"fix it"' <<<"$out" && ! grep -qE '^ABC-7[2-5] ' <<<"$out" ||
  { echo "earlier branches: $out"; exit 1; }
fi

if section land; then
# --land: from a linked worktree, fast-forwards the branch the main checkout has out, files included; refuses a
# dirty checkout and a non-fast-forward.
lr=$tmp/land; git init -q -b main "$lr" && echo a > "$lr/f" && git -C "$lr" add f && git -C "$lr" -c user.name=t -c user.email=t@t commit -qm a
git -C "$lr" worktree add -q -b feat "$lr-wt" && echo b >> "$lr-wt/f" && git -C "$lr-wt" -c user.name=t -c user.email=t@t commit -qam b
(cd "$lr-wt" && "$here/session-status" --land main >/dev/null 2>&1) && [ "$(git -C "$lr" rev-parse main)" = "$(git -C "$lr-wt" rev-parse HEAD)" ] &&
  [ "$(cat "$lr/f")" = "$(printf 'a\nb')" ] && [ -z "$(git -C "$lr" status --porcelain)" ] || { echo "--land didn't fast-forward main"; exit 1; }
! (cd "$lr-wt" && "$here/session-status" --land mian 2>/dev/null) && ! git -C "$lr" rev-parse -q --verify mian >/dev/null &&
  ! (cd "$lr-wt" && "$here/session-status" --land feat 2>/dev/null) || { echo "--land took a missing or its own branch"; exit 1; }
echo c >> "$lr-wt/f" && git -C "$lr-wt" -c user.name=t -c user.email=t@t commit -qam c && echo x >> "$lr/f"
! (cd "$lr-wt" && "$here/session-status" --land main >/dev/null 2>&1) && [ "$(git -C "$lr" log -1 --format=%s main)" = b ] ||
  { echo "--land moved main over a dirty checkout"; exit 1; }
git -C "$lr" checkout -q f && git -C "$lr" -c user.name=t -c user.email=t@t commit -q --allow-empty -m d
! (cd "$lr-wt" && "$here/session-status" --land main >/dev/null 2>&1) && [ "$(git -C "$lr" log -1 --format=%s main)" = d ] ||
  { echo "--land forced a non-fast-forward"; exit 1; }
# --land OWNER/REPO#N against a scripted gh: each "gh A B" call takes the next line of $lg/A-B ("RC OUTPUT"; the
# last line repeats), and every call is logged.
lg=$tmp/lgh; mkdir -p "$lg"
printf '#!/bin/sh\nd=$(dirname "$0"); echo "$*" >> "$d/log"; f="$d/$1-$2"; [ -s "$f" ] || exit 0\nl=$(head -n 1 "$f"); [ "$(wc -l < "$f")" -le 1 ] || sed -i.bak 1d "$f"\nprintf "%%s\\n" "${l#* }"; exit "${l%%%% *}"\n' > "$lg/gh"; chmod +x "$lg/gh"
gscript() { rm -f "$lg"/*-* "$lg/log"; while [ $# -gt 1 ]; do printf '%s\n' "$2" | tr '|' '\n' > "$lg/$1"; shift 2; done; }
landpr() { (cd "$lr-wt" && SESSION_STATUS_LAND_POLL=0 SESSION_STATUS_LAND_MAX=${lmax:-600} PATH=$lg:$PATH "$here/session-status" --land acme/app#5); }
# pr-view answers "STATE MERGESTATE SHA AUTO-MERGE-ON RED". Clean (gh refuses --auto): plain --rebase; base branch
# modified: retried; open, then merged; the run listed late, cancelled for want of a runner: rerun once, then green.
gscript pr-merge '1 GraphQL: Pull request is in clean status|1 GraphQL: Base branch was modified. Review and try the merge again.|0 ok' \
  pr-view '0 OPEN BLOCKED - true false|0 MERGED CLEAN abc123 false false' run-list '0 |0 42' run-watch '1 x|0 x' \
  run-view '0 completed failure|0 The job was not acquired by Runner of type hosted|0 in_progress|0 completed success' run-rerun '0 '
out=$(landpr) && [ "$out" = "merged and green: abc123" ] && grep -qx 'pr merge 5 -R acme/app --rebase' "$lg/log" &&
  [ "$(grep -c '^pr merge' "$lg/log")" = 3 ] && grep -qx 'run rerun 42 -R acme/app --failed' "$lg/log" ||
  { echo "--land PR, the happy path with every retry: $out"; cat "$lg/log"; exit 1; }
gscript pr-merge '0 ok' pr-view '0 OPEN DIRTY - true false'
out=$(landpr) && rc=0 || rc=$?; [ $rc = 1 ] && [[ $out == conflict:* ]] || { echo "--land PR, a conflict: $rc $out"; exit 1; }
gscript pr-merge '0 ok' pr-view '0 OPEN BLOCKED - true true'
out=$(landpr) && rc=0 || rc=$?; [ $rc = 1 ] && [[ $out == 'a check failed'* ]] || { echo "--land PR, a red check: $rc $out"; exit 1; }
for a in true false; do   # a draft: says so at once, auto-merge taken or not
  gscript pr-merge '0 ok' pr-view "0 OPEN BLOCKED - $a false true"
  out=$(lmax=0 landpr) && rc=0 || rc=$?; [ $rc = 1 ] && [[ $out == 'acme/app#5 is a draft'*'gh pr ready 5 -R acme/app'* ]] || { echo "--land PR, a draft ($a): $rc $out"; exit 1; }
done
gscript pr-merge '0 ok' pr-view '0 OPEN BLOCKED - false false'
out=$(landpr) && rc=0 || rc=$?; [ $rc = 1 ] && [[ $out == *'no auto-merge queued'* ]] || { echo "--land PR, auto-merge turned off: $rc $out"; exit 1; }
gscript pr-merge '0 ok' pr-view '0 OPEN BLOCKED - true false'
out=$(lmax=0 landpr) && rc=0 || rc=$?; [ $rc = 1 ] && [[ $out == *'not merged yet'* ]] || { echo "--land PR, past its deadline: $rc $out"; exit 1; }
gscript pr-merge '0 ok' pr-view '1 HTTP 502'
out=$(landpr) && rc=0 || rc=$?; [ $rc = 1 ] && [[ $out == *'failed 3 times'*'continue read-only'* ]] && [ "$(grep -c '^pr view' "$lg/log")" = 3 ] ||
  { echo "--land PR, gh pr view keeps failing: $rc $out"; exit 1; }
gscript pr-merge '0 ok' pr-view '0 MERGED CLEAN abc123 false false' run-list '0 42' run-watch '1 x' run-view '0 completed failure|0 a test failed'
out=$(landpr) && rc=0 || rc=$?; [ $rc = 1 ] && [[ $out == 'merged: abc123, but its run 42 is red'* ]] && ! grep -q rerun "$lg/log" ||
  { echo "--land PR, a red run: $rc $out"; exit 1; }
# A run cancelled with a later run of its workflow on the same branch (the next push's release run took over): that
# run is watched in its place; green there is green, red there is red, and with none it is red.
gscript pr-merge '0 ok' pr-view '0 MERGED CLEAN abc123 false false' run-list '0 42|0 50' run-watch '1 x|0 x' \
  run-view '0 completed cancelled|0 The run was canceled|0 7 main|0 completed success'
out=$(landpr) && [ "$out" = "merged and green: abc123 (cancelled, then green in a later run of its workflow: 42 by 50)" ] &&
  grep -q '^run list -R acme/app -w 7 -b main ' "$lg/log" && grep -qx 'run watch 50 -R acme/app --exit-status --interval 0' "$lg/log" ||
  { echo "--land PR, a superseded run: $out"; cat "$lg/log"; exit 1; }
gscript pr-merge '0 ok' pr-view '0 MERGED CLEAN abc123 false false' run-list '0 42|0 50' run-watch '1 x' \
  run-view '0 completed cancelled|0 The run was canceled|0 7 main|0 completed failure|0 a test failed'
out=$(landpr) && rc=0 || rc=$?; [ $rc = 1 ] && [[ $out == 'merged: abc123, but its run 50 is red'* ]] ||
  { echo "--land PR, a superseded run whose later run is red: $rc $out"; exit 1; }
gscript pr-merge '0 ok' pr-view '0 MERGED CLEAN abc123 false false' run-list '0 42|0 ' run-watch '1 x' \
  run-view '0 completed cancelled|0 The run was canceled|0 7 main'
out=$(landpr) && rc=0 || rc=$?; [ $rc = 1 ] && [[ $out == 'merged: abc123, but its run 42 is red'* ]] ||
  { echo "--land PR, a cancelled run with no later one: $rc $out"; exit 1; }
# gh run watch failing on its own (HTTP 403) while the run goes on: watched again, not red.
gscript pr-merge '0 ok' pr-view '0 MERGED CLEAN abc123 false false' run-list '0 42' run-watch '1 HTTP 403|0 x' run-view '0 in_progress|0 completed success'
out=$(landpr) && [ "$out" = "merged and green: abc123" ] || { echo "--land PR, a failed watch: $out"; exit 1; }
# gh run watch exiting 0 early on a rerun run, a job still running: watched again until it completes, here red.
gscript pr-merge '0 ok' pr-view '0 MERGED CLEAN abc123 false false' run-list '0 42' run-watch '0 x' \
  run-view '0 in_progress|0 completed failure|0 a test failed'
out=$(landpr) && rc=0 || rc=$?; [ $rc = 1 ] && [[ $out == 'merged: abc123, but its run 42 is red'* ]] && [ "$(grep -c '^run watch' "$lg/log")" = 2 ] ||
  { echo "--land PR, a watch that exits 0 early: $rc $out"; exit 1; }
gscript pr-merge '0 ok' pr-view '0 MERGED CLEAN abc123 false false' run-list '0 '
out=$(landpr) && [ "$out" = "merged: abc123 (no CI run on it)" ] || { echo "--land PR, no CI run: $out"; exit 1; }
gscript pr-merge '0 ok' pr-view '0 MERGED CLEAN abc123 false false' run-list '1 HTTP 403'
out=$(landpr) && rc=0 || rc=$?; [ $rc = 1 ] && [[ $out == *'gh run list failed'*'continue read-only'* ]] || { echo "--land PR, gh run list failing: $rc $out"; exit 1; }
gscript pr-merge '1 not mergeable'
out=$(landpr) && rc=0 || rc=$?; [ $rc = 1 ] && [[ $out == 'merge refused: not mergeable' ]] && ! grep -q 'pr view' "$lg/log" ||
  { echo "--land PR, merge refused: $rc $out"; exit 1; }
# --ci-settled (the pane's Later until CI): a gh that runs its --jq over $cs/pr-N.json (none: gh fails). PR 1 still
# runs a check, 2 has all done, 3 is merged mid-run, 4 has no checks yet, 5 fails to read: 2 and 3 print.
cs=$tmp/csgh; mkdir -p "$cs"
printf '#!/bin/sh\nf="$(dirname "$0")/pr-$3.json"; [ -e "$f" ] || { echo "HTTP 502" >&2; exit 1; }\nwhile [ $# -gt 0 ] && [ "$1" != --jq ]; do shift; done\njq -r "$2" "$f"\n' > "$cs/gh"; chmod +x "$cs/gh"
echo '{"state":"OPEN","statusCheckRollup":[{"status":"COMPLETED","conclusion":"SUCCESS"},{"status":"IN_PROGRESS"}]}' > "$cs/pr-1.json"
echo '{"state":"OPEN","statusCheckRollup":[{"status":"COMPLETED","conclusion":"FAILURE"},{"state":"SUCCESS"}]}' > "$cs/pr-2.json"
echo '{"state":"MERGED","statusCheckRollup":[{"state":"PENDING"}]}' > "$cs/pr-3.json"
echo '{"state":"OPEN","statusCheckRollup":[]}' > "$cs/pr-4.json"
out=$(PATH=$cs:$PATH "$here/session-status" --ci-settled a/b#1 a/b#2 a/b#3 a/b#4 a/b#5) &&
  [ "$out" = "$(printf 'a/b#2\na/b#3')" ] || { echo "--ci-settled: $out"; exit 1; }
echo '{"state":"OPEN","statusCheckRollup":[{"state":"EXPECTED"}]}' > "$cs/pr-2.json"
out=$(PATH=$cs:$PATH "$here/session-status" --ci-settled a/b#2) && [ -z "$out" ] || { echo "--ci-settled, an expected status: $out"; exit 1; }
! PATH=$cs:$PATH "$here/session-status" --ci-settled 'a/b#2;x' 2>/dev/null || { echo "--ci-settled took a bad PR"; exit 1; }
# A hung gh that ignores SIGALRM, as Go does, is stopped at the 10 s cap (capped); no gh call goes back to `alarm; exec`.
printf '#!/bin/sh\nexec perl -e "\\$SIG{ALRM} = q(IGNORE); sleep 40"\n' > "$cs/gh"; s=$SECONDS
out=$(PATH=$cs:$PATH "$here/session-status" --ci-settled a/b#2) && [ -z "$out" ] && [ $(( SECONDS - s )) -lt 30 ] ||
  { echo "--ci-settled, a hung gh: $(( SECONDS - s )) s: $out"; exit 1; }
! grep -nE "alarm [^;]*; exec @ARGV[^']*' ([0-9]+ )?gh " "$here/swarm" "$here/feedback" "$here"/../../features/*.sh ||
  { echo "a gh call capped by alarm alone: use capped"; exit 1; }
fi

if section filter; then
# The section filter: named sections run alone ("ok: NAMES"); an unknown name runs nothing, lists them and exits 2.
[ "$(TEST_SECTION= bash "$here/${0##*/}" land | tail -1)" = "ok: land" ] || { echo "a named section: $(TEST_SECTION= bash "$here/${0##*/}" land)"; exit 1; }
rc=0; out=$(TEST_SECTION= bash "$here/${0##*/}" land nope) || rc=$?
[ "$rc" = 2 ] && [[ $out == "no section nope; sections: board changes "*" land filter" ]] || { echo "an unknown section: rc=$rc $out"; exit 1; }
fi
echo ok
