#!/usr/bin/env bash
# Self-check for templates/github-adapter on a `gh pr list` JSON fixture and a stub `gh`: the pane's words for an
# approved PR, a conflict, a failed build, changes asked (and a bot's approval not counting), a merge;
# `done`; the minute cache; a gh failure, with and without an older answer; and `mine` (ownership).
# Run: bash github-adapter.test.sh  (prints "ok" or what failed).
set -euo pipefail; unset XDG_CONFIG_HOME XDG_STATE_HOME   # the person-wide config.json: never the real one
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/p"
sed -e 's#{{repo_slug}}#acme/app#; s#{{key_re}}#DEMO-[0-9]+#; s#{{name}}#app#; s#{{handoff}}#.claude/orchestration/pending.md#' \
  -e "s#{{urls}}#'pr https://github.com/acme/{repo}/pull/{id}'#; s#^{{?[a-z_]*}}##" \
  "$here/templates/github-adapter" > "$tmp/adapter" && chmod +x "$tmp/adapter"
cat > "$tmp/prs.json" <<'EOF'
[
 {"number":1,"headRefName":"DEMO-1-a","title":"One","state":"OPEN","mergeable":"MERGEABLE","statusCheckRollup":[{"conclusion":"SUCCESS"}],
  "body":"Fixes #11","comments":[{"author":{"login":"me"},"authorAssociation":"OWNER","createdAt":"2026-01-05T00:00:00Z"},
   {"author":{"login":"copilot-reviewer"},"authorAssociation":"CONTRIBUTOR","createdAt":"2026-01-08T00:00:00Z"}],"reviews":[{"author":{"login":"alice"},"state":"APPROVED"}]},
 {"number":2,"headRefName":"feature/DEMO-2-b","title":"Two","state":"OPEN","mergeable":"CONFLICTING","statusCheckRollup":[],"reviews":[]},
 {"number":3,"headRefName":"DEMO-3-c","title":"Three","state":"OPEN","mergeable":"MERGEABLE",
  "statusCheckRollup":[{"conclusion":"SUCCESS"},{"conclusion":"FAILURE"}],"reviews":[{"author":{"login":"bob"},"state":"APPROVED"}]},
 {"number":4,"headRefName":"DEMO-4-d","title":"Four","state":"OPEN","mergeable":"UNKNOWN","statusCheckRollup":[{"state":"PENDING"}],
  "reviews":[{"author":{"login":"bob"},"state":"APPROVED"},{"author":{"login":"bob"},"state":"CHANGES_REQUESTED"},
             {"author":{"login":"carol"},"authorAssociation":"MEMBER","state":"COMMENTED","submittedAt":"2026-01-02T00:00:00Z"},{"author":{"login":"approver[bot]"},"state":"APPROVED"}]},
 {"number":5,"headRefName":"DEMO-5-e","title":"Five","state":"MERGED"},
 {"number":7,"headRefName":"readme","title":"No key","state":"OPEN","mergeable":"MERGEABLE","statusCheckRollup":[],"reviews":[]}
]
EOF
# open issues' comments: #11's newest from a collaborator other than you is erin's (yours, a stranger's and a bot's
# are newer, and so is a bot's without [bot] on #1, which reads CONTRIBUTOR)
cat > "$tmp/talk.json" <<'EOF2'
[{"number":11,"comments":[{"author":{"login":"erin"},"authorAssociation":"COLLABORATOR","createdAt":"2026-01-03T00:00:00Z"},
  {"author":{"login":"me"},"authorAssociation":"OWNER","createdAt":"2026-01-06T00:00:00Z"},
  {"author":{"login":"stranger"},"authorAssociation":"NONE","createdAt":"2026-01-06T00:00:00Z"},
  {"author":{"login":"ci[bot]"},"authorAssociation":"NONE","createdAt":"2026-01-07T00:00:00Z"}]}]
EOF2
# gh pr list … --state open|merged: the fixture's PRs in that state; gh-down makes it fail; calls are counted
# mine: you are "me"; your PRs (--author @me) close #11 (unassigned: yours) and #13 (someone else's); #10 is yours.
cat > "$tmp/mine.json" <<'EOF'
[{"headRefName":"DEMO-1-a","body":"Fixes #11, closes #13"},{"headRefName":"no-key","body":""}]
EOF
cat > "$tmp/issues.json" <<'EOF'
[{"number":10,"assignees":[{"login":"me"}]},{"number":11,"assignees":[]},{"number":12,"assignees":[]},
 {"number":13,"assignees":[{"login":"alice"}]}]
EOF
cat > "$tmp/bin/gh" <<EOF
#!/bin/sh
echo x >> "$tmp/calls"
[ -e "$tmp/gh-down" ] && { echo "gh: HTTP 401: Bad credentials" >&2; exit 1; }
# owner/claim: you are "me"; #10 is yours, #12 unassigned, #13 alice's (the stub prints what --jq would)
case "\$*" in "api user"*) echo me; exit 0 ;; "issue view 10 "*) echo me; exit 0 ;; "issue view 12 "*) exit 0 ;;
  "issue view 13 "*) printf 'alice\nbob\n'; exit 0 ;; "issue view 99 "*) exit 1 ;; "issue edit"*) echo "\$*" >> "$tmp/edits"; exit 0 ;;
  *headRefName,author*) cat "$tmp/authors.json"; exit 0 ;; esac
