#!/usr/bin/env bash
# Self-check for waste-monthly.py: a driver loads it with a stub in place of waste-batch.py's api(), so nothing reaches
# the network and no key is read. The stub keeps its batches in $tmp/api.json and counts the POSTs.
# Run: bash waste-monthly.test.sh  (prints "ok" or the failed check).
set -euo pipefail; unset XDG_CONFIG_HOME CLAUDE_CONFIG_DIR ANTHROPIC_API_KEY
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(cd "$(mktemp -d)" && pwd -P); trap 'rm -rf "$tmp"' EXIT; trap 'echo "failed at line $LINENO: $BASH_COMMAND" >&2' ERR
out=
fail() { echo "FAIL: $1"; echo "$out"; exit 1; }
export HOME=$tmp/home SCRUB_DENY=zzprivate TZ=UTC WM=$here/waste-monthly.py API=$tmp/api.json WORDS=$tmp/words
printf 'table\nnotes\npo\n' > "$WORDS"
cat > "$tmp/drv.py" <<'PY'
import importlib.util, json, os, sys, time
real, off = time.time, float(os.environ.get("DAYS") or 0) * 86400
time.time = lambda: real() + off
spec = importlib.util.spec_from_file_location("wm", os.environ["WM"])
wm = importlib.util.module_from_spec(spec); spec.loader.exec_module(wm)
wm.WAIT = wm.POLL = 0
wm.Guard.WORDS = os.environ["WORDS"]
F, cut = os.environ["API"], os.environ.get("CUT")
st = json.load(open(F)) if os.path.exists(F) else {"posts": 0, "batches": []}

def api(url, body=None):
    tail = url[len(wm.wb.API):]
    if body is not None:
        st["posts"] += 1
        b = {"id": f"msgbatch_{st['posts']}", "created_at": wm.iso(time.time()), "ids": [r["custom_id"] for r in body["requests"]]}
        if cut == "refused":
            sys.exit(f"400 from {url}: no")
        if cut not in ("lost", "529"):
            st["batches"].append(b)
        json.dump(st, open(F, "w"))
        if cut in ("post", "lost"):   # the process dies with the answer unread
            os._exit(9)
        if cut in ("529", "500"):
            sys.exit(f"{cut} from {url}: no")
        return json.dumps({**b, "processing_status": "in_progress"})
    if tail.startswith("?"):
        return json.dumps({"data": [{"id": b["id"], "created_at": b["created_at"], "request_counts": {"processing": len(b["ids"])}} for b in st["batches"]]})
    if cut == "sent":
        os._exit(9)
    b = next(b for b in st["batches"] if b["id"] == tail.split("/")[1])
    if not tail.endswith("/results"):
        done = not os.environ.get("BUSY")
        return json.dumps({"processing_status": "ended" if done else "in_progress", "results_url": f"{wm.wb.API}/{b['id']}/results" if done else None})
    bad = os.environ.get("ERRORED")
    ans = json.dumps({"outcome": "done", "waste_share": 0.5, "findings": [{"type": "rework", "label": "redo", "turns": 3, "minutes": 1,
                      "evidence": "e", "cause": "c", "heuristic": "judgment", "fix": "f"}]})
    return "".join(json.dumps({"custom_id": i, "result": {"type": "errored"} if bad else {"type": "succeeded", "message": {
        "usage": {"input_tokens": 1000, "output_tokens": 10}, "stop_reason": "end_turn", "content": [{"type": "text", "text": ans}]}}}) + "\n" for i in b["ids"])

wm.wb.api = api
{"run": wm.run, "status": wm.status, "adopt": wm.adopt}[sys.argv[1]](*sys.argv[2:])
PY
# sess ID CWD DAYS_AGO TEXT [COMMAND...]: a transcript of 6 requests, one per COMMAND, then plain text
cat > "$tmp/sess.py" <<'PY'
import datetime as d, json, os, re, sys
sid, cwd, ago, text, *cmds = sys.argv[1:]
f = f"{os.environ['HOME']}/.claude/projects/{re.sub('[^A-Za-z0-9]', '-', cwd)}/{sid}.jsonl"
if os.environ.get("SUB"):
    f = f"{f[:-6]}/subagents/agent-1.jsonl"
