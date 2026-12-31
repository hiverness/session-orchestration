#!/usr/bin/env bash
# Self-check for swarm's command line and the session-status wrapper: swarm.tsv against the script's own options and
# status-reference.md's Commands, the grammar, each sub's help and usage, and that the wrapper only translates.
# What each sub does is session-status.test.sh's, run through the wrapper. Run: bash swarm.test.sh
set -uo pipefail; unset XDG_CONFIG_HOME XDG_STATE_HOME XDG_CACHE_HOME CLAUDE_CODE_SESSION_ID SWARM_OLD SO_HOST GIT_DIR GIT_WORK_TREE
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(cd "$(mktemp -d)" && pwd -P); trap 'rm -rf "$tmp"' EXIT
export HOME=$tmp CLAUDE_CONFIG_DIR=$tmp/cfg
fails=0; fail() { echo "FAIL $*"; fails=$((fails + 1)); }
mkdir -p "$tmp/bin" "$tmp/cfg/projects" "$tmp/proj/.claude" "$tmp/proj/notes" "$tmp/proj/replies" "$tmp/cut" "$tmp/stub" "$tmp/out"
for c in claude gh osascript open; do printf '#!/bin/sh\necho "[]"\n' > "$tmp/bin/$c"; chmod +x "$tmp/bin/$c"; done
export PATH=$tmp/bin:$PATH
git -C "$tmp/proj" init -q
echo '{"pending": {"file": "notes/pending.md"}, "features": {"answers": true}}' > "$tmp/proj/.claude/coordination.local.json"
echo '- Replies folder: `replies`' > "$tmp/proj/CLAUDE.md"; echo '# Pending' > "$tmp/proj/notes/pending.md"
cd "$tmp/proj" || exit 1
tsv=$here/swarm.tsv ref=$here/status-reference.md
words=() olds=()
while IFS=$'\t' read -r w o; do words+=("$w") olds+=("$o"); done < "$tsv"
[ "${#words[@]}" -gt 80 ] || fail "swarm.tsv: only ${#words[@]} rows"
# batch N: waits after every 6th background job, so a loaded machine isn't flooded
batch() { [ $(($1 % 6)) != 5 ] || wait; }

# --- the map: one row per form, and every option the script tests for has a row or is a documented argument
for c in 1 2; do d=$(cut -f$c "$tsv" | sort | uniq -d); [ -z "$d" ] || fail "swarm.tsv names twice: $d"; done
cat > "$tmp/opts.py" <<'E'
import re, sys
code, tsv, ref = (open(p).read() for p in sys.argv[1:])
mine = set()
for l in code.split('\n'):
    if re.match(r'\s*#', l): continue
    for m in re.finditer(r'(?:^|[\s(;|])((?:--[a-z-]+(?:=\*)?\|)*--[a-z-]+(?:=\*)?)\)', l): mine |= set(re.findall(r'--[a-z-]+', m[1]))
    for m in re.finditer(r'\$\{?\d(?::-)?\}?"? !?=+ "?(--[a-z-]+)', l): mine.add(m[1])
    for m in re.finditer(r'usage:.*', l): mine |= set(re.findall(r'--[a-z][a-z-]+', m[0]))
rows = [l.split('\t') for l in tsv.splitlines()]
flags = {f for _, o in rows for f in o.split() if f.startswith('--')}
cells = [re.split(r'(?<!\\) \| ', l)[0] for l in ref.splitlines() if l.startswith('| `swarm ')]
listed = set(re.findall(r'--[a-z][a-z-]+', ref))
# git's and claude's own options, which the script passes on or reads in their command lines
theirs = {'--', '---', '--porcelain', '--show-current', '--git-common-dir', '--dangerously-skip-permissions', '--permission-mode'}
# list_sessions' and list_accounts' (lib.sh), and set.sh's between its own steps
theirs |= {'--all', '--separate', '--interactive'}
if len(mine) < 90: print('the option scan found only', len(mine))
for f in sorted(mine - flags - listed - theirs): print(f, 'has no swarm.tsv row and status-reference.md does not name it')
# plan's sub-options are read by plan.py
for f in sorted(flags - mine - {'--brief', '--next', '--check', '--done'}): print(f, 'is in swarm.tsv, but the script never tests for it')
forms = {w for w, _ in rows}
for c in cells:
    for f in re.findall(r'(?:`|/ )swarm ([a-z][a-z-]*(?: [a-z][a-z-]*)*)', c):
        w = f.split()
        if not any(' '.join(w[:n]) in forms for n in (1, 2, 3)): print('Commands names swarm', f, 'which is no form')
