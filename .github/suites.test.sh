#!/usr/bin/env bash
# suites.sh: in this repo the shards together are every tracked suite and every section it would run itself, each once;
# in a fixture repo a new suite needs no list, a failing one fails its shard, and scope tells docs from code.
set -euo pipefail
export LC_ALL=C
s=$(cd "$(dirname "$0")" && pwd)/suites.sh
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
fail() { echo "FAIL $*"; exit 1; }
cd "$(dirname "$s")/.."

# --- this repo: the suites and sections, read the way each suite reads its own (`all=$(sed …)`)
git ls-files '*.test.sh' | while IFS= read -r f; do
  all=$(sed -n 's/^if section \([^ ;]*\); then$/\1/p' "$f")
  for n in ${all:--}; do printf '%s\t%s\n' "$f" "$n"; done
done | sort > "$tmp/want"
# A section line in any other form is one neither its suite nor CI would run.
odd=$(git ls-files -z '*.test.sh' | xargs -0 grep -nE '^[[:space:]]*(el)?if section ' | grep -vE ':if section [^ ;]*; then$') || :
[ -z "$odd" ] || fail "a section neither its suite nor CI runs (want \`if section NAME; then\` at column 0): $odd"
for n in 1 4 5; do
  for i in $(seq "$n"); do "$s" shard "$i" "$n"; done | cut -f2,3 | sort | diff "$tmp/want" - || fail "$n shards aren't every suite once"
done
! "$s" shard 6 5 2>/dev/null || fail "shard 6 of 5 ran"

# --- a fixture repo
mkdir "$tmp/r"; cd "$tmp/r"; git init -q; git config user.email t@t; git config user.name t
commit() { git add -A; git commit -qm x; }
echo 'echo "ran a"' > a.test.sh
printf 'section() { :; }\necho "ran s: $*"\nif section one; then\n:\nfi\nif section two; then\n:\nfi\n' > s.test.sh
commit
out=$("$s" run 1 1) || fail "green suites: $out"
grep -qx 'ran a' <<<"$out" && grep -qxE 'ran s: (one two|two one)' <<<"$out" || fail "didn't run both: $out"
echo 'echo "ran new"; exit 3' > new.test.sh; commit
rc=0; out=$("$s" run 1 1) || rc=$?
[ "$rc" = 1 ] && grep -qx 'ran new' <<<"$out" && grep -qx 'ran s: .*' <<<"$out" && grep -qx '== failed in shard 1 of 1: new.test.sh' <<<"$out" ||
  fail "a failing new suite (exit $rc): $out"

scope() { local got; got=$("$s" scope "${2:-HEAD^}"); [ "$got" = "$1" ] || fail "$3: $got, not $1"; }
scope full '' 'a suite'
echo hi > README.md; commit; scope docs '' 'a .md file'
scope full HEAD~2 'a suite before the docs'
mkdir -p p/templates; echo hi > p/templates/x.md; commit; scope full '' 'a template a script copies'
git mv a.test.sh a.md; commit; scope full '' 'a suite renamed to .md'
scope full 0000000000000000000000000000000000000000 'an unknown base'
scope full HEAD 'no change'
echo ok
