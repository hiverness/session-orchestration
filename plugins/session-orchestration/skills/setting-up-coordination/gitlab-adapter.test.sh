#!/usr/bin/env bash
# Self-check for templates/gitlab-adapter on a GraphQL JSON fixture and a stub `glab`: the pane's words for an
# approved MR, a conflict, a failed pipeline, a bot's approval not counting, a merge; `done`; the minute cache; a glab
# failure, with and without an older answer; a GraphQL error answered with exit 0; `mine` and `owner` (ownership).
# Run: bash gitlab-adapter.test.sh  (prints "ok" or what failed).
set -euo pipefail; unset XDG_CONFIG_HOME XDG_STATE_HOME   # the person-wide config.json: never the real one
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/p"
# a project in a subgroup on a self-hosted server: the REST id is acme%2Ftools%2Fapp, every call names the server
sed -e 's#{{repo_slug}}#acme/tools/app#; s#{{git_host}}#gitlab.example.com#; s#{{key_re}}#DEMO-[0-9]+#; s#{{name}}#app#' \
  -e 's#{{handoff}}#.claude/orchestration/pending.md#' \
  -e "s#{{urls}}#'pr https://gitlab.example.com/acme/tools/{repo}/-/merge_requests/{id}'#; s#^{{?[a-z_]*}}##" \
  "$here/templates/gitlab-adapter" > "$tmp/adapter" && chmod +x "$tmp/adapter"
cat > "$tmp/gql.json" <<'EOF'
{"data":{"project":{
 "open":{"nodes":[
  {"iid":"1","title":"One","state":"opened","sourceBranch":"DEMO-1-a","conflicts":false,
   "approvedBy":{"nodes":[{"username":"alice","bot":false}]},"headPipeline":{"status":"SUCCESS"}},
  {"iid":"2","title":"Two","state":"opened","sourceBranch":"feature/DEMO-2-b","conflicts":true,"approvedBy":{"nodes":[]},"headPipeline":null},
  {"iid":"3","title":"Three","state":"opened","sourceBranch":"DEMO-3-c","conflicts":false,
   "approvedBy":{"nodes":[{"username":"bob","bot":false}]},"headPipeline":{"status":"FAILED"}},
  {"iid":"4","title":"Four","state":"opened","sourceBranch":"DEMO-4-d","conflicts":false,
   "approvedBy":{"nodes":[{"username":"approver-bot","bot":true}]},"headPipeline":{"status":"RUNNING"}},
  {"iid":"7","title":"No key","state":"opened","sourceBranch":"readme","conflicts":false,"approvedBy":{"nodes":[]},"headPipeline":null}]},
 "merged":{"nodes":[{"iid":"5","title":"Five","state":"merged","sourceBranch":"DEMO-5-e"}]}}}}
EOF
# mine: your open MRs (scope=created_by_me); owner: the open MRs' authors, you are "me"
cat > "$tmp/mine.json" <<'EOF'
[{"source_branch":"DEMO-1-a"},{"source_branch":"no-key"},{"source_branch":"feature/DEMO-2-b"}]
EOF
cat > "$tmp/authors.json" <<'EOF'
[{"source_branch":"DEMO-1-a","author":{"username":"me"}},{"source_branch":"feature/DEMO-2-b","author":{"username":"alice"}},
 {"source_branch":"DEMO-3-c","author":{"username":"me"}},{"source_branch":"DEMO-3-d","author":{"username":"alice"}}]
EOF
# glab api …: answers only the calls the adapter should make (anything else fails); glab-down makes every call fail;
# gql-error / gql-null answer the query with exit 0 and an error or no project, as GitLab does; calls are counted
cat > "$tmp/bin/glab" <<EOF
#!/bin/sh
echo x >> "$tmp/calls"
[ -e "$tmp/glab-down" ] && { echo "glab: 401 Unauthorized" >&2; exit 1; }
case "\$*" in
  "api graphql --hostname gitlab.example.com -f query="*"-f p=acme/tools/app")
    if [ -e "$tmp/gql-error" ]; then echo '{"errors":[{"message":"Field must have selections"}]}'
    elif [ -e "$tmp/gql-null" ]; then echo '{"data":{"project":null}}'
    else cat "$tmp/gql.json"; fi ;;
  "api --hostname gitlab.example.com user") echo '{"username":"me"}' ;;
  "api --hostname gitlab.example.com projects/acme%2Ftools%2Fapp/merge_requests?state=opened&scope=created_by_me&per_page=100") cat "$tmp/mine.json" ;;
  "api --hostname gitlab.example.com projects/acme%2Ftools%2Fapp/merge_requests?state=opened&per_page=100") cat "$tmp/authors.json" ;;
  *) echo "unexpected glab call: \$*" >&2; exit 1 ;;