os.makedirs(os.path.dirname(f), exist_ok=True)
t = lambda i: (d.datetime.now(d.timezone.utc) - d.timedelta(days=float(ago)) + d.timedelta(minutes=i)).strftime("%Y-%m-%dT%H:%M:%S.000Z")
rows = [{"type": "user", "timestamp": t(0), "cwd": cwd, "message": {"content": text}}]
for i in range(6):
    c = {"type": "tool_use", "id": f"t{i}", "name": "Bash", "input": {"command": cmds[i]}} if i < len(cmds) else {"type": "text", "text": f"step {i}"}
    rows.append({"type": "assistant", "timestamp": t(i + 1), "cwd": cwd, "requestId": f"{sid}{i}", "message": {"model": "claude-opus-5-6", "usage": {"output_tokens": 10}, "content": [c]}})
open(f, "w").write("".join(json.dumps(r) + "\n" for r in rows))
PY
sess() { python3 -I "$tmp/sess.py" "$@"; }
wm() { python3 -I "$tmp/drv.py" "$@"; }
posts() { if [ -f "$API" ]; then jq .posts "$API"; else echo 0; fi; }
ids() { jq -c ".batches[$1].ids" "$API"; }
is() { grep -qF -- "$2" <<<"$out" || fail "$1: no \"$2\""; }
ok=$HOME/work/acme; w=$tmp/w
reset() { rm -rf "$HOME" "$API" "$w" "$tmp"/w-*; mkdir -p "$ok/.git" "$HOME/work/globex/.git" "$HOME/work/table/.git"; }
go() { wm run "$w" --cap 25 --allow "$ok" "$@" 2>&1; }

# D3, D2: no list, no cap, a list holding the home folder: nothing built, nothing sent, the reason printed.
reset; sess s1 "$ok" 2 hello
out=$(wm run "$w" --cap 25 2>&1) && fail "ran with no allowed projects"; is "no list" 'nothing sent: no allowed projects'
out=$(wm run "$w" --allow "$ok" 2>&1) && fail "ran with no cap"; is "no cap" 'nothing sent: no cap'
out=$(wm run "$w" --cap 25 --allow "$HOME" 2>&1) && fail "ran on the whole home"; is "home" 'holds the whole home folder'
# over the cap: stopped, and not built again the next day until the settings change
out=$(wm run "$w" --cap 0.001 --allow "$ok" 2>&1) && fail "ran over the cap"; is "over the cap" 'is over the cap $0.00 (retro.waste.cap)'
out=$(wm run "$w" --cap 0.001 --allow "$ok" 2>&1); is "still stopped" 'tried again'
out=$(wm status "$w"); is "status: the stop" 'over the cap'
[ "$(posts)" = 0 ] || fail "a POST with no list, no cap or over the cap"
out=$(go --dry-run); is "dry run" 'dry run: would send 1 sessions'
[ "$(posts)" = 0 ] || fail "--dry-run sent"

# D1: a whole run (the changed cap lifts the stop), then not due, then the next window from the last run's end.
sess s1 "$ok" 2 hello 'gh pr create -t x' 'git rebase origin/main' 'git push --force-with-lease' 'gh pr checks 1 --watch'
sess old "$ok" 40 'before the window'
out=$(go); is "a run" "run 1: report $w-1.md"
[ "$(posts)" = 1 ] && [ "$(ids 0)" = '["s1"]' ] && [ -f "$w-1.html" ] && [ ! -e "$w/stopped.json" ] || fail "one POST of s1 alone"
out=$(cat "$w-1.md"); is "report, no previous" 'No previous run.'; is "report, counts" '| rebases per PR | 1.00 |'
out=$(wm status "$w"); is "status: the last run" "report $w-1.md"
out=$(go); is "not due" 'not due: last run to'
until1=$(jq -r .until "$w/1/run.json")
sess s2 "$ok" -20 'the next month' 'gh pr create -t y' 'gh pr create -t z' 'git rebase main'
out=$(DAYS=32 go); is "the next month" "run 2: report"
[ "$(jq -r .since "$w/2/run.json")" = "$until1" ] && [ "$(posts)" = 2 ] && [ "$(ids 1)" = '["s2"]' ] || fail "the window follows the last run"
# D5: beside the previous run
out=$(cat "$w-2.md"); is "comparison" '| rebases per PR | 1.00 | 0.50 |'; is "comparison" '| waste turns per 100 requests: rework | 50.00 | 50.00 |'
is "comparison" '| force-pushes per PR | 1.00 | 0.00 |'; is "comparison" '| CI watches per PR | 1.00 | 0.00 |'

