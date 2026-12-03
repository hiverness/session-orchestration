#!/usr/bin/env bash
# Self-check for verify-row.sh and post-approved.sh: rows hashed the way inbox.html hashes them (the same
# JavaScript, run in node), a stub bitbucketdc / forgejo-cli / gh / glab that records its arguments and stdin. Posts
# nothing anywhere.
# Run: bash review-inbox.test.sh  (prints "ok" or the failure).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/rows/findings"; now=$(date -u +%Y-%m-%dT%H:%M:%S.000Z)

# The page's hash, taken from inbox.html itself, so a change there that verify-row.sh doesn't follow fails here.
{ sed -n '/^const HASH_FIELDS/,/^}/p' "$here/inbox.html"
  echo 'const fs = require("fs"); const [id, file] = process.argv.slice(2); const r = JSON.parse(fs.readFileSync(file, "utf8"));'
  echo 'decisionHash(id, r).then(h => fs.writeFileSync(file, JSON.stringify({ ...r, decisionHash: h })));'
} > "$tmp/hash.js"
row() { # $1 doc id, $2 jq patch over an approved row; hashed after the patch unless $3 = raw
  local f=$tmp/rows/findings/$1.json
  jq -n --arg now "$now" '{project: "TEST", repo: "test", pr: 7, file: "src/a.ts", line: 3, lineType: "ADDED", fileType: "TO",
    severity: "nit", draft: "x", status: "approved", final: "Use `??` here — \"\" is valid.\n\nñ ✓", note: "",
    decidedBy: "u_abcdefghijklmnopqrstuv", decidedAt: $now, deciderIsOwner: true}' | jq "$2" > "$f"
  [ "${3:-}" = raw ] || node "$tmp/hash.js" "$1" "$f"
}
row ok1 .
row general '.file = null | .line = null | .final = "General remark"'
row filelevel '.line = null'
row pending '.status = "pending"'
row noted '.note = "why not ?? everywhere"'
row guest '.deciderIsOwner = false'
row posted '.commentId = 99'
row stale '.decidedAt = "2020-01-01T00:00:00.000Z"'
row edited .; jq '.final = "something else"' "$tmp/rows/findings/edited.json" > "$tmp/e" && mv "$tmp/e" "$tmp/rows/findings/edited.json"
row moved .; jq '.line = 4' "$tmp/rows/findings/moved.json" > "$tmp/e" && mv "$tmp/e" "$tmp/rows/findings/moved.json"
row unhashed . raw
row badrepo '.repo = "a b"'
row float . ; jq '.pr = 7.0' "$tmp/rows/findings/float.json" | sed 's/"pr": 7,/"pr": 7.0,/' > "$tmp/e" && mv "$tmp/e" "$tmp/rows/findings/float.json"
grep -q '"pr": 7.0' "$tmp/rows/findings/float.json" || { echo "FAIL test setup: no 7.0"; exit 1; }

v() { bash "$here/verify-row.sh" "$tmp/rows/findings/$1.json" || true; }
check() { [ "$(v "$1")" = "$2" ] || { echo "FAIL verify $1: got '$(v "$1")', want '$2'"; exit 1; }; }
check ok1 verified
check general verified
check pending "rejected: status is pending, not approved"
check noted "rejected: it has a note: a fresh session handles it"
check guest "rejected: not decided by the inbox owner"
check posted "rejected: already posted as comment 99"
check stale "rejected: decision is older than 72h or has no time"
check edited "rejected: changed after the decision (hash mismatch)"
check moved "rejected: changed after the decision (hash mismatch)"
check unhashed "rejected: changed after the decision (hash mismatch)"
check badrepo "rejected: bad project, repo or pr"
check float verified                                                 # a stored 7.0 hashes like the page's 7

