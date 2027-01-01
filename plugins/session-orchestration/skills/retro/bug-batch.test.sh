#!/usr/bin/env bash
# Self-check for bug-batch.py on a throwaway repo, with the API replaced by canned answers (no network, no key): what
# a request holds and leaves out, the cap, the second check, that no finding comes twice, and that a hunt goes on
# where it stopped. Run: bash bug-batch.test.sh  (prints "ok" or the failed check).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export HOME=$tmp/home XDG_STATE_HOME=$tmp/state SCRUB_DENY=acmecorp GIT_CONFIG_GLOBAL=/dev/null
unset XDG_CONFIG_HOME ANTHROPIC_API_KEY
mkdir -p "$HOME"; r=$tmp/repo; git init -q -b main "$r"; r=$(cd "$r" && pwd -P)
g() { git -C "$r" -c user.name=t -c user.email=t@example.invalid "$@"; }
at() { GIT_AUTHOR_DATE=$1 GIT_COMMITTER_DATE=$1 g commit -qam "$2"; g update-ref refs/remotes/origin/main HEAD; }
ago() { python3 -c 'import sys, time; print(int(time.time() - float(sys.argv[1]) * 86400), "+0000")' "$1"; }
mkdir "$r/src"
printf 'export function loadState(p) {\n  return read(p)\n}\n' > "$r/src/state.ts"
{ printf 'import { loadState } from "./state"\n'; printf '// filler\n%.0s' {1..30}; printf 'boot(loadState("a.json"))\n'; } > "$r/src/boot.ts"
echo 'export const gone = 1' > "$r/src/gone.ts"; echo 'import "./gone"; import "./oldname"' > "$r/src/uses.ts"
printf 'export const row%s = 1\n' {1..9} > "$r/src/oldname.ts"
big() { echo 'export function bigOne(n) {'; printf '  // padding, padding, padding, pad\n%.0s' {1..2000}; echo "  return n + $1"; echo '}'; }
big 1 > "$r/src/big.ts"; echo 'show(bigOne(5))' > "$r/src/usebig.ts"
echo '{}' > "$r/skipme.json"; echo "Rule: never lose state." > "$r/RULES.md"
g add -A; at "$(ago 30)" "start"
printf 'export function loadState(p, strict) {\n  if (strict) throw p\n  return read(p)\n}\nconst mail = "ops@acmecorp.example"\nconst t = "sk-ant-api03-Zq9xVb7Rt2LmN4pK8sW1yH6dF3gJ0cE5"\n' > "$r/src/state.ts"
echo '{"a":1}' > "$r/skipme.json"; echo 'test("x")' > "$r/src/state.test.ts"; g add -A
at "$(ago 2)" "state: strict load (#7)"
echo 'uncommitted' >> "$r/src/state.ts"   # the working tree is never read
P=$tmp/state/session-orchestration/projects/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$r")/bug-hunt
mkdir -p "$P"
cat > "$P/settings.json" <<'J'
{"ignore": ["skipme.json"], "rules": ["RULES.md"], "focus": ["lost state"], "not_bugs": ["the boot stops on purpose"], "marks": {"a\\.json": "check against #9"}}
J
fail() { echo "FAIL: $1"; echo "${out:-}"; exit 1; }
bb() { python3 -I "$here/bug-batch.py" "$@"; }

# dry: one request with the change, its caller and the settings; nothing left out by them, scrubbed.
out=$(bb dry "$r") || fail "dry"
grep -q ' 1 changes, 1 files, 1 requests' <<<"$out" || fail "what is read"
grep -q 'cap \$5.00' <<<"$out" || fail "the default cap"
q=$(cat "$P/dry/requests.jsonl")
for x in 'state: strict load (#7)' '|export function loadState(p, strict) {' '-|export function loadState(p) {' '=== src/boot.ts' '32|boot(loadState(' \
         'Rule: never lose state.' '- lost state' '- the boot stops on purpose' 'const mail = \"<email>\"' '\"<masked>\"'; do
  grep -qF -- "$x" <<<"$q" || fail "missing: $x"