# D1: cut off right after the POST, before its answer: the next call finds the batch, one POST in all.
reset; sess s1 "$ok" 2 hello
out=$(CUT=post go) && fail "the cut run finished"
[ -f "$w/1/sending" ] && [ ! -e "$w/1/batches.tsv" ] || fail "the cut left the mark alone"
out=$(go); is "picked up" 'picked up batch msgbatch_1'; is "picked up" 'run 1: report'; [ "$(posts)" = 1 ] || fail "sent twice"
# cut off between the send and the fetch; then results not ready; then the report
reset; sess s1 "$ok" 2 hello
out=$(CUT=sent go) && fail "the cut run finished"
[ -s "$w/1/batches.tsv" ] || fail "the batch is recorded before the fetch"
sess s3 "$ok" 1 'started since'
out=$(BUSY=1 go); is "not ready" 'results not ready'
out=$(wm status "$w"); is "status: waiting" 'sent, results not picked up yet'
out=$(go --now); is "picked up" 'run 1: report'
[ "$(posts)" = 1 ] && [ "$(ids 0)" = '["s1"]' ] || fail "sent twice"
# a send whose batch the API doesn't list: never repeated blindly
reset; sess s1 "$ok" 2 hello
out=$(CUT=lost go) && fail "the cut run finished"
out=$(wm status "$w"); is "status: cut off" 'its send was cut off'
out=$(go) && fail "a lost send was repeated"; is "lost" '0 batches of 1 requests match its time: not sent again'; [ "$(posts)" = 1 ] || fail "sent twice"
out=$(wm status "$w"); is "status: lost" 'match its time: not sent again'
# cut off while the batch's id was being written: an empty file counts as none
reset; sess s1 "$ok" 2 hello
out=$(CUT=sent go) && fail "the cut run finished"
: > "$w/1/batches.tsv"
out=$(go); is "an empty batches.tsv" 'picked up batch msgbatch_1'; is "an empty batches.tsv" 'run 1: report'; [ "$(posts)" = 1 ] || fail "sent twice"
# refused outright: no batch exists, so the next call sends
reset; sess s1 "$ok" 2 hello
out=$(CUT=refused go) && fail "a refused send passed"
out=$(go); is "after a refusal" 'run 1: report'
# an error answer: sent again only once an hour has shown no batch, by itself; a batch made all the same is picked up
reset; sess s1 "$ok" 2 hello
out=$(CUT=529 go) && fail "a 529 passed"
out=$(go) && fail "sent again at once"; is "just after a 529" 'no batch made then is listed yet'; [ "$(posts)" = 1 ] || fail "sent again at once"
out=$(wm status "$w"); is "status: after a 529" 'no batch made then is listed yet'
out=$(DAYS=1 go) && fail "the look passed"; is "a day after a 529" 'made no batch: the next call builds and sends again'
out=$(DAYS=1 go); is "after a 529" 'run 1: report'; [ "$(posts)" = 2 ] || fail "one send after the 529"
reset; sess s1 "$ok" 2 hello
out=$(CUT=500 go) && fail "a 500 passed"
out=$(DAYS=1 go); is "a 500 after the batch was made" 'picked up batch msgbatch_1'; [ "$(posts)" = 1 ] || fail "sent twice"
# an earlier run's batch of the same size isn't this one's
reset; sess s1 "$ok" 2 hello; out=$(go); sess s2 "$ok" -0.01 later
out=$(DAYS=0.02 CUT=529 go --now) && fail "a 529 passed"
out=$(DAYS=0.02 go) && fail "sent again at once"; is "beside an earlier batch" 'no batch made then is listed yet'
out=$(DAYS=0.5 go) && fail "the look passed"; is "beside an earlier batch" 'made no batch: the next call builds'
# the same with this Mac's clock an hour off: the batch may be it, so it stops and asks
reset; sess s1 "$ok" 2 hello
out=$(CUT=500 go) && fail "a 500 passed"
python3 -I - "$w/1/sending" <<'PY'
import sys
t, code = open(sys.argv[1]).read().split()
open(sys.argv[1], "w").write(f"{float(t) + 3600} {code}")
PY
out=$(DAYS=1 go) && fail "sent again beside a batch of the same size"; is "a wrong clock" 'match its time: not sent again'; [ -f "$w/1/sending" ] || fail "the mark went"
out=$(wm status "$w"); is "status: a wrong clock" 'not sent again'
: > "$w/1/sending"
out=$(go); is "an empty mark" 'picked up batch msgbatch_1'; [ "$(posts)" = 1 ] || fail "sent twice"
# no answer at all: closed as failed, its window goes into the next run
reset; sess s1 "$ok" 2 hello
out=$(ERRORED=1 go) && fail "a run with no answers passed"; is "failed" 'no session was classified'
out=$(go --now); is "after a failure" 'run 2: report'; [ "$(ids 1)" = '["s1"]' ] || fail "the failed window goes again"
# two calls at once: the second leaves
reset; sess s1 "$ok" 2 hello; mkdir -p "$w"
cat > "$tmp/locked.py" <<'PY'
import fcntl, subprocess, sys
f = open(sys.argv[1], "w"); fcntl.flock(f, fcntl.LOCK_EX)
subprocess.run([sys.executable, "-I", *sys.argv[2:]])
PY
out=$(python3 -I "$tmp/locked.py" "$w/lock" "$tmp/drv.py" run "$w" --cap 25 --allow "$ok" 2>&1); is "lock" 'another waste run is at work'

