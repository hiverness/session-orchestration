#!/usr/bin/env bash
# Self-check for pending: the hook's history and auto-archive, done (exact, prefix, ambiguous, none), history --last
# and --find, notices, yesterday, the default archive, tidy, add, brief, and --scan/--seed over a fixture transcript (a full Read, an Edit without its
# file, a copy swapped in with mv, a test fixture with the same header elsewhere). Run: bash pending.test.sh
set -euo pipefail; unset XDG_CONFIG_HOME XDG_STATE_HOME CLAUDE_CODE_SESSION_ID
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT; trap 'echo "failed at line $LINENO: $BASH_COMMAND" >&2' ERR
export HOME=$tmp CLAUDE_CONFIG_DIR=$tmp/cfg XDG_CACHE_HOME=$tmp/cache
fail() { echo "pending.test: $*"; exit 1; }
mkroot() {
  local r; r=$(mkdir -p "$tmp/$1/.claude" "$tmp/$1/notes" && cd "$tmp/$1" && pwd -P)
  echo '{"pending": {"file": "notes/pending.md"}}' > "$r/.claude/coordination.local.json"; echo "$r"
}
root=$(mkroot proj); P=$root/notes/pending.md
run() { (cd "$root" && bash "$here/pending" "$@"); }
hook() { printf '{"session_id":"aaaabbbb-1111","cwd":"%s"}' "$root" | bash "$here/pending" hook; }

cat > "$P" <<'EOF'
# Pending

- 2026-10-01 ABC-1 (waits on review): first wording
  continued: an indented line of the same entry
