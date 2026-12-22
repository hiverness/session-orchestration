#!/usr/bin/env bash
# Self-check for test-slot.sh, with one slot under a throwaway HOME. Run: bash test-slot.test.sh  (prints "ok" or the failure).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d); pids=; trap 'kill -9 $pids 2>/dev/null || true; rm -rf "$t"' EXIT
export HOME=$t TEST_SLOTS=1; unset CI
fail() { echo "FAIL $*"; exit 1; }
# a suite: takes its slot, leaves a child behind as a killed run does, then runs until it is killed
printf '. "%s/test-slot.sh"\nsleep 60 & echo $! > "$1.child"; echo in > "$1"; wait $!\n' "$here" > "$t/suite"
start() { bash "$t/suite" "$t/$1" 2> "$t/$1.err" & pid=$!; pids="$pids $pid"; disown; }   # disown: no "Killed" lines
# until_ok CMD…: CMD succeeds within 20 s
until_ok() { local i; for i in $(seq 100); do "$@" 2>/dev/null && return 0; sleep 0.2; done; return 1; }

start a; a=$pid; until_ok test -s "$t/a" || fail "the first run got no slot: $(cat "$t/a.err")"
[ ! -s "$t/a.err" ] || fail "a run that didn't wait says: $(cat "$t/a.err")"
start b; b=$pid; until_ok grep -q 'waiting for a test slot' "$t/b.err" || fail "the second run doesn't say it waits"
start w; w=$pid; until_ok grep -q 'waiting for a test slot' "$t/w.err" || fail "the third run doesn't say it waits"
sleep 2; [ ! -e "$t/b" ] && [ ! -e "$t/w" ] || fail 'a run started while the only slot was taken'
CI=1 bash "$t/suite" "$t/ci" 2> "$t/ci.err" & pids="$pids $!"; disown
until_ok test -s "$t/ci" && [ ! -s "$t/ci.err" ] || fail 'a CI run waits for a slot'
for n in 0 abc; do   # no count to wait for: it says so and goes on
  TEST_SLOTS=$n bash "$t/suite" "$t/n$n" 2> "$t/n$n.err" & pids="$pids $!"; disown
  until_ok test -s "$t/n$n" && grep -q 'going on without one' "$t/n$n.err" || fail "TEST_SLOTS=$n: $(cat "$t/n$n.err")"
  pids="$pids $(cat "$t/n$n.child")"
done

kill -9 "$w"   # killed while it waits: it must not take the slot later
kill -9 "$a"; pids="$pids $(cat "$t/a.child" "$t/ci.child")"
until_ok test -s "$t/b" || fail "a killed run's slot isn't free: $(cat "$t/b.err")"
kill -0 "$(cat "$t/a.child")" || fail "the killed run's child is gone, so this proved nothing"
pids="$pids $(cat "$t/b.child")"
kill -9 "$b"; start c; until_ok test -s "$t/c" || fail "a killed waiter blocks the next run: $(cat "$t/c.err")"
pids="$pids $(cat "$t/c.child")"
[ ! -e "$t/w" ] || fail 'the killed waiter ran'
echo ok
