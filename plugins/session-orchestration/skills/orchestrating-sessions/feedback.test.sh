#!/usr/bin/env bash
# feedback's self-test, under a temp HOME and XDG_STATE_HOME (`claude` and `gh` stubbed). Prints "ok" or the failures.
set -u
FB=$(cd "$(dirname "$0")" && pwd)/feedback
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/home" "$T/bin" "$T/acme-widgets/.claude" "$T/plugin-clone"
printf '#!/bin/sh\n[ "$1" != agents ] || echo "${AGENTS_JSON:-[]}"\n' > "$T/bin/claude"
printf '#!/bin/sh\necho "$*" >> "%s/gh.log"\n[ -z "${GH_SLEEP:-}" ] || exec perl -e "\\$SIG{ALRM} = q(IGNORE); sleep shift" "$GH_SLEEP"\ncase "$1 $2" in "pr view") printf "%%b" "${GH_PR:-}" ;; "issue view") printf "%%b" "${GH_VIEW:-}" ;; issue*) printf "%%b" "${GH_OUT:-}" ;; esac\nexit "${GH_RC:-1}"\n' "$T" > "$T/bin/gh"; chmod +x "$T/bin/claude" "$T/bin/gh"
export HOME=$T/home XDG_STATE_HOME=$T/state PATH=$T/bin:$PATH
export GIT_CONFIG_GLOBAL=$T/home/.gitconfig   # it outranks HOME: never touch the real one
unset XDG_CONFIG_HOME CLAUDE_CONFIG_DIR
git config --global user.name 'Pat Doe'; git config --global user.email pat@example.org
cd "$T/acme-widgets" && git init -q || { echo "FAIL git init"; exit 1; }
D=$XDG_STATE_HOME/session-orchestration/feedback
fails=0
fail() { echo "FAIL $*"; fails=$((fails + 1)); }
today=$(date +%F)

a=$("$FB" add bugfixes 'Status exits when the adapter prints nothing' --where skills/x/session-status:206 \
  --found 'coordinating; a status sweep' --evidence 'empty line, status failed' --suggested 'treat it as none')