- 2026-10-02 deploy window: ask ops
Rules: a plain line between entries (an entry added above the template's) ends nothing.
- 2026-10-03 ABC-2: something
- 2026-10-03 ABC-3a: one
- 2026-10-03 ABC-3b: two

## Log
- not an entry
EOF
hook
[ "$(grep -c '^- ' "$root/notes/pending/ABC-1.history.md")" = 1 ] && [ ! -f "$root/notes/pending/not-an-entry.history.md" ] ||
  fail "first hook run didn't record the entries"
grep -qF '(aaaabbbb) 2026-10-01 ABC-1 (waits on review): first wording' "$root/notes/pending/ABC-1.history.md" || fail "history line"
# a cwd holding a JSON escape is read with jq, not the hook's bash regex
r2=$(mkroot esc); printf -- '- 2026-10-01 ESC-1: one\n' > "$r2/notes/pending.md"
printf '{"session_id":"aaaabbbb-1111","cwd":"%s"}' "${r2//\//\\/}" | bash "$here/pending" hook
[ -f "$r2/notes/pending/ESC-1.history.md" ] || fail "an escaped cwd"
# entries (stale.jq's feed): LABEL, SLUG, LINE (its continuation joined on), and the history's last change. A plain line
# ends nothing.
run entries > "$tmp/entries"
[ "$(grep -c . "$tmp/entries")" = 5 ] && [ "$(sed -n 1,2p "$tmp/entries" | cut -f1-3)" = "$(printf 'ABC-1\tABC-1\t2026-10-01 ABC-1 (waits on review): first wording continued: an indented line of the same entry\ndeploy window\tdeploy-window\t2026-10-02 deploy window: ask ops')" ] &&
  sed -n 1p "$tmp/entries" | cut -f4 | grep -qE '^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}$' || fail "entries: $(cat "$tmp/entries")"
hook   # unchanged: nothing more
[ "$(grep -c '^- ' "$root/notes/pending/ABC-1.history.md")" = 1 ] || fail "an unchanged file was recorded again"

# a new wording, a detail file's pointer, an entry gone → archived with reason unknown
printf 'Detail.\nHistory: old\n' > "$root/notes/pending/ABC-1.md"
sed -i.bak -e 's/first wording/second, longer wording/' -e '/ABC-2:/d' "$P"; rm "$P.bak"
hook
[ "$(grep -c '^- ' "$root/notes/pending/ABC-1.history.md")" = 2 ] || fail "a new wording wasn't recorded"
[ "$(tail -1 "$root/notes/pending/ABC-1.md")" = "History: pending/ABC-1.history.md (2 changes, 1 KB)" ] || fail "pointer: $(tail -1 "$root/notes/pending/ABC-1.md")"
grep -q 'resolved: unknown' "$root/notes/pending-archive/ABC-2.history.md" && [ ! -f "$root/notes/pending/ABC-2.history.md" ] ||
  fail "a removed entry wasn't archived"
grep -qE '^- 2026-10-03 → [0-9-]+ [0-9:]+ ABC-2: something · reason: unknown → pending-archive/ABC-2.history.md$' "$root/notes/pending-archive.md" ||
  fail "index line: $(cat "$root/notes/pending-archive.md")"

# detail: the detail file without its History: line and the earlier wordings; by the whole text; none; a named report
out=$(run detail ABC-1) || fail "detail: exit $?"
grep -qx 'Detail\.' <<<"$out" && ! grep -q '^History:' <<<"$out" && grep -A1 -x 'Earlier wordings:' <<<"$out" | grep -q 'first wording' &&
  ! grep -q 'second, longer' <<<"$out" || fail "detail: $out"
[ "$(run detail 'ABC-1 (waits on review): second, longer wording continued: an indented line of the same entry')" = "$out" ] || fail "detail by text"
rc=0; out=$(run detail 'deploy window') || rc=$?; [ "$rc:$out" = 1: ] || fail "detail with none: $rc $out"
r3=$(mkroot det); mkdir -p "$tmp/replies"; printf 'Out.\n' > "$tmp/x.md"; printf 'Opening.\n\nMore.\n' > "$tmp/replies/r-1.md"
printf 'Replies folder: `%s`\n' "$tmp/replies" > "$r3/CLAUDE.md"
printf -- '- 2026-10-01 on you: pick one, see replies/r-1.md\n- 2026-10-01 on you: see replies/../x.md\n- 2026-10-01 r-1: filed\n' > "$r3/notes/pending.md"
det() { (cd "$r3" && bash "$here/pending" detail "$1"); }
[ "$(det 'on you: pick one, see replies/r-1.md')" = "$(printf 'From replies/r-1.md:\n\nOpening.\nMore.')" ] || fail "detail of a named report: $(det 'on you: pick one, see replies/r-1.md')"
[ "$(det r-1 | tail -1)" = More. ] || fail "detail of a report filed under the label"
rc=0; out=$(det 'on you: see replies/../x.md') || rc=$?; [ "$rc:$out" = 1: ] || fail "detail left the replies folder: $out"

# two entries with one SLUG: neither shows the file or report found by it; spaces don't matter; a return to an earlier
# wording lists the other one; a cut says so
printf -- '- 2026-10-01 on you: pick a db\n- 2026-10-01 On you: approve\n- 2026-10-01 tab: a\tb \n  more \n  end\n- 2026-10-01 back: A\n- 2026-10-01 big: x\n' > "$r3/notes/pending.md"
mkdir -p "$r3/notes/pending"; echo 'Take X.' | tee "$r3/notes/pending/on-you.md" > "$r3/notes/pending/tab.md"; echo Y > "$tmp/replies/on-you.md"
rc=0; out=$(det 'on you: pick a db') || rc=$?; [ "$rc:$out" = 1: ] || fail "detail of a shared SLUG: $out"
[ "$(det "$(printf 'tab: a\tb  more end')")" = 'Take X.' ] || fail "detail by a text spaced another way"
printf '# back: history\n\n- 2026-10-01 10:00 (u) 2026-10-01 back: A\n- 2026-10-01 11:00 (u) 2026-10-01 back: B\n' > "$r3/notes/pending/back.history.md"
[ "$(det back)" = "$(printf 'Earlier wordings:\n- 2026-10-01 back: B')" ] || fail "detail after a return to a wording: $(det back)"
printf 'щ%.0s' $(seq 1 2500) > "$r3/notes/pending/big.md"; out=$(det big)
[ "$(printf %s "$out" | wc -c)" -le 4096 ] && [ "$(tail -1 <<<"$out")" = '(cut at 4 KB: the rest is in pending/big.md)' ] && iconv -f UTF-8 -t UTF-8 <<<"$out" >/dev/null || fail "a cut detail: $(tail -2 <<<"$out")"
# a root with letters outside ASCII: the state folder's name goes by letters, not bytes
u=$(locale -a | grep -iE '^(C|en_US)\.utf-?8$' | sed -n 1p) || :
if [ -n "$u" ]; then
  r4=$(mkroot 'проєкт'); printf '#!/bin/sh\n' > "$r4/.claude/session-status-adapter"; chmod +x "$r4/.claude/session-status-adapter"
  rp=$(cd "$r4" && LC_ALL=$u bash -c '. "$0/../../lib.sh"; replies_path' "$here"); mkdir -p "$rp"; echo 'Seen.' > "$rp/r-9.md"
  echo '- 2026-10-01 on you: see replies/r-9.md' > "$r4/notes/pending.md"
  out=$(cd "$r4" && LC_ALL=$u bash "$here/pending" detail 'on you') || :
  [ "$(tail -1 <<<"$out")" = Seen. ] || fail "detail in a root outside ASCII ($rp): $out"
fi

# done: none, ambiguous, a unique prefix
rc=0; out=$(run done nope -- why) || rc=$?
[ $rc = 2 ] && grep -q 'no entry labelled nope' <<<"$out" || fail "done with no match: $rc $out"
rc=0; out=$(run done ABC-3 -- why) || rc=$?
[ $rc = 2 ] && grep -q 'ABC-3a' <<<"$out" && grep -q 'ABC-3b' <<<"$out" || fail "done ambiguous: $rc $out"
run done deploy -- ops said yes >/dev/null
! grep -q 'deploy window' "$P" && grep -q 'Log' "$P" || fail "done didn't drop the line"
grep -q '(user) resolved: ops said yes' "$root/notes/pending-archive/deploy-window.history.md" || fail "done's history"
[ "$(grep -c '^- ' "$root/notes/pending-archive.md")" = 2 ] && tail -1 "$root/notes/pending-archive.md" | grep -q 'deploy window: ask ops · reason: ops said yes' ||
  fail "done's index: $(cat "$root/notes/pending-archive.md")"
hook   # the hook after done: nothing archived twice
[ "$(grep -c 'resolved:' "$root/notes/pending-archive/deploy-window.history.md")" = 1 ] || fail "archived twice"
# a prefix stops at a word: ABC-3 isn't ABC-30; an entry already archived by the hook says so; a log copy stays
awk '{ print } /ABC-3b:/ { print "- 2026-10-04 ABC-30: thirty" } /^## Log/ { print "- 2026-10-04 ABC-30: thirty" }' "$P" > "$P.n"; mv "$P.n" "$P"
hook; rc=0; out=$(run done ABC-30x -- why) || rc=$?; [ $rc = 2 ] || fail "done ABC-30x"
grep -v 'ABC-3b:' "$P" > "$P.n"; mv "$P.n" "$P"
rc=0; out=$(run done ABC-3b -- why) || rc=$?
[ $rc = 2 ] && grep -q 'archived already' <<<"$out" || fail "done on an entry the hook archived: $rc $out"
run done ABC-30 -- thirty done >/dev/null
[ "$(grep -c 'ABC-30: thirty' "$P")" = 1 ] && sed -n '/^## Log/,$p' "$P" | grep -q 'ABC-30' || fail "done dropped the log's copy"
before=$(ls -l "$root/notes/pending/ABC-1.md"); sleep 1
awk '{ print } NR == 2 { print "- 2026-10-05 ABC-4: new" }' "$P" > "$P.n"; mv "$P.n" "$P"; hook
[ "$(ls -l "$root/notes/pending/ABC-1.md")" = "$before" ] || fail "an unchanged detail file was rewritten"
run done ABC-1 -- reviewed >/dev/null
[ ! -f "$root/notes/pending/ABC-1.md" ] && [ "$(tail -1 "$root/notes/pending-archive/ABC-1.md")" = "History: pending-archive/ABC-1.history.md" ] ||
  fail "detail not archived"

# history
[ "$(run history ABC-1 --last 1)" = "$(printf '# ABC-1: history\n%s' "$(tail -1 "$root/notes/pending-archive/ABC-1.history.md")")" ] || fail "--last"
[ "$(run history --find ABC-3a)" = notes/pending/ABC-3a.history.md ] && [ "$(run history --find ABC-2)" = notes/pending-archive/ABC-2.history.md ] ||
  fail "--find"
[ "$(cd "$root" && bash "$here/session-status" --pending-history --find ABC-2)" = notes/pending-archive/ABC-2.history.md ] ||
  fail "session-status --pending-history"

# notices and yesterday
awk 'BEGIN { for (i = 0; i < 100; i++) print "a line of detail, fifty characters long, near enough" }' > "$root/notes/pending/ABC-3a.md"
grep -q 'notes/pending/ABC-3a.md is 6 KB' <<<"$(run notices)" || fail "notices: $(run notices)"
y=$(run yesterday 0 'ABC-[0-9]+')
[ "$(cut -f1 <<<"$y" | sort | tr '\n' ' ')" = '"deploy window" ABC-1 ABC-2 ABC-3 ABC-30 ' ] && grep -q $'\tresolved from pending: ops said yes$' <<<"$y" ||
  fail "yesterday: $y"
[ -z "$(run yesterday "$(( $(date +%s) + 3600 ))" 'ABC-[0-9]+')" ] || fail "yesterday since later"

# --scan and --seed: a fixture transcript in the project's transcript folder
root=$(mkroot seed); P=$root/notes/pending.md
d=$CLAUDE_CONFIG_DIR/projects/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$root"); mkdir -p "$d"
v1=$'# Pending\n\n- 2026-10-01 OLD-9: will go\n- 2026-10-02 KEEP-1: stays'
v2=$'# Pending\n\n- 2026-10-02 KEEP-1: stays, reworded'
fx=$'# Pending\n\n- 2026-10-02 FIXTURE-1: a test file elsewhere'
{ jq -nc '{type: "user", message: {content: "start"}, timestamp: "2026-10-05T10:00:00Z"}'
  jq -nc --arg f "$P" --arg c "$v1" '{type: "user", message: {content: [{type: "tool_result", tool_use_id: "r1"}]},
    toolUseResult: {file: {filePath: $f, content: $c, numLines: 4, totalLines: 4, startLine: 1}}, timestamp: "2026-10-05T10:01:00Z"}'
  jq -nc --arg c "$fx" '{type: "user", message: {content: [{type: "tool_result", tool_use_id: "r2"}]},
    toolUseResult: {file: {filePath: "/x/test/notes/pending.md.fixture", content: $c, numLines: 3, totalLines: 3, startLine: 1}}, timestamp: "2026-10-05T10:02:00Z"}'
  jq -nc --arg f "$P" '{type: "user", message: {content: [{type: "tool_result", tool_use_id: "e1"}]},
    toolUseResult: {filePath: $f, oldString: "stays", newString: "stays, reworded", originalFile: "", replaceAll: false}, timestamp: "2026-10-05T10:03:00Z"}'
  jq -nc --arg c "$v2" '{type: "user", message: {content: [{type: "tool_result", tool_use_id: "w1"}]},
    toolUseResult: {type: "create", filePath: "/tmp/pending.new", content: $c}, timestamp: "2026-10-05T10:04:00Z"}'
  jq -nc '{type: "assistant", message: {content: [{type: "text", text: "OLD-9 is done, so I removed it."},
    {type: "tool_use", id: "b1", name: "Bash", input: {command: "mv /tmp/pending.new notes/pending.md"}}]}, timestamp: "2026-10-05T10:05:00Z"}'
} > "$d/11112222-aaaa.jsonl"
printf '%s\n\n## Log\n' "$v2" > "$P"
scan=$(run history --scan)
grep -q $'\t11112222\tOLD-9\tOLD-9\tgone\tOLD-9 is done, so I removed it.$' <<<"$scan" || fail "scan's gone event: $scan"
grep -q $'\tKEEP-1\tKEEP-1\tchange\t2026-10-02 KEEP-1: stays, reworded$' <<<"$scan" && ! grep -q FIXTURE <<<"$scan" ||
  fail "scan's change events: $scan"