# The stub CLI: logs each call's args and body, answers like Bitbucket with an id.
cat > "$tmp/bb" <<EOF
#!/usr/bin/env bash
n=\$(( \$(cat "$tmp/n" 2>/dev/null || echo 0) + 1 )); echo \$n > "$tmp/n"
echo "npm warn exec The following package was not found and will be installed" >&2
[ -f "$tmp/fail" ] && { echo "Error: socket hang up" >&2; exit 1; }
{ printf '%s|' "\$@"; echo; cat; echo; echo ---; } >> "$tmp/calls"
echo "{\"id\": \$((1000 + n)), \"text\": \"...\"}"
EOF
chmod +x "$tmp/bb"
post() { REVIEW_INBOX_HOST=bitbucket BITBUCKETDC=$tmp/bb REVIEW_INBOX_LEDGER=$tmp/ledger AI_DISCLOSURE=$tmp/ai.on bash "$here/post-approved.sh" "$tmp/rows" | sort; }

out=$(post)
grep -qx 'posted ok1 100[0-9]' <<<"$out" || { echo "FAIL post ok1: $out"; exit 1; }
grep -qx 'skipped noted: it has a note: a fresh session handles it' <<<"$out" || { echo "FAIL skip noted: $out"; exit 1; }
[ "$(grep -c '^posted' <<<"$out")" = 4 ] || { echo "FAIL want 3 posted: $out"; exit 1; }
grep -qF 'pr|comment|create|7|--project|TEST|--repo|test|--body-file|-|--path|src/a.ts|--line|3|--line-type|ADDED|--file-type|TO|' "$tmp/calls" || { echo "FAIL inline args"; cat "$tmp/calls"; exit 1; }
grep -qxF 'pr|comment|create|7|--project|TEST|--repo|test|--body-file|-|' "$tmp/calls" || { echo "FAIL general args"; cat "$tmp/calls"; exit 1; }
grep -qxF 'pr|comment|create|7|--project|TEST|--repo|test|--body-file|-|--path|src/a.ts|' "$tmp/calls" || { echo "FAIL file-level args"; cat "$tmp/calls"; exit 1; }
grep -qF 'Use `??` here — "" is valid.' "$tmp/calls" || { echo "FAIL body not exact"; exit 1; }
grep -qi 'approve\|merge' "$tmp/calls" && { echo "FAIL the CLI was asked to approve or merge"; exit 1; }
grep -q 'AI-generated' "$tmp/calls" && { echo "FAIL marker without the switch"; exit 1; }

# A re-run posts nothing twice (the ledger), and the marker comes first once the switch is on.
out2=$(post); [ "$(cat "$tmp/n")" = 4 ] || { echo "FAIL re-run posted again: $out2"; exit 1; }
grep -q 'earlier run' <<<"$out2" || { echo "FAIL re-run: $out2"; exit 1; }
: > "$tmp/ai.on"; rm "$tmp/ledger"; : > "$tmp/calls"
post >/dev/null
[ "$(grep -c '^\[AI-generated\]$' "$tmp/calls")" = 4 ] || { echo "FAIL default marker"; cat "$tmp/calls"; exit 1; }
echo '[by AI]' > "$tmp/ai.on"; rm "$tmp/ledger"; : > "$tmp/calls"
post >/dev/null
[ "$(grep -c '^\[by AI\]$' "$tmp/calls")" = 4 ] || { echo "FAIL custom marker"; cat "$tmp/calls"; exit 1; }

