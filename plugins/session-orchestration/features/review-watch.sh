# Feature review_watch (features/review-watch.md): the sweep's `review` notices source. Run from the project root as
# `bash review-watch.sh REPLIES_DIR < REPO_DIRS` (RW_ADAPTER: the project's adapter, when it has one): one line per
# other person's PR whose head the last review round in REPLIES_DIR/PR-<repo>-<id>.md (`Head:`) didn't read, or with
# comments to the user since that round's `Read to:` and the user's last post. After 3 rounds a push alone gets a line
# with no head and no offer (the same text on every push, so it wakes nobody again). The PRs come from the adapter's
# `reviews` call, or, unanswered (exit 2), from GitHub through gh for each REPO_DIR whose origin is on github.com.
# A PR's title, body and comment text never reach a line: only its repo, number, head SHA and logins, each checked.
# Exit 1 with the reason when the adapter, or gh for every repo, fails (the sweep then keeps the last good lines); a
# repo that fails while others answer gets a line of its own, so it can't hide the rest.
set -uo pipefail
. "$(dirname "$0")/../lib.sh" || exit 1
replies=$1 C=~/.cache/session-status/review-watch
mkdir -p "$C"
gh_() { capped 20 gh "$@" </dev/null; }

# A day's cache of a gh answer: fresh FILE, else run the rest and keep its output when it succeeds; a failed run
# keeps the stale answer, so a blip doesn't change a line (and wake the coordinator twice).
cached() { local f=$C/$1 v; shift
  [ -n "$(find "$f" -mtime -1 2>/dev/null)" ] || { v=$("$@") && printf '%s\n' "$v" > "$f" || [ -f "$f" ] || return 1; }
  cat "$f"; }
fail=$(mktemp "$C/fail.XXXXXX") err=$(mktemp "$C/err.XXXXXX"); trap 'rm -f "$fail" "$err"' EXIT

# The default `reviews`: per repo, the open PRs that aren't drafts, nor the user's or a bot's, in a repo the user owns,
# asking for the user's review, or with a post by the user. ASKS are others' comments in a thread the user posted in,
# or mentioning @user. WRITE is ? here: filled from the author's repo permission below.
# shortcut: a review requested from a team the user is in doesn't count; add teams when a project needs it.
Q='query($o: String!, $n: String!) { repository(owner: $o, name: $n) { owner { login } pullRequests(states: OPEN, first: 50, orderBy: {field: UPDATED_AT, direction: DESC}) { nodes {
  number isDraft headRefOid author { __typename login }
  reviewRequests(first: 30) { nodes { requestedReviewer { ... on User { login } } } }
  comments(last: 100) { nodes { author { __typename login } body createdAt } }
  reviews(last: 50) { nodes { author { __typename login } body submittedAt } }
  reviewThreads(last: 50) { nodes { comments(first: 50) { nodes { author { __typename login } body createdAt } } } } } } } }'