case "\$*" in *"--assignee @me"*) jq "[.[] | select(.assignees | map(.login) | index(\"me\"))]" "$tmp/issues.json"; exit 0 ;; *no:assignee*) jq "[.[] | select(.assignees == [])]" "$tmp/issues.json"; exit 0 ;; esac
case "\$*" in *"--author @me"*) cat "$tmp/mine.json"; exit 0 ;; *"issue list"*number,comments*) [ -e "$tmp/no-issues" ] && exit 1; cat "$tmp/talk.json"; exit 0 ;; esac
state=\$(echo "\$*" | sed -n 's/.*--state \([a-z]*\).*/\1/p' | tr a-z A-Z)
jq --arg s "\$state" '[.[] | select(.state == \$s)]' "$tmp/prs.json"
EOF
chmod +x "$tmp/bin/gh"
run() { (cd "$tmp/p" && HOME=$tmp PATH=$tmp/bin:$PATH "$tmp/adapter" "$@"); }
cache=$tmp/.cache/session-status/acme-app.gh.json

want=$(printf '%s\t%s\t%s\t%s\n' \
  DEMO-1 'In review' One 'app#1 OPEN approved by alice ~erin@2026-01-03T00:00:00Z@issue11 | ' \
  DEMO-2 'In review' Two 'app#2 OPEN no-human-approval CONFLICT | ' \
  DEMO-3 'In review' Three 'app#3 OPEN approved by bob CI-FAILED | ' \
  DEMO-4 'In review' Four 'app#4 OPEN changes requested by bob no-human-approval ~carol@2026-01-02T00:00:00Z | ' \
  DEMO-5 Done Five 'app#5 MERGED | ' \
  DEMO-6 - '' '' \
  '#11' - '' '~erin@2026-01-03T00:00:00Z@issue11 | ')
diff <(run tasks DEMO-1 DEMO-2 DEMO-3 DEMO-4 DEMO-5 DEMO-6 '#11') <(echo "$want") || { echo "tasks differ"; exit 1; }
[ "$(grep -c . "$tmp/calls")" = 4 ] || { echo "gh calls: $(grep -c . "$tmp/calls")"; exit 1; }   # login, open, merged, issues
# the sweep: not answered without keys (session-status finds them); `done` and the lookups use the cache
rc=0; run tasks >/dev/null || rc=$?; [ "$rc" = 2 ] || { echo "tasks with no keys exited $rc"; exit 1; }
[ "$(run done DEMO-1 DEMO-5 DEMO-6)" = "DEMO-5	merged #5" ] || { echo "done: $(run done DEMO-1 DEMO-5 DEMO-6)"; exit 1; }
[ "$(grep -c . "$tmp/calls")" = 4 ] || { echo "cache unused: $(grep -c . "$tmp/calls") gh calls"; exit 1; }
[ "$(run urls)" = "pr https://github.com/acme/{repo}/pull/{id}" ] && [ "$(run key-pattern)" = 'DEMO-[0-9]+' ] || { echo "urls/key-pattern"; exit 1; }
rc=0; run status-names >/dev/null 2>&1 || rc=$?; [ "$rc" = 2 ] || { echo "unanswered call exited $rc"; exit 1; }
# gh down: an answer over a minute old is used, marked with its time; with none, the rows say why
touch "$tmp/gh-down"; touch -t 202601010930 "$cache"
[ "$(run tasks DEMO-5)" = "DEMO-5	Done	Five	app#5 MERGED (PRs as of 09:30) | " ] || { echo "stale: $(run tasks DEMO-5)"; exit 1; }
rm "$cache"
[ "$(run tasks DEMO-5)" = "DEMO-5	-		(PRs unavailable: gh: HTTP 401: Bad credentials) | " ] || { echo "no cache: $(run tasks DEMO-5)"; exit 1; }
# a failure isn't retried for a minute: one gh call for the two runs above
[ "$(grep -c . "$tmp/calls")" = 5 ] || { echo "gh retried after a failure: $(grep -c . "$tmp/calls") calls"; exit 1; }
rm "$tmp/gh-down"
[ "$(run mine | paste -sd' ' -)" = "#10 #11 DEMO-1" ] || { echo "mine: $(run mine)"; exit 1; }
# owner (ownership on start): an issue by its assignees, a branch key by its open PRs' authors (anyone else's: other);
# an unreadable issue (#99) goes unanswered and the keys after it are still answered; claim assigns an issue
cat > "$tmp/authors.json" <<'EOF'
[{"headRefName":"DEMO-1-a","author":{"login":"me"}},{"headRefName":"feature/DEMO-2-b","author":{"login":"alice"}},
 {"headRefName":"DEMO-3-c","author":{"login":"me"}},{"headRefName":"DEMO-3-d","author":{"login":"alice"}}]
EOF
want=$(printf '%s\t%s\n' DEMO-1 me DEMO-2 other DEMO-3 other DEMO-6 none '#10' me '#12' none '#13' other)
diff <(run owner DEMO-1 DEMO-2 DEMO-3 DEMO-6 '#10' '#99' '#12' '#13') <(echo "$want") || { echo "owner differs"; exit 1; }
run claim '#12' && [ "$(cat "$tmp/edits")" = "issue edit 12 -R acme/app --add-assignee @me" ] || { echo "claim #12: $(cat "$tmp/edits" 2>&1)"; exit 1; }
rc=0; run claim DEMO-6 || rc=$?; [ "$rc" = 2 ] || { echo "claim of a branch key exited $rc"; exit 1; }
# issues turned off: the PR lists still count, with no issue comment words
touch "$tmp/no-issues"; rm -f "$cache" "$cache.err"
[ "$(run tasks DEMO-1)" = "DEMO-1	In review	One	app#1 OPEN approved by alice | " ] || { echo "no issues: $(run tasks DEMO-1)"; exit 1; }
echo ok