# A CLI that fails (maybe after Bitbucket took the comment) leaves the row ledgered as unknown: no second post.
rm "$tmp/ledger" "$tmp/ai.on"; : > "$tmp/fail"; echo 0 > "$tmp/n"
out=$(post); grep -q '^failed ok1: .*Error: socket hang up' <<<"$out" || { echo "FAIL failure line: $out"; exit 1; }
rm "$tmp/fail"; out=$(post)
[ "$(cat "$tmp/n")" = 4 ] && grep -qx 'posted ok1 unknown (earlier run; mark it in the inbox, or check the PR if unknown)' <<<"$out" || { echo "FAIL retried after failure: $out"; exit 1; }
# A second run while one holds the lock posts nothing.
mkdir "$tmp/ledger.lock"; rm "$tmp/ledger"
REVIEW_INBOX_HOST=bitbucket BITBUCKETDC=$tmp/bb REVIEW_INBOX_LEDGER=$tmp/ledger bash "$here/post-approved.sh" "$tmp/rows" 2>/dev/null && { echo "FAIL ran under a held lock"; exit 1; }
[ "$(cat "$tmp/n")" = 4 ] || { echo "FAIL posted under a held lock"; exit 1; }
# With no REVIEW_INBOX_LEDGER, each account keeps its own ledger, in its CLAUDE_CONFIG_DIR.
rmdir "$tmp/ledger.lock"; mkdir "$tmp/acct"
CLAUDE_CONFIG_DIR=$tmp/acct REVIEW_INBOX_HOST=bitbucket BITBUCKETDC=$tmp/bb AI_DISCLOSURE=$tmp/ai.on bash "$here/post-approved.sh" "$tmp/rows" >/dev/null
grep -q '^ok1	' "$tmp/acct/review-inbox-posted.tsv" || { echo "FAIL ledger not in CLAUDE_CONFIG_DIR"; exit 1; }
# On Forgejo: --repo PROJECT/REPO and no --project; a file-level row is skipped (Forgejo has none).
rm "$tmp/ledger"; : > "$tmp/calls"; echo 0 > "$tmp/n"
out=$(REVIEW_INBOX_HOST=forgejo FORGEJO=$tmp/bb REVIEW_INBOX_LEDGER=$tmp/ledger AI_DISCLOSURE=$tmp/ai.on bash "$here/post-approved.sh" "$tmp/rows" | sort)
grep -qx "skipped filelevel: Forgejo has no file-level comment; put it on the file's first changed line" <<<"$out" || { echo "FAIL forgejo file-level: $out"; exit 1; }
[ "$(grep -c '^posted' <<<"$out")" = 3 ] || { echo "FAIL forgejo want 3 posted: $out"; exit 1; }
grep -qF 'pr|comment|create|7|--repo|TEST/test|--body-file|-|--path|src/a.ts|--line|3|--line-type|ADDED|--file-type|TO|' "$tmp/calls" || { echo "FAIL forgejo inline args"; cat "$tmp/calls"; exit 1; }
grep -qxF 'pr|comment|create|7|--repo|TEST/test|--body-file|-|' "$tmp/calls" || { echo "FAIL forgejo general args"; cat "$tmp/calls"; exit 1; }
grep -q -- '--project' "$tmp/calls" && { echo "FAIL forgejo got --project"; exit 1; }
# The row's prUrl picks the host over the default; another host is skipped, not posted.
rm -rf "$tmp/rows"; mkdir -p "$tmp/rows/findings"; : > "$tmp/calls"; echo 0 > "$tmp/n"
row onfj '.prUrl = "https://forgejo.example.com/TEST/test/pulls/7" | .line = 9 | .lineType = "REMOVED" | del(.fileType)'
row onbb '.prUrl = "https://bitbucket.example.com/projects/TEST/repos/test/pull-requests/7"'
row nohost .
out=$(REVIEW_INBOX_HOST=none FORGEJO=$tmp/bb BITBUCKETDC=$tmp/bb REVIEW_INBOX_LEDGER=$tmp/ledger3 bash "$here/post-approved.sh" "$tmp/rows" | sort)
grep -qx 'skipped nohost: the review inbox posts to github, gitlab, bitbucket or forgejo, not host=none' <<<"$out" &&
  [ "$(grep -c '^posted' <<<"$out")" = 2 ] || { echo "FAIL per-row host: $out"; exit 1; }
grep -qF 'pr|comment|create|7|--repo|TEST/test|--body-file|-|--path|src/a.ts|--line|9|--line-type|REMOVED|--file-type|FROM|' "$tmp/calls" &&
  grep -qF 'pr|comment|create|7|--project|TEST|--repo|test|' "$tmp/calls" || { echo "FAIL per-row host args"; cat "$tmp/calls"; exit 1; }
# No CLI set for the host: skipped with how to set it, nothing fetched or run, nothing ledgered.
: > "$tmp/calls"
out=$(env -u FORGEJO -u BITBUCKETDC REVIEW_INBOX_HOST=none REVIEW_INBOX_LEDGER=$tmp/ledger4 bash "$here/post-approved.sh" "$tmp/rows" | sort)
grep -qx 'skipped onfj: set FORGEJO to your forgejo CLI command (no default)' <<<"$out" &&
  grep -qx 'skipped onbb: set BITBUCKETDC to your bitbucket CLI command (no default)' <<<"$out" &&
  [ ! -s "$tmp/calls" ] && [ ! -s "$tmp/ledger4" ] || { echo "FAIL unset CLI: $out"; exit 1; }

