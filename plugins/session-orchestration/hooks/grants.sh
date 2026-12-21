# Upstream's pane grants (register.tsx writeGrant; skills/orchestrating-sessions/relaying.md, Grants): the user's Yes
# on an ask that carries an action and a session writes ~/.cache/session-status/grants/act-<ask>-<at>.json, {kind:
# "action", session, key, action, quote, at, by}. Sourced, definitions only, by hooks/approved-action.sh, which takes one
# for the action a gated command names, and by session-status, whose --set and --handover take one for a settings
# change (features/agent-settings.md). Also app_hosted (at the end), shared by both.

# sha256_of [FILE]: same as lib.sh sha256_of (hooks/approved-action.sh doesn't source lib.sh).
sha256_of() {
  local cmd out
  if command -v sha256sum >/dev/null 2>&1; then cmd=(sha256sum -b)
  elif command -v shasum >/dev/null 2>&1; then cmd=(shasum -a 256 -b)
  elif command -v openssl >/dev/null 2>&1; then cmd=(openssl dgst -r -sha256)
  else return 127; fi
  if [ $# -gt 0 ]; then out=$("${cmd[@]}" < "$1") || return
  else out=$("${cmd[@]}") || return; fi
  printf '%s\n' "${out%%[[:space:]]*}"
}

# jq -n: pane_texts(SINCE) gives {t, at, id} for each pane answer a transcript holds from SINCE (epoch s) on: a row this
# plugin's pane submitted (the engine sets that origin; no other plugin or session can), or its queued copy. A row of
# held answers (register.tsx, one "Approval pane answer for " line each) gives one per line, its id the row's, `#N`
# after it from the second line on. An answer a nested project's pane took from an ancestor's (register.tsx
# takeAnswered) is followed by a line naming the click's time: it ages (`at`, epoch s) and sorts from that time, not the row's.
pane_def='def pane: (. // {}) | .kind == "plugin" and .name == "session-orchestration";
  def clicked_at: (capture("^Coordinator pane: the answer above was clicked at (?<t>[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z) ").t | try fromdate catch null) // null;
  def answer_lines: if startswith("Approval pane answer for ") then [splits("\n")] as $ls
      | [range($ls | length) | select($ls[.] | startswith("Approval pane answer for ")) | {t: $ls[.], c: ($ls[. + 1] // "" | clicked_at)}]
    else [{t: ., c: null}] end;
  def pane_texts($since): inputs | . as $e
    | (if .type == "user" and (.origin | pane) then (.message.content | if type == "string" then . else ([.[]? | .text? // empty] | join(" ")) end)
       elif .type == "attachment" and .attachment.type == "queued_command" and (.attachment.origin | pane) then .attachment.prompt | tostring
       else empty end) as $t
    | ($e.timestamp // "" | sub("\\.[0-9]+Z$"; "Z") | try fromdate catch 0) as $ts
    | $t | answer_lines | to_entries[]
    | ([$ts, (.value.c // $ts)] | min) as $at | select($at >= $since)
    | {t: .value.t, at: $at, id: "\($e.uuid // $e.timestamp)\(if .key > 0 then "#\(.key)" else "" end)"};'

# grant_lines SID ME NOW: the action grants a session may take, unchecked against the pane (grant_backed), one JSON line
# each in file order, {grant: 1, name, quote, action, key, by, tp} (tp: its file): its fields strings, dated within a
# day of NOW (5 s ahead at most), naming the session by its name ME (non-empty) or an 8+ hex prefix of its id SID. A
# file holding more than one grant gives none: it never passed grant_backed's --argjson.
grant_lines() {
  local g l
  for g in ~/.cache/session-status/grants/act-*.json; do
    [ -f "$g" ] || continue
    l=$(jq -c --arg me "$2" --arg sid "$1" --argjson now "$3" --arg f "$g" '
      select(.kind == "action" and ([.action, .quote, .session, .key] | all(type == "string")) and (.at | type == "number")
        and .at >= $now - 86400 and .at <= $now + 5
        and (.session as $s | ($s == $me and $me != "") or (($s | test("^[0-9a-f]{8}[0-9a-f-]*$")) and ($sid | startswith($s)))))
      | {grant: 1, name: .session, quote, action, key, by, tp: $f}' "$g" 2>/dev/null) || continue
    [ -z "$l" ] || [[ $l == *$'\n'* ]] || printf '%s\n' "$l"
  done
}

# grant_backed GRANT NOW: GRANT (a grant_lines line) is the user's. A session can write a grant file too, so it counts
# only when the answer it quotes is the newest pane answer for its key (a Yes to an ask with another Action aside), a
# Yes ending in its Action, within a day of NOW, in the transcript of the coordinator that wrote it (`by`): a row only
# the pane writes (pane_texts). Prints that row's id (pane_texts: its uuid, else its timestamp).
grant_backed() {
  local by bt
  by=$(jq -r '.by // ""' <<<"$1")
  [[ $by =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]] || return 1
  for bt in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/projects/*/"$by".jsonl; do [ -f "$bt" ] && break; done
  [ -f "$bt" ] || return 1
  grep -F "Approval pane answer for $(jq -r .key <<<"$1"): " "$bt" 2>/dev/null |
    jq -enr --argjson g "$1" --argjson since $(( $2 - 86400 )) "$pane_def"'
      ("Approval pane answer for \($g.key): ") as $p
      # a Yes under the key to an ask with another Action (a deletion after a merge) leaves it; a No voids it (register.tsx voidGrants)
      | [pane_texts($since) | select(.t | startswith($p))
         | select(.t | ((test("\\. Asked: .* Action: ") and (.[($p | length):] | test("^yes\\b"; "i"))) | not)
                       or endswith(" Action: \($g.action)"))] | sort_by(.at) | last // empty
      | select(.t == $g.quote and (.t | endswith(" Action: \($g.action)")) and (.t[($p | length):] | test("^yes\\b"; "i")))
      | .id' 2>/dev/null
}

# grant_find ACTION SID ME NOW: PATH<TAB>GRANT of the backed grant (grant_lines, grant_backed) for exactly ACTION, the
# newest by its at, GRANT with `row`, the id of the pane row that backs it; exit 1 when there is none.
grant_find() {
  local l f r
  while IFS= read -r l; do
    jq -e --arg a "$1" '.action == $a' <<<"$l" >/dev/null 2>&1 && r=$(grant_backed "$l" "$4") || continue
    f=$(jq -r .tp <<<"$l")
    printf '%s\t%s\t%s\n' "$(jq -r '.at | numbers' "$f" 2>/dev/null)" "$f" "$(jq -c --arg r "$r" '. + {row: $r}' <<<"$l")"
  done < <(grant_lines "$2" "$3" "$4") | sort -t$'\t' -k1,1n | tail -1 | cut -f2- | grep .
}

# grant_take GRANT: claims GRANT (grant_find's) once, by the pane row that backs it: mkdir of its stamp,
# ~/.cache/session-status/approved/grant-<first 32 hex of sha256("by|key|action|row")>, printed; exit 1 when the stamp
# is there already (used) or GRANT has no row. A copy of its file is backed by the same row, so it is the same grant; a
# second Yes in the same words is a new row, so a new grant.
grant_take() {
  local s
  s=$(jq -j 'select(.row | type == "string" and . != "") | "\(.by)|\(.key)|\(.action)|\(.row)"' <<<"$1" 2>/dev/null) && [ -n "$s" ] || return 1
  s=$(printf '%s' "$s" | sha256_of) || return 1
  s=${s:0:32}
  [[ $s =~ ^[0-9a-f]{32}$ ]] || return 1
  s=~/.cache/session-status/approved/grant-$s
  mkdir -p "${s%/*}" && mkdir "$s" 2>/dev/null && echo "$s"
}
# grant_done PATH: the change it approved is made: its file goes (its stamp stays). grant_undo STAMP: the change
# failed: unclaimed, for the next try.
grant_done() { rm -f "$1"; }
grant_undo() { rmdir "$1" 2>/dev/null; }

# Feature grants (relaying.md, Feature approvals): a Yes to a feature ask writes grants/feat-<ask>-<at>.json, {kind:
# "feature", key, root, slices, covers, until, quote, at, by}: covers (start, land, release) for each listed slice, the
# session named so at its start, in root, until `until` (at most 14 days after the click), each slice's landing once.
# The quote ends with the Feature tail (register.tsx featureTail; until is whole minutes), rebuilt here from the grant's own fields:
feature_def='def tail: " Feature: \(.covers | join(", ")) of \(.slices | join(", ")) in \(.root) until \(.until | todate | .[:16])Z";'

# feature_all NOW: the well-formed feature grants live at NOW, unchecked against the pane (feature_backed), one JSON line
# each, {feature: 1, key, root, slices, covers, until, at, quote, by, tp} (tp: its file).
feature_all() {
  local g l
  for g in ~/.cache/session-status/grants/feat-*.json; do
    [ -f "$g" ] || continue
    l=$(jq -c --argjson now "$1" --arg f "$g" '
      select(.kind == "feature" and ([.key, .root, .quote, .by] | all(type == "string")) and ([.at, .until] | all(type == "number"))
        and (.slices | type == "array" and length > 0 and length <= 12 and all(type == "string" and test("^[A-Za-z0-9._-]+$")))
        and (.covers | type == "array" and length > 0 and all(IN("start", "land", "release")))
        and (.root | startswith("/")) and .at <= $now + 5 and $now < .until and .until > .at and .until - .at <= 14 * 86400)
      | {feature: 1, key, root, slices, covers, until, at, quote, by, tp: $f}' "$g" 2>/dev/null) || continue
    [ -z "$l" ] || [[ $l == *$'\n'* ]] || printf '%s\n' "$l"
  done
}

# grant_dirs: the config dirs (accounts) whose transcripts a feature grant's checks read, one per line: GRANT_DIRS, which
# the caller sets to the accounts the user set up (list_accounts --separate); unset, the current one only.
grant_dirs() { printf '%s\n' "${GRANT_DIRS:-${CLAUDE_CONFIG_DIR:-$HOME/.claude}}"; }
# grant_transcript SID: SID's transcript in one of them.
grant_transcript() {
  local d t
  while IFS= read -r d; do
    for t in "$d"/projects/*/"$1".jsonl; do [ ! -f "$t" ] || { printf '%s\n' "$t"; return 0; }; done
  done <<<"$(grant_dirs)"   # no pipe: this loop may return early
  return 1
}

# named_at_start SID NAME: SID's transcript names it NAME first and last (no /rename or name_session into NAME).
named_at_start() {
  local t
  t=$(grant_transcript "$1") && grep -F 'agent-name' "$t" 2>/dev/null |
    jq -se --arg n "$2" '[.[] | select(.type == "agent-name") | .agentName] | length > 0 and first == $n and last == $n' >/dev/null 2>&1
}

# feature_lines ME SID CWD NOW: the feature grants (feature_all) session SID, named ME, in CWD may take: ME listed, SID
# named ME at its start (SID empty: no session yet, a start's check), CWD the grant's root or inside it.
feature_lines() {
  [ -n "$1" ] && { [ -z "$2" ] || named_at_start "$2" "$1"; } || return 0
  feature_all "$4" | jq -c --arg me "$1" --arg cwd "$3" 'select((.slices | index([$me])) and (.root as $r | $cwd == $r or ($cwd | startswith($r + "/"))))'
}

# feature_backed GRANT NOW: GRANT (a feature_all line) is the user's: `by`'s transcript holds its quote, a Yes ending with
# the tail its fields rebuild, clicked from `at` to `until`; no later answer voids it (feature_voided); no revoke stamp
# (feature_revoked). Prints the id of the row that backs it: the first with the quote, as the pane picks it
# (register.tsx featureRow), since the stamps' names hold it.
feature_backed() {
  local by bt r
  by=$(jq -r '.by // ""' <<<"$1")
  [[ $by =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]] && bt=$(grant_transcript "$by") || return 1
  r=$(grep -F "Approval pane answer for $(jq -r .key <<<"$1"): " "$bt" 2>/dev/null |
    jq -nr --argjson g "$1" --argjson since "$(jq '.at | floor' <<<"$1")" "$pane_def$feature_def"'
      ("Approval pane answer for \($g.key): ") as $p
      | [pane_texts($since) | select(.t == $g.quote)] | first // empty
      | select(.at <= $g.until and (.t | startswith($p) and endswith($g | tail)) and (.t[($p | length):] | test("^yes\\b"; "i")))
      | "\(.at) \(.id)"' 2>/dev/null) && [ -n "$r" ] || return 1
  ! feature_voided "$1" "${r%% *}" "$bt" "$2" && ! feature_revoked "$(jq -c --arg r "${r#* }" '. + {row: $r}' <<<"$1")" || return 1
  echo "${r#* }"
}
# feature_voided GRANT AT BT NOW: a pane answer from AT on (the backing row's time) voids GRANT, in any session's
# transcript in the folder of `by`'s (BT) or of the grant's root, under any account (grant_dirs): after a handover the
# user answers on the successor's pane. What voids it: an answer to a feature ask under its key and root (a No, a
# Withdraw, another Yes), or typed words to the same question (the pane adds no tail to those). Unreadable: voided.
# shortcut: typed words to a reworded re-ask read like any other ask's answer, so only the pane's deleting the file voids
# it then; a mark on that answer line (register.tsx answerText) would close it.
feature_voided() {
  local c d f p seen= files=
  p="Approval pane answer for $(jq -r .key <<<"$1"): "
  while IFS= read -r c; do
    for d in "$c" "$c/projects"; do [ ! -d "$d" ] || [ -x "$d" ] || return 0; done
    for d in "$c/projects/$(basename "$(dirname "$3")")" "$c/projects/$(jq -r '.root | gsub("[^A-Za-z0-9]"; "-")' <<<"$1")"; do
      [ -d "$d" ] || continue
      d=$(cd "$d" 2>/dev/null && pwd -P) || return 0
      [[ $seen != *"|$d|"* ]] || continue
      seen+="|$d|"
      # only files written since AT, in the C locale: a project's folder holds hundreds of MB
      files+=$(LC_ALL=C find "$d" -maxdepth 1 -name '*.jsonl' -mmin "-$(( ($4 - $2) / 60 + 2 ))" -exec sh -c '
        p=$1; shift; for f; do [ -r "$f" ] || exit 2; done; grep -lF -- "$p" "$@"; [ $? -le 1 ]' sh "$p" {} + 2>/dev/null)$'\n' || return 0
    done
  done <<<"$(grant_dirs)"   # no pipe: this loop may return early
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    # in a file with the Yes itself, only what was clicked after it: by click time (a nested project's pane writes an
    # ancestor's answers later, in any order), then in file order (answers held together share one row, so one time)
    [ "$(grep -F -- "$p" "$f" 2>/dev/null | jq -n --argjson g "$1" --argjson since "$2" --arg p "$p" "$pane_def$feature_def"'
      ($g.quote | rtrimstr($g | tail) | capture("^.*?(?<q>\\. Asked: .*)$").q) as $q
      | [pane_texts($since)] | sort_by(.at) | map(.t) | .[(rindex([$g.quote]) // -1) + 1:]
      | any(.[]; startswith($p)
          and (endswith($q) or (test(" Asked: .* Feature: [^\n]* until [0-9TZ:-]+$") and contains(" in \($g.root) until "))))' 2>/dev/null)" = false ] || return 0
  done <<<"$files"
  return 1
}

# feature_hash GRANT [SLICE]: the first 32 hex of sha256("by|key|row") (its revoke stamp), or of "by|key|SLICE|row" (that
# slice's used stamp: it landed), GRANT carrying the backing row's id as `row` (feature_find).
feature_hash() {
  local s
  s=$(jq -j --arg s "${2:-}" 'select(.row | type == "string" and . != "") | [.by, .key] + (if $s == "" then [] else [$s] end) + [.row] | join("|")' <<<"$1" 2>/dev/null) &&
    [ -n "$s" ] && s=$(printf '%s' "$s" | sha256_of) && [[ ${s:0:32} =~ ^[0-9a-f]{32}$ ]] && echo "${s:0:32}"
}
# feature_revoked GRANT: withdrawn (the pane's Withdraw, session-status --feature KEY --withdraw): ~/.cache/session-status/grants/revoked/<hash> is there.
feature_revoked() { local h; h=$(feature_hash "$1") && [ -e ~/.cache/session-status/grants/revoked/"$h" ]; }
# feature_used_path GRANT SLICE: SLICE's used stamp, ~/.cache/session-status/approved/<hash> (the approval hook makes it
# at the slice's landing; the pane reads it): its landing is taken. It only takes rights away: any session can make one,
# so a release is covered by the slice's merged PR (session-status slice_merged), never by this.
feature_used_path() { local h; h=$(feature_hash "$1" "$2") && echo ~/.cache/session-status/approved/"$h"; }

# feature_find KEY ME SID CWD NOW: the backed, unwithdrawn feature grants under KEY that ME may take (feature_lines),
# each with `row`, one line each; exit 1 when there is none. ME empty: all of them, wherever they are (a listing).
feature_find() {
  local l r n=0
  while IFS= read -r l; do
    jq -e --arg k "$1" '.key == $k or $k == ""' <<<"$l" >/dev/null 2>&1 && r=$(feature_backed "$l" "$5") || continue
    jq -c --arg r "$r" '. + {row: $r}' <<<"$l"; n=1
  done < <(if [ -n "$2" ]; then feature_lines "$2" "$3" "$4" "$5"; else feature_all "$5"; fi)
  [ "$n" = 1 ]
}

# app_hosted: the caller runs in a session the coordinator app hosts: SO_HOST=app, and the CLI running the caller (its
# first ancestor that isn't a shell or timeout) is a child of SO_APP_PID, the app's own node process. A claude a session starts
# from its Bash inherits both variables, but its parent is that shell (one that sets SO_APP_PID=$$ too), so it isn't.
# approved-action.sh asks the user in the app for it; session-status --start marks the registry row `app` by it.
# shortcut: a program a session writes (node spawning claude with both set) still passes; the upgrade is the app
# answering the hook itself (a per-session secret the session's env never holds).
app_hosted() {
  local p=$PPID c
  [ "${SO_HOST:-}" = app ] && [[ ${SO_APP_PID:-} =~ ^[0-9]+$ ]] || return 1
  # Node 24 on Linux names its main thread, so ps shows MainThread there
  c=$(ps -o comm= -p "$SO_APP_PID" 2>/dev/null) && [[ ${c##*/} =~ ^(node|MainThread)$ ]] || return 1
  while [[ $p =~ ^[0-9]+$ ]] && [ "$p" -gt 1 ] && c=$(ps -o comm= -p "$p" 2>/dev/null) && [[ ${c##*/} =~ ^-?(sh|bash|zsh|dash|g?timeout)$ ]]; do
    p=$(ps -o ppid= -p "$p" 2>/dev/null | tr -d ' ')
  done
  [[ $p =~ ^[0-9]+$ ]] && [ "$(ps -o ppid= -p "$p" 2>/dev/null | tr -d ' ')" = "$SO_APP_PID" ]
}