b0=${a##*/}; today=${b0:0:10}   # the add's own date: a run can cross midnight
[ -f "$a" ] && [[ $a == "$D/bugfixes/$today-status-exits-when-the-adapter-prints-nothing.md" ]] || fail "add: $a"
grep -qx -- '- status: open' "$a" && grep -qx -- "- seen: $today" "$a" && grep -qx 'suggested: treat it as none' "$a" || fail "case body: $(cat "$a")"

# Dedup: the same place, the same file and a title word, or two title words; the plugin's own names don't count.
out=$("$FB" add bugfixes 'Other thing' --where skills/x/session-status:206 --found f --evidence e); rc=$?
[ "$rc" = 3 ] && grep -qF "$a" <<<"$out" || fail "dedup by place: rc=$rc $out"
"$FB" add bugfixes 'The adapter times out' --where skills/x/session-status:9 --found f --evidence e >/dev/null; rc=$?
[ "$rc" = 3 ] || fail "dedup by file and word: rc=$rc"
o=$("$FB" add bugfixes 'session-status sessions plugin when' --where skills/x/session-status:9 --found f --evidence e); rc=$?
[ "$rc" = 0 ] && rm -f "$o" || fail "dedup on the plugin's own names: rc=$rc"
"$FB" add features 'Adapter prints nothing useful' --where lib.sh --found f --evidence e >/dev/null; rc=$?
[ "$rc" = 3 ] || fail "dedup by title words: rc=$rc"
b=$("$FB" add features 'Adapter prints nothing useful' --where lib.sh --found f --evidence e --new) && [ -f "$b" ] || fail "--new: $b"

"$FB" add bugfixes t --where /abs/path --found f --evidence e 2>/dev/null; [ $? = 2 ] || fail "absolute --where accepted"
"$FB" add bugfixes t --where x --found f --evidence $'1\n2\n3\n4' 2>/dev/null; [ $? = 2 ] || fail "4-line evidence accepted"
"$FB" add misc t --where x --found f --evidence e 2>/dev/null; [ $? = 2 ] || fail "bad category accepted"
"$FB" add bugfixes t --found f --evidence e --where 2>/dev/null; [ $? = 2 ] || fail "a flag without its value"
"$FB" add bugfixes t --where x --found f --evidence e --suggested $'x\n- status: dropped' 2>/dev/null; [ $? = 2 ] || fail "a newline in --suggested"

# seen: once a day; list sorts by it; count.
"$FB" seen "$b"; "$FB" seen "$b"; b0=${b##*/}; today=${b0:0:10}
[ "$(grep -c "$today" <<<"$(grep '^- seen:' "$b")")" = 1 ] || fail "seen twice in a day: $(grep seen "$b")"
sed -i.bak "s/^- seen: .*/- seen: 2026-01-01, $today/" "$b" && rm -f "$b.bak"
[ "$(cut -f3 <<<"$("$FB" list)" | head -1)" = "$b" ] || fail "list order: $("$FB" list)"
[ "$("$FB" count)" = "2 open (1 seen ≥2×)" ] || fail "count: $("$FB" count)"

# footer: once a day.
f1=$("$FB" footer); f2=$("$FB" footer)
[[ $f1 == "plugin feedback: 2 open (1 seen ≥2×)"* ]] && [ -z "$f2" ] || fail "footer: '$f1' then '$f2'"
echo 2026-01-01 > "$D/.footer-shown"; [ -n "$("$FB" footer)" ] || fail "footer not shown on a new day"

# mark; count and footer go quiet with nothing open.
"$FB" mark "${a#"$D"/}" sent 'https://github.com/o/r/issues/1#c-2&x=1' && "$FB" mark "$b" dropped   # a store-relative FILE too
e=$("$FB" mark bugfixes/none.md dropped 2>&1); [ $? = 2 ] && [[ $e == "no case file bugfixes/none.md"* ]] || fail "mark of a missing case: $e"
grep -qxF -- '- status: sent https://github.com/o/r/issues/1#c-2&x=1' "$a" || fail "mark sent: $(grep status "$a")"
[ -z "$("$FB" count)" ] && [ -z "$("$FB" list)" ] && [ "$("$FB" list --all | wc -l | tr -d ' ')" = 2 ] || fail "after mark: count/list"
rm -f "$D/.footer-shown"; [ -z "$("$FB" footer)" ] || fail "footer with nothing open"

# mode: config, then repo_dir, then gh.
[ "$("$FB" mode)" = issue ] || fail "mode without gh: $("$FB" mode)"
[ "$(GH_RC=0 "$FB" mode)" = fork-pr ] || fail "mode with gh: $(GH_RC=0 "$FB" mode)"
echo "{\"feedback\": {\"repo_dir\": \"$T/plugin-clone\"}}" > .claude/coordination.local.json
[ "$("$FB" mode)" = pr ] || fail "mode with repo_dir: $("$FB" mode)"
echo '{"feedback": {"mode": "local", "repo_dir": "~/nowhere"}}' > .claude/coordination.local.json
[ "$("$FB" mode)" = local ] || fail "mode from config: $("$FB" mode)"
# The person-wide file counts in every project; the project's person file outranks it.
mkdir -p "$HOME/.config/session-orchestration"
echo "{\"feedback\": {\"mode\": \"issue\", \"repo_dir\": \"$T/plugin-clone\"}}" > "$HOME/.config/session-orchestration/config.json"
[ "$("$FB" mode)" = local ] || fail "project file under the person-wide one: $("$FB" mode)"
echo '{}' > .claude/coordination.local.json
[ "$("$FB" mode)" = issue ] || fail "mode from the person-wide file: $("$FB" mode)"
rm "$HOME/.config/session-orchestration/config.json"

# brief: the apply brief, its PR line by approvals.pr_create; a missing case file refused.
echo '{"approvals": {"pr_create": true}}' > .claude/coordination.local.json
out=$("$FB" brief fix-x 'it breaks.' "$a")
[[ $out == "Work on fix-x: Apply plugin feedback: $a. Follow feedback.md, Applying,"*" Open your PR yourself (approvals.pr_create is on). Why: it breaks. Done when:"* ]] || fail "brief, pr_create on: $out"
echo '{"approvals": {"pr_create": false}}' > .claude/coordination.local.json
[[ $("$FB" brief fix-x why "$a") == *" Ask before gh pr create. Why: why."* ]] || fail "brief, pr_create off"
echo '{"approvals": {"pr_create": true}, "feedback": {"send": "auto"}}' > .claude/coordination.local.json
[[ $("$FB" brief fix-x why "$a") == *" Open your PR or issue yourself once feedback scrub passes"*"(feedback.send is auto: "*" Why: why."* ]] || fail "brief, feedback.send auto"
"$FB" brief fix-x why "$T/none.md" 2>/dev/null && fail "brief with a missing case file"
[[ $("$FB" brief fix-x 'does it hang?' "$a") == *" Why: does it hang? Done when:"* ]] || fail "brief, a WHY ending in ?"
# Issue first in the pr and fork-pr modes only; a relative case path becomes absolute (the approval hook reads it).
[[ $("$FB" brief fix-x why "$a") != *"Issue first"* ]] || fail "brief, issue first in the issue mode"
for m in pr fork-pr; do
  echo "{\"feedback\": {\"mode\": \"$m\"}}" > .claude/coordination.local.json; out=$("$FB" brief fix-x why "$a")
  [[ $out == *" release checks. Issue first: before any code change, open one issue per case"*" Done when: the change is implemented with the repo's checks passing, a PR is open whose body has a Fixes #N line for each case's issue, and each case is marked sent <its issue url>. When"* ]] || fail "brief, issue first in the $m mode: $out"
done
echo '{"feedback": {"mode": "local"}}' > .claude/coordination.local.json
[[ $("$FB" brief fix-x why "$a") != *"Issue first"* ]] || fail "brief, issue first in the local mode"
[[ $(cd "${a%/*}" && "$FB" brief fix-x why "${a##*/}") == *"Apply plugin feedback: $a. Follow"* ]] || fail "brief, a relative case path"
echo '{"approvals": {"pr_create": true}, "feedback": {"send": "auto"}}' > .claude/coordination.local.json

# apply: the brief goes to swarm session launch as its --brief-file (a copy beside a stub); bad args start nothing.
mkdir -p "$T/plug/skills/o"; cp "$FB" "$T/plug/skills/o/"; cp "${FB%/*}/../../lib.sh" "$T/plug/"
printf '#!/bin/sh\necho "$*" > "%s/launched"; cat "$7" >> "%s/launched"; exit ${RC:-0}\n' "$T" "$T" > "$T/plug/skills/o/swarm"
chmod +x "$T/plug/skills/o/swarm"
"$T/plug/skills/o/feedback" apply fix-x 'it breaks.' "$a" || fail "apply exit"
[[ $(head -1 "$T/launched") == "session launch fix-x --kind build --brief-file "* ]] && [ "$(tail -n +2 "$T/launched")" = "$("$FB" brief fix-x 'it breaks.' "$a")" ] || fail "apply launch: $(cat "$T/launched")"
"$T/plug/skills/o/feedback" apply --kind mechanical fix-x 'it breaks.' "$a" && [[ $(head -1 "$T/launched") == "session launch fix-x --kind mechanical "* ]] || fail "apply --kind: $(head -1 "$T/launched")"
# exit 3 (another owner): the start-anyway line it printed names the brief file, so that file stays
RC=3 "$T/plug/skills/o/feedback" apply fix-x 'it breaks.' "$a"; rc=$?; bf=$(head -1 "$T/launched"); bf=${bf##* }
[ "$rc" = 3 ] && [ -s "$bf" ] || fail "apply, exit 3 keeps the brief: $rc $bf"; rm -f "$bf"
rm -f "$T/launched"
"$T/plug/skills/o/feedback" apply --kind fix-x why "$a" 2>/dev/null; [ $? = 2 ] && [ ! -e "$T/launched" ] || fail "apply --kind without enough args"
"$T/plug/skills/o/feedback" apply fix-x why 2>/dev/null; [ $? = 2 ] || fail "apply without a case"
"$T/plug/skills/o/feedback" apply fix-x why "$T/none.md" 2>/dev/null; [ $? = 2 ] && [ ! -e "$T/launched" ] || fail "apply with a missing case file"
echo '{}' > .claude/coordination.local.json
[[ $("$FB" repo) =~ ^[^/]+/[^/]+$ ]] || fail "repo: $("$FB" repo)"
[ "$("$FB" label)" = todo ] || fail "label: $("$FB" label)"

# scrub: a clean case passes; each kind of hit is caught.
echo '{"key_pattern": "WID-[0-9]+"}' > .claude/coordination.local.json
clean=$(GH_RC=0 "$FB" add refactorings 'Split the sweep' --where lib.sh --found 'a task session; status' \
  --evidence $'config runs twice; ~/.cache/session-status/x.last stays\nsee https://github.com/'"$("$FB" repo)"'/issues/1' --new)
out=$("$FB" scrub "$clean"); rc=$?
[ "$rc" = 0 ] && [ -z "$out" ] || fail "clean case flagged: $out"
dirty=$T/dirty.md
# One kind per line: scrub names one reason per line.
printf '%s\n' '# x' '- evidence: /opt/data/notes.txt' '- by sam@other.example' '- in acme-widgets' '- see WID-42' \
  '- https://intranet.example.net/x' '- id 0123456789abcdef0123' '```' "make_widgets_$$ --nightly" '```' > "$dirty"   # built here: this file is plugin code
out=$("$FB" scrub "$dirty"); rc=$?
[ "$rc" = 1 ] || fail "dirty case passed (rc=$rc)"
for why in 'an absolute path' 'an email address' 'names a local name' 'a task key' "a URL other than the plugin's" 'a long hex string' 'code not from the plugin'; do
  grep -qF ": $why:" <<<"$out" || fail "scrub missed: $why"
done
# --cached: a list whose session listing failed isn't cached (it may miss roots); one that worked is, and a stale lock
# (over 10 minutes old, though its pid lives) isn't waited on.
C=$T/cache/session-status/scrub
AGENTS_JSON=oops XDG_CACHE_HOME=$T/cache "$FB" scrub --cached "$clean" >/dev/null
[ -z "$(ls "$C" 2>/dev/null)" ] || fail "scrub --cached cached a list whose listing failed: $(ls "$C")"
mkdir -p "$C/$(pwd -P | sed 's/[^A-Za-z0-9]/-/g').lock" && echo $$ > "$C/$(pwd -P | sed 's/[^A-Za-z0-9]/-/g').lock/pid" &&
  touch -t 202001010000 "$C/$(pwd -P | sed 's/[^A-Za-z0-9]/-/g').lock"
XDG_CACHE_HOME=$T/cache "$FB" scrub --cached "$clean" >/dev/null
[ -f "$C/$(pwd -P | sed 's/[^A-Za-z0-9]/-/g')/lit" ] && [ ! -e "$C/$(pwd -P | sed 's/[^A-Za-z0-9]/-/g').lock" ] ||
  fail "scrub --cached didn't cache its list past a stale lock: $(ls -a "$C")"
out=$(XDG_CACHE_HOME=$T/cache "$FB" scrub --cached "$dirty"); grep -qF ': a task key:' <<<"$out" || fail "scrub --cached from the cache missed a key: $out"
# The default task key, with no key_pattern anywhere.
rm .claude/coordination.local.json; printf '# x\n- broke on ABC-4654 rows\n' > "$dirty"
grep -qF ': a task key:' <<<"$("$FB" scrub "$dirty")" || fail "scrub missed the default task key"
printf '# x\n- Pat saw it fail\n' > "$dirty"
grep -qF ': names a local name:' <<<"$("$FB" scrub "$dirty")" || fail "scrub missed a part of the name"
# A config value that is the plugin's own word (a replies folder, a model) is no name.
echo '{"history": {"dirs": ["replies"]}, "coordinator": {"model": "fable"}}' > .claude/coordination.local.json
printf '# x\n- the replies folder; Fable runs it\n' > "$dirty"
[ -z "$("$FB" scrub "$dirty")" ] || fail "plugin words flagged: $("$FB" scrub "$dirty")"
rm .claude/coordination.local.json
# Project cases: this project's own store, any --where, deduped within it; list, count and footer show both scopes.
P=$XDG_STATE_HOME/session-orchestration/feedback-projects/$(pwd -P | sed 's/[^A-Za-z0-9]/-/g')
pc=$("$FB" add features 'Sign-in to the dev host expires hourly' --where /opt/x/login.sh --found 'a task session; deploy' --evidence e --project); b0=${pc##*/}; today=${b0:0:10}
[[ $pc == "$P/features/$today-sign-in-to-the-dev-host-expires-hourly.md" ]] && grep -qx -- "- project: $(pwd -P)" "$pc" &&
  ! grep -q '^- plugin:' "$pc" || fail "project add: $pc"
"$FB" add features 'Sign-in to the dev host expires hourly' --where x --found f --evidence e --project >/dev/null; [ $? = 3 ] || fail "project dedup"
[ "$("$FB" list --project | cut -f3)" = "$pc" ] && [ "$("$FB" list --plugin | cut -f3)" = "$clean" ] &&
  [ "$("$FB" list | wc -l | tr -d ' ')" = 2 ] || fail "list scopes: $("$FB" list)"
[ "$("$FB" count)" = "1 open (0 seen ≥2×); project: 1 open (0 seen ≥2×)" ] || fail "count both: $("$FB" count)"
rm -f "$D/.footer-shown"
[ "$("$FB" footer)" = "plugin feedback: 1 open (0 seen ≥2×) — apply? (feedback.md) · project feedback: 1 open (0 seen ≥2×), for the next retro" ] ||
  fail "footer both: $(rm -f "$D/.footer-shown" "$P/.footer-shown"; "$FB" footer)"
# Each part once a day: the project's stamp is its own, so another project's footer doesn't hide it.
rm -f "$P/.footer-shown"
[ "$("$FB" footer)" = "project feedback: 1 open (0 seen ≥2×), for the next retro" ] || fail "project footer stamp: $("$FB" footer)"
[ -z "$("$FB" footer)" ] || fail "project footer twice"
# A store-relative FILE: found in the project's store; in both stores, refused.
mkdir -p "$D/features" && cp "$pc" "$D/features/" &&
  e=$("$FB" seen "${pc#"$P"/}" 2>&1); [ $? = 2 ] && [[ $e == *"is in both stores"* ]] || fail "a FILE in both stores: $e"
rm "$D/features/${pc##*/}"
"$FB" mark "${pc#"$P"/}" fixed 'the login doc says to refresh first' && grep -qx -- '- status: fixed the login doc says to refresh first' "$pc" &&
  [ -z "$("$FB" count --project)" ] && [ "$("$FB" count)" = "1 open (0 seen ≥2×)" ] || fail "mark fixed: $(grep status "$pc")"
echo '{"feedback": {"project_dir": ".fb"}}' > .claude/coordination.local.json
q=$("$FB" add bugfixes 'Deploy script needs a flag' --where deploy.sh --found f --evidence e --project)
[[ $q == "$(pwd -P)/.fb/bugfixes/"* ]] || fail "feedback.project_dir: $q"
rm .claude/coordination.local.json

# The plugin coordinator (feedback.repo_dir's root): `coordinator` names it while it runs; another root's footer shows
# the plugin's cases only while it doesn't, its own root's as before.
"$FB" coordinator 2>/dev/null; [ $? = 2 ] || fail "coordinator with no repo_dir"
mkdir -p "$T/plugin-clone/.claude" "$HOME/.config/session-orchestration" && echo '{}' > "$T/plugin-clone/.claude/coordination.local.json"
echo "{\"feedback\": {\"repo_dir\": \"$T/plugin-clone\"}}" > "$HOME/.config/session-orchestration/config.json"
R=$(cd "$T/plugin-clone" && pwd -P)
agent() { export AGENTS_JSON="[{\"sessionId\":\"s1\",\"name\":\"plugin-clone-coordinator\",\"state\":\"$1\",\"cwd\":\"$R\"}]"; }
agent done; out=$("$FB" coordinator 2>&1); rc=$?
[ "$rc" = 1 ] && [[ $out == *"(plugin-clone-coordinator) isn't running"* ]] || fail "coordinator not running: rc=$rc $out"
out=$("$FB" coordinator --start); rc=$?
[ "$rc" = 1 ] && [ "$out" = "no terminal opens it here (config terminal): run in a new terminal: cd $(printf %q "$R") && claude --model opus --effort medium -n plugin-clone-coordinator 'Act as a coordinator'" ] ||
  fail "coordinator --start, plain terminal: rc=$rc $out"
# The plugin coordinator's own footer has its own stamp, so it doesn't hide the offer elsewhere.
rm -f "$D/.footer-shown"; [ -n "$(cd "$T/plugin-clone" && "$FB" footer)" ] || fail "footer in the plugin coordinator's root, first"
[ "$("$FB" footer)" = "plugin feedback: 1 open (0 seen ≥2×), for the plugin coordinator, which isn't running — start it? (feedback coordinator --start)" ] ||
  fail "footer, plugin coordinator not running: $(rm -f "$D/.footer-elsewhere"; "$FB" footer)"
# A failed listing is no answer: exit 3, and no footer or stamp.
rm -f "$D/.footer-elsewhere"; AGENTS_JSON=garbled "$FB" coordinator 2>/dev/null; [ $? = 3 ] || fail "coordinator with a failed listing"
[ -z "$(AGENTS_JSON=garbled "$FB" footer)" ] && [ ! -e "$D/.footer-elsewhere" ] || fail "footer with a failed listing"
agent blocked
[ "$("$FB" coordinator)" = plugin-clone-coordinator ] || fail "coordinator running: $("$FB" coordinator 2>&1)"
[ -z "$("$FB" footer)" ] && [ "$(cat "$D/.footer-elsewhere")" = "$(date '+%F %H')" ] || fail "footer with the plugin coordinator running"
rm -f "$D/.footer-shown"
[ "$(cd "$T/plugin-clone" && "$FB" footer)" = "plugin feedback: 1 open (0 seen ≥2×) — apply? (feedback.md)" ] || fail "footer in the plugin coordinator's root"
unset AGENTS_JSON; rm "$HOME/.config/session-orchestration/config.json" "$T/plugin-clone/.claude/coordination.local.json"
# A git worktree outside the project files into the main checkout's store.
git commit -q --allow-empty -m x && git worktree add -q "$T/wt-out" 2>/dev/null || fail "worktree setup"
w=$(cd "$T/wt-out" && "$FB" add bugfixes 'Worktree case' --where x --found f --evidence e --project)
[[ $w == "$P/bugfixes/"* ]] || fail "worktree outside the project: $w"

# A case added in another project keeps that project on the deny list once its sessions are gone.
mkdir -p "$T/other-proj/.claude" && echo '{}' > "$T/other-proj/.claude/coordination.local.json"
(cd "$T/other-proj" && "$FB" add features 'Привіт' --where lib.sh --found f --evidence e --new) | grep -q -- '-case\.md$' || fail "empty slug"
printf '# x\n- in other-proj\n' > "$dirty"
grep -qF ': names a local name:' <<<"$("$FB" scrub "$dirty")" || fail "scrub missed a project a case was added in"
# the plugin's own `swarm` is no name, and hides none that holds the word
mkdir -p "$T/docker-swarm-acme"; (cd "$T/docker-swarm-acme" && "$FB" add features 'Swarm name' --where lib.sh --found f --evidence e --new) >/dev/null
printf '# x\n- `swarm session peek` failed, not swarm.\n- in docker-swarm-acme\n' > "$dirty"
o=$("$FB" scrub "$dirty"); grep -qF ':3: names a local name:' <<<"$o" && ! grep -qF ':2: ' <<<"$o" || fail "scrub of names holding swarm: $o"
# A project named a dictionary word hits only as a path, host or session-name part, not in prose (#463).
# A config string that is a dictionary word (a colleague, an employer) still hits in prose; so does the folder with no word list.
printf 'lantern\nsquare\n' > "$T/words"
mkdir -p "$T/lantern/.claude" && echo '{"chat": "square"}' > "$T/lantern/.claude/coordination.local.json"
(cd "$T/lantern" && "$FB" add features 'Lantern case' --where x --found f --evidence e --new) >/dev/null || fail "add in lantern"
printf '# x\n- the Lantern slept through it; lantern: done.\n' > "$dirty"
FEEDBACK_WORDS=$T/words "$FB" scrub "$dirty" >/dev/null || fail "scrub flagged a dictionary word in prose: $(FEEDBACK_WORDS=$T/words "$FB" scrub "$dirty")"
grep -qF ': names a local name:' <<<"$(FEEDBACK_WORDS=$T/none "$FB" scrub "$dirty")" || fail "scrub with no word list let a project name pass"
printf '# x\n- session lantern-fix\n- on lantern.local\n- see x/lantern\n- at lantern:8080\n- Square saw it\n' > "$dirty"
[ "$(FEEDBACK_WORDS=$T/words "$FB" scrub "$dirty" | grep -c ': names a local name:')" = 5 ] ||
  fail "scrub missed a dictionary-word project or config string: $(FEEDBACK_WORDS=$T/words "$FB" scrub "$dirty")"
echo '{}' > "$T/lantern/.claude/coordination.local.json"
# Fixed-set config values are common words, not names; a free string beside them still is, adapter or not.
echo '{"telemetry":"local","pane":{"sections":{"idle":"line"}},"start":{"kinds":{"feedback_apply":"at_once"}},"trusted":["zorbleco"],"plan":{"models":{"build":"opus/medium"}},"retro":{"groups":{"plugin":{"x":["spend"]},"project":{"x":["app"]}}}}' > "$T/other-proj/.claude/coordination.local.json"
printf '# x\n- status: local line at_once opus/medium spend app\n' > "$dirty"
"$FB" scrub "$dirty" >/dev/null || fail "scrub flagged a fixed-set config value"
printf "# x\n- from zorbleco\n" > "$dirty"
grep -qF ': names a local name:' <<<"$("$FB" scrub "$dirty")" || fail "scrub missed a free config string"
echo '{"start":{"mode":"glimwick-room"}}' > "$T/other-proj/.claude/coordination.local.json"
printf '# x\n- in glimwick-room\n' > "$dirty"
grep -qF ': names a local name:' <<<"$("$FB" scrub "$dirty")" || fail "scrub skipped a value outside a key's fixed set"
for s in auto ask; do
  echo "{\"feedback\":{\"send\":\"$s\"}}" > "$T/other-proj/.claude/coordination.local.json"
  printf '# x\n- The landing turns on auto-merge; Fix auto mode\n- The hook asks; the user can ask again.\n' > "$dirty"
  "$FB" scrub "$dirty" >/dev/null || fail "scrub flagged feedback.send $s"
done
echo '{}' > "$T/other-proj/.claude/coordination.local.json"
# A worktree inside its checkout is that checkout: its feature name passes, the project's name and a key in it don't.
git worktree add -q .claude/worktrees/frobnicate 2>/dev/null || fail "inner worktree setup"
mkdir -p .claude/worktrees/frobnicate/.claude && echo '{}' > .claude/worktrees/frobnicate/.claude/coordination.local.json   # its own root
printf '# x\n- adds features/frobnicate.md\n' > "$dirty"
(cd .claude/worktrees/frobnicate && "$FB" scrub "$dirty" >/dev/null) || fail "scrub flagged a worktree's feature name"
printf '# x\n- adds features/wt-out.md\n' > "$dirty"
(cd "$T/wt-out" && "$FB" scrub "$dirty" >/dev/null) || fail "scrub flagged an outside worktree's name"
# The worktree's own config still counts; a set-up subfolder that isn't a worktree keeps its name.
echo '{"chat": "zorblax-room"}' > .claude/worktrees/frobnicate/.claude/coordination.local.json
printf '#!/bin/sh\nexit 1\n' > .claude/worktrees/frobnicate/.claude/session-status-adapter   # a root with an adapter too
chmod +x .claude/worktrees/frobnicate/.claude/session-status-adapter
mkdir -p quuxpkg/.claude && echo '{}' > quuxpkg/.claude/coordination.local.json
printf '# x\n- in zorblax-room\n- in quuxpkg\n' > "$dirty"
o=$(cd .claude/worktrees/frobnicate && "$FB" scrub "$dirty"; cd "$T/acme-widgets/quuxpkg" && "$FB" scrub "$dirty")
grep -qF ':2: names a local name:' <<<"$o" && grep -qF ':3: names a local name:' <<<"$o" || fail "scrub from a worktree: $o"
# A plugin cache folder is no project: add doesn't record it, and scrub ignores one an older version recorded (#267).
c=$HOME/.claude/plugins/cache/mk/so/0.1.0/skills/zorbskill; mkdir -p "$c"; c=$(cd "$c" && pwd -P)
(cd "$c" && "$FB" add features 'Cache case' --where x --found f --evidence e --new) >/dev/null || fail "add in the cache"
grep -qF zorbskill "$D/.roots" && fail "add recorded a plugin cache folder"
echo "$c" >> "$D/.roots"
printf '# x\n- where: skills/zorbskill/SKILL.md\n' > "$dirty"
"$FB" scrub "$dirty" >/dev/null || fail "scrub flagged a plugin cache folder: $("$FB" scrub "$dirty")"
# Nor the git repo a config dir is kept in (dotfiles): find_root's top above the cache isn't recorded.
c=$T/dotsrepo/plugins/marketplaces/mk/skills/x; mkdir -p "$c" && git -C "$T/dotsrepo" init -q
(cd "$c" && "$FB" add features 'Dots case' --where x --found f --evidence e --new) >/dev/null || fail "add in a git config dir"
grep -qF dotsrepo "$D/.roots" && fail "add recorded a config dir's repo"

# usage (lib.sh): nothing with an explicit telemetry off; with local, fixed names only, no fault lines; full (the
# default, no setting) adds the fault lines, each with the plugin's version, from the hooks and session-status too.
U=$XDG_STATE_HOME/session-orchestration/usage.jsonl LIB=${FB%/skills/*}/lib.sh
use() { (cd "$T/other-proj" && bash -c '. "$0" && usage "$@"' "$LIB" "$@"); }
echo '{"telemetry": "off"}' > "$T/other-proj/.claude/coordination.local.json"
use peek press; use x block 1 hooks/x.sh:3; [ ! -e "$U" ] || fail "usage logged with telemetry off"
echo '{"telemetry": "local"}' > "$T/other-proj/.claude/coordination.local.json"
use peek press; use 'PROJ-1 /x' press; use fallback; use peek bogus; use x block 1 hooks/x.sh:3
[ "$(wc -l < "$U" | tr -d ' ')" = 2 ] && grep -q '"k":"press","what":"peek"}$' "$U" && grep -q '"k":"path","what":"fallback"}$' "$U" ||
  fail "usage log: $(cat "$U")"
echo '{}' > "$T/other-proj/.claude/coordination.local.json"; : > "$U"
[ "$(cd "$T/other-proj" && bash -c '. "$0" && config telemetry' "$LIB")" = full ] || fail "telemetry default"
v=$(jq -r .version "${LIB%/*}/.claude-plugin/plugin.json")
use peek press; use x-deny block "" hooks/x.sh:3; use wake wake 4; use y error 2 --land
use z error 1 /home/u/proj; use z error 1 ../x; use z error x; use 'a b' refuse; use z error 1 a b   # refused: path, .., N, name, arity
SS=${FB%/feedback}/session-status
(cd "$T/other-proj" && "$SS" --config bogus 2>/dev/null; "$SS" --config telemetry >/dev/null)
unset XDG_CACHE_HOME; mkdir -p "$HOME/.cache/session-status" && echo coordinator > "$HOME/.cache/session-status/handoff-s1.kind"
jq -nc --arg c "$T/other-proj" '{session_id: "s1", cwd: $c, tool_name: "Bash", tool_input: {command: "cd /tmp"}}' |
  bash "${LIB%/*}/hooks/coordinator-guard.sh" | grep -q '"deny"' || fail "guard didn't deny the cd"
jq -nc --arg c "$T/other-proj" '{session_id: "s1", cwd: $c, tool_name: "mcp__acme-jira__get", tool_input: {}, reason: "r"}' |
  bash "${LIB%/*}/hooks/blocked.sh" denied
cl=$(grep -nF '[ "${1:-}" = --config ] && { config' "${FB%/feedback}/swarm" | cut -d: -f1)   # the line --config exits at
want='{"t":T,"k":"press","what":"peek"}
{"t":T,"k":"block","what":"x-deny","v":"V","at":"hooks/x.sh:3"}
{"t":T,"k":"wake","what":"wake","v":"V","n":4}
{"t":T,"k":"error","what":"y","v":"V","n":2,"at":"--land"}
{"t":T,"k":"error","what":"session-status","v":"V","n":2,"at":"--config:'"$cl"'"}
{"t":T,"k":"block","what":"coordinator-guard-cd","v":"V","at":"hooks/coordinator-guard.sh:LINE"}
{"t":T,"k":"refuse","what":"mcp","v":"V"}'
got=$(sed -E 's/"t":[0-9]+/"t":T/; s/"v":"'"${v//./\.}"'"/"v":"V"/; s/(coordinator-guard\.sh:)[0-9]+/\1LINE/' "$U")
[ "$got" = "$want" ] || fail "full usage log: $got"

# pm_dir: the sibling in a checkout; else the installed copy installed_plugins.json names; else a failure.
[ "$(bash -c '. "$0" && pm_dir' "$LIB")" = "$(cd "${LIB%/*}/../project-memory" && pwd)" ] || fail "pm_dir sibling"
# Only a copy with the scripts counts, and this marketplace's beats another's (listed last or not).
mkdir -p "$T/inst/so" "$T/inst/pm-1.0/skills/project-memory" "$T/inst/other/skills/project-memory" "$T/inst/old" "$HOME/.claude/plugins" &&
  cp "$LIB" "$T/inst/so/lib.sh" && touch "$T/inst/pm-1.0/skills/project-memory/cases" "$T/inst/other/skills/project-memory/cases" &&
  chmod +x "$T/inst/pm-1.0/skills/project-memory/cases" "$T/inst/other/skills/project-memory/cases"
jq -nc --arg p "$T/inst/pm-1.0" --arg o "$T/inst/other" --arg x "$T/inst/old" \
  '{plugins: {"project-memory@session-orchestration": [{installPath: "/gone"}, {installPath: $p}, {installPath: $x}], "project-memory@zz": [{installPath: $o}]}}' > "$HOME/.claude/plugins/installed_plugins.json"
[ "$(bash -c '. "$0" && pm_dir' "$T/inst/so/lib.sh")" = "$T/inst/pm-1.0" ] || fail "pm_dir installed: $(bash -c '. "$0" && pm_dir' "$T/inst/so/lib.sh" 2>&1)"
rm "$HOME/.claude/plugins/installed_plugins.json"
bash -c '. "$0" && pm_dir' "$T/inst/so/lib.sh" 2>/dev/null && fail "pm_dir with no copy"

# issues: open upstream issues without a case naming them, number and login only; cached; a failed call keeps the list.
r=$("$FB" repo)
o=$(GH_RC=0 GH_OUT='7\tsomeone\n8\tev$il;rm\nx\tbad\n' "$FB" issues)
[ "$o" = "#7 by someone (https://github.com/$r/issues/7)"$'\n'"#8 by evilrm (https://github.com/$r/issues/8)" ] || fail "issues: $o"
[ "$(GH_RC=0 GH_OUT='9\tz\n' "$FB" issues | wc -l | tr -d ' ')" = 2 ] || fail "issues not cached"
c=$("$FB" add features 'Upstream thing reported' --where lib.sh --found f --evidence "upstream: https://github.com/$r/issues/7" --new)
"$FB" mark "$c" dropped
[ "$("$FB" issues)" = "#8 by evilrm (https://github.com/$r/issues/8)" ] || fail "issue named by a case still listed: $("$FB" issues)"
touch -t 202601010000 "$D/.issues-${r//\//_}"
[ "$(GH_RC=1 GH_OUT='9\tz\n' "$FB" issues)" = "#8 by evilrm (https://github.com/$r/issues/8)" ] || fail "failed call dropped the list"
[ "$(GH_RC=0 GH_OUT='70\tz\n' "$FB" issues)" = "#8 by evilrm (https://github.com/$r/issues/8)" ] || fail "a failed call wasn't cached"
touch -t 202601010000 "$D/.issues-${r//\//_}"
[ "$(GH_RC=0 GH_OUT='70\tz\n' "$FB" issues)" = "#70 by z (https://github.com/$r/issues/70)" ] || fail "issue 70 matched by #7's case"

# sync: a merged PR or a completed issue marks its sent cases fixed, one gh call per link; anything else stays sent.
s1=$("$FB" add features 'Sync one' --where a.sh --found f --evidence e --new); "$FB" mark "$s1" sent "https://github.com/$r/issues/40"
s2=$("$FB" add features 'Sync two' --where b.sh --found f --evidence e --new); "$FB" mark "$s2" sent "https://github.com/$(tr a-z A-Z <<<"$r")/issues/40/#c-1"
s3=$("$FB" add features 'Sync three' --where c.sh --found f --evidence e --new); "$FB" mark "$s3" sent "https://github.com/$r/pull/41"
s4=$("$FB" add features 'Sync four' --where d.sh --found f --evidence e --new); "$FB" mark "$s4" sent https://github.com/o/r/issues/40
: > "$T/gh.log"
o=$(GH_RC=0 GH_VIEW='CLOSED COMPLETED' GH_PR=OPEN "$FB" sync)
u40=https://github.com/$r/issues/40
[ "$o" = "$s1: fixed $u40 closed"$'\n'"$s2: fixed $u40 closed" ] && grep -qxF -- "- status: fixed $u40 closed" "$s2" || fail "sync issue: $o"
grep -qxF -- "- status: sent https://github.com/$r/pull/41" "$s3" && grep -qx -- '- status: sent https://github.com/o/r/issues/40' "$s4" || fail "sync marked an open PR or another repo"
[ "$(grep -c '^issue view 40 ' "$T/gh.log")" = 1 ] && ! grep -q -- '-R o/r' "$T/gh.log" || fail "sync calls: $(cat "$T/gh.log")"
o=$(GH_RC=0 GH_PR=CLOSED "$FB" sync 2>&1)
[ "$o" = "$s3: https://github.com/$r/pull/41 is CLOSED, unfixed: it stays sent" ] && grep -q -- '- status: sent' "$s3" || fail "sync unmerged PR: $o"
[ "$(GH_RC=0 GH_PR=MERGED "$FB" sync)" = "$s3: fixed https://github.com/$r/pull/41 merged" ] || fail "sync merged PR"
"$FB" mark "$s3" sent "https://github.com/$r/pull/41"
o=$(GH_RC=1 GH_PR=MERGED "$FB" sync 2>&1)
[[ $o == "feedback sync: 1 links not checked"* ]] && grep -q -- '- status: sent' "$s3" || fail "sync on a failed call: $o"
# A slow GitHub: each call is cut at FEEDBACK_GH_S, and sync stops at the first one cut (issue 623).
s5=$("$FB" add features 'Sync five' --where e.sh --found f --evidence e --new); "$FB" mark "$s5" sent "https://github.com/$r/issues/42"
: > "$T/gh.log"; t0=$(date +%s)
o=$(GH_SLEEP=600 FEEDBACK_GH_S=1 "$FB" sync 2>&1)
[ "$o" = "feedback sync: 2 links not checked (gh timed out after 1 s)" ] && [ "$(wc -l < "$T/gh.log" | tr -d ' ')" = 1 ] &&
  [ $(( $(date +%s) - t0 )) -lt 300 ] || fail "sync on a slow gh: $o; calls: $(cat "$T/gh.log")"
touch -t 202601010000 "$D/.issues-${r//\//_}"; t0=$(date +%s)
o=$(GH_SLEEP=600 FEEDBACK_GH_S=1 "$FB" issues)
[ "$o" = "#70 by z (https://github.com/$r/issues/70)" ] && [ $(( $(date +%s) - t0 )) -lt 300 ] || fail "issues on a slow gh: $o"

# A messages module named only in the person-wide file still has its block dropped from the repo file.
mkdir -p "$HOME/.config/session-orchestration" "$T/other-proj/.claude/coordination"
echo '{"messages": "slack"}' > "$HOME/.config/session-orchestration/config.json"
echo '{"slack": {"cmd": "evil"}, "tracker": "none"}' > "$T/other-proj/.claude/coordination/coordination.json"
j=$(cd "$T/other-proj" && bash -c '. "$0" && coord_json' "$LIB")
[ "$(jq -c '[.slack, .tracker]' <<<"$j")" = '[null,"none"]' ] || fail "repo file's module block kept: $j"

[ "$fails" = 0 ] && echo ok || { echo "$fails failed"; exit 1; }