esac
EOF
chmod +x "$tmp/bin/glab"
run() { (cd "$tmp/p" && HOME=$tmp PATH=$tmp/bin:$PATH "$tmp/adapter" "$@"); }
calls() { grep -c . "$tmp/calls"; }
cache=$tmp/.cache/session-status/gitlab.example.com-acme-tools-app.glab.json

want=$(printf '%s\t%s\t%s\t%s\n' \
  DEMO-1 'In review' One 'app#1 OPEN approved by alice | ' \
  DEMO-2 'In review' Two 'app#2 OPEN no-human-approval CONFLICT | ' \
  DEMO-3 'In review' Three 'app#3 OPEN approved by bob CI-FAILED | ' \
  DEMO-4 'In review' Four 'app#4 OPEN no-human-approval | ' \
  DEMO-5 Done Five 'app#5 MERGED | ' \
  DEMO-6 - '' '')
diff <(run tasks DEMO-1 DEMO-2 DEMO-3 DEMO-4 DEMO-5 DEMO-6) <(echo "$want") || { echo "tasks differ"; exit 1; }
[ "$(calls)" = 1 ] || { echo "glab calls: $(calls)"; exit 1; }   # one query: open and merged
# the sweep: not answered without keys (session-status finds them); `done` and the lookups use the cache
rc=0; run tasks >/dev/null || rc=$?; [ "$rc" = 2 ] || { echo "tasks with no keys exited $rc"; exit 1; }
[ "$(run done DEMO-1 DEMO-5 DEMO-6)" = "DEMO-5	merged #5" ] || { echo "done: $(run done DEMO-1 DEMO-5 DEMO-6)"; exit 1; }
[ "$(calls)" = 1 ] || { echo "cache unused: $(calls) glab calls"; exit 1; }
[ "$(run urls)" = "pr https://gitlab.example.com/acme/tools/{repo}/-/merge_requests/{id}" ] && [ "$(run key-pattern)" = 'DEMO-[0-9]+' ] ||
  { echo "urls/key-pattern"; exit 1; }
rc=0; run status-names >/dev/null 2>&1 || rc=$?; [ "$rc" = 2 ] || { echo "unanswered call exited $rc"; exit 1; }
# glab down: an answer over a minute old is used, marked with its time; with none, the rows say why
touch "$tmp/glab-down"; touch -t 202601010930 "$cache"
[ "$(run tasks DEMO-5)" = "DEMO-5	Done	Five	app#5 MERGED (PRs as of 09:30) | " ] || { echo "stale: $(run tasks DEMO-5)"; exit 1; }
rm "$cache"
[ "$(run tasks DEMO-5)" = "DEMO-5	-		(PRs unavailable: glab: 401 Unauthorized) | " ] || { echo "no cache: $(run tasks DEMO-5)"; exit 1; }
# a failure isn't retried for a minute: one glab call for the two runs above
[ "$(calls)" = 2 ] || { echo "glab retried after a failure: $(calls) calls"; exit 1; }
rm "$tmp/glab-down"
# a GraphQL error or an unreadable project (exit 0 from glab) is a failure too: nothing cached, the rows say why
rm -f "$cache.err"; touch "$tmp/gql-error"
r=$(run tasks DEMO-5); [[ $r == "DEMO-5	-		(PRs unavailable: "*"Field must have selections) | " ]] && [ ! -e "$cache" ] ||
  { echo "graphql error: $r"; exit 1; }
rm -f "$cache.err" "$tmp/gql-error"; touch "$tmp/gql-null"
r=$(run tasks DEMO-5); [[ $r == *"(PRs unavailable: "*"project acme/tools/app not found"* ]] && [ ! -e "$cache" ] ||
  { echo "null project: $r"; exit 1; }
rm -f "$cache.err" "$tmp/gql-null"
[ "$(run mine | paste -sd' ' -)" = "DEMO-1 DEMO-2" ] || { echo "mine: $(run mine 2>&1)"; exit 1; }
# owner (ownership on start): a branch key by its open MRs' authors (anyone else's: other); an issue key unanswered
want=$(printf '%s\t%s\n' DEMO-1 me DEMO-2 other DEMO-3 other DEMO-6 none)
diff <(run owner DEMO-1 DEMO-2 '#10' DEMO-3 DEMO-6) <(echo "$want") || { echo "owner differs"; exit 1; }
rc=0; run claim '#12' || rc=$?; [ "$rc" = 2 ] || { echo "claim exited $rc"; exit 1; }
echo ok