# GitHub (a github.com prUrl, over REVIEW_INBOX_HOST): gh api calls per kind of row, through the GH stub.
rm -rf "$tmp/rows"; mkdir -p "$tmp/rows/findings"; : > "$tmp/calls"; echo 0 > "$tmp/n"
C=0123456789abcdef0123456789abcdef01234567
gh_row() { row "$1" ".prUrl = \"https://github.com/TEST/test/pull/7\" | .commit = \"$C\" | $2"; }
gh_row ghgen '.file = null | .line = null | del(.commit)'
gh_row ghright .
gh_row ghleft '.line = 9 | .lineType = "REMOVED"'
gh_row ghfile '.line = null'
gh_row ghreply '.replyTo = 555'
gh_row ghnocommit 'del(.commit)'
gh_row ghbadcommit '.commit = "abc123"'
gh_row ghbadreply '.replyTo = "555"'
gh_row ghedcommit .; jq '.commit = "f123456789abcdef0123456789abcdef01234567"' "$tmp/rows/findings/ghedcommit.json" > "$tmp/e" && mv "$tmp/e" "$tmp/rows/findings/ghedcommit.json"
gh_row ghedreply '.replyTo = 555'; jq '.replyTo = 556' "$tmp/rows/findings/ghedreply.json" > "$tmp/e" && mv "$tmp/e" "$tmp/rows/findings/ghedreply.json"
# A row decided before commit and replyTo existed: hashed the old way (13 fields), it still verifies.
row oldrow . raw; jq --arg h "$(jq -cj '["oldrow", .project, .repo, .pr, .file, .line, .lineType, .fileType, .status, .final, .note, .decidedBy, .decidedAt, .deciderIsOwner]' "$tmp/rows/findings/oldrow.json" | shasum -a 256 | cut -d' ' -f1)" \
  '.decisionHash = $h' "$tmp/rows/findings/oldrow.json" > "$tmp/e" && mv "$tmp/e" "$tmp/rows/findings/oldrow.json"
check oldrow verified
# The same 13-field hash on a row with a commit: decided on a page published before this change.
cp "$tmp/rows/findings/oldrow.json" "$tmp/oldpage.json"; jq --arg c "$C" '.commit = $c' "$tmp/oldpage.json" > "$tmp/rows/findings/oldpage.json"
jq --arg h "$(jq -cj '["oldpage", .project, .repo, .pr, .file, .line, .lineType, .fileType, .status, .final, .note, .decidedBy, .decidedAt, .deciderIsOwner]' "$tmp/oldpage.json" | shasum -a 256 | cut -d' ' -f1)" \
  '.decisionHash = $h' "$tmp/rows/findings/oldpage.json" > "$tmp/e" && mv "$tmp/e" "$tmp/rows/findings/oldpage.json"
check oldpage "rejected: decided on an older inbox page that doesn't cover commit and replyTo: republish inbox.html, then decide it again"
# A GitHub row whose prUrl isn't its own PR's, a row from another host with the default host github, and a thread
# reply off GitHub: all skipped, never posted.
gh_row ghotherpr '.prUrl = "https://github.com/TEST/test/pull/8"'
row corp '.prUrl = "https://git.corp.example/projects/TEST/repos/test/pull-requests/7"'
row bbreply '.prUrl = "https://bitbucket.example.com/projects/TEST/repos/test/pull-requests/7" | .replyTo = 555'
check ghright verified
check ghbadcommit "rejected: bad commit: not a 40-hex sha"
check ghbadreply "rejected: bad replyTo: not a comment id"
check ghedcommit "rejected: changed after the decision (hash mismatch)"
check ghedreply "rejected: changed after the decision (hash mismatch)"
gpost() { REVIEW_INBOX_HOST=bitbucket REVIEW_INBOX_GH=$tmp/bb BITBUCKETDC=$tmp/bb REVIEW_INBOX_LEDGER=$tmp/ledger5 AI_DISCLOSURE=$tmp/ai.on bash "$here/post-approved.sh" "$tmp/rows" | sort; }
out=$(gpost)
grep -qx 'skipped ghotherpr: a GitHub row needs prUrl https://github.com/TEST/test/pull/7' <<<"$out" &&
  grep -qx 'skipped bbreply: a thread reply (replyTo) posts on GitHub only' <<<"$out" || { echo "FAIL gh prUrl/replyTo guard: $out"; exit 1; }