done
for x in skipme 'test(' acmecorp Zq9xVb7Rt2 uncommitted '20|// filler'; do ! grep -qF -- "$x" <<<"$q" || fail "sent: $x"; done
out=$(SCRUB_DENY='' bb dry "$r" 2>&1) && fail "dry with no deny pattern"
# the cap refuses before anything is sent, writes a refusal report and tells the coordinator when --tell is given
mkdir -p "$r/.claude"; echo .claude >> "$r/.git/info/exclude"; printf '#!/bin/sh\n' > "$r/.claude/session-status-adapter"; chmod +x "$r/.claude/session-status-adapter"
rc=0; out=$(bb run "$r" --cap 0.01 --out "$tmp/refused.md" --tell 2>&1) || rc=$?
[ "$rc" -eq 3 ] || fail "over the cap should exit 3 (got $rc)"
grep -q 'refused: the estimate .* nothing sent' <<<"$out" || fail "the cap's words"
[ ! -e "$(echo "$P"/runs/*)/batches.tsv" ] || fail "sent over the cap"
grep -q 'Refused: the estimate .* is over the cap \$0\.01; nothing sent\.' "$tmp/refused.md" || fail "refusal report"
[ -s "$tmp/refused.html" ] || fail "refusal html"
inbox=${P%/bug-hunt}/replies/coordinator-inbox.md
grep -q 'Bug hunt: refused: .* over the cap \$0\.01' "$inbox" || fail "refusal inbox message"
[ "$(cat "$P/last")" = "$(git -C "$r" rev-parse HEAD~1)" ] || fail "a refused first hunt keeps where it started"
# what stops a run before it reads anything is told too
out=$(SCRUB_DENY='' bb run "$r" --out "$tmp/setup.md" --tell 2>&1) && fail "run with no deny pattern"
grep -q '^Failed: no deny pattern' "$tmp/setup.md" && grep -q 'Bug hunt: failed: no deny pattern' "$inbox" || fail "a failed setup's report and message"
# a repo younger than the days read starts at the empty tree: refused, the next run reads all of it again
y=$tmp/young; git init -q -b main "$y"; echo 'a()' > "$y/a.ts"; git -C "$y" add -A
git -C "$y" -c user.name=t -c user.email=t@example.invalid commit -qm one; git -C "$y" update-ref refs/remotes/origin/main HEAD
for i in 1 2; do bb run "$y" --cap 0.01 --out "$tmp/y$i.md" 2> "$tmp/y.err" && fail "young repo over the cap"
  out=$(cat "$tmp/y$i.md" "$tmp/y.err"); grep -q '^Refused: ' "$tmp/y$i.md" || fail "young repo, run $i"; done

# run, the API canned: FAKE is `stop` or `stop-check` (the hunt's or the check's wait is killed), `lost` or `busy` (the send gets no
# answer, or a 500), or how the second check answers.
cat > "$tmp/fake.py" <<'Y'
import importlib.util, io, json, os, sys, urllib.error, urllib.request
s = importlib.util.spec_from_file_location("bb", sys.argv[1]); bb = importlib.util.module_from_spec(s); s.loader.exec_module(bb)
box, mode, bb.POLL = sys.argv[2], sys.argv[3], 0
def finding(title, conf, line=2):
    return dict(title=title, file="src/state.ts", line=line, input="a.json", result="it throws", why="src/state.ts:2", severity="high",
                confidence=conf, changes=["abc"], related=[dict(file="src/boot.ts", line=32)], unseen="")
def answer(q):
    refuted = "strict throws" if mode == "first-refuted" else "refuted one"
    body = q["params"]["messages"][0]["content"]
    if q["custom_id"].startswith("area"):
        return {"findings": [finding("strict throws", .9), finding("refuted one", .5), finding("strict throws again", .4), dict(finding("no such file", .3), file="gone.ts")]}
    first = q["custom_id"][:-3] + "001"
    if "strict throws again" in body.split("Files:")[0].split("Known findings")[0]:
        assert first + " src/state.ts:2 strict throws" in body, body[:900]
        return {"verdict": "real", "proof": "same", "same_as": first}
    assert "32|boot(loadState" in body
    return {"verdict": "not_real" if f'"title": "{refuted}"' in body else "real", "proof": "src/state.ts:2 throws", "same_as": ""}