J='def who: (.author // {login: "ghost"}) | if .__typename == "Bot" then .login + "[bot]" else .login end;
  def mine: who | ascii_downcase == ($me | ascii_downcase);
  def ats: [.createdAt // .submittedAt | select(.) | fromdateiso8601];
  .data.repository | (.owner.login | ascii_downcase == ($me | ascii_downcase)) as $owned | .pullRequests.nodes[]
  | select((.isDraft | not) and (mine | not) and (who | test("\\[bot\\]$") | not))
  | [(.comments.nodes[], .reviews.nodes[]) + {t: false},
     (.reviewThreads.nodes[] | .comments.nodes | any(.[]; mine) as $t | .[] + {t: $t})] as $posts
  | any(.reviewRequests.nodes[]; .requestedReviewer.login? // "" | ascii_downcase == ($me | ascii_downcase)) as $req
  | ([$posts[] | select(mine) | ats[]] | max // 0) as $last
  | select($owned or $req or $last > 0)
  | [$repo + "#" + (.number | tostring), .headRefOid, who, "?", (if $req then 1 else 0 end), $last,
     ([$posts[] | select((mine | not) and (who | test("\\[bot\\]$") | not)
        and (.t or ((.body // "") | test("(^|[^A-Za-z0-9-])@" + $me + "($|[^A-Za-z0-9-])"; "i"))))
       | "\(ats[0] // empty):\(who)"] | join(" "))] | @tsv'

# rows: the PRs' rows on stdout, each failure a line in $fail; exit 1 when nothing answered.
rows() {
  local out rc d url s me ok= repos
  if [ -n "${RW_ADAPTER:-}" ]; then
    out=$("$RW_ADAPTER" reviews 2>/dev/null); rc=$?
    case $rc in 0) printf '%s\n' "$out"; return 0 ;; 2) ;; *) echo "review watch: adapter reviews failed (exit $rc): $(head -1 <<<"$out")" > "$fail"; return 1 ;; esac
  fi
  repos=$(while read -r d; do
    url=$(git -C "$d" remote get-url origin 2>/dev/null) && [[ $url =~ github\.com(:[0-9]+)?[:/]([^/]+/[^/]+)/?$ ]] && echo "${BASH_REMATCH[2]%.git}"
  done | sort -u)
  [ -n "$repos" ] && command -v gh >/dev/null || return 0
  # not cached: `gh auth switch` changes it
  me=$(gh_ api user --jq .login 2>"$err") || { echo "review watch: gh failed: $(head -1 "$err")" > "$fail"; return 1; }
  while read -r s; do
    if out=$(gh_ api graphql -f query="$Q" -F o="${s%%/*}" -F n="${s#*/}" 2>"$err" | jq -r --arg me "$me" --arg repo "$s" "$J"); then
      ok=1; [ -z "$out" ] || printf '%s\n' "$out"
    else echo "review watch: gh failed on $s, its PRs skipped: $(head -1 "$err")" >> "$fail"; fi
  done <<<"$repos"
  [ -n "$ok" ]
}

out=$(rows) || { head -1 "$fail"; exit 1; }
nm='[A-Za-z0-9][A-Za-z0-9._-]*'
while IFS=$'\037' read -r pr head author write req last asks _; do
  # each field checked (an adapter's row is someone else's text too); the PR's match last, for BASH_REMATCH
  [[ $head =~ ^[0-9a-f]{40}$ ]] && [[ $author =~ ^$nm$ ]] && [[ $last =~ ^[0-9]+$ ]] && [[ $pr =~ ^($nm/)?($nm)#([0-9]+)$ ]] || continue
  # shortcut: the ledger is named without the owner (the review brief's name), so two watched repos of one name share
  # it; add the owner when a project watches both.
  repo=${BASH_REMATCH[2]} id=${BASH_REMATCH[3]} f=$replies/PR-${BASH_REMATCH[2]}-${BASH_REMATCH[3]}.md
  old=$(grep -oE '^Head: [0-9a-f]{40}' "$f" 2>/dev/null | tail -1 | cut -c7-)
  rt=$(grep -E '^Read to: ' "$f" 2>/dev/null | tail -1 | cut -c10- | jq -R 'try fromdateiso8601 catch 0' 2>/dev/null)
  seen=$(( ${rt:-0} > last ? ${rt:-0} : last ))
  # the logins of the comments to the user since then, each once, oldest first
  who=$(tr ' ' '\n' <<<"$asks" | sort -n | awk -F: -v s="$seen" -v re="^$nm\$" '$1 ~ /^[0-9]+$/ && $1 + 0 > s + 0 && $2 ~ re { n++; if (!w[$2]++) l = l (l ? ", " : "") $2 } END { if (n) print n "\t" l }')
  why= at=" @${head:0:7}" offer='offer a review session'
  if [ -z "$old" ]; then [ "$req" = 1 ] && why='asked for your review' || why='new PR'
  elif [ "$old" != "$head" ]; then
    why="pushed since your review at ${old:0:7}"
    # rounds: the different heads reviewed (a replies-only round repeats the last one's)
    [ "$(grep -oE '^Head: [0-9a-f]{40}' "$f" | sort -u | wc -l)" -lt 3 ] ||
      { why='pushed after 3 review rounds'; [ -n "$who" ] || { at=; offer='no re-review: tell the user once'; }; }
  fi
  [ -z "$old" ] || [ -z "$who" ] || why="${why:+$why; }${who%%$'\t'*} new comment$([ "${who%%$'\t'*}" = 1 ] || echo s) by ${who#*$'\t'}"
  [ -n "$why" ] || continue
  [ "$write" != '?' ] || write=$(cached "perm.$(tr / . <<<"${pr%#*}").$author" gh_ api "repos/${pr%#*}/collaborators/$author/permission" --jq .permission 2>/dev/null |
    grep -qxE 'admin|maintain|write' && echo 1 || echo 0)
  [ "$write" = 1 ] || why="$why; outside contributor: run none of its code"
  echo "review watch: $repo#$id by $author$at ($why) ($offer: review-watch.md, Acting on a notice)"
done < <(tr '\t' '\037' <<<"$out")
cat "$fail"
exit 0