grep -q 'seeded from transcripts: 1 open' <<<"$(run history --seed)" || fail "seed"
[ "$(grep -c '^- ' "$root/notes/pending/KEEP-1.history.md")" = 2 ] || fail "seeded history: $(cat "$root/notes/pending/KEEP-1.history.md")"
grep -qE '^- 2026-10-01 → 2026-10-05 [0-9:]+ OLD-9: will go · reason: OLD-9 is done, so I removed it\. → pending-archive/OLD-9.history.md$' "$root/notes/pending-archive.md" ||
  fail "seeded index: $(cat "$root/notes/pending-archive.md")"

# --scan past a Bash write: a gap, then Edits with no file before them, counted by their patches (one rewords what the
# sed wrote, one removes an entry)
root=$(mkroot gap); P=$root/notes/pending.md
d=$CLAUDE_CONFIG_DIR/projects/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$root"); mkdir -p "$d"
{ jq -nc --arg f "$P" --arg c $'# Pending\n\n- 2026-10-01 A-1: first\n- 2026-10-01 B-2: other' '{type: "user", message: {content: [{type: "tool_result", tool_use_id: "r1"}]},
    toolUseResult: {file: {filePath: $f, content: $c, numLines: 4, totalLines: 4, startLine: 1}}, timestamp: "2026-10-05T10:01:00Z"}'
  jq -nc --arg c "sed -i '' 's/first/first, by sed/' notes/pending.md" '{type: "assistant", message: {content: [{type: "tool_use", id: "b1", name: "Bash",
    input: {command: $c}}]}, timestamp: "2026-10-05T10:02:00Z"}'
  jq -nc --arg f "$P" '{type: "user", message: {content: [{type: "tool_result", tool_use_id: "e1"}]},
    toolUseResult: {filePath: $f, oldString: "first, by sed", newString: "first, by edit", contentNotInModelContext: true,
      structuredPatch: [{lines: [" ", "-- 2026-10-01 A-1: first, by sed", "+- 2026-10-01 A-1: first, by edit", " - 2026-10-01 B-2: other"]}]},
    timestamp: "2026-10-05T10:03:00Z"}'
  jq -nc --arg f "$P" '{type: "user", message: {content: [{type: "tool_result", tool_use_id: "e2"}]},
    toolUseResult: {filePath: $f, oldString: "\n- 2026-10-01 B-2: other", newString: "", contentNotInModelContext: true,
      structuredPatch: [{lines: [" - 2026-10-01 A-1: first, by edit", "-- 2026-10-01 B-2: other"]}]}, timestamp: "2026-10-05T10:04:00Z"}'
  # a hunk below the entries isn't one; a second line under A-1's label, then the first one removed: A-1 stays
  for e in '"05", "\n\n## Log", "\n\n## Log\n- 2026-10-05 LOG-1: logged", [" ## Log", "+- 2026-10-05 LOG-1: logged"]' \
    '"06", "first, by edit", "first, by edit\n- 2026-10-01 A-1: second line", [" - 2026-10-01 A-1: first, by edit", "+- 2026-10-01 A-1: second line"]' \
    '"07", "- 2026-10-01 A-1: first, by edit\n", "", ["-- 2026-10-01 A-1: first, by edit", " - 2026-10-01 A-1: second line"]'; do
    jq -nc --arg f "$P" "[$e] as [\$m, \$o, \$n, \$l]"' | {type: "user", message: {content: [{type: "tool_result", tool_use_id: "e\($m)"}]},
      toolUseResult: {filePath: $f, oldString: $o, newString: $n, contentNotInModelContext: true, structuredPatch: [{lines: $l}]},
      timestamp: "2026-10-05T10:\($m):00Z"}'
  done
} > "$d/33334444-aaaa.jsonl"
printf '# Pending\n\n- 2026-10-01 A-1: second line\n\n## Log\n- 2026-10-05 LOG-1: logged\n' > "$P"
scan=$(run history --scan)
grep -q $'\t33334444\t\t\tgap\tsed -i' <<<"$scan" || fail "scan's gap: $scan"
grep -q $'\tA-1\tA-1\tchange\t2026-10-01 A-1: first, by sed$' <<<"$scan" &&
  grep -q $'\tA-1\tA-1\tchange\t2026-10-01 A-1: first, by edit$' <<<"$scan" || fail "scan's patch changes: $scan"
[ "$(grep -c $'\tB-2\tB-2\tgone\t' <<<"$scan")" = 1 ] && ! grep -q $'\tA-1\tgone\t' <<<"$scan" && ! grep -q LOG-1 <<<"$scan" ||
  fail "scan's patch removal: $scan"
grep -q '^1 Bash write(s)' <<<"$(run history --seed)" || fail "seed's gap count"

# an Edit whose patch doesn't fit the last version (an unseen write added F-6) makes it stale, so the next one, which
# fits, counts by its patch too and doesn't lose F-6; removing one of A-1's two lines keeps A-1. Of three commands
# naming the file only the sed writes it
root=$(mkroot stale); P=$root/notes/pending.md
d=$CLAUDE_CONFIG_DIR/projects/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$root"); mkdir -p "$d"
edit() { jq -nc --arg f "$P" --arg m "$1" --arg o "$2" --arg n "$3" --argjson l "$4" '{type: "user", message: {content: [{type: "tool_result",
  tool_use_id: "e\($m)"}]}, toolUseResult: {filePath: $f, oldString: $o, newString: $n, contentNotInModelContext: true,
  structuredPatch: [{lines: $l}]}, timestamp: "2026-10-05T10:\($m):00Z"}'; }
{ jq -nc --arg f "$P" --arg c $'# Pending\n\n- 2026-10-01 A-1: one\n- 2026-10-01 B-2: two\n- 2026-10-01 A-1: one more' '{type: "user",
    message: {content: [{type: "tool_result", tool_use_id: "r1"}]}, toolUseResult: {file: {filePath: $f, content: $c, numLines: 5,
    totalLines: 5, startLine: 1}}, timestamp: "2026-10-05T10:01:00Z"}'
  edit 02 six six! '[" - 2026-10-01 A-1: one more", "-- 2026-10-01 F-6: six", "+- 2026-10-01 F-6: six!"]'
  edit 03 $'- 2026-10-01 A-1: one\n' '' '[" ", "-- 2026-10-01 A-1: one", " - 2026-10-01 B-2: two"]'
  jq -nc '{type: "assistant", message: {content: ([
    "cat notes/pending.md > \"$out\"", "cp notes/pending.md \"$bak\"", "sed -e s/two/2/ -i notes/pending.md"] | to_entries
    | map({type: "tool_use", id: "b\(.key)", name: "Bash", input: {command: .value}}))}, timestamp: "2026-10-05T10:04:00Z"}'
} > "$d/55556666-aaaa.jsonl"
printf '# Pending\n\n- 2026-10-01 B-2: 2\n- 2026-10-01 A-1: one more\n- 2026-10-01 F-6: six!\n' > "$P"
scan=$(run history --scan)
grep -q $'\tF-6\tF-6\tchange\t2026-10-01 F-6: six!$' <<<"$scan" && ! grep -q $'\tgone\t' <<<"$scan" || fail "stale scan: $scan"
[ "$(grep -c $'\tgap\t' <<<"$scan")" = 1 ] && grep -q $'\tgap\tsed -e' <<<"$scan" || fail "scan's writes: $scan"

