#!/usr/bin/env bash
# PreToolUse on Bash: a PR or Jira comment post (bitbucketdc-cli pr comment create|reply|update, forgejo-cli pr
# comment create|update, jiradc-cli issue comment create|update), a PR review (forgejo-cli pr review), a PR merge
# (bitbucketdc-cli or forgejo-cli pr merge) and their GitHub twins (gh pr merge|comment|review, gh issue comment), and
# gh pr|issue create (its Action: "create pr|issue on OWNER/REPO from BODYFILE (sha256 SHA) <its other flags, word for
# word>", --title required, --fill/--template/--editor/--web denied; forgejo-cli pr create the same, its body file
# --description-file; bitbucketdc-cli pr create, whose flags aren't read, can't be relayed: asked, when attended; a
# pr create passes when approvals.pr_create is
# true, and an apply session's gh pr|issue create on the plugin's own repo when feedback.send is auto, its flags are
# on the allow-list and feedback scrub finds nothing in them and its body file; a hit or another flag is denied; an
# apply session's gh pr create there whose body doesn't close each of its cases' issues, or with no case sent to an
# issue, asks however it's configured), run only on a relayed approval that names it: a coordinator's "APPROVAL relayed from the user" block, received by this session, whose quote
# verify-approval.sh verifies and whose Action line names the target (REPO#ID for a PR, the issue key for Jira),
# plus the body file's sha256 for a post (and, for a gh review, its kind), or "merge"/"approve" (and no sha256) for a
# merge or a bodiless approval. A forgejo-cli REPO is its --repo OWNER/REPO. A gh REPO is OWNER/REPO (HOST/OWNER/REPO off github.com), from -R/--repo or the PR's
# URL (never guessed from a remote: gh picks its base repo by rules of its own). A relay whose Action names no tracker key (a project with
# session-name keys) is verified with REPO's last part #ID as the key; a merge's Action may instead end "(<this session's name>)",
# verified with that name (approving the task covers its landing), or "(<this session's name>, approved under KEY)",
# verified with KEY (a yes under another task's key that started this session with its landing); a keyless create
# (no #ID) is verified with this session's task key, then its name, as context-watch.sh's relay check does. Then: allow, once per relay
# (~/.cache/session-status/approved/; a gh merge again while its PR stays open with no auto-merge).
# A merge takes no --admin and no text or author of its own (-t, -b, -F, -A): "merge X" names none. A post isn't run
# after a command that waits (gh run watch, --watch, tail -f). gh pr edit and gh pr revert pass on approvals.pr_create
# outside an apply session, else they can't be relayed: asked, when attended; so is gh pr close --comment, always.
# (hand_command's card shows the whole command, so --read takes those merge options and a closing comment.)
# gh pr merge --disable-auto passes: it only takes a landing back. The command must be that one CLI call alone (a gh one: beside
# read-only gh calls only, see ghro below). gh stack view|push|sync|rebase and other branch moves pass; gh stack
# submit|link (they open PRs) pass on approvals.pr_create outside an apply session; any other gh stack verb (merge,
# unstack, alias …) can't be relayed: asked, when attended; nor can a gh release or gh workflow verb that isn't a known
# read, or gh run rerun. Anything else on
# those commands: deny, with the exact action to report. A GitHub inline PR comment, gh api -X POST
# repos/OWNER/REPO/pulls/N/comments, is gated like a post: its body only as -F body=@ABSOLUTE_PATH, its other fields
# (path, line, side, commit_id, start_line, start_side) plain literals, sides RIGHT only, and its Action names "inline
# comment", OWNER/REPO#N, "at PATH:LINE" (PATH:START-LINE for a range), the commit and the body's sha256. Any other `gh api` call with a write method or fields, a
# `forgejo-cli raw` call with a write method, or gh reached through a variable or $(…), is denied (asked, when
# attended): it can't be named as an action.
# A missing or unverified approval asks instead (the
# normal permission dialog, same text) in an interactive session: CLAUDE_CODE_SESSION_ATTENDED=1, set in every
# hook's env. A `--bg` session gets 0 even while `claude attach`ed (tested on 2.1.296: the binary forces 0 for
# CLAUDE_CODE_SESSION_KIND=bg), so it is denied; unset or any other value is denied too. Wherever this says "asked,
# when attended", a session the coordinator app hosts is asked too (app(), below): the app's canUseTool holds the ask
# until the user's click (interfaces/app.md); one that only needs a plainer form (plainer(), below), or that is chained
# with others, is denied there with its reason, for the session to rewrite. Fails closed: any error
# here exits 2, which blocks (hooks.json also sets onFailure: block, for a timeout). Every other command exits 0 at once, with no decision,
# and so does every command outside coordinated work (coordinated(), below).
# A denial of a gated post, merge or create also carries worker.md's Posting and merging, once per context (posting_rules()).
# gh counts as a call where a command starts. gh itself must be named plainly (not through a variable, $(…), an alias
# or xargs), and a gated call's target, its verb and a gh api call hold no variable, or it is denied (asked, when
# attended); a read-only call may take a variable as an argument (gh pr view $n), but $(…) in gh's words always asks
# (denied unattended). A post or merge it can't find as a call (inside bash -c, a heredoc a shell reads) is
# denied too: post from a file. A command that only mentions one (a grep pattern, a commit message, a prompt, a
# heredoc cat writes to a file or session-status --inbox-add stores) passes when every command in it is on an allowlist of ones that never run their text
# (SAFE), or as a quoted argument when the command is only those, this plugin's own scripts and plain assignments (inert(), below); read-only calls (gh pr view, gh api GET, an inline graphql query) pass too. A gated call may share its
# command with read-only gh calls (gh pr view|checks, gh run view|watch, …, gh by name right after the subcommand), in
# $(…) or a loop too: a landing's status poll. A read-only gh call in $(…) passes alone too as echo's argument,
# on a line of plain echo calls (echo "#$n $(gh pr view $n …)", in a for loop too). A read-only call that could still
# run code is denied (asked, when attended): --web, gh browse, gh config set, a variable set in its command, an
# integer or -v test on its $(…), its output piped into anything but a filter (jq, grep, head, …), and a git -c or
# --config-env beside it (an alias or pager that runs gh).
# ponytail: a text check, not a sandbox: a file one call writes (a script, a git hook) can run its text in a later
# call this hook never links to it. Gate at execution (a wrapper for gh and the CLIs on PATH) if that matters.
# ponytail: gh subcommands outside pr/issue/api/stack/release/workflow and run rerun (repo, secret, run cancel|delete)
# aren't gated; add them when a project reserves them. A gh built by an expansion ($(…), ${x}, a glob g[h]) isn't seen.
# A Teams or mail send under the user's name (msgraph message send|update, mail send|reply|forward) is gated like a
# post: the action names the body file's sha256 and everything else the call sends (chat or message id, recipients,
# mentions, subject, --format, a Teams attachment's absolute path and sha256, …) word for word. A --draft or --dry-run sends nothing and passes. What can't be named by a
# sha256 is denied (asked, when attended): mail attachments, mail draft|scheduled send, mail rule create|update (a
# rule can forward), calendar create|update|cancel|respond (they mail the attendees), file grant (mails an invite),
# msgraph raw with a write method, and msgraph through a variable or $(…).
# shortcut: the CLI is known by the names msgraph and msgraph-cli; a wrapper under another name (msgraph.cli in the
# config, node …/dist/index.js) isn't gated. Read the config's cli name here if a project uses one.
# TODO: GitLab. glab mr merge|note|approve and glab issue note pass ungated; gate them like gh (glab has no body-file
# flag: -m "$(cat /abs/file)").
# A link message to another person's coordinator (session-status --link send), and a renew of such a link, run only on
# the user's Yes in this session's own pane naming it (below, before coordinated()).
# The user's own mail (features/mail.py) takes no approval from here: its helper and locked files are denied, and in an
# app session the request asks first (below, before coordinated || pass).
# The other gated way to post: skills/orchestrating-sessions/review-inbox/post-approved.sh, whose CLI call this hook
# doesn't see. It posts only review-inbox rows the user approved on the page, each checked by verify-row.sh.
# --read (hand_command, before it stores a command): prints what this hook makes of it for a card whose one click on Run
# approves it, as {"refuse": REASON} or {"files": [{"path", "sha256"}]}, those whose text it sends; nothing when it isn't
# gated and sends none. The app's verdict, with no session behind it: no relay is read or used, nothing is written.
reading=; [ "${1:-}" != --read ] || { reading=1 CLAUDE_CODE_SESSION_ATTENDED=; }
input=$(cat)
# (The raw JSON: a newline before gh is the two characters \n.)
pre='git[^A-Za-z0-9_].*push|--land|--link|bitbucketdc-cli|forgejo-cli|jiradc-cli|msgraph|\$[^[:space:]]*[[:space:]]+(message|mail|calendar|file)[[:space:]]|(^|[^A-Za-z0-9_.-]|\\[nrt])gh([^A-Za-z0-9_.-]|$)'
# `swarm land X`, `swarm link send|renew …` (session-status's future name and forms), or a project's own wrapper with
# those words. The name isn't known yet, so any word before them counts; bare: only this let the command in.
# bvar: the word land set apart from the name (X=land; swarm $X main). lword: a _ after it too, as lex() below spells
# the } or ) in "${Z:-land}".
bword='[[:space:]]+(land|link[[:space:]]+(send|renew))([^A-Za-z0-9_-]|$)' bare=
bvar='(swarm|session-status).*[$`]' lword='(^|[^A-Za-z0-9_])land([^A-Za-z0-9-]|$)'
# The user's mail; mailin: no name in pre let the command in, so once the mail check below has read it nothing else in
# it is gated.
mpre='mail-touch|\.sealed|mail\.py|session-orchestration/mail' mailin=
# Also on the command as bash joins it (g\<nl>h, g''h, "g"h, bitbucket\dc-cli, --l\and: a quote or backslash anywhere
# in a word), and any $'…', whose escapes build any word ($'\x67h' is gh): both are read in full below.
# (The JSON escapes a " as \", so a command with no ' or \ exits here without jq.)
if ! [[ $input =~ $pre || $input == *"\$'"* ]]; then
  t=; [[ $input != *[\'\\]* ]] ||
    t=$(jq -r '.tool_input.command // "" | gsub("\\\\\n"; "") | gsub("[\"'"'"'\\\\]"; "")' <<<"$input" 2>/dev/null)
  if ! [[ $t =~ $pre ]]; then
    ! [[ $input =~ $mpre || $t =~ $mpre ]] || mailin=1
    ! [[ $input =~ $bword || $t =~ $bword || $input$t =~ $bvar && $input$t =~ $lword ]] || bare=1
    [ -n "$bare$mailin" ] || exit 0
  fi
fi

done=
trap 'rc=$?; [ -n "$done" ] || { fault approved-action error "$rc" hooks/approved-action.sh 2>/dev/null; echo "approved-action hook failed, so this command is blocked. Report \"needs your approval: <the exact action>\" to the coordinator and end your turn." >&2; exit 2; }' EXIT
set -uo pipefail
# Bytes, not characters: under a UTF-8 locale macOS awk dies on a multibyte character its substr cut in two (towc:
# multibyte conversion failure), which blocked any gated-looking command holding one. Every separator here is ASCII.
export LC_ALL=C
here=$(cd "$(dirname "$0")" && pwd)
. "$here/grants.sh" || exit 1   # pane_def and upstream's pane grants (grant_lines, grant_backed)
pass() { [ ${#rf[@]} = 0 ] || decide files; done=1; exit 0; }   # (rf: under --read, what an ungated call sends)
hit= apply= prc= postdoc=
# fault NAME KIND [N [AT]]: lib.sh usage, a telemetry=full fault line (never fails, prints nothing).
fault() { ( l=${here:-${0%/*}}/../lib.sh; cd "${cwd:-.}" 2>/dev/null; . "$l" && usage "$@" ) >/dev/null 2>&1; }
rf=()   # --read: path, sha256, path, …
mgq='mergePullRequest|enablePullRequestAutoMerge|enqueuePullRequest|mergeBranch'
decide() {
  if [ -n "$reading" ]; then
    [ "$1" = deny ] || ! shares || set -- deny "Blocked: one click covers this call alone, and anything beside it (a chain, a pipe, &, a redirection, a second line, a # comment) could change what it sends. Give the call by itself."
    done=1
    if [ "$1" = deny ]; then jq -nc --arg r "$2" '{refuse: $r}'
    else jq -nc '$ARGS.positional as $p | {files: ([range(0; $p | length; 2) | {path: $p[.], sha256: $p[. + 1]}] | unique_by(.path))}' --args ${rf[@]+"${rf[@]}"}; fi
    exit 0
  fi
  local r=$2; [ "$1" != deny ] || [ -z "$postdoc" ] || r+=$(posting_rules)
  done=1; jq -nc --arg d "$1" --arg r "$r" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: $d, permissionDecisionReason: $r}}'
  [ "$1" = allow ] || fault "approved-action-$1" block "" "hooks/approved-action.sh:${BASH_LINENO[${#BASH_LINENO[@]}-2]}"   # the top-level line whose call decided
  exit 0
}
# shares: the command as typed is more than one plain call: an operator, a redirection, a newline, $(…) or a comment the
# shell reads, or a quote this can't follow ($'…', one left open). For --read alone: stricter than chained(), below.
shares() {
  printf '%s' "$raw" | awk -v q="'" '{ s = s (NR > 1 ? "\n" : "") $0 } END { n = length(s)
    for (j = 1; j <= n; j++) { c = substr(s, j, 1); p = j > 1 ? substr(s, j - 1, 1) : " "
      if (iq == q) { if (c == q) iq = ""; continue }
      if (c == "\\") { j++; continue }
      if (c == "`" || c == "$" && substr(s, j + 1, 1) == "(") exit 0
      if (iq != "") { if (c == iq) iq = ""; continue }
      if (c == q && p == "$" || index(";|&<>()\n", c) || c == "#" && p ~ /[ \t]/) exit 0
      if (c == q || c == "\"") iq = c }
    exit iq == "" }'
  [ $? != 1 ]
}
# app: this hook runs for a session the coordinator app hosts (grants.sh app_hosted); a claude a session starts from its
# Bash, whose ask may have no one to click it, is denied as before.
app() { [ -n "$reading" ] || app_hosted; }
# pinned: --read takes only a merge of the commit the card was made for: it may wait for days while new commits arrive.
# mhc, mfl: gh pr merge's --match-head-commit and its flags, as gh reads them. --auto merges later, maybe a later commit.
pinned() {
  local n=N r=OWNER/REPO
  [ -n "$reading" ] && [[ ! ${mhc:-} =~ ^[0-9a-f]{40}$ || " ${mfl:-}" == *' --auto '* ]] || return 0
  [[ ! ${what:-} =~ ^([^#[:space:]]+/[^#[:space:]]+)#([0-9]+)$ ]] || r=${BASH_REMATCH[1]} n=${BASH_REMATCH[2]}
  decide deny "Blocked: a merge waits on its card while new commits may arrive, so it names the one it merges: gh pr merge $n -R $r --match-head-commit <full sha>, with its merge method and without --auto."
}
# reads FILE: --read names it as one whose text the command sends.
reads() {
  local h
  [ -n "$reading" ] || return 0
  case "$1" in /*) ;; *) decide deny "Blocked: give the file whose text it sends as an absolute path, written out: $1" ;; esac
  [ -f "$1" ] || decide deny "Blocked: no such file: $1"
  h=$(sha256_of "$1"); [ "${#h}" = 64 ] || exit 1
  rf+=("$1" "$h")
}
# posting_rules: worker.md's Posting and merging, for a denial of a gated post, merge or create (postdoc set below), once
# per context (the stamp .postdoc, which context-watch.sh clears at a compaction): 79-85% of the sessions that merged
# or posted hadn't read it. Not on an ask (the user reads that reason), nor for a coordinator (not its doc) or a
# subagent (it would take its parent's once). Its
# section ends where worker.md's next `## ` heading starts.
posting_rules() {
  local s=${XDG_CACHE_HOME:-$HOME/.cache}/session-status/handoff-$sid k=
  [[ $sid =~ ^[A-Za-z0-9_-]+$ ]] || return 0
  [ -z "$(jq -r '.agent_id // empty' <<<"$input" 2>/dev/null)" ] || return 0   # a subagent's call carries its parent's sid
  { read -r k _ < "$s.kind"; } 2>/dev/null || :
  case $k in coordinator|subcoordinator) return 0 ;; esac
  mkdir -p "${s%/*}" 2>/dev/null && (set -C; : > "$s.postdoc") 2>/dev/null || return 0
  printf '\n\nThe rules for these commands (worker.md, sent once per context):\n\n'
  awk '$0 == "## Posting and merging" { p = 1; print; next } p && /^## / { exit } p' "$here/../skills/orchestrating-sessions/worker.md"
}
# attended REASON: ask where a user can answer (a CLI session's dialog, the app's Decisions column), else deny. In the
# app, project-memory's bg-compound.sh refuses the ask of a chained command, hiding REASON: denied here with it instead.
attended() {
  [ "${CLAUDE_CODE_SESSION_ATTENDED:-}" != 1 ] || decide ask "$1"
  app || decide deny "$1"
  # a force-push's reason ends in handing it over, which running it alone comes before
  ! chained || decide deny "${1%% No relay covers *} In this app session, first $runalone"
  decide ask "$1"
}
runalone="run it alone, as one plain command (no pipe, chain, \$(…), < or second line, also inside quotes): if it still needs the user, the app asks them."
# plainer REASON [on]: attended, for a command that has a plainer form REASON names. The app denies it, so the session
# rewrites it instead of the user approving text this hook couldn't read. on: a test that the command as typed really
# has what REASON says; when it fails (a literal '$5', a --label A=B), nothing is left to rewrite, so the app asks.
plainer() {
  [ -z "${2:-}" ] || "$2" || attended "$1"
  local d=deny; [ "${CLAUDE_CODE_SESSION_ATTENDED:-}" != 1 ] || d=ask; decide "$d" "$1"
}
# expands: a $ or backtick the shell expands (not in '…', not escaped). webflag: --web or -w outside quotes.
# notgh: more than one plain gh call.
expands() { [[ $(sed -E "s/'[^']*'//g; s/\\\\.//g" <<<"$raw") == *[\$\`]* ]]; }
webflag() { sed "s/'[^']*'//g; s/\"[^\"]*\"//g" <<<"$raw" | grep -qE '[[:space:]](--web|-[A-Za-z]*w[A-Za-z]*)([=[:space:]<>]|$)'; }
notgh() { chained || ! [[ $raw =~ ^[[:space:]]*gh[[:space:]] ]]; }
# chained: the command as typed is one bg-compound.sh refuses (the same test: keep both in step).
chained() {
  local b u r
  b=$(sed "s/'[^']*'//g" <<<"$raw"); u=$(sed 's/"[^"]*"//g' <<<"$b"); r=$(sed 's/<<<*//g' <<<"$u")
  [[ $b == *'$('* || $b == *'`'* || $b == *$'\n'* || $b == *'<('* || $u == *'|'* || $u == *';'* || $u == *'&&'* || $r == *'<'* ]]
}
ask_for() {
  if app; then
    ! chained || decide deny "Reserved: ${hit:+$hit }$1 needs the user's Approve in the coordinator app, which can't ask for a chained command: $runalone"
    decide ask "Reserved: ${hit:+$hit }$1 needs the user's Approve in the coordinator app, naming exactly this: $2."
  fi
  attended "Blocked: ${hit:+$hit }$1 needs the user's approval, relayed by the coordinator and naming exactly this. Don't retry it, and don't route it another way. Send the coordinator your blocked status report with the line: needs your approval: $2. Then end your turn. When the relay arrives (Action naming $3), run the same command again; this hook verifies it."
}
# first_prompt TRANSCRIPT: its first prompt as lib.sh first_prompt reads it (not sourced here), and only when it isn't a
# peer's message. A slash or `!` command's rows are skipped outright: no prompt read here is one.
first_prompt() {
  { head -n 50 "$1" || :; } | jq -Rrn 'first(inputs | fromjson? | select(.type == "user" and (.isMeta | not))
    | [.origin.kind?, (.message.content
      | if type == "string" then . elif type == "array" then map(select(.type == "text") | .text) | join("\n") else "" end)]
    | select((.[1] | length > 0) and (.[1] | startswith("This session is being continued") or test("^<(command-(name|message)|local-command-[a-z]+|bash-(input|stdout|stderr))>") | not)))
    | select(.[0] != "peer") | .[1]' 2>/dev/null
}
# own_key: this session's task key as context-watch.sh's relay check takes it: a task's or chunk's in its cached .kind,
# else (a keyless task, one keyed only by its given name (N `named`), or no .kind yet) the one its first prompt starts with (`Work on X`, `Session task: X`,
# `Task X (KIND)`; a `Task X:` one only as the session's name, which the caller tries anyway), else its `Task key: X` line's (lib.sh brief_key); none for another kind (a sub-coordinator's KEY is its big task's).
own_key() {
  local ck=task tk= tn= l fp
  [[ $sid =~ ^[A-Za-z0-9_-]+$ ]] || return 0
  [ ! -f "${XDG_CACHE_HOME:-$HOME/.cache}/session-status/handoff-$sid.kind" ] ||
    read -r ck tk tn _ < "${XDG_CACHE_HOME:-$HOME/.cache}/session-status/handoff-$sid.kind" || :
  case $ck in task|chunk) ;; *) return 0 ;; esac
  [ "$tk" != - ] || tk=
  if [ "$ck" = task ] && { [ -z "$tk" ] || [ "$tn" = named ]; } && [ -f "$tp" ]; then
    fp=$(first_prompt "$tp") || :; l=$(grep -m1 . <<<"$fp" || :)
    [[ ! $l =~ ^[[:space:]]*([Ww]ork\ on|Session\ task:)\ +([A-Za-z0-9]([A-Za-z0-9._-]*[A-Za-z0-9_-])?) &&
       ! $l =~ ^[[:space:]]*(Task)\ +([A-Za-z0-9][A-Za-z0-9._-]*)\ +\( ]] || { tk=${BASH_REMATCH[2]}; fp=; }
    [ -z "$fp" ] || { l=$( . "$here/../lib.sh" >/dev/null 2>&1; brief_key "$fp") || :; tk=${l:-$tk}; }
  fi
  printf '%s' "$tk"
}

cmd=$(jq -r '.tool_input.command // ""' <<<"$input") || exit 1
raw=$cmd sid=$(jq -r '.session_id // ""' <<<"$input") || exit 1
cwd=$(jq -r '.cwd // ""' <<<"$input") tp=$(jq -r '.transcript_path // ""' <<<"$input") || exit 1
[ -z "$reading" ] || sid= tp=
# Each $'…' as bash decodes it, rewritten as '…' (a ' in it as '\''), so an escape hides no word from the reading
# below ($'echo\ngh …' is two commands, $'\x67h' is gh). Only where it is code: not inside '…' or "…", but in a $(…)
# or `…` there. A byte other than a tab, newline or printable ASCII becomes _: no gated word holds one, and lex()
# uses some as marks. An unclosed one stays as written. With ALL=1 (alld): only the decoded windows, one from every $', in
# quotes, a comment or a heredoc body too, since bash -c "$'\x67h' …" or eval decodes it there; read only for a gated
# word, so it over-denies.
dec='
function ch(v) { return v == 9 || v == 10 || v >= 32 && v < 127 ? sprintf("%c", v) : v == 0 ? "" : "_" }
function num(p, base, max,   v, k, d) { v = 0
  for (k = 0; k < max; k++) { d = index(substr("0123456789abcdef", 1, base), tolower(substr(s, p + k, 1))); if (!d) break; v = v * base + d - 1 }
  NL = k; return v }
# The $'"'"'…'"'"' starting at j, decoded; JE: its closing quote (past n when unclosed).
function ans(j,   d, c, p, v) { d = ""
  for (j += 2; j <= n && (c = substr(s, j, 1)) != Q; j++) {
    if (c != "\\") { d = d c; continue }
    c = substr(s, ++j, 1)
    if (p = index("abefnrtvE", c)) d = d ch(M[p])
    else if (c == "x" || c == "u" || c == "U") { v = num(j + 1, 16, c == "x" ? 2 : c == "u" ? 4 : 8); if (NL) { d = d ch(v); j += NL } else d = d "\\" c }
    else if (c ~ /[0-7]/) { v = num(j, 8, 3); d = d ch(v % 256); j += NL - 1 }
    else if (c == "c" && substr(s, j + 1, 1) != "\\" && (p = index("@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\]^_", toupper(substr(s, j + 1, 1))))) { d = d ch(p - 1); j++ }
    else if (c == "\\" || c == Q || c == "\"" || c == "?") d = d c
    else d = d "\\" c }
  JE = j; gsub(Q, Q "\\" Q Q, d); return Q d Q }
{ s = s (NR > 1 ? "\n" : "") $0 } END { n = length(s); o = ""; st = "c"; split("7 8 27 12 10 13 9 11 27", M, " ")
  for (j = 1; j <= n; j++) { c = substr(s, j, 1); t = substr(st, length(st))
    # ALL: each $'"'"' opens its own window, the rest of its line after it, on a line of its own: overlapping ones are
    # fine, so a $'"'"' a quote state or another $'"'"' pairs wrongly can'"'"'t hide the real one
    if (ALL) { if (c == "$" && substr(s, j + 1, 1) == Q) { d = ans(j); if (JE <= n) { r = substr(s, JE + 1); p = index(r, "\n"); o = o "\n" d (p ? substr(r, 1, p - 1) : r) } }; continue }
    if (c == "\\") { o = o c substr(s, j + 1, 1); j++; continue }
    if (t == "d") {   # in "…": only a $(…) or `…` is code
      if (c == "\"") st = substr(st, 1, length(st) - 1)
      else if (c == "$" && substr(s, j + 1, 1) == "(") { st = st "c"; o = o "$("; j++; continue }
      else if (c == "`") st = st "b"
      o = o c; continue }
    if (c == Q) { e = index(substr(s, j + 1), Q); if (!e) { o = o substr(s, j); break }; o = o substr(s, j, e + 1); j += e; continue }
    if (c == "\"" || c == "(") st = st (c == "(" ? "c" : "d")
    else if (c == "`") st = t == "b" ? substr(st, 1, length(st) - 1) : st "b"
    else if (c == ")" && t == "c" && length(st) > 1) st = substr(st, 1, length(st) - 1)
    else if (c == "$" && substr(s, j + 1, 1) == Q) {
      d = ans(j); if (JE > n) { o = o substr(s, j); break }
      o = o d; j = JE; continue }
    o = o c }
  printf "%s", o }'
cmd=$(printf '%s' "$raw" | awk -v Q="'" "$dec") || exit 1
alld=; [[ $raw != *"\$'"* ]] || alld=$(printf '%s' "$raw" | awk -v Q="'" -v ALL=1 "$dec") || exit 1
# A project's own wrapper of session-status (its adapter's status-names) meets the --land and --link send|renew gates as
# session-status does: sa TEXT is TEXT with a wrapper's name before a --l… option spelled session-status, and with
# `swarm land|link` or `NAME land|link` spelled session-status --land|--link, so every matcher below reads one form
# (each wants it where a command starts, so `docker swarm land` or a grep for it is none). A wrapper may
# cd to its project, so every registered coordinator's names count (oth) beside the cwd's folders' (own).
# A project whose names can't be read (over 10 s, not a regex: badn) has any word taken for its wrapper.
# shortcut: a wrapper no adapter names, or only an untrusted committed one, isn't seen; name it in status-names.
# joined: the command and its $'…' decoded, lines joined and quotes and backslashes dropped, as the shell joins words.
joined=$(printf '%s\n' "$raw" "$alld" | awk '{ c = match($0, /\\+$/) && RLENGTH % 2; if (c) sub(/\\$/, ""); printf "%s%s", $0, (c ? "" : "\n") }' | tr -d "\"'\\\\") || exit 1
gopt='--(land|link[^A-Za-z0-9]+(send|renew))([^A-Za-z0-9_-]|$)'
# (a wrapper by its path too: /bin/bash, /usr/bin/env; and the word a shell's -o takes: -euo pipefail)
fwrap='((then|do|else|if|while|until|!|([^[:space:]]*/)?(env|command|rtk|proxy|sudo|exec|nohup|time|nice|timeout|xargs|watch|caffeinate|bash|sh|zsh|dash|ksh|fish)|[-+][A-Za-z]*[oO][[:space:]]+[A-Za-z_]+|--(rcfile|init-file)[[:space:]]+[^[:space:]]+|-[aguknpsCDU][[:space:]]+[^-;&|[:space:]][^[:space:]]*|-[^[:space:]]*|[0-9]+[smhd]?|[A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*)[[:space:]]+)*'
cpre='(^|[;&|({`]|'$'\n'')[[:space:]]*'$fwrap'([^[:space:]]*/)?'   # where a command starts, up to its name
own='swarm|session-status' oth= badn=
# (Looked up only when another word than session-status or swarm is before the option, or starts a command with the
# bare words, unless it is a common tool: `grep land f` asks no adapter.)
rest=$(sed -E 's/(^|[^A-Za-z0-9_.-])(session-status[[:space:]]+--l|(swarm|session-status|git|grep|rg|echo|docker)[[:space:]]+l)/\1/g' <<<"$joined") || exit 1
# (odd: the bare words beside a path, a redirect, eval or a variable, which may put the name where cpre doesn't look.)
odd='[/<>$`]|(^|[^A-Za-z0-9_.-])(eval|source)[[:space:]]'
if [[ $rest =~ $gopt || $rest =~ ${cpre}[A-Za-z0-9_][A-Za-z0-9_.-]*$bword ]] || [[ $rest =~ $bword && $rest =~ $odd ]]; then
  found=$( . "$here/../lib.sh" >/dev/null 2>&1 || exit 1
    { d=$cwd; while [ "${d:-/}" != / ] && [ "$d" != . ]; do printf 'own\t%s\n' "$d"; d=$(dirname "$d"); done
      cut -f1 "$(coord_registry)" 2>/dev/null | sed $'s/^/oth\t/' || :; } | awk -F'\t' '!s[$2]++' | { while IFS=$'\t' read -r k d; do
        { a=$(adapter_path "$d" 2>/dev/null) || exit 0
          rc=0; n=$(cd "$d" && capped 10 "$a" status-names 2>/dev/null </dev/null) || rc=$?
          if [ "$rc" = 124 ]; then n=; elif [ "$rc" != 0 ] || [ -z "$n" ]; then exit 0
          else n=${n//$'\n'/|}; jq -n --arg n "$n" '"" | test("(?:\($n))")' >/dev/null 2>&1 || n=; fi
          printf '%s\t%s\t%s\n' "$k" "$d" "$n"; } &
      done; wait; }) || exit 1
  while IFS=$'\t' read -r k d n; do
    [ -n "$k" ] || continue
    # shortcut: before the bare words only a name ending in -status counts here, or `grep land f` would be refused;
    # widen it if a project with an unreadable adapter names its wrapper otherwise
    [ -n "$n" ] || { n='(?!session-status(?![A-Za-z0-9_.-]))[A-Za-z0-9_][A-Za-z0-9_.-]*(?:(?=["'"'"']?\s+["'"'"']?--l)|(?<=-status))' badn+=" $d"; }
    if [ "$k" = own ]; then own+=${own:+|}$n; else oth+=${oth:+|}$n; fi
  done <<<"$found"
fi
# sw TEXT NAMES WORD: TEXT with each of NAMES before a --l… option or a word holding a $ or ` spelled WORD, and before
# land|link WORD --land|--link.
sw() {
  [ -n "$2" ] && [[ $2 != 'swarm|session-status' || $1 == *swarm* || $1 == *session-status* ]] && [[ $1 == *--l* || $1 == *land* || $1 == *link* ]] || { printf '%s' "$1"; return; }
  printf '%s' "$1" | jq -Rsj --arg n "$2" --arg w "$3" 'gsub("(?<![A-Za-z0-9_.-])(?:\($n))(?=[\"\u0027]?\\s+[\"\u0027]?(?:--l|-*`|[^\\s;&|<>`]*[$]))"; $w)
    | gsub("(?<![A-Za-z0-9_.-])(?:\($n))(?<q>[\"\u0027]?\\s+[\"\u0027]?)(?=(?:land|link)(?![A-Za-z0-9_-]))"; "\($w)\(.q)--")'
}
sa() { sw "$1" "$own${own:+${oth:+|}}$oth" session-status; }
# named: the command has the word swarm, session-status or a wrapper's name anywhere.
named() { jq -ne --arg c "$joined" --arg n "$own${oth:+|$oth}" '$c | test("(?<![A-Za-z0-9_.-])(?:\($n))(?![A-Za-z0-9_.-])")' >/dev/null; }
sraw=$(sa "$raw") && sjoined=$(sa "$joined") && ojoined=$(sw "$joined" "$own" session-status) && ojoined=$(sw "$ojoined" "$oth" other-status) || exit 1
# Only coordinated work is gated: a project set up for it (an adapter or a coordination file, the cwd or a folder
# above: worktrees sit below the root), or a session a coordinator started or messaged (its transcript). Anywhere
# else, gh and the CLIs run as without the plugin, `claude -p` and --bg automation included.
# The folder test is wider than lib.sh's find_root/shared_dir (any adapter, person file or committed folder), so the
# gate covers at least what they call coordinated. It walks the cwd as a string: a deleted worktree still counts.
# The transcript markers: the first prompts a coordinator starts sessions with (orchestrating-sessions, handover), a
# relay, a message. A yes is cached per session; a no records how far it read, so the next call reads only what's new.
coordinated() {
  local d=${cwd:-$PWD} c n=0 sz
  [ -z "$reading" ] || return 0
  while [ "${d:-/}" != / ] && [ "$d" != . ]; do
    [ -e "$d/.claude/session-status-adapter" ] || [ -e "$d/.claude/coordination.local.json" ] || [ -d "$d/.claude/coordination" ] && return 0
    d=$(dirname "$d")
  done
  [ -f "$tp" ] || return 1
  [[ $sid =~ ^[A-Za-z0-9_-]+$ ]] && c=${XDG_CACHE_HOME:-$HOME/.cache}/session-status/coordinated/$sid && mkdir -p "${c%/*}" 2>/dev/null || c=
  [ -n "$c" ] && read -r n 2>/dev/null < "$c"; [ "$n" = yes ] && return 0; [[ $n =~ ^[0-9]+$ ]] || n=0
  sz=$(( $(wc -c < "$tp") )); [ "$n" -le "$sz" ] || n=0
  # From 64 bytes back: a marker the last read cut in two is read whole.
  # (Not a pipe: grep -q stops early, and pipefail would read tail's SIGPIPE as no match.)
  if LC_ALL=C grep -qE '"(Work on |Chunk: |You succeed \\")|Session task: |Act as a coordinator|APPROVAL relayed from the user|<cross-session-message from=' \
    < <(tail -c +"$(( n > 64 ? n - 63 : 1 ))" "$tp"); then
    [ -z "$c" ] || echo yes > "$c"; return 0
  fi
  [ -z "$c" ] || echo "$sz" > "$c"; return 1
}
# A link message (session-status --link send, features/remote.md, Links) leaves for another person's coordinator, and
# a renew keeps that link open: each runs alone, and only on the user's Yes in this session's own pane (no relay: the
# coordinator acts itself), whose question names the action ("send link message FILE to PEER (sha256 SHA)", "renew
# link PEER for DAYS days"), within 24 h, once. --check sends nothing, and a send to your own other account (--link
# kind: self) carries no one else's data, so both pass. A session-status --link send|renew that isn't that one plain
# call is denied: a quoted path, a quoted word, a wrapper. Text that only mentions one (a grep, a commit message) passes. Checked before coordinated(): a link is only ever
# a coordinator's.
kpre='session-status["'"'"']?[[:space:]]+["'"'"']?--link[^A-Za-z0-9]+(send|renew)([^A-Za-z0-9]|$)'
# (By its path alone: the word swarm in a grep or a message is no call.)
kspre='/orchestrating-sessions/(swarm|session-status)["'"'"']?[[:space:]]+["'"'"']?link[^A-Za-z0-9]+(send|renew)([^A-Za-z0-9]|$)'
[ -z "$bare" ] || [[ $raw =~ $kspre || $sjoined =~ ${cpre}session-status[[:space:]]+$gopt ]] || named ||
  { [ -n "$mailin" ] && bare=; } || pass   # no call of swarm or a wrapper
kone='^[[:space:]]*(bash[[:space:]]+)?([^[:space:];&|<>`$"'"'"'\\]*/)?session-status[[:space:]]+--link[[:space:]]+send[[:space:]]+([A-Za-z0-9][A-Za-z0-9._-]*)[[:space:]]+--kind[[:space:]]+[a-z]+([[:space:]]+--re[[:space:]]+[0-9]+)?[[:space:]]+(/[^[:space:];&|<>`$\\"'"'"']+)([[:space:]]+--check)?[[:space:]]*$'
rone='^[[:space:]]*(bash[[:space:]]+)?([^[:space:];&|<>`$"'"'"'\\]*/)?session-status[[:space:]]+--link[[:space:]]+renew[[:space:]]+([A-Za-z0-9][A-Za-z0-9._-]*)([[:space:]]+([0-9]{1,3}))?[[:space:]]*$'
pone='^[[:blank:]]*(bash[[:blank:]]+)?([^[:space:];&|<>`$]*/)?session-status[[:blank:]]+--land[[:blank:]]+[A-Za-z0-9._-]+/[A-Za-z0-9._-]+#[0-9]+[[:blank:]]*$'
# Another project's wrapper acts on that project's branch or link, which this session's Yes or relay doesn't name: the
# user's click only. A PR named whole (OWNER/REPO#N) is the same from anywhere, and --check sends nothing.
if [[ $ojoined =~ ${cpre}other-status[[:space:]]+$gopt ]] && ! [[ $sraw =~ $pone ]] &&
   ! { [[ $sraw =~ $kone ]] && [ -n "${BASH_REMATCH[6]}" ]; }; then
  attended "Blocked: this runs another project's status wrapper, whose land BRANCH or link acts on that project, so no approval given here covers it. Run it from that project's folder, or land a PR as swarm land OWNER/REPO#N, alone.${badn:+ (status-names unreadable, so any command counts as a wrapper of:$badn. Fix that adapter.)}"
fi
if [[ $raw =~ $kpre || $raw =~ $kspre || $sjoined =~ ${cpre}session-status[[:space:]]+--link[^A-Za-z0-9]+(send|renew)([^A-Za-z0-9]|$) ]]; then
  if [[ $sraw =~ $kone ]]; then
    peer=${BASH_REMATCH[3]} file=${BASH_REMATCH[5]}
    [ -z "${BASH_REMATCH[6]}" ] || pass
    [ "$(cd "${cwd:-.}" 2>/dev/null && "$here/../skills/orchestrating-sessions/swarm" link kind "$peer" 2>/dev/null)" != self ] || pass
    [ -f "$file" ] || decide deny "Blocked: no file $file."
    lsha=$(sha256_of "$file"); [ "${#lsha}" = 64 ] || exit 1
    reads "$file"
    action="send link message $file to $peer (sha256 $lsha)"
    how="ask your user on your pane: ask_approval with key link-$peer, body_file $file, the question naming exactly \"$action\" (swarm link send … --check prints it) and a first option starting Yes; on their Yes, run the same command again"
  elif [[ $sraw =~ $rone ]]; then
    peer=${BASH_REMATCH[3]}
    action="renew link $peer for $((10#${BASH_REMATCH[5]:-14})) days"
    how="ask your user on your pane: ask_approval with key link-$peer, the question naming exactly \"$action\" and a first option starting Yes; on their Yes, run the same command again"
  else
    decide deny "Blocked: run swarm link send PEER --kind K [--re N] /abs/FILE (or swarm link renew PEER [DAYS]) alone, as its own plain command, so the approval hook can name it."
  fi
  # The pane's click (pane_texts), its option a yes, its question naming the action.
  row=$([ -f "$tp" ] && jq -rn --arg a "$action" --argjson since "$(( $(date +%s) - 86400 ))" "$pane_def"'
    pane_texts($since) | .t as $t
    | select($t | startswith("Approval pane answer for "))
    | ($t | index(". Asked: ")) as $i | select($i != null)
    | select($t[:$i] | sub("^Approval pane answer for [^:]*: "; "") | test("^yes\\b"; "i"))
    | select($t[$i + 9:] | contains($a))
    | .id' "$tp" 2>/dev/null | tail -1)
  [ -n "$row" ] || attended "Blocked: $action needs your user's Yes on your pane first (a link to another person's coordinator): $how."
  used=~/.cache/session-status/approved/$(printf 'link|%s|%s|%s' "$tp" "$action" "$row" | sha256_of | cut -c1-32)
  [ ! -e "$used" ] || attended "Blocked: that Yes was used already; $how."
  mkdir -p "${used%/*}" && : > "$used" || exit 1
  decide allow "Your user's Yes on the pane for: $action"
fi
# Mail (features/mail.md): approved by the user's finger and click on the Mac, so no relay, grant or approvals.delegate
# is read here, and it holds in every session, coordinated or not. Running the Touch ID helper (mail-touch) or naming
# a locked mail file (icloud.sealed, gmail.sealed, their folder) other than through mail.py is denied. In an app session mail.py
# read|send, alone, asks: the app's card, whose Approve only lets the windows open. Anywhere else it passes.
# Text that only mentions a name passes: what echo, printf or claude is given, a git or gh argument that is no path, a
# search pattern, prose, a heredoc no shell or interpreter reads.
# shortcut: a text check; a script file, a wrapper not in PRE, a copy under another name, a glob after cd, other letter
# case, a script from <(…) or a case inside "$(…)" isn't seen. The locked file opens only with the user's finger anyway.
# The awk prints "deny", "card N" (N: the commands in it) or nothing. parse(J, E) reads S from J up to E as the shell
# would and judges each command: W its words, INP its heredocs; P is what the command before a pipe printed.
mailawk='
function base(t) { sub(/^.*\//, "", t); return t }
function sealed(t) { return t !~ /[ \t\n]/ && t ~ /(^|[\/=@:])((icloud|gmail)\.sealed([;,:]|$)|[^\/]*[*?{}$[][^\/]*\.sealed$)/ }
function folder(t) { return t !~ /[ \t\n]/ && t ~ /session-orchestration\/mail(\/\.?|\/[^\/]*[*?{$[][^\/]*)?$/ }
function named(t) { return t ~ /(^|[^A-Za-z0-9_.-])(mail-touch|(icloud|gmail)\.sealed)([^A-Za-z0-9_.-]|$)/ }
function no() { print "deny"; done = 1; exit }
function code(t, e,   s) { s = S; S = t; parse(1, e); S = s }
function fill(t,   o, k, b) {   # the variables the command set before
  while (match(t, /[$]([A-Za-z_][A-Za-z0-9_]*|[{][A-Za-z_][A-Za-z0-9_]*[}])/)) { b = k = substr(t, RSTART, RLENGTH); gsub(/[${}]/, "", b)
    o = o substr(t, 1, RSTART - 1) (b in V ? V[b] : k); t = substr(t, RSTART + RLENGTH) }
  return o t }
function judge(w, m, inp, pipe,   y, z, t, b, k, p, pre, xa, pat, a, x, opt, stop) {
  if (!m) return
  N++; p = P inp; P = ""
  for (y = 1; y <= m; y++) { t = fill(w[y]); k = t != w[y]; w[y] = t
    if (k && t ~ /[ \t]/ && t !~ /^[A-Za-z_][A-Za-z0-9_]*=/) { for (z = y + 1; z <= m; z++) t = t " " w[z]; code(t, ""); return }
    if (t ~ /^[A-Za-z_][A-Za-z0-9_]*=/) { if (sealed(t)) no(); k = index(t, "="); V[substr(t, 1, k - 1)] = substr(t, k + 1); continue }
    b = base(t)
    if (index(PRE, " " b " ")) { if (b == "command" && w[y + 1] ~ /^-[vV]$/) return; pre = 1; if (b == "xargs") xa = 1; continue }
    if (b == "function" || b == "uv" && w[y + 1] == "run") { y++; pre = 1; continue }
    if (pre && t ~ /^-/) { opt = 1; if (t ~ /^-([aguknstCDUILof]|arch|-(signal|kill-after|chdir|unset|user|group))$/ && base(w[y + 1]) !~ /^mail(-touch|\.py)$/) y++; continue }
    if (pre && t ~ /^[0-9.]+[smhd]?$/) continue
    if (b ~ /^(sh|bash|zsh|dash|ksh)$/) {
      for (z = y + 1; z <= m && w[z] ~ /^[-+]/; z++) {
        if (w[z] ~ /^-[A-Za-z]*c[A-Za-z]*$/) { code(fill(w[z + 1]), ""); return }
        if (w[z] ~ /^-[A-Za-z]*s[A-Za-z]*$/) { code(p, ""); return }
        if (w[z] ~ /^([-+][A-Za-z]*[oO]|--(rcfile|init-file))$/) z++ }
      if (z > m || w[z] == "/dev/stdin") { code(p, ""); return }
      y = z - 1; continue }
    break }
  if (xa && named(p)) no()
  for (z = y + 1; z <= m; z++) w[z] = fill(w[z])
  if (opt) for (z = 1; z <= m; z++) {   # an option value above may have been taken for the command
    if (w[z] ~ /\/mail-touch$/) no()
    if (base(w[z]) == "mail.py" && w[z + 1] ~ /^(read|send)$/) { card = 1; return } }
  if (y > m) return
  if (pre && t ~ /[ \t]/) { code(t, ""); return }
  if (b == "mail-touch" || sealed(t) || folder(t)) no()
  if (b == "for") { V[w[y + 1]] = w[y + 3]; for (z = y + 4; z <= m; z++) if (named(w[z])) V[w[y + 1]] = w[z] }
  a = ""; for (z = y + 1; z <= m; z++) a = a " " w[z]
  if (b ~ /^(eval|trap)$/) { code(a, ""); return }
  if (b ~ /^(python[0-9.]*|perl|ruby|node|osascript)$/) {
    stop = b ~ /^python/ ? "^-[A-Za-z]*[cm]$" : "^-[A-Za-z]*[eE]$"
    for (z = y + 1; z <= m && w[z] ~ /^-/ && w[z] !~ stop; z++) if (w[z] ~ /^-[A-Za-z]*[WX]$/) z++
    if (z <= m && base(w[z]) == "mail.py") { y = z; t = w[z]; b = "mail.py" }
    else { if ((z > m || w[z - 1] == "-") && named(p)) no()   # no script or -c: it reads its code from there
      for (z = y + 1; z <= m; z++) if (w[z - 1] ~ /^-[A-Za-z]*[ceE]$/ && named(w[z]) || base(w[z]) == "mail-touch") no() } }
  if (b == "mail.py") { if (w[y + 1] ~ /^(read|send)$/ && (t ~ /features\/mail\.py$/ || a ~ / (icloud|gmail)( |$)/)) card = 1; return }
  if (pipe) P = b ~ /^(cat|tee)$/ ? p : b ~ /^(echo|printf)$/ ? a : ""
  if (b ~ /^(echo|printf|claude)$/) return
  if (b ~ /^(git|gh)$/) { for (z = y + 1; z <= m; z++) if (w[z] ~ /\// && (sealed(w[z]) || folder(w[z]))) no(); return }
  pat = b !~ /^(grep|egrep|fgrep|rg|sed|awk|jq)$/
  for (z = y + 1; z <= m; z++) {
    if (b ~ /^(grep|egrep|fgrep|rg|sed)$/) {
      if (w[z] ~ /^(-[A-Za-z]*e|--(regexp|expression))$/) { z++; pat = 1; continue }
      if (w[z] ~ /^(-e.|--(regexp|expression)=)/) { pat = 1; continue }
      if (w[z] ~ /^(-[A-Za-z]*f|--file)$/) { pat = 1; continue }
      if (b != "sed" && w[z] ~ /^(-[A-Za-z]*[ABCmdDgt]|--(include|exclude|exclude-dir|glob|iglob|type|type-not|context|after-context|before-context|max-count))$/) { z++; continue } }
    if (b == "find") {
      if (w[z] ~ /^-i?(name|path|regex)$/) { z++; continue }
      if (w[z] ~ /^-(exec|ok)(dir)?$/) { split("", x); for (k = 0; ++z <= m && w[z] !~ /^[;+]$/;) x[++k] = w[z]; judge(x, k, ""); continue } }
    if (!pat) { if (w[z] != "" && w[z] !~ /^-/) pat = 1; continue }
    if (sealed(w[z]) || folder(w[z]) && b !~ /^(ls|cd|pushd|mkdir|stat)$/) no() } }
function parse(j, e,   w, m, t, has, rd, inp, c, d, k, r, p, q, b, l, r2, dl, dash, quo, found, x) {
  m = 0; t = ""; inp = ""
  for (;; j++) { c = substr(S, j, 1); d = substr(S, j + 1, 1)
    if (c == "\\") { j++; if (d != "\n") { t = t d; has = 1 }; continue }
    if (c == Q) { k = index(substr(S, j + 1), Q); if (!k) k = length(S) - j + 1; t = t substr(S, j + 1, k - 1); has = 1; j += k; continue }
    if (c == "\"") { has = 1
      for (j++; (c = substr(S, j, 1)) != "" && c != "\""; j++) { d = substr(S, j + 1, 1)
        if (c == "\\") { j++; if (d != "\n") t = t (index("$`\"\\", d) ? "" : c) d }
        else if (c == "$" && d == "(") { j = parse(j + 2, ")"); t = t "$()" }
        else if (c == "`") { j = parse(j + 1, "`"); t = t "$()" }
        else t = t c }
      continue }
    if (c == "$" && d == "(") { j = parse(j + 2, ")"); t = t "$()"; has = 1; continue }
    if (c == "`" && e != "`") { j = parse(j + 1, "`"); t = t "$()"; has = 1; continue }
    if (c == "#" && !has) { k = index(substr(S, j), "\n"); j = k ? j + k - 2 : length(S); continue }
    if (c == "<" && d == "<" && substr(S, j + 2, 1) != "<") {   # a heredoc: its body leaves S for INP
      r = substr(S, j + 2); dash = r ~ /^-/; sub(/^-?[ \t]*/, "", r); p = index(r, "\n")
      if (p && match(r, /^[^ \t\n;|&<>()]+/)) { k = RLENGTH; dl = substr(r, 1, k); quo = index(dl, Q) || dl ~ /["\\]/; gsub("[\"\\\\" Q "]", "", dl)
        b = ""; found = 0; r2 = substr(r, p + 1)
        while (r2 != "" && !found) { q = index(r2, "\n"); l = q ? substr(r2, 1, q - 1) : r2; r2 = q ? substr(r2, q + 1) : ""
          if (dash) sub(/^\t+/, "", l); if (l == dl) found = 1; else b = b l "\n" }
        if (found) { S = substr(S, 1, j - 1) " " substr(r, k + 1, p - k) r2; j--; inp = inp "\n" b
          if (!quo) { l = b; while (k = index(b, "$(")) { b = substr(b, k + 2); code(b, ")") }
            while (split(l, x, "`") > 2) { code(x[2], ""); l = substr(l, length(x[1] x[2]) + 3) } }
          continue } }
      j++; rd = 1; continue }
    if (c != "" && c !~ /[ \t\n;|&()<>`]/) { t = t c; has = 1; continue }
    # a word ends: a redirect target (RD 1), a here-string (2) or an argument
    if (has) { if (rd == 1) { if (sealed(t) || folder(t)) no() } else if (rd == 2) inp = inp "\n" t; else w[++m] = t; rd = 0; t = ""; has = 0 }
    if (c == " " || c == "\t") continue
    if (substr(S, j, 3) == "<<<") { rd = 2; j += 2; continue }
    if (c == "<" || c == ">") { rd = 1; while (substr(S, j + 1, 1) ~ /[<>&|]/) j++; continue }
    if (c == "&" && d == ">") continue
    if (c == "(") { if (rd) { rd = 0; w[++m] = "$()" } else { judge(w, m, inp); m = 0; inp = "" }
      j = parse(j + 1, ")"); continue }
    judge(w, m, inp, c == "|" && d != "|"); m = 0; inp = ""; rd = 0
    if (c == "" || c == e) return j } }
{ S = S (NR > 1 ? "\n" : "") $0 } END { if (done) exit; parse(1, ""); if (card) print "card " N }'
if [[ $joined =~ $mpre ]]; then
  mail=$(printf '%s' "$cmd" | awk -v Q="'" -v "PRE= env command time nohup rtk proxy sudo exec nice timeout gtimeout xargs watch caffeinate arch setsid stdbuf sandbox-exec coproc export declare local readonly typeset open then do else ! { } if elif while until done fi esac " "$mailawk") || exit 1
  case $mail in
    deny) decide deny "Blocked: only features/mail.py runs the Touch ID helper or opens a locked mail file, and no approval changes that. Need an email? Run features/mail.py read (features/mail.md): the user decides on the Mac. To write text that only mentions one, use the Write or Edit tool." ;;
    card*)
      sole=; [ "$mail" != "card 1" ] || chained || sole=1
      if app; then
        [ -n "$sole" ] || decide deny "Blocked: a mail request shows the user a card in the coordinator app first, which can't ask for a chained command: $runalone"
        decide ask "A mail request. Approve only lets the Touch ID prompt and then the window open on the Mac, where the user decides what is shared or sent; it approves nothing by itself."
      fi
      [ -z "$sole" ] || pass ;;   # its --reason may name anything the gates below look for
  esac
fi
[ -z "$mailin" ] || [ -n "$bare" ] || pass
# unco: outside coordination only a link is gated: a command with a link send or renew is read on for one spelled as
# lany and lvar say (below), and the force-push and landing gates skip it.
unco=
coordinated || { [[ $joined =~ link[[:space:]]+(send|renew) ]] && named && unco=1; } || pass
# A force-push (worker.md, "A PR event on your PR"): a task session may force-push its own PR's branch after a rebase,
# without an ask: the branch named after the session (its agent name), while a PR from it that the gh user opened is
# open, as one plain command, `[cd DIR && ]git [-C DIR ]push [-q ]--force-with-lease [--force-if-includes] [-q ]origin
# <name>[ 2>&1][ | tail [-n] [N]]` (-q and a tail change nothing it pushes; DIR, a plain path, is where its checks
# read origin and the PR), with no push refspec or mirror configured for origin. Any other force-push (main, another
# person's branch, --force, a +refspec, an abbreviated --for…, one in any other chain or a bash -c) asks the user
# (denied unattended). A push counts where a command starts, behind a quote too (bash -c '…'), past wrappers,
# keywords and git's global options; text that only mentions one mid-sentence (a commit message, a grep) passes on.
# fwrap (set above, before the link gate): its wrappers take a flag with its argument too (exec -a X, env -u V, sudo -u U, watch -n 1; not -c, so bash -c
# 'echo …' stays a mention).
# shortcut: a text check; a push it can't see (a git alias, a script, a wrapper not listed) is left to the permission
# mode, as before.
fgit='git([[:space:]]+(-[Cc]|--git-dir|--work-tree|--namespace|--exec-path|--config-env|--super-prefix)[[:space:]]+[^[:space:]]+|[[:space:]]+-[^[:space:]]+)*[[:space:]]+push([[:space:]][^;&|'$'\n'']*)?[[:space:]](--for[a-z-]*|--mi[a-z]*|-[A-Za-z]*f[A-Za-z]*|\+[^[:space:]]*)([=[:space:]"'"'"']|$)'
fpre='(^|[;&|({`"'"'"']|'$'\n'')[[:space:]]*'$fwrap$fgit
# (fone and fork take [[:blank:]], not [[:space:]]: a newline between its words makes two commands, not one push.)
fdir='([A-Za-z0-9_./@+][A-Za-z0-9_./@+-]*)'
fone='^[[:blank:]]*(cd[[:blank:]]+'$fdir'[[:blank:]]*&&[[:blank:]]*)?git([[:blank:]]+-C[[:blank:]]+'$fdir')?[[:blank:]]+push([[:blank:]]+(-q|--quiet))?[[:blank:]]+--force-with-lease([[:blank:]]+--force-if-includes)?([[:blank:]]+(-q|--quiet))?[[:blank:]]+origin[[:blank:]]+([A-Za-z0-9][A-Za-z0-9._-]*)([[:blank:]]+2>&1)?([[:blank:]]*\|[[:blank:]]*tail([[:blank:]]+-n)?([[:blank:]]+-?[0-9]+)?)?[[:blank:]]*$'
# A PR's head in another repository (a fork that lets maintainers edit it), on a relay naming the PR: `git push
# --force-with-lease=REF:SHA [--force-if-includes] https://github.com/OWNER/REPO[.git] SRC:REF`, alone, the lease
# pinned to the PR's head commit. The PR: the one open in origin's GitHub repository from that repository's REF; its
# action "force-push BASE#N with SRC's full sha", relayed like a merge (the relay gate below).
fork='^[[:blank:]]*git[[:blank:]]+push[[:blank:]]+--force-with-lease=([A-Za-z0-9][A-Za-z0-9._/-]*):([0-9a-f]{40})([[:blank:]]+--force-if-includes)?[[:blank:]]+(https://github\.com/|git@github\.com:)([A-Za-z0-9._-]+)/([A-Za-z0-9._-]+)[[:blank:]]+([A-Za-z0-9][A-Za-z0-9._/-]*):([A-Za-z0-9][A-Za-z0-9._/-]*)[[:blank:]]*$'
fpush=
if [[ $cmd =~ $fpre ]] && [[ $raw =~ $fork ]]; then
  fref=${BASH_REMATCH[1]} flease=${BASH_REMATCH[2]} fown=${BASH_REMATCH[5]} frep=${BASH_REMATCH[6]%.git} fdst=${BASH_REMATCH[8]}
  furl=${BASH_REMATCH[4]}${BASH_REMATCH[5]}/${BASH_REMATCH[6]} fsrc=${BASH_REMATCH[7]} fname=${BASH_REMATCH[7]}
  fask="Send the coordinator your blocked status report with the line: needs your approval: force-push OWNER/REPO#N with SHA (origin's OWNER/REPO, not the fork's, the number of the PR whose head this is, and the full commit you push: a rebase after the yes needs a new yes). Then end your turn."
  [ "$fdst" = "$fref" ] || attended "Blocked: the lease names $fref but the push updates $fdst: name one ref. $fask"
  # The approval pins what is pushed: the action names the source commit, so another commit needs a new yes.
  fsrc=$(git -C "$cwd" rev-parse --verify -q "$fsrc^{commit}" 2>/dev/null) ||
    attended "Blocked: the push's source $fname isn't a commit in $cwd. $fask"
  # git push resolves the source under refs/ first (a branch, tag or remote ref of that name), rev-parse reads a full sha
  # as itself and a top-level ref (.git/NAME, HEAD, ORIG_HEAD) first: a ref there at another commit sends that one.
  [ -z "$(git -C "$cwd" for-each-ref --format='%(objectname)' "refs/$fname" "refs/*/$fname" "refs/remotes/$fname/HEAD" 2>/dev/null | grep -vxF "$fsrc")" ] ||
    attended "Blocked: a ref here named $fname is at another commit than $fsrc, so git push may send that one: delete or move it. $fask"
  # Git may send a URL elsewhere: a remote named by it (remote.<URL>.pushurl), or a url.*.insteadOf/pushInsteadOf
  # rewrite of it other than between GitHub's https and ssh prefixes.
  # shortcut: core.sshCommand, GIT_SSH_COMMAND or a pre-push hook can still send it elsewhere (a text check, not a
  # sandbox); check them too if a session is ever seen setting one.
  [ -z "$(git -C "$cwd" config --get-regexp '^remote\..*[:/].*\.' 2>/dev/null)" ] ||
    attended "Blocked: a remote is configured under a URL's name, so this push may go to another repository than it names. $fask"
  gp=' https://github.com/ git@github.com: ssh://git@github.com/ '
  # (-z: a record is "KEY\nVALUE", so a URL with a space in the key's base stays whole)
  while IFS= read -r -d '' k; do
    v=${k#*$'\n'} k=${k%%$'\n'*} k=${k#url.} k=${k%.*}
    [[ $furl != "$v"* ]] || [[ $gp == *" $v "* && $gp == *" $k "* ]] ||
      attended "Blocked: url.$k.insteadOf (or pushInsteadOf) $v rewrites this push's URL, so it may go to another repository than it names. $fask"
  done < <(git -C "$cwd" config -z --get-regexp '^url\..*insteadof$' 2>/dev/null || :)
  fbase=$(git -C "$cwd" config --get remote.origin.url 2>/dev/null) || fbase=
  [[ $fbase =~ ^(https://github\.com/|git@github\.com:|ssh://git@github\.com/)([A-Za-z0-9._-]+/[A-Za-z0-9._-]+)$ ]] ||
    attended "Blocked: a force-push to another repository's PR head is read against origin's GitHub repository, and origin here is ${fbase:-unset}. $fask"
  fbase=${BASH_REMATCH[2]%.git}
  # A head in origin's own repository is a branch there (a teammate's), not a fork's: the relay names only the PR.
  [ "$(tr A-Z a-z <<<"$fown/$frep")" != "$(tr A-Z a-z <<<"$fbase")" ] ||
    attended "Blocked: $fown/$frep is origin's own repository, not a fork: a relay covers only a fork's PR head, so a force-push to a branch here needs the user in this session."
  # (owner and repo hold only [A-Za-z0-9._-]: safe inside the jq string)
  # shortcut: gh pr list returns 30, so with more open PRs from forks' same-named ref (main, patch-1) the right one may
  # be cut off and the push refused (never wrongly allowed); raise -L if that is ever seen.
  fpr=$(gh pr list -R "$fbase" --head "$fref" --state open --json number,headRepositoryOwner,headRepository,headRefOid \
    -q ".[] | select((.headRepositoryOwner.login | ascii_downcase) == \"$(tr A-Z a-z <<<"$fown")\" and (.headRepository.name | ascii_downcase) == \"$(tr A-Z a-z <<<"$frep")\") | \"\(.number) \(.headRefOid)\"" 2>/dev/null) || fpr=
  [[ $fpr =~ ^([0-9]+)\ ([0-9a-f]{40})$ ]] ||
    attended "Blocked: force-push to $fown/$frep $fref: no one open PR in $fbase from it (gh pr list: ${fpr:-none}). $fask"
  [ "${BASH_REMATCH[2]}" = "$flease" ] ||
    attended "Blocked: the lease's commit $flease isn't the head of $fbase#${BASH_REMATCH[1]} (${BASH_REMATCH[2]}): fetch it and rebase on it first. $fask"
  fpush=${BASH_REMATCH[1]}
elif [ -z "$unco" ] && [[ $cmd =~ $fpre || $alld =~ $fpre ]]; then
  # (no relay or grant is read on this path: only the user in this session, or the user running it, passes it)
  fask="No relay covers it: only the user approves it in this session, or runs it themselves. Hand them the exact command with hand_command, say so in your blocked status report to the coordinator, and end your turn."
  [[ $raw =~ $fone ]] || attended "Blocked: a force-push runs without the user only as \`git push --force-with-lease --force-if-includes origin <this session's name>\`, alone (or after cd DIR &&, with git -C DIR, -q, or a trailing 2>&1 | tail), while that branch's PR is open. $fask"
  fb=${BASH_REMATCH[10]} fd1=${BASH_REMATCH[2]} fd2=${BASH_REMATCH[4]}
  # where git runs it: the cwd, then cd DIR, then -C DIR
  fd=$(cd "$cwd" 2>/dev/null && cd "${fd1:-.}" 2>/dev/null && cd "${fd2:-.}" 2>/dev/null && pwd) ||
    attended "Blocked: force-push to $fb: no folder ${fd2:-$fd1} from $cwd. $fask"
  me=$(jq -r 'select(.type == "agent-name") | .agentName // empty' "$tp" 2>/dev/null | tail -1)
  [ -n "$me" ] && [ "$fb" = "$me" ] || attended "Blocked: force-push to $fb: a session force-pushes only its own branch, the one named after it (${me:-this session is unnamed}). $fask"
  [ -z "$(cd "$fd" 2>/dev/null && { git config --get-all remote.origin.push; git config --get remote.origin.mirror; })" ] ||
    attended "Blocked: origin has a push refspec or mirror configured, so this force-push may update more than $fb. $fask"
  # The PR's author is the gh user: a teammate's open PR from a branch of the same name stays theirs.
  fs=$(cd "$fd" 2>/dev/null && gh pr view "$fb" --json state,author --jq '.state + " " + .author.login' 2>/dev/null) || fs=
  fu=$(cd "$fd" 2>/dev/null && gh api user --jq .login 2>/dev/null) || fu=
  [ -n "$fu" ] && [ "$fs" = "OPEN $fu" ] ||
    attended "Blocked: force-push to $fb: no open PR from it that ${fu:-the gh user} opened (gh pr view $fb: ${fs:-none}). $fask"
  decide allow "This session's own branch $fb, whose PR is open: a force-push after a rebase needs no approval."
fi
# A landing by fast-forward (session-status --land BRANCH, worker.md) is gated as a merge: its action is "merge
# BRANCH", relayed as "merge BRANCH (<this session's name>)". Seen where a command starts, after any of fpre's command
# words (env, then, bash -c …); it must run alone. (No quote before it: uq below reads bash -c '…' with quotes dropped.)
lpre='(^|[;&|({`]|'$'\n'')[[:space:]]*'$fwrap'([^[:space:]]*/)?session-status[[:space:]]+--land([[:space:]]|$)'
# vend: what ends a verb or option where a shell reads the text: a blank or an operator glued to it (create>log).
# lany, lvar: a landing or a link send|renew behind eval or source, or whose command is a variable or $(…) ($X --land main, $X land main; counted only when
# the command names session-status or a wrapper). Both are matched only on text a shell reads (live, inner, below).
# shortcut: session-status lands only on --land as its first word (--land=X and --verbose --land X exit 2,
# unknown option), so only that is matched.
# lopt: that first word comes from an expansion, and the word land can reach it: lset, a variable or loop set to it
# (X=land, X=${1:-land}, for X in land); lself, in the word itself (${Z:-land}, $(echo land)); or, for a "$@" or $1
# (larg), lfirst, as the first argument of a function, set -- or sh -c. Any other land beside swarm $area (a grep
# pattern, a file, a document's text) passes. A backtick counts only where the word starts: later it closes a mention
# (`swarm land` in a document).
# shortcut: not seen, since each needs the shell's own evaluation: the word built from pieces (X=la; swarm ${X}nd main),
# read from a file or input, or set by printf -v; the CLI and the word both from variables (C=swarm; X=land; $C $X main,
# or a project's own wrapper: p-status $X main); session-status $X main alone (no earlier Bash call leaves X set); and an
# alias (alias s=swarm; s land main runs no alias, but eval 's land main' after it does in zsh). Gate in swarm land
# itself if one is ever seen.
vend='([[:space:];&|<>)]|$)'
lverb='(land|link[[:space:]]+(send|renew))'$vend; [ -z "$unco" ] || lverb='link[[:space:]]+(send|renew)'$vend
lany='(^|[;&|({`]|'$'\n'')[[:space:]]*'$fwrap'((builtin[[:space:]]+)?(eval|source|\.)[[:space:]]+'$fwrap')?'
lvar=$lany'([^[:space:]]*[$`][^[:space:]]*|\$\([^)]*\)[^[:space:]]*|`[^`]*`[^[:space:]]*)[[:space:]]+(--)?'$lverb
lcli=$lany'([^[:space:]]*/)?session-status[[:space:]]+' lwe='(--)?land([^A-Za-z0-9-]|$)'
lopt=$lcli'(-*`|[^[:space:];&|<>`]*[$])' larg=$lcli'[^[:space:];&|<>`]*[$][{_]?[@*0-9]'
lself=$lcli'([^[:space:];&|<>`]*[$][^[:space:];&|<>]*[^A-Za-z0-9_]|-*([$][(]|`)[^)`;&|<>]*[^A-Za-z0-9_`])'$lwe
lset='[A-Za-z0-9_]=([(]|[$][{_][^}[:space:];&|<>]*[-=])?'$lwe'|(^|[[:space:];])for[[:space:]]+[A-Za-z0-9_]+[[:space:]]+in[[:space:]]+([^;&|<>]*[[:space:]])?'$lwe
lfirst='(^|[;&|({`]|'$'\n'')[[:space:]]*([^[:space:];&|<>]+|set[[:space:]]+--|[^;&|<>]*[[:space:]]-[a-z]*c[[:space:]]+[^[:space:]]+([[:space:]]+[^[:space:];&|<>]+)?)[[:space:]]+'$lwe
lany+='([^[:space:]]*/)?session-status[[:space:]]+--'$lverb
# (lone takes [[:blank:]], as fone does: a newline between its words makes two commands.)
lone='^[[:blank:]]*(bash[[:blank:]]+)?([^[:space:];&|<>`$]*/)?session-status[[:blank:]]+--land[[:blank:]]+([A-Za-z0-9._/#-]+)[[:blank:]]*$'
landing=
if [ -z "$unco" ] && [[ $(sa "$cmd") =~ $lpre || $(sa "$alld") =~ $lpre ]]; then
  [[ $sraw =~ $lone ]] || decide deny "Blocked: run swarm land BRANCH (or OWNER/REPO#N) alone, as its own command, so the approval hook can name it."
  landing=${BASH_REMATCH[3]}
fi
if [ -z "$landing$fpush" ]; then   # (not indented: the rest of the command parsing, up to the relays)
# Text given to a command is text, not calls, only when every command in sight is one that never runs what it's
# given and the call writes no file (no > but to /dev/null or &N; a file written could be run by what comes next:
# a git hook, a config) and sets no variable (GIT_EDITOR=bash git commit, X=bash; …, printf -v). An allowlist, so
# anything else (a shell, awk, a variable, a path or `.` as the command, read, set, sudo, sort, uniq, tee) fails
# closed. git counts only as git [-C DIR] [--no-pager] add|commit|status|log|diff|show|branch|push|fetch, not with
# --output, and push/fetch not with --r…, --e…, --u… (-c, aliases, other subcommands can run text); npx only for the
# four CLIs (bitbucketdc, forgejo, jiradc, msgraph; any npm scope); rg not with --pre; and those (git push|fetch|log|diff|show,
# rg, printf) with no word the shell could rewrite into an option (below). Shared by both passes.
SAFE=' cat echo printf grep egrep fgrep rg git claude head tail wc ls cd mkdir touch test [ true false cut tr diff jq gh bitbucketdc-cli forgejo-cli jiradc-cli msgraph '
# lex(S): S with quoting resolved: quote marks dropped, and each separator, < and ( inside quotes made `_` (an escape: char 1; a $ in "…" kept), so what
# is left splits into commands as the shell would (unclosed quote: the rest counts as quoted). A # at a word start
# becomes its own command `#`, which safe() refuses: where a comment starts (x\ #y, ${x/ #/}) is the shell's call,
# so a command with one is read whole. safe(U[, CAT]): every command in lexed text U starts with a SAFE word (after
# prefixes like env, then, while), as above; with CAT, every command is cat, and it may write files.
awklib='
function lex(s,   o, c, j, n, iq) { o = ""; iq = ""; n = length(s)
  for (j = 1; j <= n; j++) { c = substr(s, j, 1)
    if (iq == "" && c == "\\" || iq == "\"" && c == "\\") { o = o sprintf("%c", 1); j++; continue }
    if (iq == "" && c == "#" && (j == 1 || substr(s, j - 1, 1) ~ /[ \t\n;|&()]/)) { o = o ";#"; continue }
    if (iq == "") { if (c == "\"" || c == Q) iq = c; else o = o c; continue }
    if (c == iq) { iq = ""; continue }
    # "…$x" expands and "…`cmd`" runs cmd: kept, so safe() sees them (its ( still becomes _: the scan below keeps a "…$(")
    if (iq == "\"" && (c == "`" || c == "$")) { o = o c; continue }
    # quoted glob and brace characters are text too, so safe() sees only live ones; a quoted blank is char 3, so a
    # quoted run stays one word (claude "Use --plugin-dir x" names no option)
    o = o (c ~ /[;|&()<>`$\n{}*?[^]/ ? "_" : c ~ /[ \t]/ ? sprintf("%c", 3) : c) }
  LQ = iq; return o }
# qat(S, P): the quote open at char P of S ("" none, a backslash when an escape takes char P)
function qat(s, p,   j, c, iq) { iq = ""
  for (j = 1; j < p; j++) { c = substr(s, j, 1)
    if (iq != Q && c == "\\") { if (++j >= p) return c; continue }
    if (iq == "") { if (c == "\"" || c == Q) iq = c } else if (c == iq) iq = "" }
  return iq }
function safe(u, cat,   n, seg, x, m, w, y, t, z, M) {
  # a space before each separator, so a redirect target is a whole word: >&2hook writes the file 2hook
  if (!cat) { gsub(/[;|&)]/, " &", u); gsub(/&?[0-9]*>>?[ \t]*(&[0-9]+|&-|\/dev\/null)([ \t]|$)/, " ", u); if (u ~ />/) return 0 }
  # a word M ends a command whose words a `…` or $(…) goes on (git push `echo --exec=sh`)
  M = sprintf("%c", 2); gsub(/`|\$\(/, " " M "&", u)
  n = split(u, seg, /[;|&()`\n]|\$\(/)
  for (x = 1; x <= n; x++) { m = split(seg[x], w, /[ \t]+/); t = ""
    for (y = 1; y <= m; y++) { if (w[y] == "" || w[y] == M || index(PRE, " " w[y] " ")) continue
      if (w[y] ~ /^[A-Za-z_][A-Za-z0-9_]*=/) return 0
      t = w[y]; break }
    if (t == "") continue
    # it stores its stdin as an inbox message (a forwarded worker message), never runs it
    if (t ~ /\/skills\/orchestrating-sessions\/session-status$/ && w[y + 1] == "--inbox-add") continue
    if (t ~ /\/skills\/orchestrating-sessions\/swarm$/ && w[y + 1] == "inbox" && w[y + 2] == "add") continue
    # it writes a feedback case whose evidence may quote a gated command, never runs it
    if (t == PROOT "/skills/orchestrating-sessions/feedback" && w[y + 1] == "add") continue
    if (cat && t != "cat") return 0
    if (t == "npx") { for (y++; w[y] == "-y" || w[y] == "--yes"; y++); t = w[y]; sub(/@[^@\/]*$/, "", t); sub(/^@[^\/]*\//, "", t)
      if (t !~ /^(bitbucketdc|forgejo|jiradc|msgraph)-cli$/) return 0 }
    if (t == "rg" && seg[x] ~ /--pre/ || t == "printf" && seg[x] ~ /(^|[ \t])-v/) return 0
    # claude --settings, --mcp-config, --plugin-dir or --agents (or a prefix of one; --agent only names an agent)
    # gives the child hooks, servers or plugins that run commands this hook never sees: their JSON is code, not text
    if (t == "claude") { if (seg[x] ~ /(^|[ \t])--(s(e(t(t(i(n(gs?)?)?)?)?)?)?|m(c(p(-(c(o(n(f(ig?)?)?)?)?)?)?)?)?|p(l(u(g(i(n(-(d(ir?)?)?)?)?)?)?)?)?|a(g(e(n(ts)?)?)?)?)([= \t]|$)/) return 0
      # and a word the shell could rewrite into one: an escape, brace, glob or $ where it starts or in an --s/--m/--p/--a
      # word (-\-settings, --sett{ings,}, --set*, --settings$_), or $_ (echo --settings=…; claude $_)
      for (z = y + 1; z <= m; z++)
        if (w[z] ~ ("^-?-?[" sprintf("%c", 1) "{}*?[]|^--?[$]|^--[smpa].*[" sprintf("%c", 1) "{}*?[$]") || w[z] ~ /\$(_|\{_\})([^A-Za-z0-9_]|$)/) return 0 }
    # -C DIR: a DIR the shell rewrites (-C {.,-c,core.sshCommand=sh}) adds a -c before the subcommand
    if (t == "git") { for (y++; w[y] == "-C" || w[y] == "--no-pager"; y += w[y] == "-C" ? 2 : 1)
        if (w[y] == "-C" && (index(w[y + 1], "$") || w[y + 1] ~ ("[" sprintf("%c", 1) "{}*?[]"))) return 0
      if (!index(" add commit status log diff show branch push fetch ", " " w[y] " ") || seg[x] ~ /--output/) return 0 }
    # Where an option runs or writes (git push/fetch --exec, log/diff/show --output, rg --pre, printf -v), a word the
    # shell rewrites could become one the checks miss: \--exec, $'--exec', $x, `…`, --{output=f,}, a glob (* matches a
    # file named --exec=sh). Refused: a word holding a $ (origin$_ splits into origin --exec=sh), starting with an
    # escape, a brace or a glob (^ too: zsh extendedglob), or a dash word holding one.
    if (t == "git" && index(" push fetch log diff show ", " " w[y] " ") || t == "rg" || t == "printf") {
      # shortcut: M also marks a closing backtick, so `git log -1` beside a gated mention fails closed too
      if (index(seg[x], M)) return 0
      for (z = y + 1; z <= m && (t != "printf" || z == y + 1); z++)
        if (index(w[z], "$") || w[z] ~ ("^[" sprintf("%c", 1) "{}*?[^]") || w[z] ~ ("^-.*[" sprintf("%c", 1) "{}*?[]")) return 0 }
    if (t == "git") {
      # git takes any unique prefix: --rec(eive-pack), --exe(c), --upl(oad-pack) run a command
      if ((w[y] == "push" || w[y] == "fetch") && seg[x] ~ /(^|[ \t])--[reu]/) return 0 }
    if (!index(SAFE, " " t " ")) return 0 }
  return 1 }
# ghcall(S, G): 1 when S (a command, heredoc bodies dropped) may run G (gh, for the variable-set and pipe rules; the
# other CLIs, for reading their verbs in quoted text). Said of gh, the same for them: a gh word
# (or a path ending /gh) in a command that is not one only reading its words (READ: grep, printf, ls, …), a command
# that re-reads text (a shell, eval, xargs, a $variable as the command), or quoting it cannot read ($'"'"'…'"'"', a comment,
# an open quote, a "…" inside "$(…)", a case inside "$(…)" whose ) ends no $(…)). A quoted run of words is text to a
# READ command; to any other (watch "gh …", env -S "gh …") one naming gh counts. A quoted single word stays ("gh",
# g'"''"'h), and so does the code of a $(…) or `…` inside "…", which runs.
function ghcall(s, g,   n, j, c, o, iq, ret, w, dq, bt, ds, seg, x, m, wd, y, z, t) {
  o = ""; iq = ""; ret = ""; n = length(s)
  for (j = 1; j <= n; j++) { c = substr(s, j, 1)
    # code: outside quotes ("") or a $(…)/`…` inside "…" ("$")
    if (iq == "" || iq == "$") {
      if (c == "\\") { c = substr(s, ++j, 1); o = o (c == "\n" ? "" : c); continue }
      if (c == Q || c == "\"") { if (c == Q && substr(s, j - 1, 1) == "$") return 1; ret = iq; iq = c; w = ""; continue }
      if (c == "#" && (j == 1 || substr(s, j - 1, 1) ~ /[ \t\n;|&()]/)) return 1
      if (iq == "$" && (bt ? c == "`" : (c == ")" && !--dq) || (c == "(" && !++dq))) { o = o c " "; iq = "\""; ret = ""; continue }
      o = o (c == "\n" ? " ; " : c); continue }
    if (iq == Q) { if (c == Q) { o = o (w !~ /[ \t\n]/ ? w : w ~ ("(^|[^A-Za-z0-9_.-])" g "([^A-Za-z0-9_.-]|$)") ? "_GHQ_" : "_"); iq = ret } else w = w c; continue }
    # in "…"
    if (c == "\\") { w = w substr(s, ++j, 1); continue }
    if (c == "\"") { o = o (w !~ /[ \t\n]/ ? w : w ~ ("(^|[^A-Za-z0-9_.-])" g "([^A-Za-z0-9_.-]|$)") ? "_GHQ_" : "_"); iq = ret; continue }
    if (c == "$" && substr(s, j + 1, 1) == "(" || c == "`") { if (ret != "") return 1
      bt = c == "`"; if (!bt) j++; dq = 1; ds = 1; o = o " " (bt ? "`" : "$("); iq = "$"; w = w " "; continue }
    w = w c }
  if (iq != "" || ds && s ~ /(^|[^A-Za-z0-9_])case[ \t]/) return 1
  gsub(/\$\(/, ";", o); n = split(o, seg, /[;|&(){}`]/)
  for (x = 1; x <= n; x++) { m = split(seg[x], wd, /[ \t]+/); t = ""
    for (y = 1; y <= m; y++) { if (wd[y] == "" || index(PRE, " " wd[y] " ") || wd[y] ~ /^[A-Za-z_][A-Za-z0-9_]*(\[[^]]*\])?\+?=/) continue
      t = wd[y]; break }
    if (t == "") continue
    if (t ~ /^(\$|\.$)/) return 1
    for (z = y; z <= m; z++) if (wd[z] ~ /^(eval|source|sh|bash|zsh|dash|ksh|fish|python3?|perl|ruby|node|xargs|awk|exec|coproc)$/) return 1
    if (index(READ, " " t " ")) continue
    if (index(seg[x], "_GHQ_")) return 1
    for (z = y; z <= m; z++) if (wd[z] ~ ("(^|/)" g "([<>]|$)")) return 1 }
  return 0 }'
# PROOT: this plugin's own folder, so only its feedback script counts, not one a session wrote under that name.
awkv=(-v "PROOT=${here%/hooks}" -v "SAFE=$SAFE" -v "PRE= env command time nohup rtk proxy then do else ! { } if elif while until done fi esac " -v "READ= echo printf grep egrep fgrep cat head tail wc ls cd mkdir touch test [ [[ cut tr diff jq " -v "Q='" -v "ID=[A-Za-z_][A-Za-z0-9_]*")
# Heredoc bodies (cat > f <<EOF … EOF) are text, not commands: dropped when nothing but cat (or session-status --inbox-add) runs in the command
# without them; else the command is printed whole, its bodies unlexed, and the first line says 1 (opaque: the scan below
# reads it all), then ghcall of the command without its bodies, for gh and for the other CLIs (1 too when they can't be read, or something beside them could run one). A << inside quotes, in (( )) arithmetic, in a <<< here-string or on a line going on with \, or with
# no terminator isn't taken as a heredoc. One whose delimiter isn't a plain word, beside a second << on its line, or
# with an unquoted delimiter and a $( or ` in its body, isn't either, and makes the command opaque.
cmd=$(printf '%s\n' "$cmd" | awk "${awkv[@]}" "$awklib"'
  { L[NR] = $0 } END { i = 1; LQ = ""; q = ""; n = 0; cut = 0
    while (i <= NR) { line = L[i++]
      s = q line; u = lex(s); q = LQ   # a quote still open goes on to the next line
      O[++n] = line; lc = s
      if (q != "" || u ~ /\(\(|<<</ || match(line, /\\+$/) && RLENGTH % 2 || gsub(/<</, "&", u) != 1) continue
      # The delimiter, read from the raw line as bash does, at its one << outside quotes and escapes (not a quoted
      # "<<E" beside a split <''<): a plain word, bare or in one pair of quotes, then a blank, a separator or the
      # end. Anything else (E;F, E F, E$(x), \E, E"x") is a heredoc this cannot read: the command is opaque, since its
      # body read as commands could open a quote (it'\''s) that hides the lines after it.
      if (gsub(/<</, "&", lc) != 1 || !match(s, "<<-?[ \t]*(" ID "|" Q ID Q "|\"" ID "\")([ \t;|&<>)]|$)") || qat(s, RSTART) != "") { bad = 1; continue }
      h = substr(s, RSTART + 2, RLENGTH - 2); dash = h ~ /^-/; quoted = index(h, Q) || index(h, "\"")
      sub(/^-?[ \t]*/, "", h); gsub(/[^A-Za-z0-9_]/, "", h)
      for (k = i; k <= NR; k++) { t = L[k]; if (dash) sub(/^\t+/, "", t); if (t == h) break }
      if (k > NR) continue
      # the body of an unquoted delimiter runs its $(…) and backticks (char 96): read as commands, and opaque as above
      if (!quoted) { for (x = i; x < k && L[x] !~ /\$\(/ && !index(L[x], sprintf("%c", 96)); x++); if (x < k) { bad = 1; continue } }
      for (; i <= k; i++) { O[++n] = L[i]; B[n] = 1 }
      cut = 1 }
    d = ""; for (x = 1; x <= n; x++) if (!B[x]) d = d O[x] "\n"
    # for ghcall, the bodies are text only when every command beside them is safe() (a file redirect allowed): else
    # one could run a body (osascript <<E, a script cat writes and the next command runs)
    hd = lex(d); gsub(/[0-9]*>>?[ \t]*[^ \t;|&()<>]+/, " ", hd)
    op = bad || cut && !safe(lex(d), 1); x = bad || op && !safe(hd)
    print op " " (x || ghcall(d, "gh")) " " (x || ghcall(d, "(bitbucketdc-cli|forgejo-cli|jiradc-cli|msgraph(-cli)?)")) " " length(d); printf "%s", d
    for (x = 1; x <= n; x++) if (op || !B[x]) print O[x] }') || exit 1
opaque=${cmd:0:1} ghcall=${cmd:2:1} clicall=${cmd:4:1} code=${cmd%%$'\n'*} cmd=${cmd#*$'\n'}
n=${code##* } code=${cmd:0:$n} cmd=${cmd:$n}   # code: the command without its heredoc bodies
# The msgraph CLI by name: msgraph, a path to it, or its npx package; not a file named after it (msgraph-body.md).
msw='(^|[^A-Za-z0-9_.-])msgraph(-cli)?(@[^[:space:]]*)?'
# Its commands that send or forward under the user's name (a mail rule can forward, a file grant mails an invite).
msv='(message[[:space:]]+(send|update)|mail[[:space:]]+((draft|scheduled)[[:space:]]+)?(send|reply|forward)|mail[[:space:]]+rule[[:space:]]+(create|update)|calendar[[:space:]]+(create|update|cancel|respond)|file[[:space:]]+grant)([[:space:]]|$)'
ops='bitbucketdc-cli[^[:space:]]*.*[[:space:]]pr[[:space:]]+(merge|create|comment[[:space:]]+(create|reply|update))([[:space:]]|$)|forgejo-cli[^[:space:]]*.*[[:space:]]pr[[:space:]]+(merge|review|create|comment[[:space:]]+(create|update))([[:space:]]|$)|jiradc-cli[^[:space:]]*.*[[:space:]]issue[[:space:]]+comment[[:space:]]+(create|update)([[:space:]]|$)|'"$msw"'[[:space:]](.*[[:space:]])?'"$msv"
# msgraph named through a variable or $(…) ($(which msgraph), M=msgraph), or a send verb right after a variable or
# $(…) ($M mail send, "$bin" message send: a wrapper whose name isn't known here).
msind='(=["'"'"']?|\$\(|`)[[:space:]]*((which|command[[:space:]]+-v|type[[:space:]]+-p)[[:space:]]+)?([^[:space:]]*/)?msgraph(-cli)?([^A-Za-z0-9_.-]|$)|\$[^[:space:]]*[[:space:]]+'"$msv"
ghw='(^|[^A-Za-z0-9_.-])gh([^A-Za-z0-9_.-]|$)'
# gh, then pr/issue and a merge, comment or review, or api, in the same command (flags may sit between): what a gated
# gh call looks like (and a gh stack verb that opens, lands or drops PRs, or runs something, and a release, workflow or
# run verb that writes). gh pr view or gh issue list don't.
# (new, gh's alias of create, and pr edit, revert and close only right after pr/issue or a flag there: after another
# word each is a common one. What follows such a flag isn't told apart, as a quoted title's words can't be:
# gh pr -R o/r list --search new counts, as with the word create. That denies it only in a command with a gh mention
# the walk can't read: bash -c, a path docs/gh/x.)
ghops='(^|[^A-Za-z0-9_.-])gh([^A-Za-z0-9_.-][^|;&]*[[:space:]]|[[:space:]]+)((pr|issue)([[:space:]][^|;&]*)?[[:space:]](merge|comment|review|create)|pr([[:space:]]+-[^|;&]*)?[[:space:]]+(edit|revert|close[[:space:]]([^|;&]*[^|;&A-Za-z0-9_./-])?(-(-comment|[A-Za-z]*c)|[{$`])[^|;&]*)|(pr|issue)([[:space:]]+artifact)?([[:space:]]+-[^|;&]*)?[[:space:]]+new|stack([[:space:]][^|;&]*)?[[:space:]](submit|link|merge|unstack|delete|alias|feedback)|release([[:space:]][^|;&]*)?[[:space:]](create|new|edit|delete|delete-asset|upload)|workflow([[:space:]][^|;&]*)?[[:space:]](run|enable|disable)|run([[:space:]][^|;&]*)?[[:space:]]rerun|api)([[:space:]]|$)'
# gh named through a variable or $(…): x=gh, $(which gh), `command -v gh`, and read as a file: bash <(gh …).
ghind='(=["'"'"']?|\$\(|`|[<>=]\()[[:space:]]*((which|command[[:space:]]+-v|type[[:space:]]+-p)[[:space:]]+)?([^[:space:]]*/)?gh([^A-Za-z0-9_.-]|$)'
# A read-only gh call (pr view|checks, run watch, …), as landing a PR polls it: chained with the merge (then it
# doesn't count as one more call), and in "$(…)" tested by [ ], [[ ]], test or case, in a wait loop too: there its
# output (a PR body, a diff, which others write) is only compared, never run; and in $(…) as an argument on a line of
# plain echo calls, only printed (below). Anywhere else (x=$(…), which $x could run, echo's output in $(…), a pipe, eval, a shell) it is
# still denied as indirect.
# shortcut: a known list of re-parsing commands (eval, shells, interpreters); add one if it shows up.
ghreparse='(^|[^A-Za-z0-9_.-])(eval|source|sh|bash|zsh|dash|ksh|fish|python3?|perl|ruby|node|xargs|awk)([^A-Za-z0-9_.-]|$)'
ghro='[[:space:]]+((pr|issue)[[:space:]]+(view|checks|list|status|diff)|run[[:space:]]+(view|list|watch)|repo[[:space:]]+view)([^A-Za-z0-9_.-]|$)'
# One line: continuations joined as bash joins them (-\<nl>-exec is --exec; a line ending \\ goes on to no next
# line), other newlines made command separators.
# (awk, not ${cmd//"$nl"/ ; }: bash 3.2's replace-all is quadratic, minutes on a 50 KB heredoc.)
oneline() { awk 'NR > 1 { printf "%s", (c ? "" : " ; ") } { c = match($0, /\\+$/) && RLENGTH % 2; if (c) sub(/\\$/, ""); printf "%s", $0 }'; }
# The start lines' own headless-browser setting (lib.sh headless_flag, as %q prints it) runs nothing: read as a harmless
# word, so the --settings checks below don't refuse a start whose brief names gh. Its quotes and escapes are whole pairs,
# so the quoting around it reads the same. Only as a whole word: with more after it, it is a path to a settings file.
cmd=$(printf '%s\n' "$cmd" | awk '{ gsub(/ --settings=\\[{]\\"env\\":\\[{]\\"PLAYWRIGHT_MCP_HEADLESS\\":\\"true\\"\\[}]\\[}]([[:space:]]|$)/, " --name=x "); print }' | oneline) || exit 1
# What the CLI mentions are counted in: the command without its quoted runs of words (a grep pattern, a commit
# message, a prompt), which are arguments, not calls. A quoted single word stays (gh "pr" merge), and so do a value
# (X='npx cli', run as $X later) and a "…" holding $( or `, which the shell runs. A command that isn't all safe()
# (a plugin script, $S/feedback brief … 'a gh comment relay') drops them too when inert() says every command in it
# is one that never runs its text: then, or when the quoting can't be read (an open quote, a comment, $'…'), the whole
# command counts.
scan=$(printf '%s' "$cmd" | awk "${awkv[@]}" -v q="'" -v opaque="$opaque" "$awklib"'
# inert(U): lexed U is only commands that never run their arguments: plain NAME=VALUE (a literal path) on their own,
# the scripts of this plugin (by path or $NAME/… with NAME set so before), and safe() ones; no input (<, <<<), no $(…)
# or `…`, no redirect but to /dev/null or &N. An allowlist: a re-parser it does not know fails closed.
# An assignment may change what a later command does (an exported GIT_EDITOR, PATH): names that steer a tool are
# refused, and after any assignment only echo, printf, true, false, test or [ may follow beside the plugin scripts.
function inert(u,   r, n, seg, x, m, w, y, t, k, val, asg) {
  if (index(u, "<") || index(u, "`") || index(u, "$(")) return 0
  r = u; gsub(/&?[0-9]*>>?[ \t]*(&[0-9]+|&-|\/dev\/null)([ \t;|&)]|$)/, " ", r); if (r ~ />/) return 0
  n = split(u, seg, /[;|&()\n]/)
  for (x = 1; x <= n; x++) { m = split(seg[x], w, /[ \t]+/)
    for (y = 1; y <= m && (w[y] == "" || index(PRE, " " w[y] " ")); y++);
    if (y > m) continue
    if (w[y] ~ /^[A-Za-z_][A-Za-z0-9_]*=/) {
      for (; y <= m; y++) { if (w[y] == "") continue
        if (w[y] !~ /^[A-Za-z_][A-Za-z0-9_]*=[A-Za-z0-9_.\/-]*$/) return 0
        k = w[y]; sub(/=.*/, "", k)
        if (k ~ /^(PATH|HOME|IFS|ENV|BASH_ENV|CDPATH|SHELLOPTS|BASHOPTS|PS4)$|^(GH_|GIT_|CLAUDE_|LD_|DYLD_|XDG_)/) return 0
        val[k] = substr(w[y], length(k) + 2); asg = 1 }
      continue }
    t = w[y]
    if (match(t, /^[$][A-Za-z_][A-Za-z0-9_]*/) || match(t, /^[$][{][A-Za-z_][A-Za-z0-9_]*[}]/)) {
      k = substr(t, 1, RLENGTH); gsub(/[^A-Za-z0-9_]/, "", k); if (!(k in val)) return 0
      t = val[k] substr(t, RLENGTH + 1) }
    if (index(t, PROOT "/skills/") == 1 && t !~ /\/\.\.(\/|$)/ && !index(t, "$")) continue
    if (asg && w[y] !~ /^(echo|printf|true|false|test|\[)$/ || !safe(seg[x])) return 0 }
  return 1 }
{ s = s (NR > 1 ? "\n" : "") $0 } END {
  if (opaque) { printf "%s", s; exit }
  full = s; ok = safe(u = lex(s))
  if (!ok && (LQ != "" || index(u, ";#") || index(s, "$" q))) { printf "%s", s; exit }
  while (match(s, "[\\\\\"" q "]")) {
    out = out substr(s, 1, RSTART - 1); c = substr(s, RSTART, 1); s = substr(s, RSTART + 1)
    if (c == "\\") { out = out c substr(s, 1, 1); s = substr(s, 2); continue }
    # The closing quote: for "…", the first one no backslash escapes.
    if (c == q) e = index(s, q); else { e = 0; r = s; while (match(r, /\\.|"/)) { e += RSTART + RLENGTH - 1; if (RLENGTH == 1) break; r = substr(r, RSTART + 2) } if (RLENGTH != 1) e = 0 }
    if (!e) e = length(s) + 1
    b = substr(s, 1, e - 1); s = substr(s, e + 1)
    if (b !~ /[ \t]/ || out ~ /=$/ || (c == "\"" && (index(b, "$(") || index(b, "`")))) out = out c b c
  }
  printf "%s", (ok || inert(u) ? out s : full) }') || exit 1
ghn=$(grep -oE "$ghw" <<<"$scan" | wc -l | tr -d ' ')
# Matched with quotes and backslashes dropped too, as a shell joins them, so a quoted subcommand (pr 'merge') or flag
# and a split word (g''h, "g"h, g\h, bash -c 'gh pr me\rge …') are still seen.
# (tr, not ${scan//[\"\']/}: bash 3.2's is quadratic, 11 s on a 5 KB heredoc.)
uq=$(tr -d "\"'\\\\" <<<"$scan")
ghq=$(grep -oE "$ghw" <<<"$uq" | wc -l | tr -d ' '); [ "$ghq" -le "$ghn" ] || ghn=$ghq
ghron=$(grep -oE "(^|[^A-Za-z0-9_.-])gh$ghro" <<<"$scan" | wc -l | tr -d ' ')
# Every $'…' decoded, quoted or not (alld): a gh or CLI only it shows counts too.
uqa=; [ -z "$alld" ] || { uqa=$(tr -d "\"'\\\\" <<<"$alld")
  ghq=$(grep -oE "$ghw" <<<"$uqa" | wc -l | tr -d ' '); [ "$ghq" -le "$ghn" ] || ghn=$ghq; }
# noredir: stdin without its redirects (2>&1, >log, < f), which may stand between any two words of a command.
noredir() { sed -E 's/(^|[[:space:]])[0-9]+([<>])/\1\2/g; s/&?[<>]+&?\|?[[:space:]]*(\$\([^)]*\)|`[^`]*`|[^[:space:];&|<>()`]+)/ /g'; }
# live: what the shell itself reads as code, quotes resolved (lex: a quoted blank or separator is none), no heredoc
# body, no redirects. inner: the same for each quoted run, one level down, as bash -c or eval reads it. There a verb
# may end at a glued operator (opsg, ghopsg). inner and the raw text count so only when a command here re-reads text
# (rerun): else a message or a pattern naming "gh pr create;" is only a mention.
# (An escaped plain character is that character: --l\and.)
plain() { sed -E 's/\\([A-Za-z0-9_-])/\1/g'; }
live=$(printf '%s\n' "$code" | oneline | plain | awk "${awkv[@]}" "$awklib"'{ printf "%s", lex($0) }' | noredir) || exit 1
# (Quoted: bash 5.2 reads an unquoted & in a replacement as the matched text.)
opsg=${ops//'([[:space:]]|$)'/"$vend"} ghopsg=${ghops//'([[:space:]]|$)'/"$vend"} rerun=$live
if [ "$ghcall$clicall" != 00 ] || [[ $live =~ $ghreparse ]]; then
  inner=$(printf '%s' "$scan" | awk "${awkv[@]}" "$awklib"'{ s = s (NR > 1 ? "\n" : "") $0 } END { n = length(s); iq = ""
    for (j = 1; j <= n; j++) { c = substr(s, j, 1); d = substr(s, j + 1, 1)
      if (iq == "") { if (c == "\\") { o = o c d; j++ } else if (c == Q || c == "\"") { iq = c; b = "" } else o = o c; continue }
      if (c == iq) { o = o lex(b); iq = b = ""; continue }
      if (iq == "\"" && c == "\\" && index("\"\\$`", d)) { b = b d; j++ } else b = b c }
    printf "%s", o b }' | plain) || exit 1
  rerun+=$'\n'$uq$'\n'$uqa$'\n'$inner; rerun+=$'\n'$(noredir <<<"$rerun") || exit 1
  # `…` in a shell's own text runs too; in a perl program or a message it is mostly a mention
  ! [[ $live =~ (^|[^A-Za-z0-9_.-])(eval|(ba|z|da|k)?sh([[:space:]]+([-+][A-Za-z]*[oO][[:space:]]+[A-Za-z_]+|-[^[:space:]]*))*[[:space:]]+-[a-z]*c)[[:space:]] ]] || rerun+=$'\n'$(tr '`' ';' <<<"$rerun")
fi
bbops=; { grep -qE "$ops" <<<"$uq"$'\n'"$uqa" || grep -qE "$opsg" <<<"$rerun"; } && bbops=1
ghop=; { grep -qE "$ghops" <<<"$uq"$'\n'"$uqa" || grep -qE "$ghopsg" <<<"$rerun"; } && ghop=1
# A --land the shell joins from quotes or backslashes (--l\and, '--land'), or spelled as lany and lvar say: the
# landing check above didn't see it. A link send or renew spelled so, too: the link gate above didn't.
lsa=$(sa "$rerun") || exit 1
{ { [ -z "$unco" ] && [[ $(sa "$uq") =~ $lpre || $(sa "$uqa") =~ $lpre || $lsa =~ $lself || $lsa =~ $lopt && $lsa =~ $lset || $lsa =~ $larg && $lsa =~ $lfirst ]]; } ||
  [[ $lsa =~ $lany ]] || { [[ $lsa =~ $lvar ]] && named; }; } &&
  decide deny "Blocked: run swarm land BRANCH (or OWNER/REPO#N), or swarm link send|renew …, alone, as its own plain command, so the approval hook can name it."
[ -z "$bare$unco" ] || pass   # its land was text, or it is outside coordination: nothing else in it is gated
# The same for a force flag ('-f', \-f, $'\x2df', '+main', -\<newline>f); one written plainly was decided above.
! [[ $uq =~ $fpre || $uqa =~ $fpre ]] ||
  attended "Blocked: a force-push runs without the user only as \`git push --force-with-lease --force-if-includes origin <this session's name>\`, alone and written plainly, while that branch's PR is open. No relay covers another: only the user approves it in this session, or runs it themselves. Hand them the exact command with hand_command, say so in your blocked status report to the coordinator, and end your turn."
# forgejo-cli raw with a write method: the gh api twin.
grep -qiE 'forgejo-cli[^[:space:]]*.*[[:space:]]raw[[:space:]].*--method[=[:space:]]+["'"'"']?(POST|PUT|PATCH|DELETE)' <<<"$uq" &&
  attended "Blocked: a forgejo-cli raw call that writes can't be named as an approved action. Use forgejo-cli pr merge|review|comment, or hand the user the command with hand_command."
grep -qiE "$msw"'[[:space:]](.*[[:space:]])?raw[[:space:]].*--method[=[:space:]]+["'"'"']?(POST|PUT|PATCH|DELETE)' <<<"$uq" &&
  attended "Blocked: a msgraph raw call that writes can't be named as an approved action. Use msgraph message send or mail send|reply|forward, or hand the user the command with hand_command."
grep -qE "$msind" <<<"$uq"$'\n'"$rerun" && grep -qiE "(^|[[:space:]])($msv|raw[[:space:]].*--method[=[:space:]]+(POST|PUT|PATCH|DELETE))" <<<"$uq"$'\n'"$rerun" &&
  plainer "Blocked: msgraph reached through a variable or \$(…) can't be checked by the approval hook. Run it by its name (msgraph …, or npx -y <package> …), as one plain command." expands
# claude --settings, --mcp-config, --plugin-dir or --agents (a prefix too) beside gh or a gated CLI: the child runs it as a hook
# or a server (JSON needs no spaces: "command":"gh","args":["pr","merge"]), which no PreToolUse sees. safe() keeps the
# JSON in the scan.
grep -qE '(^|[^A-Za-z0-9_.-])claude[[:space:]](.*[[:space:]])?--(s(e(t(t(i(n(gs?)?)?)?)?)?)?|m(c(p(-(c(o(n(f(ig?)?)?)?)?)?)?)?)?|p(l(u(g(i(n(-(d(ir?)?)?)?)?)?)?)?)?|a(g(e(n(ts)?)?)?)?)([=[:space:]]|$)' <<<"$uq" &&
  grep -qE "$ghw|bitbucketdc-cli|forgejo-cli|jiradc-cli|$msw" <<<"$uq" &&
  attended "Blocked: claude with --settings, --mcp-config, --plugin-dir or --agents in a command that names gh or a gated CLI gives the new session hooks or servers that run commands the approval hook never sees. Start it without them, or hand the user the command with hand_command."
# git config set for the call (git -c KEY=VALUE, --config-env, git config, a GIT_* variable) can run code (alias.*='!…',
# core.pager, core.sshCommand) whose value the scan drops or reads as words, so beside a gh it fails closed: a gh word
# (ghn) or a quoted one a command may run (ghcall). Found in the scan with quoted text and escapes made `_`, so a
# message or pattern only mentioning git -c passes, and a quoted | or ; can't hide the -c.
gq=$(sed -E 's/\\.|'"'"'[^'"'"']*'"'"'|"([^"\\]|\\.)*"/_/g' <<<"$scan")
{ [ "$ghn" -gt 0 ] || [ "$ghcall" = 1 ]; } &&
  grep -qE '(^|[^A-Za-z0-9_.-])git[[:space:]]([^;&|]*[[:space:]])?(-c[[:space:]]*[^-[:space:]=][^[:space:]=]*=|--config-env[=[:space:]]|config([[:space:]]|$))|(^|[^A-Za-z0-9_])GIT_[A-Z0-9_]*=' <<<"$gq" &&
  plainer "Blocked: git config set in a command that names gh (git -c, --config-env, git config, a GIT_* variable) can set an alias or pager that runs gh, which the approval hook can't check. Run the gh call alone, as one plain command, and the git call on its own."
[ -n "$bbops" ] || [ "$ghn" -gt 0 ] || pass
# a gated post, merge or create (not a read-only gh call): a denial from here on carries Posting and merging
[ -z "$bbops$ghop" ] || postdoc=1
# A read-only gh call can still run code: the browser --web or gh browse opens (gh config set picks it), another gh
# or config a variable picks (PATH=/x gh, HOME=…; gh, export, zsh's path, a function named gh), and a program its
# output is piped into (| xargs env, | sh, >(…)). Each asks (denied unattended), wherever the call sits: chained, or
# in a tested or echoed $(…). Any pipe in the command goes only into a filter that never runs its input, and a
# command word that runs or sources text (eval, ., bash, exec, coproc) shares no command with gh.
# Read from the scan with quote marks dropped and separators inside quotes made `_` (jq '.a|b' is no pipe), but
# a "$(…)" kept as code. Only when gh may run (ghcall, above): a gh only in a heredoc body, a quoted pattern or
# message, a printf line or a path another command reads passes.
# shortcut: a denylist of the setters and openers seen so far; add one when it shows up.
plain=   # 1: plainvars read the whole command, so its gh api calls hold no variable, brace or write flag
if [ "$ghn" -gt 0 ] && [ "$ghcall" = 1 ]; then
# In quotes, an = sets a variable only after a name that starts a word (t, over quoted and plain text alike: 1 at a
# word's start, 2 in a name there, 3 in an option word, 0 else), as a shell running that text reads it: $3== in an
# awk program or ?a=b in a URL sets none. An option's = stays (--web=true). shortcut: & starts a word too, so a URL's
# &per_page=15 still counts beside a gh; tell a URL from code if that bites.
mq=$(printf '%s' "$scan" | awk -v Q="'" 'function wd(c) { if (c == Q || c == "\"") return
    t = c ~ /[ \t\n;|&<>(){}`!]/ ? 1 : t == 1 ? (c ~ /[A-Za-z_]/ ? 2 : c == "-" ? 3 : 0) : t == 2 ? (c ~ /[A-Za-z0-9_+]|\[|\]/ ? 2 : 0) : t }
  { s = s (NR > 1 ? "\n" : "") $0 } END { n = length(s); iq = ""; d = 0; t = 1
  for (j = 1; j <= n; j++) { c = substr(s, j, 1)
    # an escape: the char alone, as bash joins it (g\h is gh)
    if (iq != Q && c == "\\") { c = substr(s, ++j, 1); if (c == "\n") continue   # a line going on
      wd(c); printf "%s", (iq != "" && c ~ /[|;&<>()]/ ? "_" : c); continue }
    # a "$(…)": read as code, its own quotes too, back in the "…" at its closing )
    if (d && iq == "") { d += (c == "(") - (c == ")"); if (!d) iq = "\""; wd(c); if (c != Q && c != "\"") printf "%s", (c == "\n" ? ";" : c); else iq = c; continue }
    if (iq == "\"" && c == "$" && substr(s, j + 1, 1) == "(") { d = 1; iq = ""; t = 1; printf "$("; j++; continue }
    if (iq == "" && (c == Q || c == "\"")) { iq = c; continue }
    if (c == iq) { iq = ""; continue }
    if (iq != "" && c == "=" && t != 2 && t != 3) c = "_"
    # a newline: a ; in code, a separator (_) in quotes
    wd(c); printf "%s", (c == "\n" ? (iq != "" ? "_" : ";") : iq != "" && c ~ /[|;&<>()]/ || iq == Q && c ~ /[`$]/ ? "_" : c) }
  }') || exit 1
ghcp='(^|[;&|({`]|\$\(|[[:space:]](then|do|else|!))[[:space:]]*'
# (a gh api field, -f path=x/gh/y, is an argument, never an assignment: its value is dropped here)
mqp=$(sed -E 's/(^|[[:space:]])(-[fF]|--field|--raw-field)([[:space:]]+|=)[^[:space:];&|()]+/\1\2\3_/g' <<<"$mq") || exit 1
# plainvars: the command only sets variables that mean nothing to gh, and its every part is known harmless. It reads the
# command as typed, by a small part of the shell's grammar; anything outside it (a \, {…}, a subscript, ((…)), a heredoc,
# a comment, a function, a command not listed) fails, and the rule below then refuses as without this exemption:
# - NAME=value stands alone or is a for loop's, and is no risky name: one that gh, git, a shell, a loader or what they
#   start reads, one a shell sets or evaluates itself, or one in the environment (gh inherits the new value). From: gh
#   help environment and gh's strings; man git, zshparam, bash, less, dyld; Go's net/http, crypto/x509 and runtime.
# - a command that only reads or prints its arguments (data) takes any variable; gh, git, sed, find … take one only in a
#   word that is a whole number, sha or path, never in a flag; gh api takes none and only reads, and as a command's name only a script of this plugin.
# - no command that can run another one (find -exec, git rebase -x, gh alias): its text could set PATH for a gh of its own;
#   and none that writes a file but by a data name (x.json), since git config, a git hook or a script would run later (a
#   settings.json can too: that write passes without a variable as well, so it is not this rule's to stop).
# In a word, V is a control character and stands around a variable's name, X for any other expansion.
plainvars() { printf '%s' "$raw" | awk -v S="${here%/hooks}/skills/orchestrating-sessions/" -v Q="'" -v V=$'\001' -v X=$'\002' '
  function no() { exit 1 }
  function risky(k) { return (k in ENVIRON) || k ~ R || tolower(k) ~ /(_proxy|^(local)?appdata)$/ || k ~ /^((cd|f|man|mail|module_)?path|psvar|prompt|status|pipestatus|argv|histchars|fignore|watch)$/ }
  # one number, sha or path, whatever harmless variables it is built from (one at its start may still be empty: $F--web)
  function safe(v,  i, k) {
    while (i = index(v, V)) { k = substr(v, i + 1); k = substr(k, 1, index(k, V) - 1); if (!(k in set) || k in unsafe) return 0
      if (i == 1 && substr(v, length(k) + 3) !~ /^([\/.]|$)/) return 0
      v = substr(v, 1, i - 1) "/v" substr(v, i + length(k) + 2) }
    return v ~ /^[0-9]+$/ || length(v) > 6 && v ~ /^[0-9a-f]+$/ || v ~ /\// && v ~ /^[A-Za-z0-9_.\/][A-Za-z0-9_.\/@%-]*$/ }
  function bare(v) { return index(v, V) == 1 && index(substr(v, 2), V) == length(v) - 1 }
  function put(k, v) { if (risky(k)) no(); set[k] = 1; ak[++na] = k; av[na] = v }
  # an expansion at p, as it stands in a word: $NAME, ${NAME}, $1, $? or $(…); with none, a $ before a blank or the like
  function dollar(  t, r, e) { t = substr(s, p + 1)
    if (match(t, /^[A-Za-z_][A-Za-z0-9_]*/)) { r = V substr(t, 1, RLENGTH) V; p += RLENGTH + 1 }
    else if (match(t, /^[{][A-Za-z_][A-Za-z0-9_]*[}]/)) { r = V substr(t, 2, RLENGTH - 2) V; p += RLENGTH + 1 }
    else if (match(t, /^([0-9]+|[?])/)) { r = X; p += RLENGTH + 1 }
    else if (t ~ /^[(][^(]/) { p += 2; list(1); r = X }
    else if (t ~ /^([ \t\n|),.\/]|$)/ || dq && t ~ /^"/) { p++; return "$" }
    else no()
    # what may follow it: in zsh a subscript $F[…] and a modifier $F:F:…: are arithmetic, which can set a name, and é goes on
    # with one (index, not a range: a locale could take é for a letter)
    e = substr(s, p, 1)
    if (e == ":") { if (substr(s, p + 1) !~ /^([ \t\n"]|$)/) no() }
    else if (e != "" && !index(" \t\n;|&<>)\"$/.,=@%+-_0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ" Q, e)) no()
    return r }
  # a list of commands, up to the ) of its $(…) when nested
  function list(nested,  w, plain, n, cur, has, at, dir, c, d, i) { n = 0; cur = ""; has = at = dir = 0
    for (;;) { c = p > N ? "\n" : substr(s, p, 1)
      if (c ~ /[ \t\n;|&<>)]/) {
        if (c ~ /[<>]/ && !at && cur ~ /^[0-9][0-9]+$/) no()   # 12>file: bash redirects 12, zsh takes it as a word
        if (has) { if (dir) { if (dir == 1 && cur !~ datafile) no(); dir = 0 } else if (c !~ /[<>]/ || at || cur !~ /^[0-9]+$/) { w[++n] = cur; plain[n] = at ? at : length(cur) + 1 } }
        else if (dir && c !~ /[ \t]/) no()
        cur = ""; has = at = 0
        if (p > N) { if (nested) no(); stmt(w, plain, n); return }
        d = substr(s, ++p, 1)
        if (c ~ /[ \t]/) continue
        if (c == ">") {
          if (d == "&") { if (!match(substr(s, p + 1), /^([0-9]+|-)([ \t\n;|&)]|$)/)) no(); while (substr(s, ++p, 1) ~ /[0-9-]/) ; continue }
          if (d ~ /[>|]/) p++
          dir = 1; continue }
        if (c == "<") { if (d ~ /[<>&]/) no(); dir = 2; continue }
        if (c == "&" && d == ">") { p++; if (substr(s, p, 1) == ">") p++; dir = 1; continue }
        if (c == "&" && d != "&" || c == "|" && d == "&" || c == ";" && d ~ /[;&|]/ || c == ")" && !nested) no()
        if (c ~ /[|&]/ && d == c) p++
        stmt(w, plain, n); n = 0; split("", w)
        if (c == ")") return
        continue }
      if (c == "\\") { if (substr(s, p + 1, 1) != "\n" || substr(s, p - 1, 1) !~ /[ \t]/) no(); p += 2; continue }   # a line going on: never inside a name
      d = substr(s, p + 1, 1)
      if (c ~ /[`(){}]/ || c == "#" && !has || c == "!" && !has && dir || c == "$" && (d == "\"" || d == Q)) no()
      has = 1
      if (c != "\"" && c != "$" && c != Q) { cur = cur c; p++; continue }
      if (!at) at = length(cur) + 1
      if (c == "$") { dq = 0; cur = cur dollar(); continue }
      if (c == Q) { i = index(substr(s, p + 1), Q); if (!i) no(); cur = cur substr(s, p + 1, i - 1); p += i + 1; continue }
      for (p++; (c = substr(s, p, 1)) != "\""; ) { if (p > N || c == "`") no()
        if (c == "$") { dq = 1; cur = cur dollar(); continue }
        if (c == "\\") { d = substr(s, p + 1, 1); if (d == "\n") no()
          if (d == "\"" || d == "$" || d == "`" || d == "\\") { c = d; p++ } }
        cur = cur c; p++ }
      p++ } }
  # plain[i]: where the first quote or expansion of word i is; past its end with none
  function stmt(w, plain, n,  i, j, k, c, m, g) {
    for (i = 1; i <= n && plain[i] > length(w[i]) && w[i] ~ /^(if|then|elif|else|while|until|do|!)$/; i++) ;
    if (i > n) return
    c = w[i]
    if (match(c, /^[A-Za-z_][A-Za-z0-9_]*=/) && plain[i] > RLENGTH) {
      # assignments alone: one before a command (NAME=x gh …) goes to its environment
      for (; i <= n; i++) { if (!match(w[i], /^[A-Za-z_][A-Za-z0-9_]*=/) || plain[i] <= RLENGTH) no()
        put(substr(w[i], 1, RLENGTH - 1), substr(w[i], RLENGTH + 1)) }
      return }
    # a script of this plugin by a variable ($F mode, $S/session-status --kind): read at the end, once every value is known
    if (index(c, V) == 1 && i < n && plain[i + 1] > length(w[i + 1])) { if (w[i + 1] == "--config" && n != i + 2) no()   # (it reads one KEY; more words are no call of it)
      run[++nr] = c; arg[nr] = w[i + 1]; return }
    if (plain[i] <= length(c)) no()
    if (c ~ /^(done|fi)$/) { if (i < n) no(); return }
    if (c == "set") { while (++i <= n) if (w[i] ~ /^[-+][eux]*o$/) { if (i == n || w[++i] != "pipefail") no() } else if (w[i] !~ /^[-+][eux]+$/) no()
      return }
    if (c == "for") { k = w[i + 1]; if (n < i + 2 || k !~ /^[A-Za-z_][A-Za-z0-9_]*$/ || w[i + 2] != "in") no()
      if (n == i + 2) put(k, "")
      for (j = i + 3; j <= n; j++) put(k, w[j])
      return }
    if (c == "cd") { ncd++; cdw = n == i + 1 ? w[n] : "" }   # (zsh: cd OLD NEW goes elsewhere)
    if (c ~ data) return
    # (%d and %*s are arithmetic in zsh)
    if (c == "printf") { if (i == n) no(); k = w[i + 1]; gsub(/%(%|-?[0-9]*s)/, "", k); if (k ~ /^-|%/ || index(k, V) || index(k, X)) no(); return }
    if (c == "test" || c == "[" || c == "[[") { m = n; if (c != "test" && w[m--] != (c == "[" ? "]" : "]]")) no()
      if (w[i + 1] == "!") i++
      if (!(m == i + 2 && w[i + 1] ~ /^-[nzedfrswxLh]$/ || m == i + 3 && w[i + 2] ~ /^!?==?$/)) no() }
    else if (c == "gh") { k = w[i + 1] " " w[i + 2]
      # (only reading ones: a variable could shift which PR the call means)
      if (k !~ /^(pr (view|list|checks|status|diff)|(issue|run|release|workflow|repo) (view|list)|(label|cache) list|search [a-z]+|auth status)$|^api /) no()
      # (nor a gh api that writes: an approved comment beside it could be posted twice, or its body file rewritten first;
      # nor a word a wildcard can turn into such a flag, ?XPUT where a file is named -XPUT)
      for (j = i + 1; j <= n; j++) if (w[j] == "--" || w[i + 1] == "api" && w[j] ~ /^-[A-Za-z]*[XfF]|^--(method|field|raw-field|input)|^(-[A-Za-z-]*)?[?*[]/) no() }
    else if (c == "git") { for (j = i + 1; w[j] == "-C" || w[j] == "--no-pager"; j++) if (w[j] == "-C") j++
      g = j; k = w[j]
      if (k !~ gitread && k !~ /^(add|commit|push|fetch|ls-remote|branch|worktree)$/) no()
      # (git takes any unique start of an option: --u=CMD is --upload-pack, which runs a command, as an ext:: address does)
      while (++j <= n) if (k ~ /^(push|fetch|ls-remote)$/ ? w[j] ~ /::/ || w[j] ~ /^-/ && w[j] !~ (k == "push" ? "^-u$|" gitopt : gitopt) : w[j] ~ /^--o/ && w[j] != "--oneline") no() }
    else if (c == "sed") { j = i + 1; if (w[j] == "-n") j++; if (w[j] !~ /^([0-9]+|[$])(,([0-9]+|[$]))?[pdq]$/) no()
      while (++j <= n) if (w[j] ~ /^-/) no() }
    else if (c == "awk") { for (j = i + 1; j <= n; j++) if (w[j] ~ /^-[^Fv]|system|getline|[|@>]/) no() }
    else if (c == "find") { for (j = i + 1; j <= n; j++) if (w[j] ~ /^-/ && w[j] !~ /^-(i?name|i?path|type|maxdepth|mindepth|newer|mtime|mmin|size|empty|print|not|o|a)$/) no() }
    else no()
    # a variable: in git only after the name of a reading command, and never alone after an option, which takes the next
    # word when it is empty
    for (j = i + 1; j <= n; j++) if (index(w[j], V) || index(w[j], X)) { use[++nu] = w[j]
      if (c == "gh" && w[i + 1] == "api" || c == "git" && (j <= g || w[g] !~ gitread)) no()
      if (c !~ /^(test|\[\[?)$/ && w[j - 1] ~ /^-/ && w[j - 1] != "--" && bare(w[j])) no() } }
  BEGIN { rel = "plugins/session-orchestration/skills/orchestrating-sessions/"
    data = "^(:|cd|echo|cat|head|tail|grep|egrep|fgrep|jq|wc|cut|tr|ls|mkdir|dirname|basename|date|sleep|true|pwd|which|ps|pgrep|uptime)$"
    datafile = "^(/dev/null|[A-Za-z0-9_./" V "-]+[.](json|txt|md|log|tsv|csv|out))$"
    gitread = "^(log|show|diff|status|rev-parse|rev-list|ls-files|ls-tree|merge-base|cat-file|blame|describe)$"
    gitopt = "^(-[qfnvpd]|--(quiet|verbose|prune|tags|no-tags|heads|force|force-with-lease|force-if-includes|delete|dry-run|set-upstream))$"
    R = "^(_.*|(BASH|ZSH|ZLE|COMP|READLINE|HIST|PROMPT|RPROMPT|LESS|CLICOLOR|TERM|CLAUDE|CODESPACE|PYTHON|PERL|RUBY|MALLOC)[A-Z0-9_]*"
    R = R "|(GH|GITHUB|GIT|XDG|DYLD|LD|LC|SSH|SSL|TLS|OPENSSL|CURL|GPG|GLAMOUR|TEA|GRPC|DOCKER|DBUS|WSL|KRB5|RESOLV|NODE|NPM|BUN|SO|COPILOT|SUDO|HOMEBREW|ANTHROPIC|GREP|JQ|LS|ZFTP|ZLS)_[A-Z0-9_]*"
    R = R "|[A-Z0-9_]*(PAGER|EDITOR|BROWSER|ASKPASS|CA_BUNDLE)|VISUAL|MORE|LV|PATH|HOME|IFS|ENV|ZDOTDIR|SHELL|SHELLOPTS"
    R = R "|(CD|F|MODULE_|MAN|MAIL|GCONV_|LOC|NLS)PATH|(GLOB|EXEC|F)IGNORE|POSIXLY_CORRECT|R?PS[0-9]|SPROMPT|(READ)?NULLCMD|ARGV0|STTY"
    R = R "|INPUTRC|HOSTFILE|MAIL|MAILCHECK|TMP|TEMP|TMPDIR|TMPPREFIX|TMPSUFFIX|PWD|OLDPWD|USER|USERNAME|LOGNAME|E?[UG]ID|OPT(IND|ARG|ERR)"
    R = R "|FUNCNEST|TMOUT|TIMEFMT|TIMEFORMAT|COLUMNS|LINES|LANG|LANGUAGE|TZ|TZDIR|ZONEINFO|EMAIL|GNUPGHOME|NETRC|DISPLAY|DEBUG"
    R = R "|DO_NOT_TRACK|(NO|FORCE)_COLOR|COLORTERM|COLORFGBG|ACCESSIBLE|REQUEST_METHOD|SSLKEYLOGFILE|LOCALDOMAIN|RES_OPTIONS|HOSTALIASES"
    R = R "|GLIBC_TUNABLES|GO[A-Z0-9_]+|JAVA_TOOL_OPTIONS|CI|BUILD_NUMBER|RUN_ID|(AI_|AUGMENT_)?AGENT|GEMINI_CLI|(CODEX|CURSOR|OPENCODE|ANTIGRAVITY|GOOSE)[A-Z0-9_]*"
    # (zsh evaluates what is assigned to its integer names, as bash does HISTCMD: SECONDS=PATH++)
    R = R "|SECONDS|REPORT(TIME|MEMORY)|S?RANDOM|SAVEHIST|LISTMAX|KEYTIMEOUT|DIRSTACKSIZE|LOGCHECK|LINENO|SHLVL|PPID|BAUD|ERRNO|TTYIDLE|EPOCH[A-Z]*|TRY_BLOCK_[A-Z]*"
    R = R "|MATCH|MBEGIN|MEND|PSVAR|FCEDIT|POSTEDIT|KRB5CCNAME|WATCH|WORDCHARS|KEYBOARD_HACK|ARGC|PIPESTATUS|REPLY|MAPFILE|COPROC|DIRSTACK|GROUPS"
    R = R "|(HOST|MACH|OS)TYPE|HOSTNAME"
    R = R "|USERPROFILE|HOMEDRIVE|HOMEPATH|MENU[A-Z]+|LISTPROMPT|CORRECT_IGNORE(_FILE)?|WATCHFMT|ZBEEP|VENDOR|CPUTYPE|IGNOREEOF|FUNCNAME"
    R = R "|TEXTDOMAIN(DIR)?|MSYSTEM|TMUX|STY|WT_SESSION|WAYLAND_DISPLAY|XAUTHORITY|KUBECONFIG|SECURITYSESSIONID|SESSIONNAME)$" }
  { s = s (NR > 1 ? "\n" : "") $0 } END { if (index(s, V) || index(s, X)) no()
    N = length(s); p = 1; list(0)
    # (again for each assignment: a loop may set a variable after its use)
    for (i = 1; i <= na; i++) for (j = 1; j <= na; j++) if (!safe(av[j])) unsafe[ak[j]] = 1
    for (i = 1; i <= nu; i++) if (!safe(use[i])) no()
    for (i = 1; i <= nr; i++) { c = substr(run[i], 2); k = substr(c, 1, index(c, V) - 1); m = 0
      for (j = 1; j <= na; j++) if (ak[j] == k) { m++; t = av[j] }
      u = t = t substr(c, length(k) + 2)
      # (the installed copy; by a relative path, the one where the command runs, or in this repo or a worktree of it after one cd)
      if (m != 1 || t !~ /^[A-Za-z0-9_.\/-]+$/ || t ~ /\.\./ || !sub(/(feedback|session-status)$/, "", t)) no()
      if (t != S) { if (t != rel) no()
        d = S; if (ncd && (ncd > 1 || !sub(rel "$", "", d) || index(cdw, d ".worktrees/") != 1 && cdw != substr(d, 1, length(d) - 1) || cdw !~ /^[A-Za-z0-9_.\/-]+$/ || cdw ~ /\.\./)) no() }
      if (arg[i] !~ (u ~ /feedback$/ ? "^(mode|repo|label|mark|list|scrub)$" : "^--(pending-(add|done)|kind|inbox|config)$")) no() } }'; }
# (lower-case names that matter too: zsh's path and its special arrays, a proxy, one in the environment)
envl=$(compgen -e | grep -E '^[A-Za-z0-9_]*[a-z][A-Za-z0-9_]*$' | tr '\n' '|') || envl=
low='((dis_)?(functions|[gs]?aliases|builtins)|commands|options|[a-z_]+_functions)=\(|('$envl'[a-z]+_proxy)\+?='
grep -qE '(^|[^A-Za-z0-9_$-])('"$low"'|[A-Za-z_][A-Za-z0-9_]*\+?=[^[:space:]]*[[:space:]]+([^;&|()]*[[:space:]])?([^[:space:];&|()]*/)?gh([^A-Za-z0-9_.-]|$)|([A-Z_][A-Z0-9_]*|path)(\[[^]]*\])?(::?|\+)?=|[A-Za-z_][A-Za-z0-9_]*\[[^]]*\]\+?=)|'"$ghcp"'((export|declare|typeset|readonly|alias|hash|function|unset)([[:space:]]|$)|for[[:space:]]+([A-Z_][A-Z0-9_]*|path)[[:space:]]|printf[[:space:]]+-v[[:space:]]*([A-Z_]|path)|read[[:space:]][^;&|]*[[:space:]]([A-Z_][A-Z0-9_]*|path)([[:space:];]|$)|gh[[:space:]]*\(\))' <<<"$mqp" && ! { plainvars && plain=1; } &&
  plainer "Blocked: a variable set in a command with gh (PATH=, HOME=, export, a function named gh) can pick another gh or config, so the approval hook can't check it. Run the gh call alone, as one plain command." notgh
grep -qE "$ghcp([^[:space:]]*/)?gh([[:space:]]|$)" <<<"$mq" && grep -qE "$ghcp"'(eval|source|\.|exec|coproc|(([^[:space:]]*/)?(env|command|time|nohup|nice)[[:space:]]+(-[^[:space:]]*[[:space:]]+)*)*([^[:space:]]*/)?(sh|bash|zsh|dash|ksh|fish|python3?|perl|ruby|node|xargs|awk))([[:space:]<>]|$)' <<<"$mq" &&
  plainer "Blocked: a command that runs or sources text (eval, ., bash, exec) can't share a command with gh: it could run gh's output. Run the gh call alone, as one plain command."
# (a case pattern's | (in A|B), ;; C|D)) is no pipe)
mp=$(sed -E 's/\|\|/;/g; s/\|&/|/g; s/([[:space:]]in|;;)[[:space:]]+[^;()]*\)/\1 _)/g' <<<"$mq")
# xargs into one of those filters only hands them words as arguments: grep -l 'gh' * | xargs grep x runs nothing.
filters=' cat head tail grep egrep fgrep jq wc cut tr uniq '
while IFS= read -r s; do
  read -ra pw <<<"$s"; set -- ${pw[@]+"${pw[@]}"}; s=${1:-}
  if [ "$s" = xargs ]; then shift
    # its options: a value letter takes the rest of the word, or the next word when it ends one (-tE EOF, -0tI {})
    while [[ ${1:-} == -* ]]; do
      o=${1#-}; [[ $1 == --* ]] && o=
      while [ -n "$o" ]; do c=${o:0:1} o=${o:1}; case "$c" in [adEIJLnPRsS]) [ -n "$o" ] || shift; break ;; esac; done
      shift; done
    [[ $filters == *" ${1:-} "* ]] && continue
  fi
  [[ $filters == *" $s "* ]] ||
    plainer "Blocked: in a command with gh, a pipe into ${s:-a command} could run gh's output, so the approval hook can't check it. Pipe only into jq, grep, head, tail, wc, cut, tr, uniq or cat (or xargs into one of them)."
done < <(grep -oE '\|[[:space:]]*[^|;&)]*' <<<"$mp" | sed -E 's/^\|[[:space:]]*//')
# (without its redirects too: --web>log, config >log set; as written too, since a redirect's target may be a $(gh …))
ghsegs=$( { printf '%s\n' "$mp"; noredir <<<"$mp"; } | sed -E 's/&&/;/g' | grep -oE '(^|[^A-Za-z0-9_.-])gh([^A-Za-z0-9_.-][^;&|)]*)?') || ghsegs=
while IFS= read -r g; do
  g=" $g "
  [[ $g == *[\<\>=]\(* ]] &&
    plainer "Blocked: gh's output fed to a process substitution could run it, so the approval hook can't check it. Run the gh call alone, as one plain command."
  web="Blocked: gh --web, gh browse and gh config set open or set the browser gh runs, which the approval hook can't check. Read it with gh pr view, without --web."
  [[ $g =~ [[:space:]](browse|config[[:space:]]+set)[=[:space:]] ]] && attended "$web"   # no plainer form
  # -w is --web on every read verb but run list (--workflow)
  [[ $g =~ [[:space:]]--web[=[:space:]] ]] ||
    { [[ $g =~ [[:space:]]-[A-Za-z]*w[A-Za-z]*[=[:space:]] ]] && ! [[ $g =~ [[:space:]]run[[:space:]]+list[[:space:]] ]]; } &&
    plainer "$web" webflag
done <<<"$ghsegs"
fi
# A backtick or $ inside '…' (a perl or sed program printing `gh pr create`) runs nothing: made `_`; all else stays
# as written ("$(…)" runs, x='gh' names it). Not when the text is opaque or a quote is left open: a heredoc body's
# apostrophe would hide real code. (A gated gh call such a program runs still reads as a post or merge the walk
# can't find: denied below.)
ghl=$scan
[ "$opaque" = 1 ] || ghl=$(printf '%s' "$scan" | awk -v Q="'" '{ s = s (NR > 1 ? "\n" : "") $0 } END { n = length(s); o = ""; iq = ""
  for (j = 1; j <= n; j++) { c = substr(s, j, 1)
    if (iq != Q && c == "\\") { o = o c substr(s, j + 1, 1); j++; continue }
    if (iq == "" && (c == Q || c == "\"") || c == iq) iq = (iq == "" ? c : "")
    else if (iq == Q && (c == "`" || c == "$")) c = "_"
    o = o c }
  printf "%s", (iq == "" ? o : s) }') || exit 1
ghi=$ghl
# (Not with an integer or -v test anywhere: [[ ]] evaluates a body like a[$(cmd)] there as arithmetic.)
grep -qE "$ghreparse" <<<"$ghl" || grep -qE '(^|[[:space:]])-(eq|ne|lt|le|gt|ge|v)([[:space:]]|$)' <<<"$ghl" ||
  ghi=$(sed -E "s/((^|[^A-Za-z0-9_.-])(\\[|\\[\\[|test|case)[[:space:]]+\"(\\\$\\(|\`)[[:space:]]*)gh($ghro)/\\1_\\5/g" <<<"$ghl") || exit 1
# And a line of nothing but echo calls (in one for loop too) whose words are plain text, $var and read-only
# $(gh …) calls of plain words: echo "#$n $(gh pr view $n -R O/R --json state)", a coordinator's PR-state check. The
# output is only printed. An allowlist of that one shape, since anything more can run it: a pipe, redirect, (, {, [
# (arithmetic, a[$(cmd)]), a quote or backslash, a # (a comment hides a newline), any command but echo. The loop
# variable is lower case (for PATH in … would pick the gh that runs). An unquoted $(gh …) is also
# read as a call by the token walk below, which lets a plain $var through only past a read-only group and verb.
ghrv=${ghro%'([^A-Za-z0-9_.-]|$)'}
ghrp="\\\$\\([[:space:]]*gh$ghrv([[:space:]][A-Za-z0-9_.,/=:@%+\$[:space:]-]*)?\\)"
ghph=$(sed -E "s#$ghrp#_GHRO_#g" <<<"$ghl") || exit 1
ghew='[A-Za-z0-9_.,/=:@%+-]' ghv='\$[A-Za-z_][A-Za-z0-9_]*'
ghe="echo([[:space:]]+(($ghew|$ghv)+|\"([A-Za-z0-9_.,/=:@%+#-]|[[:space:]]|$ghv)*\")+)*"
grep -qE "^[[:space:]]*(for[[:space:]]+[a-z_][a-z0-9_]*[[:space:]]+in([[:space:]]+$ghew+)*[[:space:]]*;[[:space:]]*do[[:space:]]+)?$ghe([[:space:]]*;[[:space:]]*$ghe)*([[:space:]]*;[[:space:]]*done)?[[:space:]]*;?[[:space:]]*\$" <<<"$ghph" &&
  ghi=$ghph
{ grep -qE "$ghind" <<<"$ghi" || grep -qE "$ghind" <<<"$(tr -d "\"'\\\\" <<<"$ghi")"; } &&
  plainer "Blocked: gh reached through a variable or \$(…) can't be checked by the approval hook. Run it by its name (gh …), as one plain command."
alone="Run that CLI call alone, as one plain command (the CLI, then its subcommand, then the arguments)."
# Fails closed on anything it can't read as exactly one call: a second CLI call (chained, or glued to a token), a
# subcommand behind global flags or a variable.
# (npx -p PKG msgraph …: the package and the binary it runs are one call.)
bbn=$(sed -E 's/msgraph-cli(@[^[:space:]]*)?[[:space:]]+msgraph([[:space:]]|$)/msgraph-cli /g' <<<"$scan" |
  grep -oE "bitbucketdc-cli|forgejo-cli|jiradc-cli|$msw([[:space:]]|$)" | wc -l | tr -d ' ')
[ -z "$bbops" ] || [ "$bbn" = 1 ] ||
  decide deny "Blocked: a PR/Jira comment post, review, PR merge or Teams/mail send must be the only bitbucketdc-cli/forgejo-cli/jiradc-cli/msgraph call in its command. $alone"

# Tokens, quotes honoured (xargs fails on an unbalanced quote: a heredoc's text, say). An unquoted ; ) | & or redirect
# becomes a token of its own first, marked (sep, red), so x; or x>log ends the word and a quoted 'x;' or '|' (a
# --subject value) doesn't, and the ) closing a $(…) or (…) ends its last word while a quoted one (a title "X (S6)", a
# file "/tmp/b(") stays in it. (Not \001 for a mark: bash 3.2 uses it itself.) <( and >( stay in their word.
sep=$'\005' red=$'\006'
tokstr=$(printf '%s' "$cmd" | awk -v q="'" -v S="$sep" -v R="$red" '{ s = s (NR > 1 ? "\n" : "") $0 } END { gsub("[" S R "]", "_", s); n = length(s)
  for (j = 1; j <= n; j++) { c = substr(s, j, 1)
    if (iq != q && c == "\\") { o = o c substr(s, j + 1, 1); j++; continue }
    if (iq == "") { if (c == "\"" || c == q) iq = c
      else if (c == ";" || c == ")") { o = o " " S c " "; continue }
      else if (c ~ /[|&<>]/ && substr(s, j, 2) !~ /^[<>]\(/) { r = substr(s, j, 8)
        if (match(r, /^(<<-|&?[<>]+&?[|]?)/)) { if (c != "&") sub(/(^|[ \t])[0-9]+$/, " ", o); m = R }   # its fd (2>) goes too
        else { match(r, /^([|][|&]?|&&?)/); m = S }
        o = o " " m substr(r, 1, RLENGTH) " "; j += RLENGTH - 1; continue } }
    else if (c == iq) iq = ""
    o = o c }
  printf "%s", o }' | xargs printf '%s\n' 2>/dev/null) && [ -n "$tokstr" ] ||
  { [ -z "$bbops$ghop" ] && pass; decide deny "Blocked: this command mentions a PR/Jira comment post or a PR merge, and the approval hook can't parse it. $alone"; }
toks=()
while IFS= read -r t; do toks+=("$t"); done <<<"$tokstr"
# Walk the tokens: each CLI call (up to |, ;, &&, ||) is read as SUB TARGET [flags]; a gh call (gh where a command
# starts) as GROUP VERB TARGET with its flags anywhere.
groups=' agent-task alias api attestation auth browse cache codespace completion config copilot extension gist gpg-key help issue label org pr preview project release repo ruleset run search secret ssh-key stack status variable version workflow '
ghread='^(list|view|status|diff|checks|edit|close|reopen|comment|merge|review|ready|checkout|lock|unlock|develop|delete|pin|unpin|transfer|revert|update-branch)$'
# has_exp: 0 when $cmd has a $ or backtick outside '…', or an unquoted {, [, *, ?, ~, <( or >( or =( (an awk error
# counts as an expansion, failing closed).
has_exp() {
  printf '%s' "$cmd" | awk -v q="'" '{ s = s $0 "\n" } END { n = length(s)
    for (j = 1; j <= n; j++) { c = substr(s, j, 1)
      if (iq == q) { if (c == q) iq = ""; continue }
      if (c == "\\") j++; else if (c == "\"") iq = iq == "" ? c : ""; else if (c == q && iq == "") iq = q
      else if (c == "$" || c == "`" || iq == "" && (index("{[*?~", c) || index("<>=", c) && substr(s, j + 1, 1) == "(")) exit 0 }
    exit 1 }'
  [ $? != 1 ]
}
# ghopts COMMAND WORD…: the words after GROUP VERB as gh's own parser (pflag) reads them, into na: each option a word of
# its own and its value the next (-sbX is -s -b X, --body=x is --body x), so no value is read as the PR or as --help.
# bad: the first word gh 2.103.3 has no such option for, or that no approval can name (--attach, --delete-last, a
# comment's --editor or --web), a switch with a =value, or --.
ghopts() {
  local vs bs vl bl a c
  na=() bad=
  case $1 in
    # (Not --admin, which skips the checks, nor -t, -b, -F, -A, the commit's text and author: "merge X" names none. A
    # card shows the command itself, so --read takes them.)
    'pr merge') vs=R bs=dmrsh vl=' match-head-commit repo ' bl=' auto delete-branch disable-auto merge rebase squash help '
      [ -z "$reading" ] || vs=AbFtR vl+='author-email body body-file subject ' bl+='admin ' ;;
    'pr close') vs=cR bs=dh vl=' comment repo ' bl=' delete-branch help ' ;;
    'pr review') vs=bFR bs=acrh vl=' body body-file repo ' bl=' approve comment request-changes help ' ;;
    'pr create') vs=tbFBHralpmTR bs=dewfh vl=' title body body-file base head reviewer assignee label project milestone recover template repo ' bl=' draft editor web fill fill-first fill-verbose no-maintainer-edit dry-run help ' ;;
    'issue create') vs=tbFalpmTR bs=ewh vl=' title body body-file assignee label project milestone recover template type parent blocked-by blocking repo ' bl=' editor web help ' ;;
    api) vs=XFfHptq bs=ih vl=' hostname method field raw-field header preview input template jq cache ' bl=' include slurp paginate silent verbose allow-escape-sequences help ' ;;
    *) vs=bFR bs=h vl=' body body-file repo ' bl=' edit-last create-if-none help ' ;;   # pr comment, issue comment
  esac
  shift
  while [ $# -gt 0 ]; do
    a=$1; shift
    case $a in
      --) bad=${bad:-$a}; na+=("$@"); return ;;
      --*) c=${a#--}; c=${c%%=*}
        if [[ $vl == *" $c "* ]]; then na+=("--$c")
          if [[ $a == *=* ]]; then na+=("${a#*=}"); elif [ $# -gt 0 ]; then na+=("$1"); shift; fi
        else [[ $bl == *" $c "* && $a != *=* ]] || bad=${bad:-$a}; na+=("$a"); fi ;;
      -?*) [[ $a != -test.* ]] || bad=${bad:-$a}   # pflag skips go test's own options
        a=${a#-}
        while [ -n "$a" ]; do c=${a:0:1}; a=${a:1}
          na+=("-$c")
          if [[ $vs == *"$c"* ]]; then
            [[ $a != =?* ]] || a=${a#=}
            if [ -n "$a" ]; then na+=("$a"); a=; elif [ $# -gt 0 ]; then na+=("$1"); shift; fi
          elif [[ $bs != *"$c"* || $a == =* ]]; then bad=${bad:--$c$a}; a=; fi
        done ;;
      *) na+=("$a") ;;
    esac
  done
}
# waits: names the command before the gated call that goes on until something else happens. It is looked for where a
# command starts, in a quoted $(…) or a <(…) too. An expansion in gh pr checks may be its --watch.
# shortcut: a read of a named pipe waits too and isn't seen; look at the files if one is used.
waits() {
  local w="${toks[*]:0:before}" n="[^$sep|;&)]" s='[[:space:]]' c tail run watch checks
  c="(^|[$sep(\`|;&]+)($s*(env|command|rtk|proxy|exec|time|nohup|sudo|xargs|then|do|if|elif|else|while|until|!|[{]|-[^[:space:]]*|[A-Za-z_]+=[^[:space:]]*)$s)*$s*([^[:space:]$sep(]*/)?"
  tail="${c}tail$s($n*[^$sep|;&)A-Za-z0-9_./-])?(-[^[:space:]]*[fF]|[{])"
  run="${c}gh$s($n*$s)?run$s+(-$n*$s)?watch([[:space:])]|\$)" watch="${c}gh$s$n*--watch" checks="${c}gh$s$n*checks"
  if [[ $w =~ $tail ]]; then echo 'tail -f'
  elif [[ $w =~ $run ]]; then echo 'gh run watch'
  elif [[ $w =~ $watch ]] || { [[ $w =~ $checks ]] && has_exp; }; then echo 'gh pr checks --watch'; fi
}
# opens_pr WHAT INSTEAD: returns when this session may open and change PRs unasked: approvals.pr_create is true, and it
# is no apply session, whose PR text must be scrubbed (only a create's is, below).
opens_pr() {
  { [ -f "$tp" ] && first_prompt "$tp" | head -n 1 | grep -qE '^Work on [^ :]+: Apply plugin feedback: '; } &&
    attended "Blocked: $1, and an apply session's PR text can't be scrubbed there. Put the text in a file, run feedback scrub on it, and open the PR with gh pr create --title … --body-file …; for a PR already open, hand the user the scrubbed text's command with hand_command."
  [ "$(cd "$cwd" 2>/dev/null && . "$here/../lib.sh" >/dev/null 2>&1 && config approvals.pr_create 2>/dev/null)" = true ] ||
    attended "Blocked: $1, and approvals.pr_create isn't true. $2"
}
before=0 calls=0 ghcalls=0 crb= unread= apiw= kind= target= repo= bodyfile= body= help= host= mode= modes=0 fj= cm= crk= crf= crt= crx=() crn= bbc= mfl= mhc= loc= ilc= il= gargs=
i=0 st=1
while [ "$i" -lt "${#toks[@]}" ]; do
  [ "$calls" != 0 ] || before=$i   # the words before the first gated call
  t=${toks[$i]}; i=$((i + 1)); prev=; [ "$i" -lt 2 ] || prev=${toks[$((i - 2))]}
  b=${t%;}; b=${b#\(}; b=${b#\$\(}; b=${b%\)}
  # Where a command starts: first, after a separator, or after a command prefix (env, VAR=x, sudo …) that itself
  # starts one (brew list rtk gh: rtk there is an argument, so gh is too).
  case "$prev" in ''|"$sep"*|'('|'$(') st=1 ;;
    env|command|rtk|proxy|exec|time|nohup|sudo|xargs|then|do|else|'!'|'{'|if|while|until|[A-Za-z_]*=*) ;; *) st= ;; esac
  case "$t" in
    *bitbucketdc-cli*|*forgejo-cli*|*jiradc-cli*) h= ;;
    msgraph|*/msgraph|*msgraph-cli|*msgraph-cli@*) h=ms ;;
    *) [ "${b##*/}" = gh ] || continue
       [ -n "$st" ] || [ "$t" != "$b" ] || continue
       [ "$prev" != xargs ] || plainer "Blocked: gh run through xargs can't be checked by the approval hook. $alone"
       h=gh ;;
  esac
  cli=$t args=()
  while [ "$i" -lt "${#toks[@]}" ]; do
    a=${toks[$i]}; case "$a" in "$sep"*) break ;; esac
    i=$((i + 1))
    # a redirect and its target are no words of the call; a target that may be more than this one word ($(…), ${x:-a b},
    # zsh's >! f) stays one, so a gated call holding it is refused
    case "$a" in "$red"*) case "${toks[$i]:-$sep}" in "$sep"*|*'$'*|*'`'*|'!'*) ;; *) i=$((i + 1)) ;; esac; continue ;; esac
    args+=("$a")
  done
  if [ "$h" = ms ]; then
    [ "${args[0]:-}" != msgraph ] || args=("${args[@]:1}")   # npx -p PKG msgraph …
    case "${args[*]:0:3}" in
      'message send'*|'message update'*) mv="${args[1]} teams message" ;;
      'mail send'*) mv="send mail" ;; 'mail reply'*) mv="reply to mail" ;; 'mail forward'*) mv="forward mail" ;;
      'mail draft send'*|'mail scheduled send'*|'mail rule create'*|'mail rule update'*|'calendar create'*|'calendar update'*|'calendar cancel'*|'calendar respond'*|'file grant'*)
        attended "Blocked: msgraph ${args[*]:0:3} sends or forwards under the user's name, and what it sends can't be named by a body file's sha256. Hand the user the command with hand_command." ;;
      *) continue ;;
    esac
    # Its words go into the action: a variable, $(…) or unquoted expansion there could change flags or recipients.
    case "${args[*]}" in *'$'*|*'`'*) plainer "Blocked: msgraph with a variable or \$(…) in its words can't be checked by the approval hook. Write every recipient and value out. $alone" expands ;; esac
    ! has_exp || plainer "Blocked: msgraph with a shell expansion in its words can't be checked by the approval hook. Write every recipient and value out. $alone"
    calls=$((calls + 1)); host= kind=send target= repo= bodyfile= body= mode= modes=0 cm= fj= att= msx=()
    # Everything the call sends but the body goes into the action word for word, in the command's order; the first
    # plain word is the chat or message id.
    set -- "${args[@]:2}"
    while [ $# -gt 0 ]; do
      case "$1" in --*=*) set -- "${1%%=*}" "${1#*=}" "${@:2}" ;; esac
      case "$1" in
        -h|--help|--draft|--dry-run) help=1 ;;
        --body-file|--comment-file) bodyfile=${2:-}; shift ;;
        --body|--comment) body=1; shift ;;
        --pretty) ;;
        # --format too: text and html render the same file differently.
        --format|--importance|--reply-to|--subject|--team-id|--message-id|--send-at|--mailbox) msx+=("$1 ${2:-}"); shift ;;
        # Variadic: every word up to the next option.
        --to|--cc|--bcc|--add-to|--remove-to|--add-cc|--remove-cc|--mention|--attachments)
          [ "$1 ${args[0]}" != '--attachments mail' ] || att=1
          # A Teams attachment is named with its sha256 too, so the approval covers the file it sends.
          v=$1 f=$1; while [ $# -gt 1 ] && [[ $2 != -* ]]; do
            x=$2
            if [ "$f" = --attachments ] && [ -z "$att" ]; then
              case "$x" in /*) ;; *) decide deny "Blocked: give each attachment as an absolute path, so the approval can name its sha256." ;; esac
              [ -f "$x" ] || decide deny "Blocked: no such attachment: $x"
              asha=$(sha256_of "$x"); [ "${#asha}" = 64 ] || exit 1
              reads "$x"
              x="$x (sha256 $asha)"
            fi
            v="$v $x"; shift; done; msx+=("$v") ;;
        -*) msx+=("$1") ;;
        *) if [ -z "$target" ]; then target=$1; else msx+=("$1"); fi ;;
      esac
      shift
    done
    # The key a relay with no tracker key is verified with: the chat or message id, or the first --to address.
    mshort=$target
    for v in ${msx[@]+"${msx[@]}"}; do [ -n "$mshort" ] || [[ $v != '--to '* ]] || { mshort=${v#--to }; mshort=${mshort%% *}; }; done
    what="${target:+$target }${msx[*]:-}"; what=${what% } target=$what
    continue
  fi
  if [ -z "$h" ]; then
    sub="${args[*]:0:3}"
    case "$cli:$sub" in
      *bitbucketdc-cli*:'pr merge'*) k=merge; s=2 ;;
      *bitbucketdc-cli*:'pr comment create'*|*bitbucketdc-cli*:'pr comment reply'*|*bitbucketdc-cli*:'pr comment update'*) k=prpost; s=3 ;;
      *bitbucketdc-cli*:'pr create'*|*forgejo-cli*:'pr create'*) k=create; s=2 ;;
      *forgejo-cli*:'pr merge'*) k=merge; s=2 ;;
      *forgejo-cli*:'pr review'*) k=review; s=2 ;;
      *forgejo-cli*:'pr comment create'*|*forgejo-cli*:'pr comment update'*) k=prpost; s=3 ;;
      *jiradc-cli*:'issue comment create'*|*jiradc-cli*:'issue comment update'*) k=jirapost; s=3 ;;
      *) continue ;;
    esac
    calls=$((calls + 1)); host= kind=$k target= repo= bodyfile= body= mode= modes=0 cm= fj= gargs=${args[*]}
    case "$cli" in *forgejo-cli*) fj=1 ;; esac
    if [ "$k" = create ]; then
      crk=pr crx=() crt= crf= crn=${cli##*/} bbc=; crn="${crn%%@*} pr create"; [ -n "$fj" ] || bbc=1
      # forgejo-cli's flags, word for word like gh's; bitbucketdc-cli's aren't read here (bbc: it can't be relayed).
      # Help only right after create: later, it may be an unknown flag's value.
      case "${args[2]:-}" in -h|--help) help=1 ;; esac
      set -- "${args[@]:2}"
      while [ $# -gt 0 ]; do
        case "$1" in --*=*) set -- "${1%%=*}" "${1#*=}" "${@:2}" ;; esac
        case "$1" in
          --repo) repo=${2:-}; shift ;;
          --description-file) bodyfile=${2:-}; shift ;;
          --description) body=1; shift ;;
          --title) crt=1; crx+=("$1 ${2:-}"); shift ;;
          --from|--to|--reviewers) crx+=("$1 ${2:-}"); shift ;;
          *) crx+=("$1") ;;
        esac
        shift
      done
      continue
    fi
    set -- "${args[@]:$s}"
    while [ $# -gt 0 ]; do
      case "$1" in
        -h|--help) help=1 ;;
        --repo) repo=${2:-}; shift ;; --repo=*) repo=${1#*=} ;;
        --body-file|--comment-file) bodyfile=${2:-}; shift ;; --body-file=*|--comment-file=*) bodyfile=${1#*=} ;;
        --body|--comment) body=1; shift ;; --body=*|--comment=*) body=1 ;;
        # forgejo-cli pr review's verdict; NEEDS_WORK is its alias for REQUEST_CHANGES.
        --status|--status=*) v=${2:-}; if [ "$1" = --status ]; then shift; else v=${1#*=}; fi
          case $(tr a-z A-Z <<<"$v") in APPROVED) mode=approve ;; REQUEST_CHANGES|NEEDS_WORK) mode=request-changes ;; COMMENT) mode=comment ;; *) mode= ;; esac
          [ -z "$mode" ] || modes=$((modes + 1)) ;;
        --comments|--comments-file) cm=1; shift ;; --comments=*|--comments-file=*) cm=1 ;;
        --project|--strategy|--parent-id|--path|--line|--line-type|--file-type|--comment-id) shift ;;
        -*) ;;
        *) [ -n "$target" ] || target=$1 ;;
      esac
      shift
    done
    continue
  fi
  # gh: flags anywhere; the first two other words are GROUP VERB, the third the target.
  ghcalls=$((ghcalls + 1))
  # gv: GROUP VERB as gh finds them, where any flag before the verb but --help, -x or --x with no =, takes the next word
  # (gh issue -l new list is a list, gh pr -B list create a create; -h too: gh has no such short option there). pos
  # reads -B list as a verb, so the two must agree.
  # cutv: a variable or shell expansion before the verb (gh pr -R $g view merge 99, gh pr -R $(cat f|head -1) merge), or
  # --version, which takes the next word after the group but not before it.
  gv=() gj=() x= cutv=
  for ((j = 0; j < ${#args[@]}; j++)); do v=${args[j]}
    [ "${#gv[@]}" -ge 2 ] || case "$v" in --version) [ "${#args[@]}" = 1 ] || cutv=1 ;; *[\$\`{*?[~]*|*"<("*|*">("*|*"=("*) cutv=1 ;; esac
    if [ -n "$x" ]; then x=; continue; fi
    case "$v" in --) break ;; ''|--help|--version|--*=*) ;; --*|-?) x=1 ;; -*) ;; *) gv+=("$v") gj+=("$j") ;; esac
  done
  # gk: a command gated here (new is gh's alias of create, the one alias of a verb gated here). gh cuts the group and
  # verb out and reads every other word, those before them too, by that command's own options: so are args put here.
  gk= bad=
  case "${gv[0]:-} ${gv[1]:-}" in
    'pr merge'|'pr comment'|'pr review'|'pr create'|'pr close'|'issue comment'|'issue create') gk="${gv[0]} ${gv[1]}" ;;
    'pr new'|'issue new') gk="${gv[0]} create" ;;
    'api '*) gk=api ;;
  esac
  if [ -n "$gk" ]; then
    gr=(); for ((j = 0; j < ${#args[@]}; j++)); do
      [ "$j" = "${gj[0]}" ] || { [ "$gk" != api ] && [ "$j" = "${gj[1]}" ]; } || gr+=("${args[j]}"); done
    ghopts "$gk" ${gr[@]+"${gr[@]}"}
    args=($gk ${na[@]+"${na[@]}"})
  fi
  # --read: the files a gh api call's fields and --input, a release's notes, a workflow run's fields, a merge and an
  # ungated pr or issue verb (edit) send. The other gated ones' body file: below.
  # shortcut: a release's assets aren't named; add them if a card must show them.
  if [ -n "$reading" ] && [[ $gk == api || $gk == 'pr merge' || -z $gk && ${gv[0]:-} =~ ^(release|workflow|pr|issue)$ ]]; then
    for ((j = 1; j < ${#args[@]}; j++)); do
      a=${args[j]} n=${args[j+1]:-}
      if [ "$gk" = api ]; then
        case $a in --input) reads "$n" ;; -F|--field) [[ $n != *=@* ]] || reads "${n#*=@}" ;; esac
      elif [ "${gv[0]}" = workflow ]; then
        [[ ! $a =~ ^--field(=(.*))?$ && ! $a =~ ^-F(=?(.+))?$ ]] || { x=${BASH_REMATCH[2]:-$n}; [[ $x != *=@* ]] || reads "${x#*=@}"; }
      elif [[ $a =~ ^--(notes|body)-file(=(.*))?$ ]]; then reads "${BASH_REMATCH[3]:-$n}"
      elif [[ $a =~ ^-[dp]*F(=?(.+))?$ ]]; then reads "${BASH_REMATCH[2]:-$n}"; fi
    done
  fi
  # --read: gh api's own ways to merge pin the commit too: a PR's REST call by its sha field, a branch's (repos/O/R/merges)
  # by its head; a mutation has no plain one. With --input the file is the body (gh moves the fields to the URL), so only
  # its value counts; of a field given twice, the last.
  # shortcut: a mutation in a file a -F or --input names is read by its text; one written with escapes in JSON isn't found.
  if [ -n "$reading" ] && [ "$gk" = api ]; then
    mt= ms= mk=sha mi=
    for a in "${args[@]}"; do
      [[ ! $a =~ pulls/([^/]+)/merge/?([?#]|$) ]] || mt=1
      [[ ! $a =~ (^|/)repos/[^/[:space:]]+/[^/[:space:]]+/merges/?([?#]|$) ]] || mt=1 mk=head
    done
    for ((j = 1; j < ${#args[@]}; j++)); do
      a=${args[j]} n=${args[j+1]:-}
      case $a in
        --input) mi=1 ms=; [ ! -f "$n" ] || { ms=$(jq -r --arg k "$mk" '.[$k]? // empty' "$n" 2>/dev/null); ! grep -qiE "$mgq" "$n" || mt=2; } ;;
        -f|-F|--field|--raw-field) [ -n "$mi" ] || [[ $n != "$mk="* ]] || ms=${n#*=}
          [[ $a == -f || $a == --raw-field || $n != *=@* ]] || [ ! -f "${n#*=@}" ] || ! grep -qiE "$mgq" "${n#*=@}" || mt=2
          ! grep -qiE "$mgq" <<<"$n" || mt=2 ;;
      esac
      [ "$mt" != 2 ] || break
    done
    [ "$mt" != 2 ] || [[ " ${args[*]} " == *' graphql '* ]] || mt=
    [ -z "$mt" ] || { [ "$mt" = 1 ] && [[ $ms =~ ^[0-9a-f]{40}$ ]]; } || {
      [ "$mt$mk" != 1head ] || decide deny "Blocked: a merge waits on its card while the branch may get new commits, so its head is the full sha of the one it merges: head=<full sha>."
      pinned; }
  fi
  pos=() r= bf= bd= hp= md= mc=0 meth= fields= il=
  set -- ${args[@]+"${args[@]}"}
  while [ $# -gt 0 ]; do
    # gh takes the last -R: a glued or bundled one (-R=x, -Rx, -dR x) would name another repo than this walk reads.
    # (A flag that takes a value holds the rest as it: -FbaseRefName=x is a field.)
    [[ $1 == -R || ! $1 =~ ^-[A-Za-z]*R || $1 =~ ^-[FfHXqtpbBT] ]] || decide deny "Blocked: give the repository as -R OWNER/REPO (or --repo), once, not glued or bundled ($1). $alone"
    case "$1" in
      -h|--help) hp=1 ;;
      -R|--repo) r=${2:-}; shift ;; --repo=*) r=${1#*=} ;;
      # -F is a body file, or an api field (gh api -F k=v).
      -F|--body-file) bf=${2:-}; fields=1; shift ;; --body-file=*) bf=${1#*=} ;;
      -b|--body) bd=1; shift ;; --body=*) bd=1 ;;
      -X|--method) meth=${2:-}; shift ;; --method=*) meth=${1#*=} ;; -X?*) meth=${1#-X} ;;
      -f|--field|--raw-field|--input) fields=1; shift ;; --field=*|--raw-field=*|--input=*|-f?*|-F?*) fields=1 ;;
      -a|--approve) md=approve; mc=$((mc + 1)) ;;
      -r|--request-changes) md=request-changes; mc=$((mc + 1)) ;;
      -c|--comment) md=comment; mc=$((mc + 1)) ;;
      -t|--subject|--title|-A|--author-email|--match-head-commit|--hostname|-H|--header|-q|--jq|--template|-p|--preview|--cache) shift ;;
      -*) ;;
      *) pos+=("$1") ;;
    esac
    shift
  done
  # Its words must be plain: a variable or $(…) there, or an unknown group (an alias), can't be read.
  # A plain $var past a plain read-only group and verb (a status poll's `for n in …; do gh pr view $n`) reads only.
  case "${pos[*]:-}" in *'$('*|*'`'*) ro= ;; *) ro=1 ;; esac
  [[ -n $ro && "${pos[0]:-}${pos[1]:-}" != *'$'* ]] && grep -qE "^$ghro" <<<" ${pos[0]:-} ${pos[1]:-}" && grep -qE "^$ghro" <<<" ${gv[0]:-} ${gv[1]:-}" || ro=
  [ -n "$ro" ] || case "${pos[*]:-}" in *'$'*|*'`'*) plainer "Blocked: gh with a variable or \$(…) in its words can't be checked by the approval hook. $alone" expands ;; esac
  { [[ ${pos[0]:-} != *[[:space:]]* ]] && { [[ ${pos[0]:-} != pr && ${pos[0]:-} != issue ]] || [[ ${pos[1]:-} != *[[:space:]]* ]]; }; } ||
    plainer "Blocked: gh with a quoted run of words as its command (gh pr 'merge 5') can't be checked by the approval hook. $alone"
  [ -z "${pos[0]:-}" ] || [[ $groups == *" ${pos[0]} "* ]] ||
    attended "Blocked: \"gh ${pos[0]}\" isn't a gh command the approval hook knows (an alias?). Run the gh command it stands for, as one plain command."
  [ -z "$cutv" ] || case "${gv[0]:-}" in ''|pr|issue|stack|release|workflow|run|extension)
    plainer "Blocked: gh with a variable, a shell expansion or --version before its verb can't be checked by the approval hook. Write it plainly. $alone" ;; esac
  [ "${gv[*]:0:2}" != 'extension exec' ] ||
    plainer "Blocked: gh extension exec runs an extension past the approval hook's checks. Run it by its own name: gh NAME …"
  # A release, a workflow dispatch or a rerun (which can deploy again) is reserved. An allowlist of reads, so a verb gh adds
  # asks; help only as the whole call (--notes --help is a note).
  case "${gv[*]:0:2}" in
    release|workflow|run|'release list'|'release ls'|'release view'|'release download'|'release verify'|'release verify-asset'|'workflow list'|'workflow ls'|'workflow view') ;;
    'release '*|'workflow '*|'run rerun'|'run '*[{*?[]*) { [ -n "$hp" ] && [ "${#args[@]}" -le 3 ]; } ||
      attended "Blocked: gh ${gv[*]:0:2} is reserved for the user (a release, a workflow run or a change to one), and no relay can name it. Hand the user the command with hand_command." ;;
  esac
  # A closing comment is text the approval can't name (-R $x could hold one). An edit rewrites a PR's text, base or
  # reviewers and a revert opens a PR: as gh stack submit, they pass on approvals.pr_create. Help only as the whole call.
  case "${gv[*]:0:2}" in
    'pr close') [ "$md" != comment ] || [ -n "$reading" ] ||   # (a card shows it)
        plainer "Blocked: gh pr close --comment posts text the approval can't name. Close the PR without it and post the text with gh pr comment --body-file <absolute path> (its own approval), or hand the user the command with hand_command."
      case "$reading${args[*]}" in 1*) ;; *[\$\`{*?[~]*)
        plainer "Blocked: gh pr close with a variable or shell expansion in its words can't be checked by the approval hook. Write it plainly, with no variable, \$(…), glob or brace. $alone" ;; esac ;;
    'pr edit'|'pr revert') { [ -n "$hp" ] && [ "${#args[@]}" -le 3 ]; } ||
        opens_pr "gh ${gv[*]:0:2} changes or opens a PR under the user's name" "Hand the user the command with hand_command." ;;
  esac
  # create's bad option waits for approvals.pr_create, below; an unknown one only makes gh api fail.
  [ -z "$bad" ] || [[ $gk == api || $gk == *create ]] ||
    plainer "Blocked: gh $gk with $bad: the approval hook takes only the options an approval can name, each written plainly (no --, no switch with a =value). Write it without, or hand the user the command with hand_command."
  # A gated verb only pos reads (gh pr -s merge 12: gh takes merge as the value of -s). Not new: nothing below gates it.
  case "$gk:${pos[*]:0:2}" in ':pr merge'|':pr comment'|':pr review'|':pr create'|':issue comment'|':issue create')
    plainer "Blocked: gh ${pos[0]} with a flag before ${pos[1]} can't be checked by the approval hook. Put the flags after: gh ${pos[0]} ${pos[1]} -R OWNER/REPO …" ;; esac
  case "${gv[*]:0:2}" in
  # Denied below: gh issue artifact create.
  'issue artifact') case "${gv[2]:-}" in create|new) pos=(issue artifact create) ;; esac ;;
  'stack '*) [ "${pos[0]:-}" = stack ] ||
      plainer "Blocked: gh with a flag before stack can't be checked by the approval hook. Put the flags after: gh stack SUBCOMMAND …" ;;
  esac
  case "${pos[*]:0:2}" in
    # mfl: its flags but -R/--repo, sorted (a land grant takes only --auto --rebase); ? with an expansion among its
    # words, which could add a flag (-R $X -R OWNER/REPO)
    'pr merge') k=merge mhc=; for ((j = 0; j < ${#args[@]}; j++)); do [ "${args[j]}" != --match-head-commit ] || mhc=${args[j+1]:-}; done
      mfl=$(printf '%s\n' ${args[@]+"${args[@]}"} | grep -E '^-' | grep -vE '^(-R|--repo)(=.*)?$' | LC_ALL=C sort | tr '\n' ' ')
      [[ "${args[*]}" != *[\$\`{*?[]* ]] || mfl='?' ;;
    'pr comment'|'issue comment') k=prpost ;;
    'pr review') k=review ;;
    # create's flags aren't the others' (-a assignee, -r reviewer, -f fill, -B base): its words are read again.
    'pr create'|'issue create') k=create crk=${pos[0]} crx=() r= bf= bd= hp= crt= cro= crn="gh ${pos[0]} create" bbc=
      set -- ${args[@]+"${args[@]}"}
      while [ $# -gt 0 ]; do
        case "$1" in
          -h|--help|--dry-run) hp=1 ;;
          -R|--repo) r=${2:-}; shift ;;
          -F|--body-file) bf=${2:-}; shift ;;
          -b|--body) bd=1; shift ;;
          # They fill in text (commits, a template, an editor, the browser) the approval can't name.
          -f|-f[A-Za-z]*|--fill|--fill-first|--fill-verbose|-e|--editor|-w|--web|-T|--template|--recover) crf=$1; [ "$1" = -T ] || [ "$1" = --template ] || [ "$1" = --recover ] && shift ;;
          -t|--title) crt=1; crx+=("$1 ${2:-}"); shift ;;
          -H|--head) crx+=("$1 ${2:-}"); shift ;;
          -B|--base|-l|--label) crx+=("$1 ${2:-}"); shift ;;
          # cro: the flags feedback.send auto refuses
          -a|--assignee|-r|--reviewer|-m|--milestone|-p|--project|--type|--parent|--blocked-by|--blocking) cro+=" $1"; crx+=("$1 ${2:-}"); shift ;;
          -d|--draft) crx+=("$1") ;;
          -*) cro+=" $1"; crx+=("$1") ;;
        esac
        shift
      done
      [ -z "$bad" ] || hp= crb=$bad ;;
    # A create misread above (a value flag before the verb: gh pr -B main create) still counts.
    # unread: no verb gh knows was read (gh pr -t $(date) merge: the walk stops at the ")"), so a text that looks like
    # a gated call is denied below.
    ''|pr|issue|'pr '*|'issue '*) [[ ${gv[1]:-} =~ $ghread || ${gv[1]:-} = ls ]] || unread=1
      [[ " ${pos[*]:2} " != *" create "* ]] || [[ ${pos[1]} =~ $ghread ]] ||
        plainer "Blocked: gh ${pos[0]} with a flag before create can't be checked by the approval hook. Put the flags after: gh ${pos[0]} create -R OWNER/REPO …"
      continue ;;
    # gh stack: help, and the verbs that only read or move branches, pass. submit and link open a PR for each branch
    # without one (text from its commits, nothing the approval could name): they pass on approvals.pr_create, but
    # never in an apply session (its PRs are scrubbed). Every other verb (merge lands the whole stack, unstack drops
    # it on GitHub, alias writes a wrapper the hook can't see, feedback opens a browser, one unknown here) asks.
    # (help only as the whole call: in --merge-method --help it is a value)
    stack|'stack '*) [[ ! ${args[*]} =~ ^stack(\ [a-z-]+)?\ (-h|--help)$ ]] || continue
      [ -n "${pos[1]:-}" ] || unread=1
      # A flag before the verb may take a value the walk reads as the verb (gh stack --remote origin merge).
      [ "${args[1]:-}" = "${pos[1]:-}" ] ||
        plainer "Blocked: gh stack with a flag before its subcommand can't be checked by the approval hook. Put the flags after: gh stack SUBCOMMAND …"
      case "${pos[1]:-}" in
        ''|view|push|sync|rebase|init|add|checkout|switch|up|down|top|bottom) ;;
        submit|link)
          opens_pr "gh stack ${pos[1]} opens a PR for each branch without one, with text from its commits" "Open each with gh pr create --title … --body-file …, or hand the user the command with hand_command." ;;
        merge) pinned; attended "Blocked: gh stack merge lands every PR in the stack at once, and an approval names one PR. Merge each with gh pr merge (one relay each), or hand the user the command with hand_command." ;;
        *) attended "Blocked: gh stack ${pos[1]} changes the stack on GitHub or runs something the approval hook can't check. Hand the user the command with hand_command." ;;
      esac
      continue ;;
    # gh api sends fields as a POST unless -X says otherwise. A graphql query given inline (no =@file, --input, $
    # outside '…' (a GraphQL $variable inside one is text), or unquoted brace or glob that could rebuild one) with no
    # mutation, quotes ignored, only reads.
    'api graphql') ! has_exp && [ -z "$meth" ] && ! tr -d "\"'\\\\" <<<"$cmd" | grep -qiE 'mutation|=@|--input' || apiw=1; continue ;;
    api*) m=$(tr a-z A-Z <<<"$meth")
      # An inline PR comment (a POST to pulls/N/comments) is a post; any other write can't be named.
      # shortcut: a path (or body file) under a folder named gh counts as another gh word and is refused, as for every
      # gated call; drop field values from the scan's gh count if comments on such files are needed.
      if [[ ${#pos[@]} = 2 && ${pos[1]} =~ ^/?repos/([A-Za-z0-9._-]+/[A-Za-z0-9._-]+)/pulls/([0-9]+)/comments/?$ && ${m:-${fields:+POST}} = POST ]]; then
        k=prpost il=1 ilr=${BASH_REMATCH[1]} ilt=${BASH_REMATCH[2]} bf= ilo= ilk=' ' ilp= iln= ils= ilc= ilsd=
        set -- ${args[@]+"${args[@]}"}
        while [ $# -gt 0 ]; do
          case "$1" in --*=*) set -- "${1%%=*}" "${1#*=}" "${@:2}" ;; -[XFfq]?*) set -- "${1:0:2}" "${1:2}" "${@:2}" ;; esac
          case "$1" in
            api|"${pos[1]}") ;;
            -X|--method|-q|--jq) shift ;;
            --silent) ;;
            -F|--field|-f|--raw-field) x=${2:-}; f=${x%%=*}
              # each field once; the body only from a file (-F body=@PATH), the others plain (-F k=@x reads a file)
              if [[ $x != *=* || $ilk == *" $f "* ]]; then ilo+=" $1 $x"
              elif [ "$f" = body ]; then [[ $1 == -F || $1 == --field ]] && [[ ${x#body=} == @* ]] && bf=${x#body=@} || ilo+=" $1 $x"
              elif [[ $f =~ ^(path|line|side|commit_id|start_line|start_side)$ ]] && [[ $1 == -f || $1 == --raw-field || ${x#*=} != @* ]]; then
                case $f in path) ilp=${x#*=} ;; line) iln=${x#*=} ;; start_line) ils=${x#*=} ;; commit_id) ilc=${x#*=} ;; *side) ilsd+=" ${x#*=}" ;; esac
              else ilo+=" $1 $x"; fi
              ilk+="$f "; shift ;;
            *) ilo+=" $1" ;;
          esac
          shift
        done
        [ -z "$ilo" ] || decide deny "Blocked: an inline PR comment (gh api -X POST repos/OWNER/REPO/pulls/N/comments) takes only -F body=@<absolute path> and the plain fields path, line, side, commit_id, start_line, start_side (each once), and -q/--jq; not:$ilo. Drop it and run it again."
        [ -n "$ilp" ] && [[ $iln =~ ^[0-9]+$ ]] && [[ -z $ils || $ils =~ ^[0-9]+$ ]] ||
          decide deny "Blocked: give the inline comment its path and line (and start_line, for a range) as plain fields, so the approval can name PATH:LINE."
        [[ "$ilp$bf" != *[\$\`]* ]] || plainer "Blocked: an inline PR comment with a \$ or backtick in its path or body file: the approval names them as written. Write the values out." expands
        # gh -F fills in {owner}, {repo}, {branch}: the action would name the placeholder, not what is sent.
        [[ $ilp != *[{}]* ]] || decide deny "Blocked: write the inline comment's path out, with no {placeholder}, so the approval names what is sent."
        # The action names PATH:LINE and the commit; a LEFT side (the old file's line) would be another line than it says.
        [[ -z $ilc || $ilc =~ ^[0-9a-f]{7,40}$ ]] && [[ -z ${ilsd// RIGHT/} ]] ||
          decide deny "Blocked: an inline comment's commit_id is a commit sha (hex) and its side and start_side only RIGHT (the new file's line), so the approval's PATH:LINE is the line it lands on."
        loc="$ilp:${ils:+$ils-}$iln"
      else
        { [ -n "$plain" ] || ! has_exp; } && { [ "${m:-${fields:+POST}}" = "" ] || [ "$m" = GET ]; } || apiw=1; continue
      fi ;;
    *) continue ;;
  esac
  calls=$((calls + 1)); host=$h kind=$k target=${pos[2]:-} repo=$r bodyfile=$bf body=$bd mode=$md modes=$mc gargs=${args[*]}
  [ -z "$il" ] || target=$ilt repo=$ilr body=
  [ -z "$hp" ] || help=1
done
[ -z "$apiw" ] || attended "Blocked: a gh api call that writes (a method other than GET, or fields) can't be named as an approved action. Use gh pr merge|comment|review (an inline comment: gh api -X POST repos/OWNER/REPO/pulls/N/comments -F body=@<absolute path> -f path=P -F line=L …), or hand the user the command with hand_command."
if [ "$calls" = 0 ]; then
  # Only read-only gh calls (pr list, issue view, api GET) or gh as a word: nothing to gate. A post or merge the walk
  # couldn't find as a call (quoted, glued, inside bash -c) fails closed.
  [ -z "$bbops" ] && { [ -z "$ghop" ] || { [ "$ghn" = "$ghcalls" ] && [ -z "$unread" ]; }; } && pass
  decide deny "Blocked: the approval hook can't read this as one PR/Jira comment post or PR merge. $alone"
fi
# Each read-only gh mention is one, never the gated call too: a hidden second post or merge still counts.
[ "$host" = gh ] || ghron=0
[ "$calls" = 1 ] && [ $((bbn + ghn - ghron)) = 1 ] ||
  decide deny "Blocked: a PR/issue comment post, review, merge or Teams/mail send must be the only bitbucketdc-cli/forgejo-cli/jiradc-cli/msgraph/gh call in its command (a gh one may share it with plain read-only gh calls: gh pr view|checks, gh run view|watch). $alone"
# A variable or shell expansion anywhere in a gated call (even in a flag's value, whatever the quoting) can drop or
# split a word and shift the target or --help to another argument. Write every word plainly.
if [ "$kind" != create ] && [ "$kind" != send ] && [ -z "${il:-}" ]; then
  case "${gargs:-}" in *[\$\`{*?[~]*|*"<("*|*">("*|*"=("*)
    plainer "Blocked: a gated $kind call with a variable or shell expansion in its words can't be checked by the approval hook: write it plainly, with no variable, \$(…), glob or brace. $alone" ;; esac
elif [ -n "${il:-}" ]; then
  ! has_exp || plainer "Blocked: a gated inline comment call with a variable or shell expansion in its words can't be checked by the approval hook: write it plainly, with no variable, \$(…), glob or brace. $alone"
fi
[ -z "$help" ] || has_exp || pass
if [ "$kind" = create ]; then
  # An apply session (first prompt from feedback brief): its create on the plugin's repo is scrubbed below first.
  # (-R as given, a URL or HOST/ form too, any case as GitHub's: a wider match only scrubs more)
  fb="$here/../skills/orchestrating-sessions/feedback" fbr=$("$here/../skills/orchestrating-sessions/feedback" repo 2>/dev/null | tr A-Z a-z)
  apply= fbkey= fp1=; [ -n "$fbr" ] && [ -f "$tp" ] && fp1=$(first_prompt "$tp" | head -n 1) && fbkey=$(sed -nE 's/^Work on ([^ :]+): Apply plugin feedback: .*/\1/p' <<<"$fp1") &&
    [ -n "$fbkey" ] && [[ -z $repo || $(tr A-Z a-z <<<"$repo") == *"$fbr"* ]] && apply=1
  # approvals.pr_create: the session opens its own task's PR without an ask (an issue still asks).
  prc=; [ "$crk" != pr ] || [ "$(cd "$cwd" 2>/dev/null && . "$here/../lib.sh" >/dev/null 2>&1 && config approvals.pr_create 2>/dev/null)" != true ] || [ -n "$reading" ] || prc=1
  [ -z "$prc" ] || [ -n "$apply" ] || pass
  [ -z "$crb" ] || plainer "Blocked: $crn with $crb: the approval hook takes only the options an approval can name, each written plainly (no --, no switch with a =value). Write it without, or hand the user the command with hand_command."
  [ -z "$bbc" ] || attended "Blocked: $crn can't be named as an approved action (the approval hook doesn't read its flags). Hand the user the command with hand_command."
  [ -z "$crf" ] || plainer "Blocked: gh $crk create $crf fills in text the approval can't name. Give --title and --body-file <absolute path>, or hand the user the command with hand_command."
  [ -n "$crt" ] || decide deny "Blocked: give $crn its --title, so the approval can name it."
  # the action names the text as written: a variable, $(…) or unquoted expansion there could hold anything when it runs
  [[ "${gargs:-}${crx[*]:-}$bodyfile$repo" != *[\$\`]* ]] && ! has_exp || plainer "Blocked: $crn with a \$ or backtick in its flags, repo or body file: the approval names them as written, not what they expand to. Write the values out." has_exp
  # the approval puts a value with a space in double quotes, so one holding a " could close them early and name other flags
  [[ "${crx[*]:-}" != *\"* ]] || attended "Blocked: $crn with a double quote in a flag's value: the approval quotes a value with a space in double quotes, so it couldn't name it unambiguously. Write the value without one."
  target=$crk
fi
[ -n "$target" ] || decide deny "Blocked: no PR id, issue key, chat, message id or recipient in this command."
short=
if [ -n "$host" ]; then
  # OWNER/REPO, from -R ([HOST/]OWNER/REPO or a URL) or the target's URL; the two must agree. A host other than
  # github.com stays in front (HOST/OWNER/REPO), so an approval for one host's PR doesn't cover another's.
  grep -qE '(^|[[:space:]])GH_HOST=' <<<"$cmd" && decide deny "Blocked: name the host in -R HOST/OWNER/REPO, not GH_HOST. $alone"
  norm() { local x=${1%/}; x=${x%.git}; x=${x#*://}; x=${x#github.com/}; echo "$x"; }
  if [[ $target =~ ^https?://([^/]+/[^/]+/[^/]+)/(pull|issues)/([0-9]+)/?$ ]]; then
    u=$(norm "${BASH_REMATCH[1]}") target=${BASH_REMATCH[3]}
    [ -z "$repo" ] || [ "$(norm "$repo")" = "$u" ] ||
      decide deny "Blocked: -R names $(norm "$repo") but the URL is in $u. Name one repository."
    repo=$u
  fi
  [ -z "$repo" ] || repo=$(norm "$repo")
  [[ $repo == */* ]] ||
    decide deny "Blocked: name the repository as -R OWNER/REPO (or give the PR's URL), so the approval can name OWNER/REPO#ID; gh's default repo isn't read here."
  if [ "$kind" = create ]; then what=$repo
  else
    [[ $target =~ ^[0-9]+$ ]] || decide deny "Blocked: the PR or issue id must be a number (or its URL), not a branch or nothing."
    what="$repo#$target" short="${repo##*/}#$target"
  fi
else
  case $kind in
    merge|prpost|review) [[ $target =~ ^[0-9]+$ ]] || decide deny "Blocked: the PR id must be a number."
                  [ -n "$repo" ] || decide deny "Blocked: name the repository with --repo, so the approval can name REPO#ID."
                  [ -z "$fj" ] || [[ $repo == */* ]] || decide deny "Blocked: name the repository as --repo OWNER/REPO, so the approval can name OWNER/REPO#ID."
                  what="$repo#$target"; [ -z "$fj" ] || short="${repo##*/}#$target" ;;
    jirapost) what=$target ;;
    create) [[ $repo == */* ]] || decide deny "Blocked: name the repository as --repo OWNER/REPO, so the approval can name it."
            what=$repo ;;
    send) short=$mshort
          [ -z "$att" ] || decide deny "Blocked: mail attachments can't be named by the body file's sha256. Send the text alone, or hand the user the command with hand_command." ;;
  esac
fi
# A glob, brace or pattern in the repo or target is the shell's to expand (zsh: acme/app* is acme/apple) and the
# relay check's to misread, so the approval would name other text than what runs.
[ "$kind" = send ] || [[ $what =~ ^[A-Za-z0-9._:/#-]+$ ]] ||
  decide deny "Blocked: the repository or target $what holds a character other than letters, digits and . _ : / # -. Name it as written, with no glob, brace or pattern."
# Turning auto-merge off only takes a landing back (a withdrawn feature approval's next step): no approval. That flag
# alone: --disable-auto=false beside a merge method merges.
[ "$kind $host $mfl" != 'merge gh --disable-auto ' ] || pass
if [ "$kind" = review ]; then
  [ "$modes" = 1 ] || decide deny "Blocked: give the review exactly one verdict (gh: one of --approve, --request-changes or --comment; forgejo-cli: --status APPROVED, REQUEST_CHANGES or COMMENT)."
  # Inline comments are text the body file's sha256 doesn't cover.
  [ -z "$cm" ] || decide deny "Blocked: a review's inline comments (--comments, --comments-file) can't be named by one sha256. Post each with forgejo-cli pr comment create --path --line --body-file <absolute path>, one approval each."
  # A review that approves with no body is a bare approval.
  [ "$mode$body$bodyfile" != approve ] || kind=approve
fi

if [ "$kind" = merge ] || [ "$kind" = approve ]; then
  action="$kind $what"
  [ "$kind" != merge ] || pinned
else
  bf='--body-file <absolute path>'; [ "$kind" != send ] || bf="$bf (mail forward: --comment-file)"
  [ "$kind$fj" != create1 ] || bf='--description-file <absolute path>'
  [ -z "$body" ] || decide deny "Blocked: post the comment with $bf, not inline text, so the approval can name the file's sha256."
  [ -n "$bodyfile" ] && [ "$bodyfile" != - ] || decide deny "Blocked: post the comment with $bf, so the approval can name the file's sha256."
  case "$bodyfile" in /*) ;; *) decide deny "Blocked: give the body file as an absolute path: $bf." ;; esac
  [ -f "$bodyfile" ] || decide deny "Blocked: no such body file: $bodyfile"
  # The sha256 is taken before the command runs, and one approval is one post: beside it only commands that can't write
  # the file or run the post again (no redirect to a file, no loop, no function, no "$(…)", which lex leaves as $_), and
  # no sleep, which leaves time to change it from another call. The post itself may be spelled by a path or a runner.
  beside=$(printf '%s\n' "$code" | awk "${awkv[@]}" -v "SAFE=${SAFE/ claude / shasum sha256sum date pwd }" "$awklib"'
    { s = s $0 "\n" } END { sub(/\n+$/, "", s); gsub(/\$\?/, "$0", s); u = lex(s)   # "$?" would read as $_ too
      gsub(/[A-Za-z0-9._\/~+-]*\/gh[ \t]/, "gh ", u); gsub(/bunx[ \t]/, "npx ", u)
      gsub(/npx([ \t]+(-y|--yes))*[ \t]+(-p|--package)[ \t=]+[A-Za-z0-9@._\/-]+[ \t]+((bitbucketdc|forgejo|jiradc|msgraph)-cli|msgraph)[ \t]/, "msgraph ", u)
      print (LQ == "" && (u !~ /[;|&()<>`\n]|\$_/ || safe(u) && u !~ /\$_|\([ \t\n\001]*\)|orchestrating-sessions|(^|[ \t\n;|&()`])(while|until)([ \t\n;|&()`]|$)/)) + 0 }') || exit 1
  [ "$beside" = 1 ] || decide deny "Blocked: a post shares its command only with plain reads (cd, cat, grep, jq, gh pr view, …): anything else could change the body file after its check, or post it twice. $alone"
  w=$(waits); [ -z "$w" ] || decide deny "Blocked: a post after a command that waits ($w, or one that may): its body file could change meanwhile, after this check. Run the wait on its own first, then the post."
  # An apply session's create on the plugin's own repo, under feedback.send auto (the person's standing yes for plugin
  # feedback) or approvals.pr_create, passes once feedback scrub finds nothing personal in its flags and body. A hit
  # goes the relay way with the scrub's lines, so the user can still pass a false positive.
  # Cheapest test first: feedback repo and config each source lib.sh, and the scrub is slow (minutes on a loaded
  # machine: it is bounded below).
  if [ "$kind" = create ] && [ -n "$apply" ] && [ "$host" = gh ] && [ "$(tr A-Z a-z <<<"$repo")" = "$fbr" ]; then
    # Issue first (feedback.md, Applying step 4): the PR closes the issue of each case its first prompt names that is
    # sent to one on this repo, and at least one is. Else it asks, however configured: the user may want it without.
    if [ "$crk" = pr ]; then
      ns= miss=
      # A transferred repo: GitHub prints the issue's URL under the new owner, which gh resolves the old name to.
      fbn=$(gh repo view "$fbr" --json nameWithOwner -q .nameWithOwner 2>/dev/null | tr A-Z a-z) && [[ $fbn == */* ]] || fbn=$fbr
      fbx="(${fbr//./\\.}|${fbn//./\\.})"
      for c in $(sed -nE 's/^Work on [^ :]+: Apply plugin feedback: (.*)\. Follow feedback\.md.*/\1/p' <<<"$fp1"); do
        n=$(grep -m 1 '^- status: sent ' "$c" 2>/dev/null | tr A-Z a-z | sed -nE "s#^- status: sent https://github\\.com/$fbx/issues/([0-9]+)([^0-9].*)?\$#\\2#p")
        [ -n "$n" ] || continue; ns+=" #$n"
        grep -qiE "(^|[^[:alnum:]])(close[sd]?|fix(e[sd])?|resolve[sd]?):?[[:space:]]+($fbx#|https://github\\.com/$fbx/issues/|#)$n([^0-9]|\$)" "$bodyfile" || miss+=" #$n"
      done
      if [ -z "$ns" ]; then miss="no case of this batch is marked sent <its issue url> yet"
      elif [ -n "$miss" ]; then miss="its body has no Fixes line for$miss"; fi
      [ -z "$miss" ] || hit="this PR doesn't close its cases' issues: $miss. Issue first (feedback.md, Applying step 4): open one issue per case, mark the case sent <its url>, give the body a Fixes #N line per issue, and run it again. Only if the user wants this PR without them, ask:"
    fi
    auto=; [ "$(cd "$cwd" 2>/dev/null && . "$here/../lib.sh" >/dev/null 2>&1 && config feedback.send 2>/dev/null)" != auto ] || auto=1
    if [ -z "$hit" ] && [ -n "$auto$prc" ]; then
      [ -z "$cro" ] || decide deny "Blocked: under feedback.send auto (or approvals.pr_create in an apply session), gh $crk create takes only -R, -t/--title, -F/--body-file <absolute path>, -l/--label, -B/--base, -H/--head and -d/--draft; not:$cro. Drop it and run it again."
      # The scrubbed flags: all, but -H only its branch, and not when it is the session's own (its name, which matches
      # key_pattern): its fork owner is public, and git push publishes that branch anyway. Own: the cwd's branch, or the
      # first prompt's task key (the branch's name), since a session in the main checkout works in a worktree by path
      # and name_session only renames it at turn end.
      own=$(git -C "$cwd" branch --show-current 2>/dev/null)
      ft=$(mktemp) || exit 1
      for x in ${crx[@]+"${crx[@]}"}; do case $x in
        '-H '*|'--head '*) x=${x#* }; x=${x#*:}; [ "$x" = "$own" ] || [ "$x" = "$fbkey" ] || printf -- '-H %s\n' "$x" ;;
        *) printf '%s\n' "$x" ;; esac; done > "$ft"
      # Bounded: past SO_SCRUB_SECS (120) of this hook's run it denies as timed out, well inside hooks.json's 180 s, so
      # a loaded machine never turns into a timeout that reads as a refusal. The scrub keeps building its cached list
      # (nohup, no fd of this hook's: it outlives the hook), so the next try reads it.
      fo=$(mktemp) || exit 1
      nohup "$fb" scrub --cached "$ft" "$bodyfile" > "$fo" 2>&1 < /dev/null & sp=$!
      while kill -0 "$sp" 2>/dev/null && [ "$SECONDS" -lt "${SO_SCRUB_SECS:-120}" ]; do sleep 1; done
      kill -0 "$sp" 2>/dev/null &&
        decide deny "Timed out, not refused: feedback scrub of this gh $crk create didn't finish in ${SO_SCRUB_SECS:-120} s (a busy machine). It keeps building its list in the background: run the same command again in a minute or two."
      wait "$sp"; fr=$? out=$(cat "$fo"); rm -f "$ft" "$fo"
      [ "$fr" != 0 ] || pass
      hit="feedback scrub found something personal in this gh $crk create (the flags or $bodyfile):
${out//"$ft"/the flags}
Reword it and run it again. Only if every line is a false positive (a commit SHA, a test key in quoted code), ask:"
    fi
  fi
  [ "$kind" != create ] || [ -z "$prc" ] || [ -n "$hit" ] || pass
  sha=$(sha256_of "$bodyfile"); [ "${#sha}" = 64 ] || exit 1
  reads "$bodyfile"
  if [ "$kind" = review ]; then action="post $mode review $bodyfile on $what (sha256 $sha)"
  elif [ "$kind" = send ]; then action="$mv $bodyfile to $what (sha256 $sha)"
  elif [ "$kind" = create ]; then
    # a value with a space in double quotes, as the command spells it: they group its words, so `--title "a --label x"`
    # is never `--title a --label x`, nor the other way round
    y=(); for x in ${crx[@]+"${crx[@]}"}; do v=${x#* }; [[ $x != *' '* || $v != *[[:space:]]* ]] || x="${x%% *} \"$v\""; y+=("$x"); done
    x=${y[*]:-}; action="create $crk on $what from $bodyfile (sha256 $sha)${x:+ $x}"
  elif [ -n "$loc" ]; then action="post inline comment $bodyfile on $what at $loc${ilc:+ on commit $ilc} (sha256 $sha)"
  else action="post comment $bodyfile on $what (sha256 $sha)"; fi
fi

elif [ -n "$fpush" ]; then
  kind=force-push repo=$fbase target=$fpush what="$fbase#$fpush" short="${fbase##*/}#$fpush" host= fj= action="force-push $fbase#$fpush with $fsrc"
else
  kind=merge what=$landing target=$landing short= host= fj= action="merge $landing"
  pinned
  # session-status --land OWNER/REPO#N (the same regex it uses) merges a GitHub PR: gated as gh pr merge N -R OWNER/REPO,
  # so one relay covers either command, used once over both.
  if [[ $landing =~ ^([A-Za-z0-9._-]+/[A-Za-z0-9._-]+)#([0-9]+)$ ]]; then
    host=gh repo=${BASH_REMATCH[1]} target=${BASH_REMATCH[2]} short=${BASH_REMATCH[1]##*/}#${BASH_REMATCH[2]}
  fi
fi
# The relays this session received: peer messages from another session (not a subagent's hand-back), newest
# first: sender name, quote, action, source sessionId, source cwd, the transcript it came in (tab-free JSON lines).
# A handover's successor (`Supersedes: ID` in its first prompt, ID's transcript beside its own) also has the relays
# its predecessors received, so an approval relayed before the handover still holds; each is used once over the chain.
[ -f "$tp" ] || ask_for "$action" "$action" "$what"
relays= f=$tp hops=0
while [ -f "$f" ] && (( hops++ < 20 )); do
  ! grep -q 'APPROVAL relayed from the user' "$f" || relays="$(jq -c --arg f "$f" '
    (if .type == "user" then .origin elif .type == "attachment" and .attachment.type == "queued_command" then .attachment.origin else null end) as $o
    | select($o.kind? == "peer" and (($o.from // "") | startswith("uds:")) and ($o.handback | not))
    | ($o.body // "") as $b
    | $b | [scan("APPROVAL relayed from the user\\nQuote: ([\\s\\S]*?)\\nAction: ([^\\n]*)\\nSource: ((?:local_)?[0-9a-f-]{36}) ([^\\n]+)")]
    | .[] | {name: $o.name, quote: .[0], action: .[1], sid: .[2], scwd: .[3], tp: $f}' "$f" 2>/dev/null)${relays:+
$relays}" || exit 1   # the predecessor's go first: older, and the loop below reads newest first
  first=$(first_prompt "$f")
  sup=$(grep -m1 -oE 'Supersedes: [0-9a-f]{8}-[0-9a-f-]{27}' <<<"$first") || break; sup=${sup#Supersedes: }
  # --handover's task prompt names the predecessor's transcript (another account's projects folder, maybe); a chunk's
  # doesn't: then it is beside this one's.
  nf=$(grep -m1 -oE "Supersedes: $sup \\(transcript [^;]+;" <<<"$first"); nf=${nf#*(transcript }; nf=${nf%;}
  [ "${nf##*/}" = "$sup.jsonl" ] && f=$nf || f=$(dirname "$tp")/$sup.jsonl
done
# A settings copy (session-status --set's resume tier: lib.sh copy_of) holds its original's rows, relays included: a
# relay's used-once stamp keys on the transcript it came in, at the root of that transcript's copy chain (each original
# beside its copy, 20 hops at most), so a relay used before the copy is used in it too. Any other transcript is its own
# root. copy_root TRANSCRIPT sets croot, memoized in roots ("TRANSCRIPT<TAB>ROOT" lines); lib.sh fails closed.
roots=
copy_root() {
  local l
  while IFS= read -r l; do [ "${l%%$'\t'*}" != "$1" ] || { croot=${l#*$'\t'}; return 0; }; done <<<"$roots"
  croot=$1
  ! grep -qF '"type":"derived-from"' "$1" 2>/dev/null ||
    croot=$( . "$here/../lib.sh" >/dev/null 2>&1 || exit 1
      r=$1; for i in $(seq 20); do o=$(copy_of "$r") || break; r=${r%/*}/$o.jsonl; done; printf '%s' "$r") || exit 1
  roots+=$1$'\t'$croot$'\n'
}
# A relay counts for this command when its Action names the target as a whole word, and the sha256 for a post or
# "merge"/"approve" with no sha256 for a merge or bare approval (a gh review: its kind and "review" too); then the quote must verify, with the task key the Action names.
tried= amon= me=$(grep -F '"agent-name"' "$tp" 2>/dev/null | jq -r 'select(.type == "agent-name") | .agentName // empty' 2>/dev/null | tail -1) now=$(date +%s)
# The user's Yes on the coordinator pane to an ask that names this session as the one that runs its action: the pane
# wrote a grant (register.tsx writeGrant), good for a day, to this session's name or an 8+ hex prefix of its id
# (grants.sh grant_lines), backed by the pane answer it quotes (grant_backed). Last line: tried first.
while IFS= read -r l; do
  grant_backed "$l" "$now" >/dev/null || continue   # the row id it prints is grant_take's; this hook's used stamp is below
  relays=${relays:+$relays
}$l
done < <(grant_lines "$sid" "$me" "$now")
# A land grant (register.tsx writeGrant): the user's Yes to the start ask that named this session, its answer ending
# "Starts: <session>". It covers only this session's own PR, as gh pr merge N -R OWNER/REPO --auto --rebase alone (or
# --rebase alone: gh refuses --auto on a PR already clean, and the retry rule below lets that rerun), once, within a
# day: matched like an action grant, but any pane Yes of `by`'s with its quote backs it (a later answer for the key
# leaves it), and never one in a background coordinator's transcript (it has no pane to click). Own PR: same repo, its
# head the cwd's branch or the session's name (a worktree added by hand leaves the cwd on the main checkout). A feature
# grant (relaying.md, Feature approvals) that lists this session and covers land is taken the same way, once per slice,
# until it ends, but only as session-status slice_merged counts a landing: a head named for the slice (never just the
# cwd's branch, which may be anyone's), into the root's default branch.
land_backed() { # $1 the grant, as JSON
  local by bt
  by=$(jq -r '.by // ""' <<<"$1")
  [[ $by =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]] || return 1
  for bt in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/projects/*/"$by".jsonl; do [ -f "$bt" ] && break; done
  [ -f "$bt" ] && ! grep -qF '"sessionKind":"bg"' "$bt" || return 1
  grep -F "Approval pane answer for $(jq -r .key <<<"$1"): " "$bt" 2>/dev/null |
    jq -en --argjson g "$1" --argjson since $(( now - 86400 )) "$pane_def"'
      ("Approval pane answer for \($g.key): ") as $p
      | any(pane_texts($since) | .t; . == $g.quote) and ($g.quote | endswith(" Starts: \($g.name)"))
        and ($g.quote[($p | length):] | test("^yes\\b"; "i"))' >/dev/null 2>&1
}
# land_lines: the backed land grants this session may take, one JSON line each.
land_lines() {
  local g l
  for g in ~/.cache/session-status/grants/land-*.json; do
    [ -f "$g" ] || continue
    l=$(jq -c --arg me "$me" --arg sid "$sid" --argjson now "$now" --arg f "$g" --arg a "$action" '
      select(.kind == "land" and ([.quote, .session, .key] | all(type == "string")) and (.at | type == "number")
        and .at >= $now - 86400 and .at <= $now + 5
        and (.session as $s | ($s == $me and $me != "") or (($s | test("^[0-9a-f]{8}[0-9a-f-]*$")) and ($sid | startswith($s)))))
      | {grant: 1, land: 1, name: .session, quote, action: $a, key, by, tp: $f}' "$g" 2>/dev/null) || continue
    [ -n "$l" ] && land_backed "$l" && printf '%s\n' "$l"
  done
}
# feature_land_lines: the same for the feature grants (grants.sh feature_find: backed, not voided or withdrawn) that
# cover this session's landing, read under every account the user set up, as session-status's feature_dirs. A session
# with no id can't be shown to be named so at its start: it takes none. Run in a subshell (it sets GRANT_DIRS).
feature_land_lines() {
  local d
  [ -n "$sid" ] && [ -n "$me" ] && compgen -G "$HOME/.cache/session-status/grants/feat-*.json" >/dev/null || return 0
  d=$(cd "$cwd" 2>/dev/null && pwd -P) &&   # root is a physical path
    GRANT_DIRS=$(cd "$d" && . "$here/../lib.sh" >/dev/null 2>&1 && list_accounts --separate 2>/dev/null | cut -f1) && [ -n "$GRANT_DIRS" ] || return 0
  feature_find "" "$me" "$sid" "$d" "$now" | jq -c --arg me "$me" --arg a "$action" 'select(.covers | index(["land"]))
    | {grant: 1, land: 1, feature: 1, name: $me, quote, action: $a, key, by, row, root, tp}'
}
# origin_repo DIR: DIR's origin as norm writes a repo (OWNER/REPO, HOST/OWNER/REPO off github.com), in lower case.
origin_repo() {
  local u; u=$(git -C "$1" remote get-url origin 2>/dev/null) || return 1
  u=${u%/}; [[ ${u%.git} =~ ^([a-z+]+://)?([^@/]+@)?([^/:]+)(:[0-9]+)?[:/]([^/]+/[^/]+)$ ]] || return 1
  u=${BASH_REMATCH[3]}/${BASH_REMATCH[5]}; tr A-Z a-z <<<"${u#github.com/}"
}
# root_branches ROOT NAME: ROOT's default branch, then the branch its tasks.branch gives NAME (NAME when it holds no
# <key>), one per line. Run in a subshell (it sources lib.sh).
root_branches() {
  local db b
  cd "$1" 2>/dev/null && . "$here/../lib.sh" >/dev/null 2>&1 && db=$(config default_branch 2>/dev/null) && [ -n "$db" ] &&
    b=$(config tasks.branch 2>/dev/null) || return 1
  [[ $b == *'<key>'* ]] || b=$2
  printf '%s\n' "$db" "${b//<key>/$2}"
}
ltried=
if [ "$kind" = merge ] && [ "$host" = gh ] && { [ "${mfl:-}" = '--auto --rebase ' ] || [ "${mfl:-}" = '--rebase ' ]; }; then
  head_ref= hwhy= br=$(git -C "$cwd" branch --show-current 2>/dev/null)
  while IFS= read -r l; do
    n=$(jq -r .name <<<"$l") g=land own=$br base=
    # A feature grant is for its root's repository, whatever -R names.
    if [ "$(jq -r '.feature // empty' <<<"$l")" = 1 ]; then
      g=feature o=$(origin_repo "$(jq -r .root <<<"$l")") || o=
      [ -n "$o" ] && [ "$(tr A-Z a-z <<<"$repo")" = "$o" ] ||
        { ltried="the feature grant covers only PRs in its project's origin (${o:-unknown}), not $repo"; continue; }
      { IFS= read -r base && IFS= read -r own; } < <(root_branches "$(jq -r .root <<<"$l")" "$n") ||
        { ltried="the feature grant needs its project's default branch, which couldn't be read"; continue; }
    fi
    # A failed lookup isn't a fork: tried twice, then named as what it is, not "another repository" (stdout only: a
    # warning on stderr would break the JSON, and gh's words stay out of the reason the session reads).
    if [ -z "$hwhy" ]; then
      hj=$(gh pr view "$target" -R "$repo" --json headRefName,baseRefName,isCrossRepository,headRepositoryOwner 2>/dev/null </dev/null) ||
        hj=$(gh pr view "$target" -R "$repo" --json headRefName,baseRefName,isCrossRepository,headRepositoryOwner 2>/dev/null </dev/null) || hj=
      case $(jq -r '.isCrossRepository' <<<"$hj" 2>/dev/null) in
        false) head_ref=$(jq -r '.headRefName // ""' <<<"$hj") hwhy=$head_ref ;;
        true) hwhy="in another repository ($(jq -r '"\(.headRepositoryOwner.login // "?"):\(.headRefName // "?")"' <<<"$hj"))" ;;
        *) hwhy="unknown: gh pr view $target -R $repo failed: run it to see why, then the merge again" ;;
      esac
    fi
    [ -n "$head_ref" ] && { [ "$head_ref" = "$n" ] || [ "$head_ref" = "$own" ]; } ||
      { ltried="the $g grant covers only this session's own PR, from its branch ($n or ${own:-none here}); the head of $what is $hwhy"; continue; }
    [ -z "$base" ] || [ "$(jq -r '.baseRefName // ""' <<<"$hj")" = "$base" ] ||
      { ltried="the feature grant lands only into $base; the base of $what is $(jq -r '.baseRefName // "?"' <<<"$hj")"; continue; }
    relays=${relays:+$relays
}$l
  done < <(land_lines; feature_land_lines)
fi
w=$(sed 's/[][\.*^$+?(){}|]/\\&/g' <<<"$what")   # the target as text in the match below, every regex character escaped
otk= otk_done=   # own_key, read once for the relays below
while IFS= read -r r; do
  [ -n "$r" ] || continue
  act=$(jq -r .action <<<"$r") hint=
  # A send names all it sends: the whole action, word for word (none dropped or added, not another verb or target).
  if [ "$kind" = send ] || [ "$kind" = create ]; then
    grep -qF -- "$action" <<<"$act" || continue
    # a create's flags end its action: after them only the key or the session's name, so none was cut short
    [ "$kind" != create ] || [[ ${act#*"$action"} =~ ^([[:space:]]+for[[:space:]]+[A-Z][A-Z0-9_]+-[0-9]+)?([[:space:]]*\([^()]*\))?[.[:space:]]*$ ]] || continue
  # (a sentence's . or : may end it, but no target character follows: a relay for release/2.0 isn't one for release)
  else grep -qE "(^|[^A-Za-z0-9._:/#-])$w[.:]?([^A-Za-z0-9._:/#-]|$)" <<<"$act" || continue; fi
  if [ "$kind" = merge ] || [ "$kind" = approve ] || [ "$kind" = force-push ]; then
    grep -qiE "(^|[^a-z])$kind([^a-z]|$)" <<<"$act" && ! grep -qE '[0-9a-f]{64}' <<<"$act" || continue
    # A force-push's Action starts with its verb, and only a force-push's does: a name or note holding the other
    # verb (a session claude-plugins-force-push-x) approves neither for the other.
    fpv=merge; ! grep -qiE '^[[:space:]]*force-push[[:space:]]' <<<"$act" || fpv=force-push
    [ "$kind" = force-push ] && [ "$fpv" = force-push ] || { [ "$kind" != force-push ] && [ "$fpv" != force-push ]; } || continue
    [ "$kind" != force-push ] || grep -qE "(^|[^0-9a-f])$fsrc([^0-9a-f]|$)" <<<"$act" ||
      { tried=${tried:-"the relay for $what names another commit than $fsrc, the one pushed: a rebase after the yes needs a new yes"}; continue; }
  else
    grep -qF "$sha" <<<"$act" || continue
    # A gh comment's relay isn't a review's, and a review's names its kind: the word review counts outside the body
    # file's path and outside a name joined by - _ or . (…-review-pr-12-comment.md, a session x-review-y).
    nb=${act//"$bodyfile"/} rv='(^|[^A-Za-z0-9_.-])review([^A-Za-z0-9_.-]|$)'
    # An inline comment's relay says so and names "at PATH:LINE" as a whole word (a.md:12 isn't a.md:123 or x/a.md:12)
    # and its commit; a plain comment's relay never says inline: one approval, one post.
    iw='(^|[^A-Za-z0-9_.-])inline[[:space:]]+comment'
    if [ -n "$loc" ]; then
      [[ " $nb " =~ [[:space:]]at[[:space:]]+"$loc"[^A-Za-z0-9_./:-] ]] && grep -qiE "$iw" <<<"$nb" &&
        { [ -z "$ilc" ] || grep -qE "(^|[^A-Za-z0-9])$ilc([^A-Za-z0-9]|$)" <<<"$nb"; } ||
        { tried=${tried:-"the relay naming this target and sha256 doesn't name an inline comment at $loc${ilc:+ on commit $ilc}"}; continue; }
      nb=${nb//"$loc"/}
    elif [ "$kind" = prpost ] && grep -qiE "$iw" <<<"$nb"; then
      tried=${tried:-"the relay naming this target and sha256 is an inline comment's, not a comment's"}; continue
    fi
    [ "$kind" != prpost ] || [ -z "$host$fj" ] || ! grep -qiE "$rv" <<<"$nb" ||
      { tried=${tried:-"the relay naming this target and sha256 is a review's, not a comment's"}; continue; }
    [ "$kind" != review ] || { grep -qiE "(^|[^a-z-])$mode([^a-z-]|$)" <<<"$nb" && grep -qiE "$rv" <<<"$nb"; } || continue
  fi
  # A pane grant's quote was checked in its coordinator's transcript (grant_backed): no relay to verify.
  if [ "$(jq -r '.grant // empty' <<<"$r")" = 1 ]; then v="verified: the user's Yes on the coordinator pane: $(jq -r .quote <<<"$r")"
  else
    # (A send's key from outside its action: a subject or id there may hold words like UTF-8.)
    a=$act; [ "$kind" != send ] && [ "$kind" != create ] || a=${act/"$action"/}
    key=$target; [ "$kind" = jirapost ] || key=$(grep -oE '[A-Z][A-Z0-9_]+-[0-9]+' <<<"$a" | head -1)
    # (A landing's "approved under KEY" is verified with that KEY alone, whatever tracker key the Action also holds. A
    # create under a tracker KEY takes it here: its yes speaks of the PR or issue, not of landing.)
    ak=1; [ "$kind" != merge ] && [ "$kind" != create ] || ak=
    if [ -z "$ak" ] && [[ $a =~ ,[[:space:]]*approved[[:space:]]+under[[:space:]]+([A-Za-z0-9][A-Za-z0-9._-]*)\)[[:space:]]*\.?[[:space:]]*$ ]]; then
      key=${BASH_REMATCH[1]}; [ "$kind" = create ] && [[ $key =~ ^[A-Z][A-Z0-9_]+-[0-9]+$ ]] || key=
    fi
    # A merge is the task's landing, which approving the task covers: with session-name keys, an Action ending
    # "(<this session's name>)" is verified with that name, so the user's yes to the task itself verifies. A yes given
    # under another key whose answer started this session with its landing (a design task's pane ask): "(<this
    # session's name>, approved under <that key>)", verified with that key.
    # (A sentence's closing . after the bracket is allowed: it claims nothing. The name may hold spaces: a title.)
    if [ -z "$key" ] && { [ "$kind" = merge ] || [ "$kind" = create ]; } && [[ $act =~ \(([A-Za-z0-9][^(),]*)(,[[:space:]]*approved[[:space:]]+under[[:space:]]+([A-Za-z0-9][A-Za-z0-9._-]*))?\)[[:space:]]*\.?[[:space:]]*$ ]]; then
      nm=${BASH_REMATCH[1]} under=${BASH_REMATCH[3]} ownk=
      # The bracket may hold this session's task key, not its name (a readable title, #734): with no KEY of its own, a
      # merge is then held to the "approved under" rule below, a create to that key.
      if [ "$nm" != "$me" ]; then
        [ -n "$otk_done" ] || otk=$(own_key) otk_done=1
        [ "$nm" != "$otk" ] || { nm=$me; [ -n "$under" ] || { under=$otk; ownk=1; }; }
      fi
      [ "$nm" = "$me" ] || hint=" (its Action names the session $nm, but this session is ${me:-unnamed})"
      # Under another key, the yes itself must speak of the landing: a yes to start some task approves no merge.
      if [ -n "$under" ] && { [ "$kind" = merge ] || [ -z "$ownk" ]; } && ! jq -r .quote <<<"$r" | sed 's/ Asked:.*//' | grep -qiE '(^|[^a-z])(land|merg)'; then
        tried=${tried:-"the quote approved under $under doesn't speak of landing or merging"}; fault not-landing relay; continue; fi
      # (a yes asked under the name without its project prefix: verify-approval.sh takes the short key itself)
      [ "$nm" != "$me" ] || key=${under:-$me}
    elif [ -z "$key" ] && [ "$kind" = merge ] && [[ $act =~ \([A-Za-z0-9][^\)]*\)[^\)]*[^[:space:].\)][^\)]*$ ]]; then
      # A hand-written Action with words after its bracket (a merge instruction) isn't the landing form: say which is.
      hint=" (its Action has text after the closing bracket: relay exactly \"merge $what (<session name>)\", or \"merge $what (<session name>, approved under KEY)\", with nothing after it: swarm approval relay KEY writes that)"
    fi
    # No tracker key (session-name keys): the user's words must name the target itself (REPO#ID; OWNER/ may precede).
    [ -n "$key" ] || key=$short
    # A create has no REPO#ID: as context-watch.sh's relay check, its Action with no key verifies with this session's
    # task key, then its name (the first that verifies wins); not one naming another session (its hint), and not a
    # sub-coordinator's (KEY's yes to start it creates none of its PRs).
    keys=("$key") fb=
    [ -n "$key$hint" ] || [ "$kind" != create ] || { [ -n "$otk_done" ] || otk=$(own_key) otk_done=1; keys=("$otk" "$me") fb=1; }
    [[ ${keys[*]} =~ [^[:space:]] ]] || { tried=${tried:-"the matching relay's Action names no task key"}; fault no-key relay; continue; }
    # A relay quoting a pane grant's Yes (the quote names its key), the grant used already (its stamp below, "grant"):
    # that Yes is spent, as session-status --relay says. Quotes compared as verify-approval.sh reads them.
    rq=$(jq -r .quote <<<"$r") gu=
    for g in ~/.cache/session-status/grants/act-*.json; do
      [ -f "$g" ] && [ -e ~/.cache/session-status/approved/"$(printf '%s|grant|grant' "$g" | sha256_of | cut -c1-32)" ] &&
        jq -e --arg q "$rq" '
          def n: gsub("\\\\\""; "\"") | gsub("[“”„]"; "\"") | gsub("[‘’]"; "'"'"'") | gsub("^\\s+|\\s+$"; "");
          .kind == "action" and (.quote | type == "string") and (.quote | n) == ($q | n)' "$g" >/dev/null 2>&1 &&
        gu=$g && break
    done
    [ -z "$gu" ] || { tried=${tried:-"the relay quotes a pane grant's Yes that this hook used once already ($(jq -r .action "$gu" 2>/dev/null)): check whether that run went through; if not, the user needs to say yes on the pane again"}; fault used-grant relay; continue; }
    v= k1=
    for k in "${keys[@]}"; do
      [ -n "$k" ] && [ "$k" != "$k1" ] || continue
      vw=$(cd "$cwd" 2>/dev/null && jq -r .quote <<<"$r" |
          ANY_KEY=$ak bash "$here/../skills/orchestrating-sessions/verify-approval.sh" "$(jq -r .sid <<<"$r")" "$(jq -r .scwd <<<"$r")" "$(jq -r .name <<<"$r")" "$k" "$act")
      [ -n "$k1" ] || { k1=$k v=$vw; }
      [[ $vw != verified* ]] || { key=$k v=$vw; break; }
    done
    [ -n "$key" ] || key=$k1
    # A sub-coordinator (cached kind `subcoordinator KEY`, context-watch.sh) is asked for under KEY on its parent's
    # pane: a relay keyed by its own name (KEY-coordinator) verifies with KEY too. A merge only when the yes speaks of
    # the landing: KEY's yes to start the sub-coordinator lands none of its chunks.
    skind= skey=; [ "$key" != "$me" ] || [ -n "$fb" ] || [[ $v == verified* ]] || ! [[ $sid =~ ^[A-Za-z0-9_-]+$ ]] ||
      read -r skind skey _ 2>/dev/null < "${XDG_CACHE_HOME:-$HOME/.cache}/session-status/handoff-$sid.kind"
    if [ "$skind" = subcoordinator ] && [ "$kind" = merge ] && ! jq -r .quote <<<"$r" | sed 's/ Asked:.*//' | grep -qiE '(^|[^a-z])(land|merg)'; then
      v="$v; with this sub-coordinator's key $skey: the quote doesn't speak of landing or merging"
    elif [ "$skind" = subcoordinator ] && [ -n "$skey" ] && [ "$skey" != - ] && [ "$skey" != "$key" ]; then
      v2=$(cd "$cwd" 2>/dev/null && jq -r .quote <<<"$r" |
        ANY_KEY=$ak bash "$here/../skills/orchestrating-sessions/verify-approval.sh" "$(jq -r .sid <<<"$r")" "$(jq -r .scwd <<<"$r")" "$(jq -r .name <<<"$r")" "$skey" "$act") && v=$v2 ||
        v="$v; with this sub-coordinator's key $skey: $v2"
    fi
  fi
  # One use per relay: a rerun (the CLI timed out after the server took it) needs a new approval.
  # ponytail: used up when allowed, not when the command succeeds; the deny says to check before asking again. A gh
  # merge whose PR is still open with no auto-merge queued (gh refused it: --auto on a clean PR, or Base branch was
  # modified) didn't use it, while the PR's head is the one the first run saw, or a rebase of it with the same diff
  # (the used stamp holds both): new commits, or a rebase that changed the diff, need a new approval.
  # A land grant is used once whatever the PR: its stamp leaves out the action. So is an action grant (it names one
  # action): its stamp is its file's alone, which session-status --relay checks before printing its go note.
  ua=$action uj=$(jq -c "del(.tp)" <<<"$r"); [ "$(jq -r '.grant // empty' <<<"$r")" != 1 ] || ua=grant uj=grant
  [ "$(jq -r '.land // empty' <<<"$r")" != 1 ] || ua=land uj=land
  # A Desktop sender may write either of its ids as the Source: one stamp for both, or one yes would run twice.
  ou=; [ "$ua" != "$action" ] || [[ $(jq -r '.name // ""' <<<"$r") != local_* ]] || { ou=$uj; uj=$(jq -c '.sid = .name' <<<"$uj"); }
  ut=$(jq -r .tp <<<"$r"); [ "$(jq -r '.grant // empty' <<<"$r")" = 1 ] || { copy_root "$ut"; ut=$croot; }
  used=~/.cache/session-status/approved/$(printf '%s|%s|%s' "$ut" "$ua" "$uj" | sha256_of | cut -c1-32)
  # a feature grant is used once per slice: the stamp the pane and session-status read (grants.sh feature_used_path)
  [ "$(jq -r '.feature // empty' <<<"$r")" != 1 ] || used=$(feature_used_path "$r" "$me") || exit 1
  # (a relay used before that, stamped with its Source as written, stays used)
  if [ -n "$ou" ] && [ ! -e "$used" ]; then
    o=~/.cache/session-status/approved/$(printf '%s|%s|%s' "$ut" "$ua" "$ou" | sha256_of | cut -c1-32)
    [ ! -e "$o" ] || used=$o
  fi
  # an action grant used before its stamp was keyed by its file (0.235.0 and older: its action and JSON) stays used
  if [ "$ua" = grant ] && [ ! -e "$used" ]; then
    o=~/.cache/session-status/approved/$(printf '%s|%s|%s' "$ut" "$action" "$(jq -c "del(.tp)" <<<"$r")" | sha256_of | cut -c1-32)
    [ ! -e "$o" ] || used=$o
  fi
  case "$v" in
    verified*) # A force-push overwrites someone's branch: the user's words (or the message they answered) say so, not
               # only the coordinator's Action: a yes to merge or approve the PR isn't one to force-push it, and a yes
               # to another commit (one before a rebase) isn't one to push this one. As one phrase, "force-push
               # [OWNER/]REPO#N with SHA", in the quote or verify-approval's first line (the answered question, folded
               # onto it), never its later lines: those hold commands this session handed the user, its own words.
               [ "$kind" != force-push ] || { fo=${fbase%%/*} fr=${fbase#*/}
                 grep -qiE "(^|[^A-Za-z0-9_./-])force[- ]?push[[:space:]]+(${fo//./\\.}/)?${fr//./\\.}#$fpush[[:space:]]+with[[:space:]]+$fsrc([^0-9a-f]|$)" <<<"$(jq -r .quote <<<"$r")
${v%%$'\n'*}"; } ||
                 { tried=${tried:-"the user's words (or the question they answered) don't hold the phrase \"force-push $fbase#$fpush with $fsrc\""}; fault not-force-push relay; continue; }
               pr= pd=; [ "$kind" != merge ] || [ "$host" != gh ] || pr=$(gh pr view "$target" -R "$repo" --json state,autoMergeRequest,headRefOid,commits 2>/dev/null) || pr=
               # pd: what the PR lands, its commits' messages and authors and its diff, but the diff's blob ids, which a
               # rebase onto a moved base (GitHub's "Base branch was modified") changes when the base changed a file the
               # PR changes, nor its hunks' line numbers, which shift when the base grew above the change (as `git
               # patch-id` drops them; the lines and their context still count). A binary file's diff is its blob ids
               # alone: then no pd, and only the head decides.
               # shortcut: without line numbers, the same lines moved under identical context elsewhere in the file
               # (a repeated config stanza) hash the same; pin each hunk's place against the base if one is seen moved.
               # shortcut: pd holds the total diff, not each commit's patch (commits A' adds a file, B' removes it, same
               # messages: same pd), nor the base branch (a retarget plus a same-diff rebase passes); compare per-commit
               # `git patch-id --stable` and add baseRefName if a session is ever seen reshaping commits or retargeting.
               [ -z "$pr" ] || { pd=$(gh pr diff "$target" -R "$repo" 2>/dev/null) && [ -n "$pd" ] &&
                 ! grep -qE '^(Binary files .* differ|GIT binary patch)$' <<<"$pd" &&
                 pd=$({ jq -c '[.commits[]? | [.messageHeadline, .messageBody, [.authors[]? | .email]]]' <<<"$pr"; printf '%s\n' "$pd" | sed -E '/^index [0-9a-f]+\.\.[0-9a-f]+/d; s/^@@ -[0-9]+(,[0-9]+)? \+[0-9]+(,[0-9]+)? @@/@@/'; } | sha256_of) || pd=; }
               uh= ud=; [ ! -e "$used" ] || read -r uh ud < "$used" || :
               # A feature grant's stamp names its PR on line 2: another PR at the same head is a second landing, no rerun.
               fpr=; [ "$(jq -r '.feature // empty' <<<"$r")" != 1 ] || fpr=$(tr A-Z a-z <<<"$what")
               [ -z "$fpr" ] || [ ! -e "$used" ] || [ "$(sed -n 2p "$used")" = "$fpr" ] || uh=
               [ ! -e "$used" ] || jq -e --arg h "$uh" --arg d "$ud" --arg pd "$pd" '$h != "" and .state == "OPEN" and .autoMergeRequest == null
                   and (.headRefOid == $h or ($d != "" and $d == $pd))' <<<"${pr:-null}" >/dev/null 2>&1 ||
                 { tried=${tried:-"this relay was used once already: check whether that run landed before asking again"}
                   # (auto-merge still on for the head the merge ran on, or the same diff rebased: nothing to run again;
                   # a changed diff needs a new yes, so it keeps the used-once ask)
                   ! jq -e --arg h "$uh" --arg d "$ud" --arg pd "$pd" '.state == "OPEN" and .autoMergeRequest != null
                       and $h != "" and (.headRefOid == $h or ($d != "" and $d == $pd))' <<<"${pr:-null}" >/dev/null 2>&1 || amon=1
                   fault used-once relay; continue; }
               mkdir -p "${used%/*}" && { printf '%s %s\n' "$(jq -r '.headRefOid // empty' <<<"${pr:-null}" 2>/dev/null)" "$pd" | sed 's/ *$//'; [ -z "$fpr" ] || printf '%s\n' "$fpr"; } > "$used" || exit 1
               # This exact command, also handed to the user (hand_command): withdrawn, or the pane's Run posts it again.
               w=
               [ -z "$sid" ] || for c in ~/.cache/session-status/commands/*.json; do
                 # (under a claim it is being run, maybe by this very call: whoever holds the claim ends it)
                 [ -f "$c" ] && [ ! -e "${c%.json}.claim" ] && jq -e --arg s "$sid" --arg c "$raw" '.session == $s and .command == $c' "$c" >/dev/null 2>&1 || continue
                 rm -f "$c" && w=" (the same command you handed the user is withdrawn from the pane)"
               done
               decide allow "Relayed approval for $action (good for this one run)$w: $v" ;;
  esac
  tried=${tried:-${v:-verify-approval.sh failed}$hint}; fault unverified relay   # relays run newest first: the newest one's reason is the deny's
done < <(awk '{ l[NR] = $0 } END { for (i = NR; i > 0; i--) print l[i] }' <<<"$relays")   # newest first (no tail -r on Linux)
tried=${tried:-$ltried}   # a relay's reason first
[ -z "$amon" ] || attended "Blocked: $action ran already on its relay, and $what's auto-merge is still on for the head (or the diff) it ran on, so GitHub lands it once its checks pass. Don't run the merge again or ask for a new approval: wait for the PR to merge (gh pr view $target -R $repo --json state,autoMergeRequest)."
ask_for "$action${tried:+ (the relay found: $tried)}" "$action" "$what"