E
out=$(python3 -I "$tmp/opts.py" "$here/swarm" "$tsv" "$ref" 2>&1); [ -z "$out" ] || fail "map: $out"

# --- the wrapper: old form in, the same old arguments at the body, nothing printed, swarm's exit code and streams
# cut/swarm: the real parser up to the body, which prints the arguments the body would get
awk '/^\[ "\$\{1:-\}" = --init \] && \{/ { print "printf \"<%s>\" \"$@\"; exit"; f = 1; exit } { print } END { exit !f }' "$here/swarm" > "$tmp/cut/swarm" || fail "the parser's end moved: fix the cut"
cp "$here/session-status" "$tsv" "$ref" "$tmp/cut/"; cp "$here/session-status" "$tsv" "$tmp/stub/"
printf '%s\n' 'printf "<%s>" "$@"; echo " ${SWARM_OLD##*/}"; echo err >&2; exit 7' > "$tmp/stub/swarm"
for i in "${!words[@]}"; do
  w=${words[i]} o=${olds[i]}; [ "$w" != help ] || continue
  if [[ $o == *FILE* ]]; then old=("${o%% *}" 'a file.md'); s=${o#*FILE}; [ -z "$s" ] || old+=("${s# }"); new=('a file.md')
  else old=($o); new=(); fi
  [ "$w" = status ] && x=(KEY-1 'b c') || x=(x 'b c' '')
  [ "$w" != inbox ] || x=()   # inbox takes a sub only
  want=$(printf '<%s>' ${old[@]+"${old[@]}"} ${x[@]+"${x[@]}"})
  got=$(bash "$tmp/cut/session-status" ${old[@]+"${old[@]}"} ${x[@]+"${x[@]}"} 2>&1); [ "$got" = "$want" ] || fail "wrapper $o: the body got $got, not $want"
  got=$(bash "$tmp/cut/swarm" $w ${new[@]+"${new[@]}"} ${x[@]+"${x[@]}"} 2>&1); [ "$got" = "$want" ] || fail "swarm $w: the body got $got, not $want"
  # the longest row wins: the words the wrapper picks are this row's
  got=$(bash "$tmp/stub/session-status" ${old[@]+"${old[@]}"} ${x[@]+"${x[@]}"} 2> "$tmp/err"); rc=$?
  [[ $got == "<${w// /><}>"*" session-status" ]] && [ "$rc $(cat "$tmp/err")" = "7 err" ] || fail "wrapper $o: ran swarm $got (exit $rc, stderr $(cat "$tmp/err"))"
done
# no argument, an unknown flag and a bare key are the sweep's
[ "$(bash "$tmp/cut/session-status" 2>&1)" = '<>' ] || fail "wrapper with no argument: $(bash "$tmp/cut/session-status" 2>&1)"
[ "$(bash "$tmp/cut/session-status" --nope x 2>&1)" = '<--nope><x>' ] || fail "wrapper: an unknown flag"
[ "$(bash "$tmp/cut/swarm" status -- land 2>&1)" = '<land>' ] || fail "swarm status -- KEY"
# an old form's argument that reads as one more swarm word stays an argument; so does one that is a row's own text
while IFS='|' read -r a b; do
  got=$(bash "$tmp/cut/session-status" "$a" "$b" 1 2>&1); [ "$got" = "<$a><$b><1>" ] || fail "wrapper $a $b: the body got $got"
done <<'E'
--inbox|read
--inbox|add
--inbox|--
--successor|done
--init|moved
--answers|read
--plan|FILE
--launch --list|x
E
got=$(bash "$tmp/cut/session-status" --plan -- --done 1 2>&1); [ "$got" = '<--plan><--><--done><1>' ] || fail "wrapper: a plan file named --: $got"
# a relative path found through an exported CDPATH, where cd prints the folder
got=$(cd "$tmp" && CDPATH=. bash cut/session-status --kind x 2>&1); [ "$got" = '<--kind><x>' ] || fail "wrapper under CDPATH: $got"
# through a symlink to this folder lib.sh still finds swarm.tsv, so the words stay the old ones
ln -s "$here" "$tmp/dl"; got=$(bash "$tmp/dl/session-status" --nope 2>&1)
[ "$got" = 'session-status: unknown option --nope (session-status --help)' ] || fail "wrapper through a symlink: $got"

# --- a CRLF swarm.tsv (a Windows clone with core.autocrlf, issue 784) reads as the LF one, by every reader
mkdir -p "$tmp/crlf" "$tmp/pl/skills/orchestrating-sessions"; cp "$tmp/cut/swarm" "$here/session-status" "$ref" "$tmp/crlf/"
awk '{ printf "%s\r\n", $0 }' "$tsv" | tee "$tmp/crlf/swarm.tsv" > "$tmp/pl/skills/orchestrating-sessions/swarm.tsv"
while IFS='|' read -r f a; do
  want=$(bash "$tmp/cut/$f" $a 2>&1; echo "exit $?") got=$(bash "$tmp/crlf/$f" $a 2>&1; echo "exit $?")
  [ "$got" = "$want" ] || fail "CRLF swarm.tsv, $f $a: $(printf %q "${got:0:300}"), not ${want:0:300}"
done <<'E'
swarm|coord successor
swarm|coord successor started x
swarm|coord start
swarm|config root
swarm|plan check x.md
swarm|session launch --list
swarm|session
swarm|help
session-status|--successor
session-status|--successor done
session-status|--plan x.md --check
session-status|--help --launch
E
cp "$here/../../lib.sh" "$tmp/pl/"
got=$(SWARM_OLD=x bash -c '. "$1"; printf %s "$O_successor|$o_successor"' _ "$tmp/pl/lib.sh" 2>&1)
[ "$got" = 'session-status --successor|--successor' ] || fail "CRLF swarm.tsv, lib.sh: $(printf %q "$got")"
# in the repo, a checkout is LF whatever the user's git config
if git -C "$here" ls-files --error-unmatch swarm.tsv > /dev/null 2>&1; then
  got=$(git -C "$here" check-attr eol -- swarm.tsv); [ "$got" = 'swarm.tsv: eol: lf' ] || fail "no eol=lf in .gitattributes: $got"
fi

# --- the grammar: refusals exit 2, say why on stderr, and run nothing
no() { # no WANT ARGS…: swarm ARGS is refused with a line holding WANT
  local want=$1 got rc; shift; got=$(bash "$tmp/cut/swarm" "$@" 2>&1 >/dev/null); rc=$?
  [ "$rc" = 2 ] && [[ $got == *"$want"* ]] || fail "swarm $*: exit $rc, $got (want 2, $want)"
}
no "nothing goes before AREA, not --kind" --kind x
no "nothing goes before AREA, not -C" -C /tmp status
no "no area sessions" sessions
no "no area  (swarm help)" ''; no "no area session launch" 'session launch' x
no "session needs one of: launch, queue list" session
no "session has no nope, only: launch" session nope
no "session has no queue, only" session queue
no "session has no queue list, only" session 'queue list'
no "session has no --launch, only" session --launch x
no "swarm session queue list" session launch --list
no "swarm status watch" status --watch
no "swarm session launch" status -- --launch
no "swarm plan check" plan show x.md --check
# SWARM_OLD in the environment opens no way past the gate's matchers: `status` still takes no old flag
export SWARM_OLD=1
no "swarm land" status --land main
no "swarm link" status --link send bob
no "swarm land" status -- --land main
no "no area nope" nope --land main
no "swarm link send" link -- send bob
no "swarm link renew" link -- renew bob
unset SWARM_OLD
no "swarm coord successor done" coord successor --done
no "inbox has no --read (swarm help inbox)" inbox --read
no "inbox has no nope" inbox nope
no "swarm help: no command nope" help nope
# the wrapper's --help takes an old flag alone, and finds the rows by it
for a in --nope inbox --outbox; do
  got=$(bash "$here/session-status" --help $a 2>&1); rc=$?
  [ "$rc $got" = "2 session-status --help: no command $a" ] || fail "wrapper --help $a: exit $rc, $got"
done
[[ $(bash "$here/session-status" --help --launch) == *'`session-status --launch --list'* ]] || fail "wrapper --help --launch: no queue row"
[[ $(bash "$here/session-status" --help --inbox) != *$'\n| `session-status --inbox-add'* ]] || fail "wrapper --help --inbox: another flag's rows"
[ "$(bash "$here/swarm" session launch -h 2>&1)" = "$(bash "$here/swarm" help session launch 2>&1)" ] || fail "session launch -h"
for a in $(cut -f1 "$tsv" | cut -d' ' -f1 | sort -u); do
  grep -qxF "$a" <(cut -f1 "$tsv") || no "$a needs one of: " "$a"
done

# --- help: the areas, each area, each sub
top=$(bash "$here/swarm" 2>&1); rc=$?; [ "$rc" = 0 ] && [ "$top" = "$(bash "$here/swarm" --help 2>&1)" ] || fail "swarm alone isn't its help: $rc $top"
for a in $(cut -f1 "$tsv" | cut -d' ' -f1 | sort -u); do
  grep -qE "^  $a +" <<<"$top" || fail "help lists no $a"
  h=$(bash "$here/swarm" help "$a" 2>&1); rc=$?
  [ "$rc" = 0 ] && ! grep -qvF "swarm $a" <<<"$h" && { [ "$a" = help ] || [ "$h" = "$(bash "$here/swarm" "$a" --help 2>&1)" ]; } || fail "help $a: exit $rc, $h"
done
for i in "${!words[@]}"; do
  w=${words[i]}
  { h=$(bash "$here/swarm" help $w 2>&1); rc=$?
    [ "$rc" = 0 ] && ! grep -qvF "swarm $w" <<<"$h" || echo "help $w: exit $rc, ${h:0:200}" > "$tmp/out/h.$i"
    h=$(bash "$here/session-status" --help ${olds[i]%% *} 2>&1); rc=$?
    [[ ${olds[i]} == --outbox* || ${olds[i]} == --pr-poll || $rc = 0 ]] && ! grep -q 'swarm ' <<<"${h%% | *}" || echo "--help ${olds[i]%% *}: exit $rc, ${h:0:200}" > "$tmp/out/o.$i"; } &
  batch "$i"
done; wait

# --- each sub's usage, exit 2, in its own caller's words: SUB|ARGS
usage='status|--nope
status stale|--nope
status owner|
status activity|--roots
status ci-settled|--nope
status brief|--nope
session launch|
session queue list|x
session queue cancel|
session queue now|
session send|
session handover|
session set|
session resume-ended|
session peek|
session dir|
session diff|
session address|
session search|
session claim|
session overlap|
session remove-worktree|
session open|
session prev-name|
session resume-limit|x
model pick|
credit status|--nope
credit reserve|
credit settle|
credit record|
credit mark|
land|
approval relay|
approval feature|
coord live|--nope
coord list|--nope
coord of|
coord successor|--nope
coord successor started|
coord successor done|--nope
coord await|
coord name-check|
coord remote|
link|
link create|
link join|
link send|
link list|x
link renew|
link remove|
inbox read|x
inbox take-held|--nope
inbox add|
notices dismiss|
notices forward|
report file|
report publish|
report artifact|
report answers|x
report answers read|
pending add|
pending done|
pending history|
pending detail|
pending git|
plan show|
plan check|
plan next|
plan brief|
plan done|
config purpose|
config parent|
config pane-section|
init|--nope
init moved|'
# These have no usage line: they take no arguments, or answer whatever they are given (as their old forms did).
none='status changes
status watch
status prs
status agents
status urls
session queue due
session stop
session compact
approval list
coord start
coord nested
link fetch
link kind
inbox
inbox sent
inbox outbox
inbox outbox-done
notices file
pending show
config get
config section
config root
help'
got=$( { cut -d'|' -f1 <<<"$usage"; echo "$none"; } | sort) want=$(cut -f1 "$tsv" | sort)
[ "$got" = "$want" ] || fail "a sub with no usage check here: $(diff <(echo "$got") <(echo "$want"))"
i=0
while IFS='|' read -r w a; do
  o=; for j in "${!words[@]}"; do [ "${words[j]}" != "$w" ] || o=${olds[j]}; done
  { export CLAUDE_CODE_SESSION_ID=11111111-2222-3333-4444-555555555555; rc2=2; [ "$w" != "session open" ] || rc2=1   # its old exit code
    e=$(bash "$here/swarm" $w $a 2>&1 </dev/null); rc=$?
    [ "$rc" = "$rc2" ] && [[ $e == *"swarm "* || $e == "unknown argument: $a"* ]] && [[ $e != *session-status* ]] || echo "swarm $w $a: exit $rc, ${e:0:300}" > "$tmp/out/u.$i"
    if [[ $o == *FILE* ]]; then set -- ${o%% *}; else set -- $o $a; fi
    e=$(bash "$here/session-status" "$@" 2>&1 </dev/null); rc=$?
    [ "$rc" = "$rc2" ] && [[ $e == *"session-status"* || $e == "unknown "* ]] && [[ $e != *swarm\ [a-z]* ]] || echo "session-status $*: exit $rc, ${e:0:300}" > "$tmp/out/w.$i"; } &
  batch "$i"; i=$((i + 1))
done <<<"$usage"; wait
for f in "$tmp"/out/*; do [ ! -s "$f" ] || fail "$(cat "$f")"; done
[ "$fails" = 0 ] || { echo "$fails failed"; exit 1; }
echo ok