# a two-line entry after an unseen write: an Edit's patch with its first line only is no new wording, and one that takes
# it out counts then
root=$(mkroot two); P=$root/notes/pending.md
d=$CLAUDE_CONFIG_DIR/projects/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$root"); mkdir -p "$d"
{ jq -nc --arg f "$P" --arg c $'# Pending\n\n- 2026-10-01 A-1: one\n  more\n- 2026-10-01 B-2: two\n- 2026-10-01 C-3: x\n  y' '{type: "user",
    message: {content: [{type: "tool_result", tool_use_id: "r1"}]}, toolUseResult: {file: {filePath: $f, content: $c, numLines: 7,
    totalLines: 7, startLine: 1}}, timestamp: "2026-10-05T10:01:00Z"}'
  edit 02 'two, unseen' 'two!' '["-- 2026-10-01 B-2: two, unseen", "+- 2026-10-01 B-2: two!", " - 2026-10-01 C-3: x"]'
  edit 03 $'- 2026-10-01 A-1: one\n  more\n' '' '["-- 2026-10-01 A-1: one", "-  more", " - 2026-10-01 B-2: two!"]'
} > "$d/77778888-aaaa.jsonl"
printf '# Pending\n\n- 2026-10-01 B-2: two!\n- 2026-10-01 C-3: x\n  y\n' > "$P"
scan=$(run history --scan)
grep -q $'\t77778888\tA-1\tA-1\tgone\t' <<<"$scan" && grep -q $'\tchange\t2026-10-01 A-1: one more$' <<<"$scan" && [ "$(grep -c $'\tC-3\t' <<<"$scan")" = 1 ] ||
  fail "scan of two-line entries: $scan"