grep -q '^posted corp ' <<<"$out" || { echo "FAIL corp row with default bitbucket: $out"; exit 1; }
out=$(REVIEW_INBOX_HOST=github REVIEW_INBOX_GH=$tmp/bb REVIEW_INBOX_LEDGER=$tmp/ledger6 bash "$here/post-approved.sh" "$tmp/rows" | sort)
grep -qx 'skipped corp: a GitHub row needs prUrl https://github.com/TEST/test/pull/7' <<<"$out" || { echo "FAIL corp row went to GitHub: $out"; exit 1; }
rm "$tmp/ledger5"; rm "$tmp/rows/findings/corp.json"; : > "$tmp/calls"; echo 0 > "$tmp/n"
out=$(gpost)
for id in ghgen ghright ghleft ghfile ghreply; do grep -qx "posted $id 10[0-9][0-9]" <<<"$out" || { echo "FAIL gh posted $id: $out"; exit 1; }; done
grep -qx "skipped ghnocommit: no commit: a GitHub comment on a file needs the reviewed head's sha" <<<"$out" || { echo "FAIL gh no commit: $out"; exit 1; }
grep -q '^posted oldrow ' <<<"$out" && [ "$(cat "$tmp/n")" = 6 ] || { echo "FAIL gh want 6 calls: $out"; exit 1; }
for want in \
  'api|-X|POST|repos/TEST/test/issues/7/comments|-F|body=@-|' \
  "api|-X|POST|repos/TEST/test/pulls/7/comments|-f|commit_id=$C|-f|path=src/a.ts|-F|line=3|-f|side=RIGHT|-F|body=@-|" \
  "api|-X|POST|repos/TEST/test/pulls/7/comments|-f|commit_id=$C|-f|path=src/a.ts|-F|line=9|-f|side=LEFT|-F|body=@-|" \
  "api|-X|POST|repos/TEST/test/pulls/7/comments|-f|commit_id=$C|-f|path=src/a.ts|-f|subject_type=file|-F|body=@-|" \
  'api|-X|POST|repos/TEST/test/pulls/7/comments/555/replies|-F|body=@-|'; do
  grep -qxF "$want" "$tmp/calls" || { echo "FAIL gh call $want"; cat "$tmp/calls"; exit 1; }
done
grep -q 'ghright	[0-9a-f]*	10[0-9][0-9]$' "$tmp/ledger5" || { echo "FAIL gh id not ledgered"; cat "$tmp/ledger5"; exit 1; }
out=$(gpost); [ "$(cat "$tmp/n")" = 6 ] && grep -q '^posted ghreply .*earlier run' <<<"$out" || { echo "FAIL gh re-run posted again: $out"; exit 1; }

# GitLab (a prUrl with /-/merge_requests/, over REVIEW_INBOX_HOST): glab api notes and discussions on the prUrl's
# host, through a stub that answers the versions read and counts only the posts.
rm -rf "$tmp/rows"; mkdir -p "$tmp/rows/findings"; : > "$tmp/calls"; : > "$tmp/reads"; echo 0 > "$tmp/n"
C2=f123456789abcdef0123456789abcdef01234567 C3=e123456789abcdef0123456789abcdef01234567
cat > "$tmp/gl" <<EOF
#!/usr/bin/env bash
case " \$* " in *' -X POST '*) ;; *)
  { printf '%s|' "\$@"; echo; } >> "$tmp/reads"
  echo '[{"id": 2, "head_commit_sha": "$C2", "base_commit_sha": "b2", "start_commit_sha": "s2"},
    {"id": 1, "head_commit_sha": "$C", "base_commit_sha": "b1", "start_commit_sha": "s1"}]'; exit 0 ;; esac
