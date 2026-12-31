#!/usr/bin/env bash
# suites.sh: the shell suites CI runs, split into shards (test.yml's ubuntu and macos jobs). A unit is one *.test.sh git
# tracks, or one `if section NAME; then` block of a suite that has them, so a new suite or section needs no list.
#   suites.sh list          every unit, `SECONDS<TAB>SUITE<TAB>SECTION` (SECTION `-`: the whole suite)
#   suites.sh shard I N     the units of shard I of N, the same way, longest first
#   suites.sh run I N       run them: whole suites one after another, since many check their own speed, and a sectioned
#                           suite once with its sections' names, which it runs a few at a time itself. Exits 1 if any failed.
#   suites.sh estimate N    the seconds each of N shards should take
#   suites.sh times < LOG   suites.tsv anew, from the `took N s: SECTION` lines of a main run's macOS jobs
# suites.tsv holds each unit's measured macOS seconds, the slower machine. A unit it lacks counts as a second per 5
# lines, so a stale table only costs balance. One shard finishing long after the others: write it anew (the command is
# `gh run view RUN -R OWNER/REPO --log > LOG`, then `times`).
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

list() {
  local files; files=$(git ls-files '*.test.sh')
  while IFS= read -r f; do
    awk -v f="$f" -v OFS='\t' '
      /^if section [^ ;]*; then$/ { if (name != "") print NR - start, f, name; name = $3; sub(/;$/, "", name); start = NR }
      END { if (name != "") print NR - start + 1, f, name; else print NR, f, "-" }' "$f"
  done <<<"$files" | awk -F '\t' -v OFS='\t' -v t=.github/suites.tsv '
    BEGIN { while ((getline l < t) > 0) { split(l, a, "\t"); sec[a[2], a[3]] = a[1] } }
    { print (($2, $3) in sec) ? sec[$2, $3] : int($1 / 5) + 1, $2, $3 }'
}
# Each unit, longest first, goes to the shard that then ends first. A shard takes its whole suites' sum plus, for each
# sectioned suite, its longest section or a quarter of their sum (both runners have 4 cores), whichever is more.
split() {   # I N: shard I's units; 0 N: every shard's seconds
  list | LC_ALL=C sort -t "$(printf '\t')" -k1,1nr -k2,2 -k3,3 | awk -F '\t' -v i="$1" -v n="$2" '
    function part(sum, top) { return sum / 4 > top ? sum / 4 : top }
    # + 0 below: gawk crashes on an unset element passed as an argument
    { best = 0
      for (s = 1; s <= n; s++) {
        k = s SUBSEP $2
        e = est[s] + ($3 == "-" ? $1 : part(sum[k] + $1, top[k] > $1 ? top[k] : $1) - part(sum[k] + 0, top[k] + 0))
        if (!best || e < low) { best = s; low = e }
      }
      est[best] = low
      if ($3 != "-") { k = best SUBSEP $2; sum[k] += $1; if ($1 > top[k]) top[k] = $1 }
      if (best == i) print }
    END { if (!i) for (s = 1; s <= n; s++) printf "%d\t%d s\n", s, est[s] }'
}
shard() {
  [[ "$1/$2" =~ ^[1-9][0-9]*/[1-9][0-9]*$ ]] && [ "$1" -le "$2" ] || { echo "suites.sh: no shard $1 of $2" >&2; exit 2; }
  split "$1" "$2"
}
times() {
  awk -F '\t' -v OFS='\t' '$1 ~ /^macos \(/ { split($3, w, " ")
    if (w[2] == "==") f = w[3]; else if (w[2] == "took" && w[4] == "s:") print w[3], f, w[5] }' |
    LC_ALL=C sort -t "$(printf '\t')" -k2,2 -k3,3
}
run() {
  local units suites t names t0 bad=()
  units=$(shard "$1" "$2")
  [ -n "$units" ] || { echo "suites.sh: shard $1 of $2 has nothing to run"; exit 1; }
  suites=$(cut -f2 <<<"$units" | sort -u)
  while IFS= read -r t <&3; do
    names=$(awk -F '\t' -v t="$t" '$2 == t && $3 != "-" { print $3 }' <<<"$units")
    echo "== $t"
    t0=$SECONDS
    bash "$t" $names </dev/null || bad+=("$t")
    [ -n "$names" ] || echo "took $(( SECONDS - t0 )) s: -"
  done 3<<<"$suites"
  [ ${#bad[@]} -eq 0 ] || { echo "== failed in shard $1 of $2: ${bad[*]}"; exit 1; }
  echo "ok: $(wc -l <<<"$units" | tr -d ' ') units in shard $1 of $2"
}
case "${1:-} $#" in
  'list 1') list ;;
  'shard 3') shard "$2" "$3" ;;
  'run 3') run "$2" "$3" ;;
  'estimate 2') split 0 "$2" ;;
  'times 1') times ;;
  *) echo "usage: suites.sh list | shard I N | run I N | estimate N | times < LOG" >&2; exit 2 ;;
esac