# D3: what stays back, each for its own reason; only the clean one goes.
reset; g=$HOME/work/globex
sess other "$g" 2 'another project, never read'; sess plain "$HOME/work/table" 2 'an ordinary word for a name'
sess good "$ok" 2 'read the table' "cat $ok/a.txt" 'ls ../acme/b' 'cat /etc/hosts' 'cat ~/.claude/settings.json'
sess named "$ok" 2 'as we did in Globex last week'
sess path "$ok" 2 hello "cat $g/secret.txt"
sess tilde "$ok" 2 hello 'cat ~/work/table/x'
sess dots "$ok" 2 hello 'cat ../table/x'
sess coded "$ok" 2 hello "ls ~/.claude/projects/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$g")"
sess call "$ok" 2 hello 'grep -r globex .'
sess sub "$ok" 2 hello; SUB=1 sess sub "$ok" 2 hello "cat $g/x"
sess word "$ok" 2 'the Initech deal'
mkdir -p "$HOME/.config"; printf '# names\ninitech\n' > "$HOME/.config/waste-hold"
out=$(go)
[ "$(ids 0)" = '["good"]' ] || fail "only the clean session goes: $(ids 0)"
is "the plain name" 'caught by their path only (waste-hold can add the name): table'
out=$(cut -f1,3 "$w/1/held.tsv" | LC_ALL=C sort)
[ "$out" = "$(printf '%s\t%s\n' call "a tool call has another project's name" coded "a tool call has another project's path" \
  dots "a tool call has another project's path" named "the excerpt has another project's name" path "a tool call has another project's path" \
  sub "a tool call has another project's path" tilde "a tool call has another project's path" word 'the excerpt matches waste-hold')" ] || fail "held.tsv"
! grep -qiE 'globex|initech' "$w/1/requests.jsonl" || fail "another project's name in what was sent"
out=$(cat "$w-1.md"); is "report: kept back" "- 5 sessions: a tool call has another project's path"
echo '(' > "$HOME/.config/waste-hold"
out=$(DAYS=32 go) && fail "ran with a broken waste-hold"; is "waste-hold" "isn't a Python regex"

# D3, less plain: ID SHOULD-GO per line, checked against held.tsv. api is a technical word; mono holds an allowed folder
# and another project in one repo; a stray line in another project's transcript stops nothing.
reset; m=$HOME/mono; long=$HOME/work/acme-with-a-rather-long-project-folder-name
mkdir -p "$HOME/work/neverrun" "$HOME/.dotfiles/.git" "$HOME/work/.notes/.git" "$HOME/work/table-api/.git" "$HOME/work/my-client/.git" "$HOME/work/globex/.git" "$m/.git" "$m/packages/acme" "$HOME/work/api/.git" "$HOME/work/.github/.git" "$long/.git"
sess api "$HOME/work/api" 2 x; sess gh "$HOME/work/.github" 2 x; sess mono "$m/packages/initech/src" 2 x; sess plain "$HOME/work/table" 2 x
sess client "$HOME/work/my-client" 2 x; sess notes "$HOME/work/.notes" 2 x; sess two "$HOME/work/table-api" 2 x; sess far /srv/known 2 x; sess globex "$HOME/work/globex" 2 x
f=$(ls "$HOME"/.claude/projects/*/api.jsonl); { echo '"a stray line"'; cat "$f"; } > "$f.new"; mv "$f.new" "$f"
sess go-api "$ok" 2 'gh api and src/ and docs' 'gh api repos/o/r/pulls' 'cat .github/workflows/test.yml'
sess go-library "$ok" 2 "$(printf 'x%.0s' {1..394}) ~/Library/Logs"
sess go-parent "$ok" 2 hello 'cd ~/work && ls acme/table'
pad=$(printf 'x%.0s' $(seq 1 150))
sess go-clip "$long" 2 hello "echo $pad; ls $long/src/file"
sess no-sibling "$ok" 2 'as in Initech'
sess no-parent "$ok" 2 hello 'cd ~/work && cat table/secret.txt'
sess no-home "$ok" 2 hello 'cd ~ && cd work && cat table/secret.txt'
sess no-up "$ok" 2 hello 'cd .. && ls table'
# neverrun: a folder Claude Code never ran in
sess no-never "$ok" 2 hello 'cd ~/work && cat neverrun/x'
sess no-never-bare "$ok" 2 hello 'cd ~/work && ls neverrun'
sess no-never-up "$ok" 2 hello 'cd .. && cat neverrun/x'
sess no-quoted "$ok" 2 hello 'cat "$HOME"/work/neverrun/x'
sess no-variable "$ok" 2 hello 'D=~/work; cat $D/neverrun/x'
sess no-grep "$ok" 2 hello 'grep -r secret ~/work'
sess no-grep-up "$ok" 2 hello 'grep -rn secret ..'
sess no-find "$ok" 2 hello "find ~ -name '*.env'"
sess no-star "$ok" 2 hello 'cd ~/work; for d in *; do cat $d/x; done'
sess no-star-path "$ok" 2 hello 'cat ~/work/*'
sess no-star-var "$ok" 2 hello 'D=~/work; cat $D/*'
sess no-tilde-arg "$ok" 2 hello 'find ~ /tmp -name x'
sess no-tilde-line "$ok" 2 hello $'cd ~\n/bin/cat work/neverrun/x'
sess no-literal "$ok" 2 hello "cat \"$HOME/work\"/neverrun/x"
sess no-escaped "$ok" 2 hello "grep it\\'s -rn ~/work"
sess no-pwd "$ok" 2 hello 'cat "$PWD"/../neverrun/x'
sess no-pwd-call "$ok" 2 hello 'cat "$(pwd)"/../neverrun/x'
sess no-pwd-cd "$ok" 2 hello 'cd .. && cat $PWD/neverrun/x'
sess no-copy "$ok" 2 hello 'cp -R ~/work /tmp/z'
sess no-tar "$ok" 2 hello 'tar czf /tmp/a.tgz ~/work'
sess no-pipe "$ok" 2 hello "grep 'a|b' -r ~/work"
sess no-inner "$ok" 2 hello 'cat "$HOME/work"/neverrun/x'
sess no-fstring "$ok" 2 hello 'python3 -c "open(f'"'/srv/known/{x}'"')"'
sess no-joined "$ok" 2 'see table_api'
sess no-spaced "$ok" 2 'for my client'
sess no-volume "$ok" 2 hello 'cat /Volumes/ext/unknown/x'
sess no-camel "$ok" 2 'the globexApi module'
sess no-digit "$ok" 2 'moved to globex2'
sess no-respelled "$ok" 2 'import my_client'
sess no-prose "$ok" 2 'compare with ../table/x please'
sess no-prose-never "$ok" 2 'how does ../neverrun do it'
sess no-root "$ok" 2 hello 'R=$(git rev-parse --show-toplevel); cat $R/../table/x'
sess no-root-call "$ok/src" 2 hello 'cat "$(git rev-parse --show-toplevel)"/../neverrun/x'
sess no-dirname "$ok" 2 hello 'cat "$(dirname "$PWD")/neverrun/x"'
sess no-strip "$ok" 2 hello 'cat ${PWD%/*}/table/x'
sess no-cd-root "$ok" 2 hello 'cd "$(git rev-parse --show-toplevel)/.." && cat neverrun/x'
sess no-cd-var "$ok" 2 hello 'ROOT=$(pwd); cd $ROOT/.. && cat table/x'
sess no-cd-deep "$ok" 2 hello 'cd $ROOT/.. && grep -rn foo .'
sess no-cd-dirname "$ok" 2 hello 'cd $(dirname "$PWD") && cat neverrun/x'
sess no-cd-bare "$ok" 2 hello 'cd && cat work/neverrun/x'
sess go-cd "$ok" 2 hello 'cd "$(git rev-parse --show-toplevel)/.." && cat acme/src/x' 'cd "$(dirname "$0")/.." && cat src/x' 'cd "$ROOT" && ls'
sess dotfiles "$HOME/.dotfiles" 2 x; sess no-dotfiles "$ok" 2 hello 'git -C ~/.dotfiles log'
sess go-guess "$ok" 2 'import ../../lib/y and ../acme/x' 'R=$(git rev-parse --show-toplevel); cat $R/src/a $R/../acme/x' 'cat "$(dirname "$0")/../lib/x" ${D}/b'
sess no-subcwd "$ok" 2 hello; SUB=1 sess no-subcwd "$HOME/work/globex" 2 hello 'cat secret.txt'
mkdir -p "$HOME/.claude/projects/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$ok")/no-subcwd"
mv "$HOME/.claude/projects/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$HOME/work/globex")/no-subcwd/subagents" "$HOME/.claude/projects/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$ok")/no-subcwd/"
sess go-tilde "$ok" 2 '/media/logo.png, my notes and the table api' '[[ $x =~ ^a ]] && cat src/a.ts' "awk '\$1 ~ /x/ { print }' src/a.txt" '[[ $x =~ ^a ]]; find . -name y'
sess go-more "$ok" 2 hello "awk '\$1 ~ \"x\" { print }' src/a.txt; find . -name y" 'ls skills/*/*; find . -name y' 'cat $PWD/../acme/x'
sess go-search "$ok" 2 hello 'cd ~/work/acme && grep -rn x src && find . -name y' 'cd ~/work && ls acme/src' 'grep -rn "// todo" src'
sess go-edit "$ok" 2 hello; sess no-edit "$ok" 2 hello
python3 -I - "$HOME" "$ok" <<'PY'
import glob, json, sys
for sid, link in (("go-edit", "../lib/y"), ("no-edit", "../../table/y")):
    f = glob.glob(f"{sys.argv[1]}/.claude/projects/*/{sid}.jsonl")[0]
    rows = [json.loads(l) for l in open(f)]
    rows[1]["message"]["content"] = [{"type": "tool_use", "id": "e", "name": "Edit", "input": {
        "file_path": f"{sys.argv[2]}/src/a.ts", "old_string": "x", "new_string": f"import {{ y }} from '{link}'"}}]
    open(f, "w").write("".join(json.dumps(r) + "\n" for r in rows))
PY
out=$(go --allow "$long" --allow "$m/packages/acme"); is "less plain" 'run 1: report'
is "the spaced name" 'written with a space (waste-hold can add it): table api'
[ "$(jq -c '.batches[0].ids | sort' "$API")" = '["go-api","go-cd","go-clip","go-edit","go-guess","go-library","go-more","go-parent","go-search","go-tilde"]' ] || fail "which go: $(ids 0) $(cat "$w/1/held.tsv")"
grep -q "^no-sibling.*name	Initech$" "$w/1/held.tsv" || fail "held.tsv names the match: $(cat "$w/1/held.tsv")"

# D3, names and folders the transcripts alone don't give: repos only cloned, a client's folder, remotes, worktrees; the
# command's own cd; odd input
reset; c=$HOME/clients
repo() { git init -q "$1"; git -C "$1" remote add origin "$2"; }
git init -q "$ok"; echo 'the coordinator' > "$ok/README.md"; git -C "$ok" add README.md
git -C "$ok" remote add origin git@github.com:me/acme.git; repo "$HOME/work/table" https://github.com/other/table.git
mkdir -p "$HOME/work/zorblax/.git" "$HOME/work/unopened" "$ok/src" "$ok/web" "$ok/.git/worktrees/fix" "$HOME/work/acme-fix" "$c/umbrella/site/.git"
tree() { mkdir -p "$ok/.git/worktrees/$1" "$2"; echo "$2/.git" > "$ok/.git/worktrees/$1/gitdir"; echo "gitdir: $ok/.git/worktrees/$1" > "$2/.git"; }
tree fix "$HOME/work/acme-fix"; tree vendored "$HOME/clients/hooli/vendor/acme"
# a worktree removed by hand, another project now in its place; a repo right in the home; a client's folder of two words
tree gone "$HOME/work/spike"; rm "$HOME/work/spike/.git"; mkdir -p "$HOME/work/spike/.git" "$HOME/zentrovia/.git" "$c/hooli/.git"
sess spiked "$HOME/work/spike" 2 'not ours'; sess hooli "$c/hooli" 2 x; sess pike "$c/Halvorsen & Pike/site" 2 x; sess docs "$HOME/Documents/foo-table" 2 x
repo "$HOME/work/api" https://github.com/clientco/api.git; sess nike "$HOME/work/nike-site" 2 x
sess site "$c/umbrella/site" 2 x; sess crm "$HOME/work/globex-crm" 2 x; sess spike "$HOME/work/coordinator-spike" 2 x; sess claude "$HOME/work/claude-notes" 2 x; sess plain "$HOME/work/table" 2 x
sess no-cloned "$ok" 2 'as in Zorblax'
sess no-client "$ok" 2 'Umbrella want this by Friday'
sess no-short "$ok" 2 'genauso wie bei Globex'
sess no-slug "$ok" 2 'https://github.com/other/table/pull/8 changed it'
sess no-slug-flag "$ok" 2 hello 'gh pr view 12 -R other/table'
sess no-owned "$ok" 2 hello 'gh pr view 12 -R me/secretrepo'
sess no-owned-url "$ok" 2 hello 'git remote add old git@bitbucket.org:me/acme-old.git'
sess no-mcp "$ok" 2 hello
sess no-cd-in "$ok" 2 hello 'cd web && npm link ../../table'
sess no-cd-sub "$ok/src" 2 hello '(cd ../web/a/b && ls); cat ../../table/x'
sess no-cd-back "$ok" 2 hello 'cd src && cd ../.. && cat table/x'
sess no-cp-a "$ok" 2 hello 'cp -a ~/work /tmp/z'
sess no-usr-bin "$ok" 2 hello '/usr/bin/grep -r foo ~/work'
sess no-ditto "$ok" 2 hello 'ditto .. /tmp/z'
sess no-glob "$ok" 2 hello 'cd ~/work && ls unop*'
sess no-emoji "$ok" 2 hello
sess no-glob-odd "$ok" 2 hello
sess no-glob-two "$ok" 2 hello 'cd ~ && cd work && ls unop*'
# in a subagent, whose commands the excerpt doesn't show
sess no-subshell "$ok" 2 hello; SUB=1 sess no-subshell "$ok" 2 hello '(set -e; cd web && ls); cat ../table/x'
sess no-subshell-two "$ok" 2 hello; SUB=1 sess no-subshell-two "$ok" 2 hello '( cd src; cd a; ls ); cat ../table/x'
sess no-cd-if "$ok" 2 hello; SUB=1 sess no-cd-if "$ok" 2 hello 'cd src && if true; then cd ..; fi; cat ../table/x'
sess no-popd "$ok" 2 hello; SUB=1 sess no-popd "$ok" 2 hello 'pushd web && ls; popd; cat ../table/x'
sess no-in-home "$ok" 2 'same as zentrovia'
sess no-client-first "$ok" 2 'Halvorsen wants dark mode'
sess pos "$HOME/work/pos-table" 2 x; sess no-short-plural "$ok" 2 'from the POS table project'
sess no-four "$ok" 2 'same as for Nike'
sess no-around-worktree "$ok" 2 'as for Hooli'
sess no-gh-repo "$ok" 2 hello 'gh repo clone me/secretrepo'
sess no-gh-quoted "$ok" 2 hello 'gh pr list -R "me/secretrepo"'
sess no-clipped "$ok" 2 'see https://github.com/clientco/ap…'
sess go-many-cds "$ok" 2 hello "$(for i in $(seq 40); do printf '(cd src/%s && ls)\npushd web/%s; popd\nif x; then cd d%s; fi\n' "$i" "$i" "$i"; done)"
sess go-words "$ok" 2 'the projects and documents of our clients'
sess go-subshell "$ok" 2 hello '(cd src && cat ../web/a); cat web/b' 'pushd src; cat ../web/a; popd'
sess go-odd "$ok" 2 hello; SUB=1 sess go-odd "$ok" 2 hello ls
sess go-cd-in "$ok" 2 hello 'cd web && cat ../src/a' 'cd src && ls ../../acme/web' 'cd web; cd ..; cat src/a' 'pushd src && cat ../a; popd'
sess go-dots "$ok" 2 hello 'go test ./... && grep -rn foo .' "echo 'wait ...' && rg foo src"
sess go-worktree "$ok" 2 hello 'git worktree add ../acme-fix -b fix' 'cd ../acme-fix && ls'
sess go-in-worktree "$HOME/work/acme-fix" 2 hello
sess go-mod "$ok" 2 hello 'cat ~/go/pkg/mod/github.com/x/y/z.go'
sess go-remote "$ok" 2 'https://github.com/me/acme/pull/3, like github.com/some/table and claude, by the coordinator, github.com/me/ac…' 'gh api repos/me/acme/pulls' 'gh pr view 1 -R me/acme' 'git clone git@github.com:me/acme.git'
python3 -I - "$HOME" <<'PY'
import glob, json, sys
def edit(sid, sub, name, i):
    f = glob.glob(f"{sys.argv[1]}/.claude/projects/*/{sid}{'/subagents/agent-1' if sub else ''}.jsonl")[0]
    rows = [json.loads(l) for l in open(f)]
    rows[1]["message"]["content"] = [{"type": "tool_use", "id": "e", "name": name, "input": i}]
    open(f, "w").write("".join(json.dumps(r) + "\n" for r in rows))
edit("no-mcp", False, "mcp__github__get_file_contents", {"owner": "other", "repo": "table", "path": "README.md"})
edit("no-emoji", False, "Bash", {"command": f"cat {sys.argv[1]}/work/other/a\ud83d"})
edit("no-glob-odd", False, "Bash", {"command": "cd ~/work && ls notes\ud83d/x*"})
edit("go-odd", True, "Bash", "a plain string")
PY
out=$(go); is "names from the disk" 'run 1: report'
[ "$(jq -c '.batches[0].ids | sort' "$API")" = '["go-cd-in","go-dots","go-in-worktree","go-many-cds","go-mod","go-odd","go-remote","go-subshell","go-words","go-worktree"]' ] || fail "which go: $(ids 0) $(cat "$w/1/held.tsv")"
is "the first words" "not caught alone (waste-hold can add one that is a client's): coordinator"
# an allowed subfolder knows its repo's owner; a folder that can't be listed stops the run
reset; rm -rf "$HOME/work/table"; git init -q "$HOME/mono"; git -C "$HOME/mono" remote add origin git@github.com:me/mono.git; mkdir -p "$HOME/mono/app"
sess no-sub-owned "$HOME/mono/app" 2 hello 'gh pr view 3 -R me/secretrepo'; sess go-sub "$HOME/mono/app" 2 hello 'gh pr view 3 -R me/mono'
out=$(wm run "$w" --cap 25 --allow "$HOME/mono/app" 2>&1); [ "$(ids 0)" = '["go-sub"]' ] || fail "a subfolder's remotes: $(ids 0)"
reset; sess s1 "$ok" 2 hello; sess s2 "$HOME/Documents/x" 2 hello; mkdir -p "$HOME/Documents"; chmod 0 "$HOME/Documents"
out=$(go) && fail "ran past a folder it can't list"; chmod 700 "$HOME/Documents"; is "unlisted" "Documents can't be listed"; [ "$(posts)" = 0 ] || fail "sent"

# adopt: a hand-made batch folder is the previous run, so its sessions don't go again
reset; sess s1 "$ok" 2 hello 'gh pr create -t x' 'git rebase main'
out=$(go); mv "$w/1" "$tmp/hand"; rm -rf "$w" "$tmp"/w-*; rm "$tmp/hand/run.json"
out=$(wm adopt "$w" "$tmp/hand"); is "adopt" '1 sessions (0 transcripts gone, not counted)'
out=$(go); is "adopt: not due" 'not due'
sess s2 "$ok" -20 later 'gh pr create -t y'
out=$(DAYS=32 go); is "after adopt" 'run 1: report'; out=$(cat "$w-1.md"); is "after adopt" '| rebases per PR | 1.00 | 0.00 |'
[ "$(ids 1)" = '["s2"]' ] || fail "an adopted session went again"
out=$(wm adopt "$w" "$tmp/hand" 2>&1) && fail "adopted after a run"; is "adopt" 'has runs already'
echo ok