n=\$(( \$(cat "$tmp/n") + 1 )); echo \$n > "$tmp/n"
{ printf '%s|' "\$@"; echo; jq -c .; } >> "$tmp/calls"
case "\$*" in *discussions*) echo "{\"id\": \"ab12cd\", \"notes\": [{\"id\": \$((2000 + n))}]}" ;; *) echo "{\"id\": \$((2000 + n))}" ;; esac
EOF
chmod +x "$tmp/gl"
gl_row() { row "$1" ".prUrl = \"https://gitlab.example.com/TEST/test/-/merge_requests/7\" | .commit = \"$C\" | $2"; }
gl_row glgen '.file = null | .line = null | del(.commit)'
gl_row glright .
gl_row glleft ".line = 9 | .lineType = \"REMOVED\" | .commit = \"$C2\""
gl_row glctx '.lineType = "CONTEXT"'
gl_row glfile '.line = null'
gl_row glnocommit 'del(.commit)'
gl_row glgone ".commit = \"$C3\""
gl_row glotherpr '.prUrl = "https://gitlab.example.com/TEST/test/-/merge_requests/8"'
gl_row glreply '.replyTo = 555'
row glnourl .
out=$(REVIEW_INBOX_HOST=gitlab REVIEW_INBOX_GLAB=$tmp/gl REVIEW_INBOX_LEDGER=$tmp/ledger7 AI_DISCLOSURE=$tmp/ai.on bash "$here/post-approved.sh" "$tmp/rows" | sort)
for id in glgen glright glleft; do grep -qx "posted $id 20[0-9][0-9]" <<<"$out" || { echo "FAIL gl posted $id: $out"; exit 1; }; done
for want in \
  "glctx: a GitLab comment on an unchanged (CONTEXT) line needs both sides' line numbers; put it on a changed line" \
  "glfile: a GitLab file-level comment isn't posted here; put it on the file's first changed line" \
  "glnocommit: no commit: a GitLab comment on a line needs the reviewed head's sha" \
  "glgone: the MR has no version at commit $C3 (pushed over?): review it again" \
  'glotherpr: a GitLab row needs prUrl https://gitlab.example.com/TEST/test/-/merge_requests/7' \
  'glreply: a thread reply (replyTo) posts on GitHub only' \
  'glnourl: a GitLab row needs prUrl https://HOST/TEST/test/-/merge_requests/7'; do
  grep -qxF "skipped $want" <<<"$out" || { echo "FAIL gl skipped $want: $out"; exit 1; }
done
[ "$(cat "$tmp/n")" = 3 ] || { echo "FAIL gl want 3 posts: $out"; cat "$tmp/calls"; exit 1; }
p='api|--hostname|gitlab.example.com|-X|POST|-H|Content-Type: application/json|--input|-|projects/TEST%2Ftest/merge_requests/7'
grep -qxF "$p/notes|" "$tmp/calls" && [ "$(grep -cxF "$p/discussions|" "$tmp/calls")" = 2 ] || { echo "FAIL gl post args"; cat "$tmp/calls"; exit 1; }
grep -qxF 'api|--hostname|gitlab.example.com|projects/TEST%2Ftest/merge_requests/7/versions?per_page=100|' "$tmp/reads" || { echo "FAIL gl versions read"; cat "$tmp/reads"; exit 1; }
# The bodies as JSON: the final text exact, each line on its reviewed version's shas and side.
fin=$(jq -c .final "$tmp/rows/findings/glright.json")
gj() { grep '^{' "$tmp/calls" | jq -se --argjson fin "$fin" "$1" >/dev/null || { echo "FAIL gl body $2"; cat "$tmp/calls"; exit 1; }; }
gj 'any(.[]; . == {body: $fin})' general
gj "any(.[]; . == {body: \$fin, position: {base_sha: \"b1\", start_sha: \"s1\", head_sha: \"$C\", position_type: \"text\", old_path: \"src/a.ts\", new_path: \"src/a.ts\", new_line: 3}})" added
gj "any(.[]; . == {body: \$fin, position: {base_sha: \"b2\", start_sha: \"s2\", head_sha: \"$C2\", position_type: \"text\", old_path: \"src/a.ts\", new_path: \"src/a.ts\", old_line: 9}})" removed
grep -q '^glright	[0-9a-f]*	20[0-9][0-9]$' "$tmp/ledger7" || { echo "FAIL gl note id not ledgered (a discussion's .id is not it)"; cat "$tmp/ledger7"; exit 1; }
echo ok