# Without config: pending.md in the project's state folder has its archive too; one a CLAUDE.md line puts in the
# checkout doesn't.
root=$(mkdir -p "$tmp/plain/.claude" && cd "$tmp/plain" && pwd -P)
printf '#!/bin/sh\ncase $1 in key-pattern) echo "ABC-[0-9]+" ;; esac\n' > "$root/.claude/session-status-adapter"; chmod +x "$root/.claude/session-status-adapter"
S=$HOME/.local/state/session-orchestration/projects/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$root"); P=$S/pending.md; mkdir -p "$S"
AR=$S/pending-archive
# gone_ok TEXT: TEXT is out of FILE and whole in the archive, the history and the index both
gone_ok() { ! grep -qF -- "$1" "$P" && grep -qF -- "$1" "$AR"/*.history.md && grep -qF -- "$1" "$AR.md"; }
cat > "$P" <<'EOF'
# Pending

- 2026-10-01 same: first of two
- 2026-10-01 same: second of two
  with more of it
- 2026-10-01 back\nslash: a \t path
- 2026-10-01 рахунок: чекає
- 2026-10-01 задача: інша
EOF
hook; s_rah=$(run entries | awk -F'\t' '$1 == "рахунок" { print $2 }') s_zad=$(run entries | awk -F'\t' '$1 == "задача" { print $2 }')
[ -f "$S/pending/same.history.md" ] && [[ $s_rah == entry-* && $s_zad == entry-* && $s_rah != "$s_zad" ]] &&
  [ -f "$S/pending/$s_rah.history.md" ] && [ -f "$S/pending/$s_zad.history.md" ] || fail "the default archive / non-Latin slugs: $s_rah $s_zad $(ls "$S/pending")"
run history 'рахунок' | grep -q 'рахунок: чекає' && ! run history 'рахунок' | grep -q 'задача' &&
  run history 'задача' | grep -q 'задача: інша' || fail "history for non-Latin labels"
# pending-diff.jq computes the exact same hashed slug as pending's entries/history (2-, 3-, 4-byte UTF-8 and punctuation-only)
printf '# Pending\n\n- 2026-10-01 рахунок: 2b\n- 2026-10-01 日本語: 3b\n- 2026-10-01 🚀🔥: 4b\n- 2026-10-01 ...: dots\n' > "$tmp/utf"
cp "$P" "$tmp/P.bak"; cp "$tmp/utf" "$P"; awk_sl=$(run entries | cut -f1,2 | sort); mv "$tmp/P.bak" "$P"
jq_sl=$(jq -nc --rawfile v "$tmp/utf" '{k: "v", v: $v, t: "2026-10-05T10:00:00Z", i: 0, s: "11112222", turn: ""}' | jq -rs -f "$here/pending-diff.jq" | cut -f3,4 | sort)
[ "$awk_sl" = "$jq_sl" ] || fail "pending-diff.jq slug mismatch: awk=($awk_sl) jq=($jq_sl)"
# any way out is archived whole: an entry whose label another one keeps, one with a second line, with no ASCII letter
cp "$P" "$tmp/all"; grep -v 'first of two' "$tmp/all" > "$P"; hook; gone_ok 'same: first of two' || fail "one of two entries with a label left unarchived"
grep -v -e ' of two' -e 'more of it' -e 'рахунок' "$tmp/all" > "$P"; hook
gone_ok 'same: second of two with more of it' && gone_ok 'рахунок: чекає' || fail "a two-line entry, another script: $(cat "$AR.md")"
run history 'рахунок' | grep -q 'resolved: unknown' || fail "archived history for non-Latin label"
rc=0; out=$(run done 'рахунок' -- why) || rc=$?; [ $rc = 2 ] && grep -q 'archived already' <<<"$out" || fail "done on archived non-Latin label: $rc $out"
run done 'задача' -- готово >/dev/null; gone_ok 'задача: інша' || fail "done on non-Latin label"
# pre-upgrade legacy entry.md / entry.history.md: sole open non-Latin entry reads them, and done/update adopts and archives both
r_leg=$(mkroot leg1); mkdir -p "$r_leg/notes/pending"
printf '# Pending\n\n- 2026-10-01 рахунок: чекає\n' > "$r_leg/notes/pending.md"
printf 'Old detail.\nHistory: pending/entry.history.md (2 changes, 1 KB)\n' > "$r_leg/notes/pending/entry.md"
printf '# рахунок: history\n\n- 2026-10-01 09:00 (aaaa1111) 2026-10-01 рахунок: перша\n- 2026-10-01 10:00 (aaaa1111) 2026-10-01 рахунок: чекає\n' > "$r_leg/notes/pending/entry.history.md"
leg1() { (cd "$r_leg" && bash "$here/pending" "$@"); }
out=$(leg1 detail 'рахунок') || fail "legacy single detail: exit $?"
grep -qx 'Old detail\.' <<<"$out" && grep -A1 -x 'Earlier wordings:' <<<"$out" | grep -q 'перша' || fail "legacy single detail: $out"
leg1 history 'рахунок' | grep -q 'перша' && [ "$(leg1 entries | cut -f4)" = '2026-10-01 10:00' ] || fail "legacy single history/entries"
leg1 done 'рахунок' -- готово >/dev/null
[ ! -f "$r_leg/notes/pending/entry.md" ] && [ ! -f "$r_leg/notes/pending/entry.history.md" ] &&
  grep -qx 'Old detail\.' "$r_leg/notes/pending-archive/$s_rah.md" &&
  [ "$(tail -1 "$r_leg/notes/pending-archive/$s_rah.md")" = "History: pending-archive/$s_rah.history.md" ] &&
  grep -q 'перша' "$r_leg/notes/pending-archive/$s_rah.history.md" &&
  grep -q 'resolved: готово' "$r_leg/notes/pending-archive/$s_rah.history.md" || fail "legacy single done/archive"
# several open non-Latin entries sharing legacy entry.*: leave files untouched and report their paths
r_leg2=$(mkroot leg2); mkdir -p "$r_leg2/notes/pending"
printf '# Pending\n\n- 2026-10-01 рахунок: чекає\n- 2026-10-01 задача: інша\n' > "$r_leg2/notes/pending.md"
printf 'Shared detail.\n' > "$r_leg2/notes/pending/entry.md"
printf '# рахунок: history\n\n- 2026-10-01 09:00 (aaaa1111) 2026-10-01 рахунок: чекає\n- 2026-10-01 09:01 (aaaa1111) 2026-10-01 задача: інша\n' > "$r_leg2/notes/pending/entry.history.md"
leg2() { (cd "$r_leg2" && bash "$here/pending" "$@"); }
leg2 detail 'рахунок' | grep -q 'pending/entry\.md.*pending/entry\.history\.md' || fail "legacy shared detail"
leg2 history 'рахунок' | grep -q 'pending/entry\.history\.md' || fail "legacy shared history"
leg2 done 'рахунок' -- готово | grep -q 'pending/entry\.md' &&
  [ -f "$r_leg2/notes/pending/entry.md" ] && [ -f "$r_leg2/notes/pending/entry.history.md" ] || fail "legacy shared done left files"
# a literal "entry" label keeps entry.md / entry.history.md exclusively
r_leg3=$(mkroot leg3); mkdir -p "$r_leg3/notes/pending"
printf '# Pending\n\n- 2026-10-01 entry: latin\n- 2026-10-01 рахунок: чекає\n' > "$r_leg3/notes/pending.md"
printf 'Latin detail.\n' > "$r_leg3/notes/pending/entry.md"
printf '# entry: history\n\n- 2026-10-01 09:00 (aaaa1111) 2026-10-01 entry: latin\n' > "$r_leg3/notes/pending/entry.history.md"
rc=0; (cd "$r_leg3" && bash "$here/pending" detail 'рахунок') >/dev/null || rc=$?
[ "$rc" = 1 ] && [ -f "$r_leg3/notes/pending/entry.md" ] || fail "literal entry label leaked to hashed slug: rc=$rc"
run done 'back' -- gone >/dev/null; gone_ok 'back\nslash: a \t path' || fail "done left an entry with a backslash: $(cat "$P")"
# done names one entry of two under a label by the start of its text, and takes neither by the label
printf -- '- 2026-10-01 two: one\n- 2026-10-01 two: other\n' > "$P"
rc=0; out=$(run done two -- x) || rc=$?; [ $rc = 2 ] && grep -q 'two: other' <<<"$out" && [ "$(grep -c . "$P")" = 2 ] || fail "done took one of two: $rc $out"
run done 'two: oth' -- x >/dev/null; gone_ok 'two: other' && grep -q 'two: one' "$P" || fail "done by an entry's text"
# a text that starts another one's, and a line pasted twice, each leave by their text
printf -- '- 2026-10-01 p: x\n- 2026-10-01 p: x more\n- 2026-10-01 q: y\n- 2026-10-01 q: y\n' > "$P"
run done 'p: x' -- x >/dev/null; run done q -- x >/dev/null; [ "$(cat "$P")" = $'- 2026-10-01 p: x more\n- 2026-10-01 q: y' ] || fail "done by a whole text: $(cat "$P")"
# a LABEL archived already isn't taken for the start of another one
printf -- '- 2026-10-01 left-1: done\n- 2026-10-01 left-1 follow-up: ask the user\n' > "$P"; hook
rc=0; out=$(run done left-1 -- why) || rc=$?
[ $rc = 2 ] && grep -q 'archived already' <<<"$out" && [ "$(cat "$P")" = '- 2026-10-01 left-1 follow-up: ask the user' ] || fail "done took another entry: $rc $out"
mkdir -p "$tmp/inrepo/.claude"; cp "$root/.claude/session-status-adapter" "$tmp/inrepo/.claude/"; printf 'Coordinator handoff file: `docs/p.md`\n' > "$tmp/inrepo/CLAUDE.md"
mkdir -p "$tmp/inrepo/docs"; printf -- '- 2026-10-01 A: b\n' > "$tmp/inrepo/docs/p.md"
printf '{"session_id":"aaaabbbb-1111","cwd":"%s"}' "$tmp/inrepo" | bash "$here/pending" hook
[ "$(ls "$tmp/inrepo/docs")" = p.md ] || fail "an archive appeared in a checkout: $(ls "$tmp/inrepo/docs")"

# tidy: only an entry that says itself it is over leaves (the hook does it), and each is in the archive
cat > "$P" <<'EOF'
# Pending

- 2026-10-01 over-1: DONE
- 2026-10-01 over-2 (0a1b2c3d): done, merged in app#12 as 1a2b3c4d.
- 2026-10-01 done: resolved 2026-10-02 at 11:30
- 2026-10-01 over-4: ask ops. Drop after 2026-01-02.
- 2026-10-01 open-1: done, tell the user
- 2026-10-01 open-2: done?
- 2026-10-01 open-3: done 3 of 5
- 2026-10-01 open-4: done, чекає на відповідь
- 2026-10-01 open-5: not done yet
- 2026-10-01 open-6: PR #3 merged 1a2b3c4d
- 2026-10-01 open-7: ask ops. Drop after 2999-01-02.
- 2026-10-01 open-8: Drop after 2026-01-02 unless ops object
- 2026-10-01 open-9: done
  then restart the app
- 2026-10-01 open-10: dropped until a CLI ships it
- 2026-10-01 open-11: watch it. Drop once app#7 merged.
- 2026-10-01 open-12: watch it. Drop once #5 merged.
- 2026-10-01 open-13: watch it. Drop once acme/app#6 merged.
- 2026-10-01 open-14: watch it. Drop once acme/app#8 is merged.
- 2026-10-01 open-15: done 1-3
- 2026-10-01 open-16: done 1.2
- 2026-10-01 open-17: done, PR #12
- 2026-10-01 open-18: resolved by #13
- 2026-10-01 open-19: done by 2026-01-15
- 2026-10-01 open-20: done 2999-01-15
- 2026-10-01 open-21: dropped at 14:30
- 2026-10-01 open-22: dropped in v2.3.1
- 2026-10-01 open-23: done in v2.3.1
- 2026-10-01 open-24: done at 18:00
- 2026-10-01 open-25: done, merged #12, PR #13
- 2026-10-01 open-26: done, installed, PR #12
- 2026-10-01 open-27: done

  then tell the user
- 2026-10-01 open-28: done
then tell the user
- 2026-10-01 open-29: done
* tell ops
- 2026-10-01 open-30: done, deployed at TODAY 23:59
- 2026-10-01 open-31 users_old table: drop after 2026-01-02
- 2026-10-01 open-32: Drop after 2026-01-02
- 2026-10-01 open-33 bucket (user confirms first): Drop after 2026-01-02
- 2026-10-01 open-34 flag new_ui: drop once #5 merged
- 2026-10-01 open-35 (part 2 still waits on you): done
- 2026-10-01 open-36 steps 1 and 2 of 5: done
- 2026-10-01 Not yet, open-37: done
- 2026-10-01 open-38: done 20270115
- 2026-10-01 open-39: done, released 15.01.2027
- 2026-10-01 open-40 (waiting): done
- 2026-10-01 open-41: remove it
  1. Tell ops.
  2. Drop after 2026-01-02
- 2026-10-01 open-42: 1. ask ops 2. Drop after 2026-01-02
- 2026-10-01 open-43: a. ask ops b. Drop once #5 merged
- 2026-10-01 open-44: done, report
- 2026-10-01 open-45: done, see replies/open-45-questions.md
- 2026-10-01 step-2/open-46: done
- 2026-10-01 open-47: done
then tell the user
- 2026-10-01 open-47: done
- 2026-10-01 open-48: two parts
  - staging: open, on the user
  - prod flag: watch it. Drop after 2026-01-02
- 2026-10-01 open-49: two parts
  staging waits on the user
  watch prod. Drop once #5 merged
- 2026-10-01 over-5: done, released in v2.3.1

## Log
- 2026-10-01 over-1: DONE
EOF
sed -i.bak "s/TODAY/$(date +%Y-%m-%d)/" "$P"; rm "$P.bak"; cp "$P" "$tmp/tidy"; hook
for t in 'over-1: DONE' 'over-2 (0a1b2c3d): done, merged' 'done: resolved 2026-10-02' 'over-4: ask ops' 'over-5: done, released'; do
  grep -qF -- "$t" "$AR"/*.history.md && grep -qF -- "$t" "$AR.md" || fail "tidied but not in the archive: $t"; done
[ "$(grep -c '^- .* open-' "$P")" = 49 ] && [ "$(grep -c '^- .*over-' "$P")" = 1 ] && grep -q '^  then restart the app$' "$P" || fail "the hook's tidy: $(diff "$tmp/tidy" "$P")"
# --net asks the tracker: #5 (the project's own repo) and acme/app#6 are merged, #8 is closed or can't be read
mkdir -p "$tmp/bin"; printf '#!/bin/sh\ncase "$*" in "pr view 5 --json"*|"pr view 6 -R acme/app "*) echo MERGED ;; *) echo CLOSED ;; esac\n' > "$tmp/bin/gh"; chmod +x "$tmp/bin/gh"
PATH=$tmp/bin:$PATH run tidy --net > "$tmp/out"
[ "$(sort "$tmp/out")" = "$(printf 'archived "open-12": #5 merged\narchived "open-13": acme/app#6 merged')" ] && gone_ok 'open-12: watch it' && gone_ok 'open-13: watch it' &&
  [ "$(grep -c '^- .* open-' "$P")" = 47 ] || fail "tidy --net: $(cat "$tmp/out")"
# the last entry gone, a log below its heading is still no entry: not tidied, not shown, and add goes above it
printf '# Pending\n\n- 2026-10-01 last-1: done\n\n## Log\n- 2026-10-01 logged: DONE\n' > "$P"; hook; echo >> "$P"; hook
gone_ok 'last-1: done' && grep -q 'logged: DONE' "$P" && [ -z "$(run entries)" ] && ! run brief < "$P" | grep -q '^- ' || fail "a log read as entries: $(cat "$P")"
run add 'after: one' >/dev/null; [ "$(grep '^[-#]' "$P" | cut -c1-6 | tr '\n' ' ')" = "# Pend - $(date +%Y | cut -c1-4) ## Log - 2026 " ] || fail "add below a log: $(cat "$P")"
# a tab inside an entry: archived once, however often the file changes, and its line leaves
printf -- '- 2026-10-01 tab\there: x\tyes. Drop after 2026-01-02\n- 2026-10-01 tab-2: open\n' > "$P"; hook; echo >> "$P"; hook
[ "$(grep -c 'tab here: x yes' "$AR.md")" = 1 ] && ! grep -q here "$P" && grep -q 'tab-2: open' "$P" || fail "an entry with a tab: $(cat "$P" "$AR.md")"
# a tab right after the dash (-<TAB>...): entries, done, tidy and brief all agree, archived once and removed
printf -- '-\t2026-10-01 tabdash-1: open\n-\t2026-10-01 tabdash-2: done\n' > "$P"; hook
gone_ok 'tabdash-2: done' && [ "$(grep -c 'tabdash-2: done' "$AR.md")" = 1 ] && ! grep -q tabdash-2 "$P" &&
  grep -q 'tabdash-1: open' "$P" && grep -q 'tabdash-1: open' <<<"$(run brief < "$P")" || fail "tab after dash (tidy): $(cat "$P" "$AR.md")"
run done tabdash-1 -- fixed >/dev/null && gone_ok 'tabdash-1: open' && [ "$(grep -c 'tabdash-1: open' "$AR.md")" = 1 ] &&
  ! grep -q tabdash-1 "$P" || fail "tab after dash (done): $(cat "$P" "$AR.md")"
# a byte that isn't UTF-8 hides no entry below it; FILE keeps its mode
printf -- '- 2026-10-01 byte-1: bad \xff byte\n- 2026-10-01 byte-2: open\n- 2026-10-01 byte-3: done\n' > "$P"; chmod 600 "$P"; LC_ALL=en_US.UTF-8 hook
gone_ok 'byte-3: done' && ! grep -q 'byte-[12]:' "$AR.md" && [ "$(LC_ALL=C grep -c 'byte-[12]:' "$P")" = 2 ] && [ "$(ls -l "$P" | cut -c1-10)" = -rw------- ] || fail "a bad byte: $(cat "$P" "$AR.md"; ls -l "$P")"
chmod 644 "$P"
# a symlinked FILE stays a link: its target is read (the hook too) and written
printf -- '- 2026-10-01 link-1: open\n- 2026-10-01 link-2: open\n' > "$tmp/target.md"; rm "$P"; ln -s "$tmp/target.md" "$P"; hook
echo '- 2026-10-01 link-3: done' >> "$tmp/target.md"; hook; run add 'link-4: new' >/dev/null; run done link-2 over >/dev/null
[ -L "$P" ] && [ "$(cut -d' ' -f3 "$tmp/target.md" | tr '\n' ' ')" = 'link-1: link-4: ' ] || fail "a symlinked file: $(ls -l "$P"; cat "$tmp/target.md")"
rm "$P"; echo '# Pending' > "$P"
# labels that differ in case are one file on a Mac: the open one keeps its detail
printf -- '- 2026-10-01 CASE-1: open\n- 2026-10-01 case-1: done\n' > "$P"; mkdir -p "$S/pending"; echo Detail. > "$S/pending/CASE-1.md"; hook
gone_ok 'case-1: done' && grep -q 'CASE-1: open' "$P" "$S/pending/CASE-1.history.md" && grep -q Detail "$S/pending/CASE-1.md" || fail "labels that differ in case: $(ls "$S/pending" "$AR")"
# FILE written by someone else while an entry is taken out (here as awk ends): what they wrote stays
printf -- '- 2026-10-01 w-1: done\n- 2026-10-01 w-2: open\n' > "$P"; mkdir -p "$tmp/wr"; aw=$(command -v awk)
printf '#!/bin/sh\n%s "$@"; r=$?\n[ -z "${DROP:-}" ] || [ -f "%s" ] || { : > "%s"; echo "- 2026-10-01 w-3: new" >> "%s"; }\nexit $r\n' "$aw" "$tmp/wrote" "$tmp/wrote" "$P" > "$tmp/wr/awk"; chmod +x "$tmp/wr/awk"
PATH=$tmp/wr:$PATH hook; [ -f "$tmp/wrote" ] && grep -q 'w-3: new' "$P" && grep -q 'w-2: open' "$P" || fail "a write during the swap was lost: $(cat "$P")"
hook; gone_ok 'w-1: done' && [ "$(grep -c '^- ' "$P")" = 2 ] || fail "the entry didn't leave at the next look: $(cat "$P")"
# another matter in an entry's place, its label another one with the same SLUG: the old one is archived
printf -- '- 2026-10-01 pay api: ask ops\n' > "$P"; hook; printf -- '- 2026-10-01 pay-api: buy a cert\n' > "$P"; hook
gone_ok 'pay api: ask ops' && ! grep -q 'buy a cert' "$AR.md" && grep -q 'buy a cert' "$S/pending/pay-api.history.md" || fail "swapped under one SLUG: $(cat "$AR.md")"
# two open entries share a SLUG: the detail and history stay with the one that stays
printf -- '- 2026-10-01 twin: one\n- 2026-10-01 twin: two. Drop after 2026-01-02\n' > "$P"; mkdir -p "$S/pending"; echo Detail. > "$S/pending/twin.md"; hook
gone_ok 'twin: two' && grep -q 'twin: one' "$P" && grep -q Detail "$S/pending/twin.md" && grep -q 'twin: one' "$S/pending/twin.history.md" && [ ! -f "$AR/twin.md" ] ||
  fail "a shared SLUG's files left with one of its entries: $(ls "$S/pending" "$AR")"
run done twin -- x >/dev/null; gone_ok 'twin: one' && grep -q Detail "$AR/twin.md" || fail "the last of a shared SLUG"
# an entry another session takes out while an entry is retired is archived too (an mv that writes FILE right after ours)
printf -- '- 2026-10-01 r-1: done\n- 2026-10-01 r-2: open\n' > "$P"; mkdir -p "$tmp/race"
printf '#!/bin/sh\n/bin/mv "$@"\n[ "$2" != "%s" ] || [ -f "%s" ] || { : > "%s"; sed -i.bak /r-2/d "$2"; rm "$2.bak"; }\n' "$P" "$tmp/raced" "$tmp/raced" > "$tmp/race/mv"; chmod +x "$tmp/race/mv"
PATH=$tmp/race:$PATH hook; [ -f "$tmp/raced" ] && gone_ok 'r-1: done' && gone_ok 'r-2: open' && [ "$(grep -c 'r-1: done' "$AR.md")" = 1 ] || fail "an entry removed meanwhile: $(cat "$AR.md")"
# a write to FILE while update() runs (after reading FILE, before snapshot) is not swallowed into the snapshot: the
# retry sees the diff, archives the removed entry and records the rewording
printf -- '- 2026-10-01 u-1: first\n- 2026-10-01 u-2: open\n' > "$P"; hook
printf -- '- 2026-10-01 u-1: second\n- 2026-10-01 u-2: open\n' > "$P"; mkdir -p "$tmp/urace"
printf '#!/bin/sh\n%s "$@"; r=$?\ncase " $* " in *" cur="*) if [ ! -f "%s" ]; then : > "%s"; printf -- "- 2026-10-01 u-1: third\\n" > "%s"; fi ;; esac\nexit $r\n' "$aw" "$tmp/uraced" "$tmp/uraced" "$P" > "$tmp/urace/awk"; chmod +x "$tmp/urace/awk"
PATH=$tmp/urace:$PATH hook
[ -f "$tmp/uraced" ] && gone_ok 'u-2: open' && grep -q 'u-1: third' "$S/pending/u-1.history.md" || fail "a write during update() was lost: $(cat "$S/pending/u-1.history.md" "$AR.md" 2>&1)"
# an archive that can't be written removes nothing
printf -- '- 2026-10-01 keep-1: DONE\n' > "$P"; mv "$AR" "$AR.was"; : > "$AR"; hook 2>/dev/null
[ "$(cat "$P")" = '- 2026-10-01 keep-1: DONE' ] || fail "removed with no archive"
rc=0; run done keep-1 -- x >/dev/null 2>&1 || rc=$?; [ $rc = 1 ] && grep -q keep-1 "$P" || fail "done with no archive: $rc"
rm "$AR"; mv "$AR.was" "$AR"

# add: no Read of FILE needed; the entry goes after the last one, above a log; a LABEL in use, a long line, none: refused
printf '# Pending\n\n- 2026-10-01 a: one\n  more\n\n## Log\n- old\n' > "$P"
run add 'b: ask ops' >/dev/null
[ "$(cat "$P")" = "$(printf '# Pending\n\n- 2026-10-01 a: one\n  more\n- %s b: ask ops\n\n## Log\n- old' "$(date +%Y-%m-%d)")" ] || fail "add: $(cat "$P")"
cp "$P" "$tmp/add"
for a in 'b: another matter' 'no label here' "c: $(printf 'x%.0s' $(seq 300))" $'c: two\nlines' ''; do
  rc=0; out=$(run add "$a") || rc=$?; [ $rc = 2 ] && cmp -s "$P" "$tmp/add" || fail "add took '$a': $rc $out"; done
[[ $(run add 'b: another matter' || :) == *'b: ask ops'* ]] || fail "a refused add doesn't show the entry it found"
run add --replace 'a: two' >/dev/null
gone_ok 'a: one more' && grep -q 'reason: replaced' "$AR.md" && [ "$(sed -n 3p "$P")" = "- $(date +%Y-%m-%d) a: two" ] || fail "add --replace: $(cat "$P")"
# 200 Cyrillic letters fit under the 298-character limit; 300 Cyrillic letters are refused with a character count
c200=$(printf 'а%.0s' $(seq 200)); c300=$(printf 'а%.0s' $(seq 300))
run add "укр: $c200" >/dev/null && grep -q "укр: $c200" "$P" || fail "add refused 200 Cyrillic letters"
rc=0; out=$(run add "укр2: $c300") || rc=$?; [ $rc = 2 ] && grep -q 'characters, over 298' <<<"$out" || fail "add on 300 Cyrillic letters: $rc $out"
printf '# Pending\n\n## Handoff log\n' > "$P"; run add 'c: first' >/dev/null; [ "$(tail -1 "$P" | cut -c14-)" = 'c: first' ] || fail "add to an empty file: $(cat "$P")"
[ "$(cd "$root" && bash "$here/session-status" --pending-add 'd: via the status command' | cut -d' ' -f1)" = added: ] || fail "session-status --pending-add"

# brief: what waits on the user first, then the newest; cut at 300 characters (not bytes); every entry printed once over its pages
c350=$(printf 'щ%.0s' $(seq 350))
b200=$(printf -- '- 2026-10-01 укр: %s\n' "$c200" | run brief)
[ "$b200" = "- 2026-10-01 укр: $c200" ] || fail "brief cut 200 Cyrillic letters: $b200"
b350=$(printf -- '- 2026-10-01 укр: %s\n' "$c350" | run brief)
iconv -f UTF-8 -t UTF-8 <<<"$b350" >/dev/null && grep -q 'cut at 300 characters' <<<"$b350" &&
  [ "$(head -1 <<<"$b350" | LC_ALL=C awk '{ gsub(/[\200-\277]/, ""); print length($0) }')" = 301 ] || fail "brief cut 350 Cyrillic letters wrongly: $b350"
{ printf '# Pending\n\nRules: here.\n- 2026-10-01 old: on you\n'
  for i in $(seq 1 60); do printf -- '- 2026-10-%02d e%s: %s\n' "$(( i % 28 + 2 ))" "$i" "$(printf 'щ%.0s' $(seq 200))"; done; printf '\n## Log\n- x\n'; } > "$tmp/big"
run brief < "$tmp/big" > "$tmp/b1"; n=$(sed -n 's/.*--brief \([0-9]*\) prints.*/\1/p' "$tmp/b1")
[ "$(sed -n 1,2p "$tmp/b1")" = $'Rules: here.\n- 2026-10-01 old: on you' ] && [[ $(sed -n 3p "$tmp/b1") == '- 2026-10-29 '* ]] && [ "$(wc -c < "$tmp/b1")" -lt 10500 ] || fail "brief: $(head -3 "$tmp/b1")"
iconv -f UTF-8 -t UTF-8 "$tmp/b1" >/dev/null || fail "brief cut a character in two"
while [ -n "$n" ]; do run brief "$n" < "$tmp/big" > "$tmp/b2"; cat "$tmp/b2" >> "$tmp/b1"; n=$(sed -n 's/.*--brief \([0-9]*\) prints.*/\1/p' "$tmp/b2"); done
[ "$(grep -oE '^- [0-9-]+ (e[0-9]+|old):' "$tmp/b1" | sort | uniq -c | awk '$1 == 1' | grep -c .)" = 61 ] || fail "brief's pages lose or repeat an entry"
# entries under a later heading show too (Start prints this in place of the file), a log's don't, whatever is below it;
# a title that starts with a log's word hides nothing
printf '# Log in and history work\n\n- 2026-10-02 a: x\n\n## Waiting on the user\nnote\n- 2026-10-01 b: y\n  z\n\n## Handoff log\n- l1\n### 2026-10\n- l2\n\n## Later\n- 2026-10-03 c: w\n' > "$tmp/sec"
[ "$(run brief < "$tmp/sec")" = "$(printf -- '- [Waiting on the user] 2026-10-01 b: y z\n- [Later] 2026-10-03 c: w\n- 2026-10-02 a: x\n(an entry headed [HEADING] is below a later heading, where swarm pending done, its Drop words and the pane miss it: move it up to the others)\n(3 more lines that are no entry, under "Waiting on the user", "Handoff log": a log or notes in the file)')" ] ||
  fail "brief's later headings: $(run brief < "$tmp/sec")"
for t in Backlog 'Browser history' 'Fix the login dialog' 'Done when ops confirm' 'Resolved? ask the user'; do
  grep -qF -- "- [$t] 2026-10-01 b: y" <<<"$(printf -- '- 2026-10-02 a: x\n\n## %s\n- 2026-10-01 b: y\n' "$t" | run brief)" || fail "brief hides what is under ## $t"; done
for t in Log 'Handoff log' Done: 'Archive (12)' 'Resolved 2026-10'; do
  ! grep -q 'b: y' <<<"$(printf -- '- 2026-10-02 a: x\n\n## %s\n- 2026-10-01 b: y\n' "$t" | run brief)" || fail "brief shows the log under ## $t"; done
[ "$(printf 'free text\n' | run brief)" = 'free text' ] || fail "brief on a text with no entries"

# another registered project's matter: a new entry on the user that starts with its name gets the session a note, once,
# past a leading date and time; own, parent and nested projects, an unregistered name and one not on the user get none
reg=$tmp/.local/state/session-orchestration/coordinators.tsv; mkdir -p "${reg%/*}"
for r in "$(mkroot crypto_trader)" "$(mkroot crypto)" "$root" "$(mkroot plain/nested)" "$(mkroot plain-b)" "$(cd "$tmp" && pwd -P)" "$tmp/gone"; do printf '%s\t%s\t1\n' "$r" "$tmp/cfg"; done > "$reg"
mkdir "$tmp/.claude"; echo '{}' > "$tmp/.claude/coordination.local.json"
note() { hook | jq -er 'select(.hookSpecificOutput.hookEventName == "PostToolUse") | .hookSpecificOutput.additionalContext' || :; }
printf '# Pending\n\n- 2026-10-01 seed: x\n' > "$P"; hook
for e in '2026-12-23 06:35 crypto-trader waits on the user: merge it' '2026-12-23 crypto_trader-fix: on you' '06:35 Crypto Trader: your call' '2026-12-23T06:35Z crypto-trader: the user picks'; do
  echo "- $e" >> "$P"; cp "$P" "$tmp/before"; out=$(note)
  [[ $out == *'belongs to crypto_trader: send it to crypto-trader-coordinator'* ]] && cmp -s "$P" "$tmp/before" || fail "no note for '$e': $out"; done
[ -z "$(note)" ] || fail "the note came twice"
CLAUDE_CODE_SESSION_ID=aaaabbbb-1111 run add 'crypto: the user picks one' >/dev/null
out=$(printf '{"session_id":"ccccdddd-2222","cwd":"%s"}' "$root" | bash "$here/pending" hook); [ -z "$out" ] || fail "another session's hook took the adder's note: $out"
out=$(note)
[[ $out == *'"crypto: the user picks one" belongs to crypto: send it to crypto-coordinator'* ]] || fail "no note after add: $out"
for e in 'plain-a: on you' 'plain-b-c: on you' 'nested-a: on you' "$(basename "$tmp")-a: on you" 'gone-a: on you' 'cryptography: on you' 'ABC-9: on you, crypto-trader' 'crypto-trader-b: waits on ops'; do
  echo "- 2026-12-23 $e" >> "$P"; out=$(note); [ -z "$out" ] || fail "a note for '$e': $out"; done
rm "$reg"

# cpu: CPU, the CPU milliseconds of what this shell ran and waited for: unlike elapsed time, a busy machine barely moves it
cpu() { times > "$tmp/times"; CPU=$(awk 'NR == 2 { gsub(",", "."); for (i = 1; i <= 2; i++) { split($i, a, /[ms]/); s += a[1] * 60 + a[2] } printf "%d", s * 1000 }' "$tmp/times"); }
# a long file: the first look and a one-line change take 5 s of CPU at most (1.6 s on CI's macOS), well inside the hook's timeout (hooks.json)
{ echo '# Pending'; for i in $(seq 1 260); do echo "- 2026-10-01 long-$i: waits on ops"; done; } > "$P"
cpu; c0=$CPU; hook; cpu; c1=$CPU; echo '- 2026-10-01 long-261: x' >> "$P"; hook; cpu
[ -f "$S/pending/long-260.history.md" ] && [ $(( CPU - c0 )) -lt 5000 ] || fail "260 entries took $(( c1 - c0 )) ms of CPU, one more $(( CPU - c1 )) ms"
echo "ok (260 entries: $(( c1 - c0 )) ms of CPU, one more: $(( CPU - c1 )) ms)"
