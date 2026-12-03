#!/usr/bin/env bash
# Post the review-inbox rows the user approved, each exactly as its final text. Comments only: it never
# approves, merges or changes a PR.
# Usage: bash post-approved.sh <dir>   (an ArtifactData out_dir; reads <dir>/findings/*.json, or <dir>/*.json)
# Per row: verify-row.sh must print "verified", else it's skipped with the reason. Then
#   bitbucketdc pr comment create <pr> --project --repo --body-file -  (+ --path/--line/--line-type/--file-type
#   when file and line are set; --path alone for a file-level one), or on Forgejo
#   forgejo-cli pr comment create <pr> --repo <project>/<repo> --body-file -  (same line flags; Forgejo has no
#   file-level comment, so such a row is skipped), or on GitHub (<project> is the owner)
#   gh api -X POST repos/<project>/<repo>/issues/<pr>/comments -F body=@-  (general), or .../pulls/<pr>/comments
#   with -f commit_id=<commit> -f path=<file> and -F line=<line> -f side=RIGHT|LEFT (LEFT for lineType REMOVED),
#   or -f subject_type=file for a file-level one (both need the row's commit), or
#   .../pulls/<pr>/comments/<replyTo>/replies (a reply in an inline thread), or on GitLab (<project> is the group)
#   glab api --hostname <prUrl's host> -X POST -H 'Content-Type: application/json' --input - \
#     projects/<project>%2F<repo>/merge_requests/<pr>/notes  (general; stdin {"body": …}), or .../discussions with a
#   text position on the MR version whose head is the row's commit (required; read from .../versions first):
#   new_path/new_line, or old_line for lineType REMOVED. A file-level or a CONTEXT row is skipped (an unchanged line
#   needs both sides' numbers, a row has one),
# with the AI disclosure marker first when ~/.claude/ai-disclosure.on exists (its text, or "[AI-generated]").
# Output, one line per row: "posted <docId> <commentId>", "skipped <docId>: <reason>" or "failed <docId>: <error>".
# Mark each posted row in the inbox afterwards (review-inbox.md). Until then the ledger stops a re-run from
# posting it twice.
# The host is the row's: its prUrl is on github.com, has /-/merge_requests/ or names forgejo, bitbucket or gitlab, else
# REVIEW_INBOX_HOST, else the project's config host. A GitHub row posts only when its prUrl is exactly
# https://github.com/<project>/<repo>/pull/<pr> (the hashed fields), so a row from another host never lands on a
# same-named public GitHub repo; a GitLab row only when it is exactly https://<host>/<project>/<repo>/-/merge_requests/<pr>.
# ponytail: a GitLab row's host isn't hashed (the project's GitLab host is in its adapter, not its config), so a prUrl
# edited to another GitLab host glab is signed in to would post there; glab sends no token to a host it doesn't know.
# Env: REVIEW_INBOX_HOST (github | bitbucket | forgejo | gitlab; default the project's config host, from the cwd),
# BITBUCKETDC / FORGEJO (the CLI command, required for that host's rows: no default, so nothing is fetched and run
# unasked), REVIEW_INBOX_GH (default gh, a local binary), REVIEW_INBOX_GLAB (default glab, a local binary),
# REVIEW_INBOX_LEDGER
# (default review-inbox-posted.tsv in the account's ${CLAUDE_CONFIG_DIR:-~/.claude}: row ids are unique only
# within one account's inbox), AI_DISCLOSURE (default ~/.claude/ai-disclosure.on).
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
dir=${1:-}; [ -d "$dir" ] || { echo "usage: post-approved.sh <dir>" >&2; exit 2; }
[ -d "$dir/findings" ] && dir=$dir/findings
dhost=${REVIEW_INBOX_HOST:-$(. "$here/../../../lib.sh" && config host 2>/dev/null)}
read -ra bbcli <<<"${BITBUCKETDC:-}"
read -ra fjcli <<<"${FORGEJO:-}"
read -ra ghcli <<<"${REVIEW_INBOX_GH:-gh}"
read -ra glcli <<<"${REVIEW_INBOX_GLAB:-glab}"
ledger=${REVIEW_INBOX_LEDGER:-${CLAUDE_CONFIG_DIR:-$HOME/.claude}/review-inbox-posted.tsv}
switch=${AI_DISCLOSURE:-$HOME/.claude/ai-disclosure.on}
touch "$ledger"
# One run at a time: two posting sessions would both pass the ledger check before either writes it.
mkdir "$ledger.lock" 2>/dev/null || { echo "another post-approved.sh run holds $ledger.lock (remove it if none runs)" >&2; exit 3; }
trap 'rmdir "$ledger.lock"' EXIT
err=$(mktemp); trap 'rmdir "$ledger.lock"; rm -f "$err"' EXIT
shopt -s nullglob
for f in "$dir"/*.json; do
  id=$(basename "$f" .json)
  # Keyed on the row alone: a row posted once is never posted again, whatever was decided since.
  if prev=$(awk -F'\t' -v id="$id" '$1 == id { print $3; exit }' "$ledger") && [ -n "$prev" ]; then
    echo "posted $id $prev (earlier run; mark it in the inbox, or check the PR if unknown)"; continue
  fi
  v=$(bash "$here/verify-row.sh" "$f") || { echo "skipped $id: ${v#rejected: }"; continue; }
  body=$(jq -r .final "$f")
  if [ -f "$switch" ]; then
    marker=$(head -c 200 "$switch" | tr -d '\n'); marker=${marker:-[AI-generated]}
    case "$body" in *"$marker"*) ;; *) body="$marker"$'\n\n'"$body" ;; esac
  fi
  url=$(jq -r '.prUrl // ""' "$f")
  case $url in
    https://github.com/*) host=github ;; */-/merge_requests/*) host=gitlab ;; *forgejo*) host=forgejo ;;
    *bitbucket*) host=bitbucket ;; *gitlab*) host=gitlab ;; *) host=$dhost ;;
  esac
  want=$(jq -r '"https://github.com/" + .project + "/" + .repo + "/pull/" + (.pr | floor | tostring)' "$f")
  [ "$host" != github ] || [ "$url" = "$want" ] || { echo "skipped $id: a GitHub row needs prUrl $want"; continue; }
  if [ "$host" = gitlab ]; then
    glh=$(sed -nE 's#^https://([A-Za-z0-9][A-Za-z0-9.-]*(:[0-9]+)?)/.*#\1#p' <<<"$url")
    want=$(jq -r --arg h "${glh:-HOST}" '"https://" + $h + "/" + .project + "/" + .repo + "/-/merge_requests/" + (.pr | floor | tostring)' "$f")
    [ -n "$glh" ] && [ "$url" = "$want" ] || { echo "skipped $id: a GitLab row needs prUrl $want"; continue; }
  fi
  [ "$host" = github ] || jq -e '.replyTo == null' "$f" >/dev/null || { echo "skipped $id: a thread reply (replyTo) posts on GitHub only"; continue; }
  case $host in
    bitbucket) var=BITBUCKETDC n=${#bbcli[@]} ;; forgejo) var=FORGEJO n=${#fjcli[@]} ;; github) var=REVIEW_INBOX_GH n=${#ghcli[@]} ;;
    gitlab) var=REVIEW_INBOX_GLAB n=${#glcli[@]} ;;
    *) echo "skipped $id: the review inbox posts to github, gitlab, bitbucket or forgejo, not host=${host:-(none)}"; continue ;;
  esac
  [ "$n" -gt 0 ] || { echo "skipped $id: set $var to your $host CLI command (no default)"; continue; }
  case $host in forgejo) cli=("${fjcli[@]}") ;; github) cli=("${ghcli[@]}") ;; gitlab) cli=("${glcli[@]}") ;; *) cli=("${bbcli[@]}") ;; esac
  file=$(jq -r '.file // ""' "$f"); line=$(jq -r '.line // "" | if type == "number" then floor else . end' "$f")
  send=$body cidq='.id // empty'
  if [ "$host" = gitlab ]; then
    mr=projects/$(jq -r '(.project + "/" + .repo | @uri) + "/merge_requests/" + (.pr | floor | tostring)' "$f")
    lt=$(jq -r '.lineType // "ADDED"' "$f") commit=$(jq -r '.commit // ""' "$f")
    args=(api --hostname "$glh" -X POST -H 'Content-Type: application/json' --input -)
    if [ -z "$file" ]; then args+=("$mr/notes"); send=$(jq -n --arg b "$body" '{body: $b}')
    elif [ -z "$line" ]; then echo "skipped $id: a GitLab file-level comment isn't posted here; put it on the file's first changed line"; continue
    elif [ "$lt" = CONTEXT ]; then echo "skipped $id: a GitLab comment on an unchanged (CONTEXT) line needs both sides' line numbers; put it on a changed line"; continue
    elif ! [[ $line =~ ^[0-9]+$ ]]; then echo "skipped $id: bad line: not a number"; continue
    elif [ -z "$commit" ]; then echo "skipped $id: no commit: a GitLab comment on a line needs the reviewed head's sha"; continue
    else
      # The reviewed version's shas, so the line lands where it was reviewed (outdated if the MR moved since).
      vers=$("${cli[@]}" api --hostname "$glh" "$mr/versions?per_page=100" </dev/null 2>"$err") ||
        { echo "skipped $id: couldn't read the MR's versions, nothing posted: $(tail -n 3 "$err" | tr '\n' ' ')"; continue; }
      pos=$(jq -c --arg c "$commit" 'first(.[]? | select(.head_commit_sha == $c)) | {base_sha: .base_commit_sha, start_sha: .start_commit_sha, head_sha: .head_commit_sha}' <<<"$vers" 2>/dev/null)
      [ -n "$pos" ] || { echo "skipped $id: the MR has no version at commit $commit (pushed over?): review it again"; continue; }
      args+=("$mr/discussions") cidq='.notes[0].id // empty'
      send=$(jq -n --arg b "$body" --argjson p "$pos" --arg f "$file" --argjson l "$line" --arg t "$lt" \
        '{body: $b, position: ($p + {position_type: "text", old_path: $f, new_path: $f} + (if $t == "REMOVED" then {old_line: $l} else {new_line: $l} end))}')
    fi
  elif [ "$host" = github ]; then
    repo=$(jq -r '"repos/" + .project + "/" + .repo' "$f"); num=$(jq -r '.pr | floor' "$f")
    commit=$(jq -r '.commit // ""' "$f"); reply=$(jq -r '.replyTo // "" | if type == "number" then floor else . end' "$f")
    if [ -n "$reply" ]; then args=(api -X POST "$repo/pulls/$num/comments/$reply/replies")
    elif [ -z "$file" ]; then args=(api -X POST "$repo/issues/$num/comments")
    elif [ -z "$commit" ]; then echo "skipped $id: no commit: a GitHub comment on a file needs the reviewed head's sha"; continue
    else
      args=(api -X POST "$repo/pulls/$num/comments" -f "commit_id=$commit" -f "path=$file")
      if [ -n "$line" ]; then
        args+=(-F "line=$line" -f "side=$(jq -r 'if .lineType == "REMOVED" then "LEFT" else "RIGHT" end' "$f")")
      else args+=(-f subject_type=file); fi
    fi
    args+=(-F body=@-)
  elif [ "$host" = forgejo ]; then
    [ -z "$file" ] || [ -n "$line" ] ||
      { echo "skipped $id: Forgejo has no file-level comment; put it on the file's first changed line"; continue; }
    args=(pr comment create "$(jq -r '.pr | floor' "$f")" --repo "$(jq -r '.project + "/" + .repo' "$f")" --body-file -)
  else
    args=(pr comment create "$(jq -r '.pr | floor' "$f")" --project "$(jq -r .project "$f")" --repo "$(jq -r .repo "$f")" --body-file -)
  fi
  if [ "$host" != github ] && [ "$host" != gitlab ] && [ -n "$file" ]; then
    args+=(--path "$file")
    [ -n "$line" ] && args+=(--line "$line" --line-type "$(jq -r '.lineType // "ADDED"' "$f")" --file-type "$(jq -r '.fileType // (if .lineType == "REMOVED" then "FROM" else "TO" end)' "$f")")
  fi
  # Ledgered before the outcome is known: a CLI that fails after the host took the comment must not lead to a
  # second post. A failure leaves it "unknown"; to retry, check the PR has no such comment and delete its line.
  printf '%s\t%s\t%s\n' "$id" "$(jq -r .decisionHash "$f")" unknown >> "$ledger"
  if ! out=$(printf '%s' "$send" | "${cli[@]}" "${args[@]}" 2>"$err"); then echo "failed $id: $(tail -n 3 "$err" | tr '\n' ' ')"; continue; fi
  cid=$(jq -r "$cidq" <<<"$out" 2>/dev/null)
  [ -n "$cid" ] || { echo "failed $id: no comment id in the CLI's answer, check the PR: $(head -c 200 <<<"$out")"; continue; }
  awk -F'\t' -v OFS='\t' -v id="$id" -v cid="$cid" '$1 == id { $3 = cid } 1' "$ledger" > "$ledger.tmp" && mv "$ledger.tmp" "$ledger"
  echo "posted $id $cid"
done
