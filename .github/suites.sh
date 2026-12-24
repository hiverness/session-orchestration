#!/usr/bin/env bash
# suites.sh: the shell suites CI runs, split into shards (test.yml's ubuntu and macos jobs). A unit is one *.test.sh git
# tracks, or one `if section NAME; then` block of a suite that has them, so a new suite or section needs no list.
#   suites.sh list          every unit, `LINES<TAB>SUITE<TAB>SECTION` (SECTION `-`: the whole suite)
#   suites.sh shard I N     the units of shard I of N, the same way, longest first
#   suites.sh run I N       run them: whole suites one after another, since many check their own speed, and a sectioned
#                           suite once with its sections' names, which it runs a few at a time itself. Exits 1 if any failed.
#   suites.sh scope BASE    `docs` when BASE..HEAD changes only *.md files, none of them one a script parses or copies;
#                           else, or in doubt, `full`
# shortcut: a unit's line count stands in for its time (about 0.2 s a line on both big suites); weigh by measured
# seconds if one shard keeps finishing long after the others.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

list() {
  local files; files=$(git ls-files '*.test.sh')
  while IFS= read -r f; do
    awk -v f="$f" -v OFS='\t' '
      /^if section [^ ;]*; then$/ { if (name != "") print NR - start, f, name; name = $3; sub(/;$/, "", name); start = NR }
      END { if (name != "") print NR - start + 1, f, name; else print NR, f, "-" }' "$f"
  done <<<"$files"
}
# Each unit, longest first, goes to the shard with the fewest lines so far.
shard() {
  [[ "$1/$2" =~ ^[1-9][0-9]*/[1-9][0-9]*$ ]] && [ "$1" -le "$2" ] || { echo "suites.sh: no shard $1 of $2" >&2; exit 2; }
  list | LC_ALL=C sort -t "$(printf '\t')" -k1,1nr -k2,2 -k3,3 |
    awk -F '\t' -v i="$1" -v n="$2" '{ m = 1; for (s = 2; s <= n; s++) if (sum[s] < sum[m]) m = s; sum[m] += $1; if (m == i) print }'
}
run() {
  local units suites t names bad=()
  units=$(shard "$1" "$2")
  [ -n "$units" ] || { echo "suites.sh: shard $1 of $2 has nothing to run"; exit 1; }
  suites=$(cut -f2 <<<"$units" | sort -u)
  while IFS= read -r t <&3; do
    names=$(awk -F '\t' -v t="$t" '$2 == t && $3 != "-" { print $3 }' <<<"$units")
    echo "== $t"
    bash "$t" $names </dev/null || bad+=("$t")
  done 3<<<"$suites"
  [ ${#bad[@]} -eq 0 ] || { echo "== failed in shard $1 of $2: ${bad[*]}"; exit 1; }
  echo "ok: $(wc -l <<<"$units" | tr -d ' ') units in shard $1 of $2"
}
scope() {
  local files f
  files=$(git diff --name-only --no-renames "$1" HEAD 2>/dev/null) && [ -n "$files" ] || { echo full; return; }
  while IFS= read -r f; do
    case $f in
      */templates/*.md | */status-reference.md | */worker.md) echo full; return ;;
      *.md) ;;
      *) echo full; return ;;
    esac
  done <<<"$files"
  echo docs
}
case "${1:-} $#" in
  'list 1') list ;;
  'shard 3') shard "$2" "$3" ;;
  'run 3') run "$2" "$3" ;;
  'scope 2') scope "$2" ;;
  *) echo "usage: suites.sh list | shard I N | run I N | scope BASE" >&2; exit 2 ;;
esac