def api(url, body=None):
    if body is not None:
        if mode == "lost":
            sys.exit(f"{url}: timed out\nThe batch may exist")
        n = len(os.listdir(box)); json.dump(body, open(f"{box}/b{n}", "w"))
        return json.dumps(dict(id=f"b{n}", processing_status="in_progress"))
    b = url.split("/")[-1]
    if b != "results":
        if mode == "stop" or mode == "stop-check" and not json.load(open(f"{box}/{b}"))["requests"][0]["custom_id"].startswith("area"):
            raise KeyboardInterrupt
        return json.dumps(dict(processing_status="ended", results_url=f"{url}/results"))
    return "\n".join(json.dumps(dict(custom_id=q["custom_id"], result=dict(type="succeeded", message=dict(usage=dict(input_tokens=200000, output_tokens=1000),
        content=[dict(type="text", text=json.dumps(answer(q)))])))) for q in json.load(open(f"{box}/{url.split('/')[-2]}"))["requests"])
def busy(req, timeout):
    raise urllib.error.HTTPError(req.full_url, 500, "", {}, io.BytesIO(b"down"))
if mode == "busy":
    os.environ["ANTHROPIC_API_KEY"], urllib.request.urlopen = "x", busy
else:
    bb.wb.api = api
bb.main(["run", *sys.argv[4:]])
Y
mkdir "$tmp/box"
fake() { local m=$1; shift; python3 -I "$tmp/fake.py" "$here/bug-batch.py" "$tmp/box" "$m" "$@"; }
out=$(fake stop "$r" --out "$tmp/r.md" --tell 2>&1) && fail "the wait should have been killed"
out=$(fake stop-check "$r" --out "$tmp/r.md" --tell 2>&1) && fail "the check's wait should have been killed"
[ "$(ls "$tmp/box" | wc -l)" -eq 2 ] || fail "a restart sends the check alone"
out=$(fake go "$r" --out "$tmp/r.md" --tell 2>&1) || fail "run"
grep -q 'going on with' <<<"$out" || fail "a killed run goes on"
[ "$(ls "$tmp/box" | wc -l)" -eq 2 ] || fail "one batch per step, none sent twice"
grep -q 'Bug hunt: 1 likely bugs in what merged up to .*, \$1\.64 spent\. Report: '"$tmp/r.md" "$inbox" || fail "normal run inbox message"
out=$(cat "$tmp/r.md")
for x in '1 likely bugs in 1 changes' '1 real, 0 unsure, 2 refuted, 1 already known' '## 1. strict throws' '`src/state.ts:2` · high · second check: real · **check against #9**' \
         'Hunt tokens: 200,000 in, 1,000 out' 'Second check tokens: 600,000 in, 3,000 out' 'Spent $1.64 (hunt $0.41, second check $1.23)'; do
  grep -qF -- "$x" <<<"$out" || fail "report: $x"
done
! grep -q 'refuted one\|no such file' <<<"$out" || fail "a refuted finding is reported"
[ -s "$tmp/r.html" ] || fail "the html"
[ "$(cat "$P/last")" = "$(git -C "$r" rev-parse HEAD)" ] || fail "the last hunt's commit"
[ "$(wc -l < "$P/known.jsonl")" -eq 3 ] || fail "known findings"
out=$(fake go "$r") || fail "a run with nothing new"
grep -q 'nothing to read' <<<"$out" || fail "nothing new"
grep -q '^Nothing new to read' "${P%/bug-hunt}"/replies/bug-hunt-*.md || fail "a quiet week's report"
cp "$tmp/r.md" "$tmp/kept.md"; fake go "$r" --out "$tmp/r.md" --tell >/dev/null || fail "nothing new, again"
cmp -s "$tmp/r.md" "$tmp/kept.md" || fail "a quiet run wrote over the day's findings"
grep -q 'Bug hunt: nothing new to read' "$inbox" || fail "a quiet week's message"
# the next hunt: only what landed since, told what is known; the cap leaves out the checks it can't pay
echo 'loadState("b", true)' >> "$r/src/boot.ts"; g checkout -q src/state.ts; at "$(ago 0)" "boot: strict"
out=$(bb dry "$r")
grep -q ' 1 changes, 1 files' <<<"$out" || fail "since the last hunt"
out=$(fake go "$r" --out "$tmp/r2.md" --cap 0.43 --tell 2>&1) || fail "second run"
grep -q '3 findings not checked. Report: '"$tmp/r2.md" "$inbox" || fail "the message says what was not checked"
grep -q '3 not checked' "$tmp/r2.md" || { out=$(cat "$tmp/r2.md"); fail "the cap on the checks"; }

# a move without edits, a deleted file, a big file changed far below its function's name, a key header with no END
g mv src/oldname.ts src/newname.ts; g rm -q src/gone.ts; big 2 > "$r/src/big.ts"
printf 'if (s.startsWith("-----BEGIN %s KEY-----")) keep(s)\nconst afterKey = 1\n' PRIVATE > "$r/src/key.ts"
cp "$r/src/boot.ts" "$r/src/copied.ts"; echo '// edited' >> "$r/src/boot.ts"   # an unedited copy of a file this window edits
g add -A; at "$(ago 0)" "move, delete, grow"
out=$(bb dry "$r") || fail "dry of a move"
q=$(cat "$P/dry/requests.jsonl")
for x in '=== src/newname.ts\n~~~ moved here from src/oldname.ts' '=== src/gone.ts\n~~~ deleted' '1|import \"./gone\"; import \"./oldname\"' \
         '=== src/copied.ts' '  return n + 2' '1|show(bigOne(5))' '|const afterKey = 1'; do
  grep -qF -- "$x" <<<"$q" || fail "missing: $x"
done
! grep -qF '1000|  // padding' <<<"$q" || fail "the big file is sent whole"
# a send whose answer was lost may have made a batch: nothing is sent again until the user has looked
sent=$(ls "$tmp/box" | wc -l)
for m in busy go lost go; do
  [ "$m" != lost ] || rm "$P"/runs/*/sending
  out=$(fake $m "$r" --days 1 --out "$tmp/r3.md" --tell 2>&1) && fail "went on after a lost send ($m)"
  grep -q 'may exist' <<<"$out" || fail "a lost send's words ($m)"
done
[ "$(ls "$tmp/box" | wc -l)" -eq "$sent" ] || fail "sent again after a lost send"
grep -q '^Failed: ' "$tmp/r3.md" && grep -q 'Bug hunt: failed: .*may exist' "$inbox" || fail "a failed run's report and message"
rm "$P"/runs/*/sending
# a short --days leaves a gap after the last hunt, so \`last\` stays; the same bug as a refuted finding is still reported
g rev-list --max-parents=0 HEAD > "$P/last"; cp "$P/last" "$tmp/last"
out=$(fake first-refuted "$r" --days 1 --out "$tmp/r3.md" 2>&1) || fail "third run"
cmp -s "$P/last" "$tmp/last" || fail "a short --days moved \`last\`"
out=$(cat "$tmp/r3.md")
grep -q '^## .*strict throws again' <<<"$out" || fail "lost with the refuted finding it is the same as"
! grep -q '^## .*strict throws$' <<<"$out" || fail "the refuted one is reported"
# main's history rewritten: a dry run leaves \`last\`, a hunt falls back to 7 days once, and the next one goes on from it
echo '// later' >> "$r/src/boot.ts"; at "$(ago 0)" "later"
git -C "$r" -c user.name=t -c user.email=t@example.invalid commit-tree -m lost "HEAD^{tree}" > "$P/last"; cp "$P/last" "$tmp/last"
out=$(bb dry "$r") && grep -q "isn't on origin/main any more" <<<"$out" || fail "a lost last commit"
cmp -s "$P/last" "$tmp/last" || fail "a dry run moved \`last\`"
out=$(fake go "$r" --out "$tmp/r4.md" --cap 0.01 2>&1) && fail "over the cap after a rewrite"
cmp -s "$P/last" "$tmp/last" || fail "a refused run after a rewrite moved \`last\`"
out=$(fake go "$r" --out "$tmp/r4.md" --cap 9 2>&1) || fail "a run after a rewrite"
[ "$(cat "$P/last")" = "$(git -C "$r" rev-parse HEAD)" ] || fail "\`last\` stays on the lost commit"
out=$(bb dry "$r") && grep -q 'nothing to read' <<<"$out" || fail "the same days are read again after a rewrite"
echo ok
