#!/usr/bin/env bash
# Self-check for swarm credit (plan.metered, ledger, status, reserve, settle, record, mark).
# Covers P1 to P6, concurrency, double settle, settle after renewal, renewal days 29-31, mistyped entries, and key secrecy.
# Run: bash credit.test.sh
set -uo pipefail
unset XDG_CONFIG_HOME XDG_STATE_HOME XDG_CACHE_HOME CREDIT_NOW SWARM_OLD GIT_DIR GIT_WORK_TREE
export TZ=UTC

here=$(cd "$(dirname "$0")" && pwd)
tmp=$(cd "$(mktemp -d)" && pwd -P); trap 'rm -rf "$tmp"' EXIT
fail() { echo "FAIL $*"; echo x >> "$top/fails"; }
top=$tmp

# setup NAME: a home, config, state and projects of the group's own, so the groups run side by side
setup() {
tmp=$top/$1; mkdir -p "$tmp"
export HOME=$tmp
export XDG_CONFIG_HOME=$tmp/cfg
export XDG_STATE_HOME=$tmp/state
export XDG_CACHE_HOME=$tmp/cache

# Two git repos (proj_a, proj_b), a worktree inside proj_a, and a worktree beside proj_a
proj_a=$tmp/proj-a
proj_b=$tmp/proj-b
mkdir -p "$proj_a/.claude" "$proj_b/.claude" "$XDG_CONFIG_HOME/session-orchestration"
git -C "$proj_a" init -q
git -C "$proj_a" -c user.email=t@example.com -c user.name=t commit -q --allow-empty -m init
git -C "$proj_b" init -q
git -C "$proj_b" -c user.email=t@example.com -c user.name=t commit -q --allow-empty -m init
printf '#!/bin/sh\nexit 2\n' > "$proj_a/.claude/session-status-adapter"
printf '#!/bin/sh\nexit 2\n' > "$proj_b/.claude/session-status-adapter"
chmod +x "$proj_a/.claude/session-status-adapter" "$proj_b/.claude/session-status-adapter"

mkdir -p "$proj_a/.worktrees"
git -C "$proj_a" worktree add -q --detach "$proj_a/.worktrees/wt-in"
git -C "$proj_a" worktree add -q --detach "$tmp/wt-out"

ucfg=$XDG_CONFIG_HOME/session-orchestration/config.json
ledger=$XDG_STATE_HOME/session-orchestration/metered/api-credit.jsonl
}
sw() { local d=$1; shift; (cd "$d" && bash "$here/swarm" credit "$@"); }
ep() { python3 -c "from datetime import datetime, timezone; import sys; print(int(datetime.strptime(sys.argv[1], '%Y-%m-%d %H:%M:%S').replace(tzinfo=timezone.utc).timestamp()))" "$1"; }

# Base valid config helper: cap_month=50, cap_task=4, tools.batch.cap_task=15, balance=60, renews=10
write_cfg() {
  cat > "$ucfg" <<EOF
{"plan":{"metered":{"api-credit":{
  "provider":"claude",
  "cap_month":${1:-50},
  "cap_task":${2:-4},
  "tools":{"batch":{"cap_task":15}},
  "balance":${3:-60},
  "renews":${4:-10},
  "key":"keychain:api-credit",
  "auto":false,
  "projects":["$proj_a"]
}}}}
EOF
}

lifecycle() {
# --- P1: without an entry, status prints out and reserve exits 4, creating no ledger
rm -f "$ucfg"
out=$(sw "$proj_a" status 2>&1); rc=$?
[ "$rc" = 0 ] && [[ $out == *out* ]] || fail "P1 status text without config: rc=$rc out=$out"
out=$(sw "$proj_a" status --json 2>&1); rc=$?
[ "$rc" = 0 ] && [ "$out" = '[]' ] || fail "P1 status --json without config: rc=$rc out=$out"
out=$(sw "$proj_a" status api-credit --json 2>&1); rc=$?
[ "$rc" = 0 ] && [ "$(jq -r .state <<<"$out")" = out ] && [ "$(jq -r '.why | length > 0' <<<"$out")" = true ] ||
  fail "P1 status LIMIT --json without config: rc=$rc out=$out"
out=$(sw "$proj_a" reserve api-credit PROJ-1 --by app --json 2>&1); rc=$?
[ "$rc" = 4 ] && [ "$(jq -r '.why | length > 0' <<<"$out")" = true ] && [ "$(jq -r 'has("at")' <<<"$out")" = false ] ||
  fail "P1 reserve without config: rc=$rc out=$out"
[ ! -e "$ledger" ] || fail "P1 reserve created a ledger without config"

# --- P3 & basic lifecycle: reserve, status, settle, settle --unknown, unsettled, double settle, unknown id, overshoot
rm -rf "$XDG_STATE_HOME/session-orchestration/metered"
write_cfg 50 4 60 10
export CREDIT_NOW=$(ep '2026-03-15 10:00:00')
out=$(sw "$proj_a" status api-credit --json)
[ "$(jq -r '[.limit,.provider,.state,.cap_month,.cap_task,.spent,.reserved,.left,.auto] | @tsv' <<<"$out")" = "$(printf 'api-credit\tclaude\troom\t50\t4\t0\t0\t50\tfalse')" ] ||
  fail "status initial: $out"
[ "$(jq -r .at <<<"$out")" = "$(ep '2026-04-10 00:00:00')" ] || fail "status initial at: $out"

# Reserve default (cap_task=4), then settle 1.25 -> frees 2.75
r1=$(sw "$proj_a" reserve api-credit PROJ-1 --by app --json); rc=$?
[ "$rc" = 0 ] && [ "$(jq -r .budget <<<"$r1")" = 4 ] || fail "reserve r1: rc=$rc out=$r1"
id1=$(jq -r .id <<<"$r1")
st=$(sw "$proj_a" status api-credit --json)
[ "$(jq -r '[.spent,.reserved,.left,.by.app.spent,.by.app.reserved] | @tsv' <<<"$st")" = "$(printf '0\t4\t46\t0\t4')" ] ||
  fail "status after r1: $st"

s1=$(sw "$proj_a" settle "$id1" 1.25 --json); rc=$?
[ "$rc" = 0 ] && [ "$(jq -r '[.usd,.reserved,.freed] | @tsv' <<<"$s1")" = "$(printf '1.25\t4\t2.75')" ] ||
  fail "settle s1: rc=$rc out=$s1"
st=$(sw "$proj_a" status api-credit --json)
[ "$(jq -r '[.spent,.reserved,.left,.by.app.spent,.by.app.reserved] | @tsv' <<<"$st")" = "$(printf '1.25\t0\t48.75\t1.25\t0')" ] ||
  fail "status after s1: $st"

# Second settle of same ID exits non-zero and changes nothing
before=$(cat "$ledger")
err=$(sw "$proj_a" settle "$id1" 0.50 2>&1); rc=$?
[ "$rc" != 0 ] && [ "$(cat "$ledger")" = "$before" ] || fail "second settle changed ledger or exited 0: rc=$rc err=$err"
err=$(sw "$proj_a" settle "$id1" --unknown 2>&1); rc=$?
[ "$rc" != 0 ] && [ "$(cat "$ledger")" = "$before" ] || fail "second settle --unknown changed ledger: rc=$rc err=$err"

# Unknown ID exits non-zero and changes nothing (with and without colon)
for badid in "api-credit:000000000000" "no-such-id"; do
  err=$(sw "$proj_a" settle "$badid" 1 2>&1); rc=$?
  [ "$rc" != 0 ] && [ "$(cat "$ledger")" = "$before" ] || fail "unknown settle $badid: rc=$rc err=$err"
done

# Reserve remaining task cap for PROJ-1 (4 - 1.25 = 2.75), settle --unknown keeps full 2.75 as spent
r2=$(sw "$proj_a" reserve api-credit PROJ-1 --by app --json); rc=$?
[ "$rc" = 0 ] && [ "$(jq -r .budget <<<"$r2")" = 2.75 ] || fail "reserve r2 task cap: rc=$rc out=$r2"
id2=$(jq -r .id <<<"$r2")
s2=$(sw "$proj_a" settle "$id2" --unknown --json); rc=$?
[ "$rc" = 0 ] && [ "$(jq -r '[.usd,.freed,.unknown] | @tsv' <<<"$s2")" = "$(printf '2.75\t0\ttrue')" ] ||
  fail "settle --unknown: rc=$rc out=$s2"
st=$(sw "$proj_a" status api-credit --json)
[ "$(jq -r '[.spent,.reserved,.left] | @tsv' <<<"$st")" = "$(printf '4\t0\t46')" ] || fail "status after s2: $st"

# Task PROJ-1 is now at its task cap (4); next reserve exits 4 with renewal time
r3=$(sw "$proj_a" reserve api-credit PROJ-1 --by app --json); rc=$?
[ "$rc" = 4 ] && [ "$(jq -r .at <<<"$r3")" = "$(ep '2026-04-10 00:00:00')" ] || fail "task cap hit: rc=$rc out=$r3"

# Reservation never settled stays spent in full (in reserved) and reduces left
r4=$(sw "$proj_a" reserve api-credit PROJ-2 --by app --json); rc=$?
[ "$rc" = 0 ] && [ "$(jq -r .budget <<<"$r4")" = 4 ] || fail "reserve r4: rc=$rc out=$r4"
st=$(sw "$proj_a" status api-credit --json)
[ "$(jq -r '[.spent,.reserved,.left] | @tsv' <<<"$st")" = "$(printf '4\t4\t42')" ] || fail "unsettled reservation: $st"

# Tool override: batch has cap_task=15, and overshoot settle (> reserved) is counted accurately
r5=$(sw "$proj_a" reserve api-credit PROJ-3 --by batch --json); rc=$?
[ "$rc" = 0 ] && [ "$(jq -r .budget <<<"$r5")" = 15 ] || fail "tool override batch: rc=$rc out=$r5"
id5=$(jq -r .id <<<"$r5")
sw "$proj_a" settle "$id5" 16.5 --json >/dev/null || fail "settle overshoot"
st=$(sw "$proj_a" status api-credit --json)
[ "$(jq -r '[.spent,.reserved,.left,.by.batch.spent] | @tsv' <<<"$st")" = "$(printf '20.5\t4\t25.5\t16.5')" ] ||
  fail "status after overshoot: $st"

# --- Settle after renewal counts in the reserve's cycle, not the new cycle
rm -rf "$XDG_STATE_HOME/session-orchestration/metered"
export CREDIT_NOW=$(ep '2026-03-25 12:00:00')
r_old=$(sw "$proj_a" reserve api-credit PROJ-9 --by batch --want 10 --json)
id_old=$(jq -r .id <<<"$r_old")
# Move past renewal (2026-04-10)
export CREDIT_NOW=$(ep '2026-04-12 09:00:00')
st_new_before=$(sw "$proj_a" status api-credit --json)
[ "$(jq -r '[.spent,.reserved,.left] | @tsv' <<<"$st_new_before")" = "$(printf '0\t0\t50')" ] ||
  fail "new cycle before settle: $st_new_before"
sw "$proj_a" settle "$id_old" 3.5 --json >/dev/null || fail "settle after renewal failed"
st_new_after=$(sw "$proj_a" status api-credit --json)
[ "$(jq -r '[.spent,.reserved,.left] | @tsv' <<<"$st_new_after")" = "$(printf '0\t0\t50')" ] ||
  fail "new cycle after settle must stay clean: $st_new_after"
# Check old cycle saw the 3.5 settle (freed 6.5)
export CREDIT_NOW=$(ep '2026-03-26 12:00:00')
st_old=$(sw "$proj_a" status api-credit --json)
[ "$(jq -r '[.spent,.reserved,.left] | @tsv' <<<"$st_old")" = "$(printf '3.5\t0\t46.5')" ] ||
  fail "old cycle after post-renewal settle: $st_old"

# --- Amounts finer than the ledger's 0.0001: a cap rounds down, a cost up, and no reservation is ever 0
rm -rf "$XDG_STATE_HOME/session-orchestration/metered"
write_cfg 1.00005 4 60 10
r=$(sw "$proj_a" reserve api-credit FINE-1 --by app --json)
[ "$(jq -r .budget <<<"$r")" = 1 ] || fail "budget rounded over the cap: $r"
r=$(sw "$proj_a" reserve api-credit FINE-2 --by app --json); rc=$?
[ "$rc" = 4 ] || fail "a reservation of nothing: rc=$rc out=$r"
write_cfg 50 4 60 10
sw "$proj_a" record api-credit 0.00001 --by manual >/dev/null || fail "record a tiny cost"
[ "$(sw "$proj_a" status api-credit --json | jq -r .spent)" = 0.0001 ] || fail "a tiny cost counted as nothing"

}
races() {
write_cfg 50 4 60 10
export CREDIT_NOW=$(ep '2026-03-26 12:00:00')
# --- A ledger that can't be read whole gives nothing out, and a cut-off last line never swallows the next row
for bad in '{"at":1,"id":"api-cr' '{"at":1,"id":"x","kind":"reserve","usd":"4"}' '[]' '{"at":1,"id":"gone","by":"app","kind":"settle","usd":1}'; do
  rm -rf "$XDG_STATE_HOME/session-orchestration/metered"
  id=$(sw "$proj_a" reserve api-credit DMG-1 --by app --json | jq -r .id)
  printf '%s' "$bad" >> "$ledger"
  st=$(sw "$proj_a" status api-credit --json)
  [ "$(jq -r .state <<<"$st")" = out ] && [[ $(jq -r .why <<<"$st") == *damaged* ]] || fail "damaged ledger status ($bad): $st"
  r=$(sw "$proj_a" reserve api-credit DMG-2 --by app --json); rc=$?
  [ "$rc" = 4 ] && [[ $r == *damaged* ]] || fail "damaged ledger reserve ($bad): rc=$rc out=$r"
  before=$(cat "$ledger"); sw "$proj_a" settle "$id" 1 >/dev/null 2>&1; rc=$?
  [ "$rc" = 5 ] && [ "$(cat "$ledger")" = "$before" ] || fail "damaged ledger settle ($bad): rc=$rc"
  sw "$proj_a" record api-credit 1 --by manual >/dev/null || fail "record after a cut-off line"
  [ "$(tail -n 1 "$ledger" | jq -r .kind)" = record ] || fail "the row after a cut-off line was joined to it ($bad)"
done

# --- A ledger that can't be written: reserve refuses, a settle's exit isn't the one of a second settle
rm -rf "$XDG_STATE_HOME/session-orchestration/metered"
id=$(sw "$proj_a" reserve api-credit RO-1 --by app --json | jq -r .id)
rm -f "$ledger.flock"; mkdir "$ledger.flock"
r=$(sw "$proj_a" reserve api-credit RO-2 --by app --json 2>&1); rc=$?
[ "$rc" = 4 ] && [[ $(jq -r .why <<<"$r") == *"not written"* ]] || fail "unwritable reserve: rc=$rc out=$r"
r=$(sw "$proj_a" settle "$id" 1 2>&1); rc=$?
[ "$rc" = 5 ] && [[ $r == *"not written"* && $r != *Traceback* ]] || fail "unwritable settle: rc=$rc out=$r"

# --- Two settles of one reservation at the same moment: one counts
rm -rf "$XDG_STATE_HOME/session-orchestration/metered"
id=$(sw "$proj_a" reserve api-credit TWICE-1 --by app --json | jq -r .id)
for i in 1 2; do (sw "$proj_a" settle "$id" "$i" >/dev/null 2>&1; echo $? > "$tmp/twice$i") & done
wait
[ "$(cat "$tmp/twice1" "$tmp/twice2" | sort | tr -d '\n')" = 01 ] && [ "$(grep -c '"kind":"settle"' "$ledger")" = 1 ] ||
  fail "two settles at once: $(cat "$tmp/twice1" "$tmp/twice2") $(cat "$ledger")"

# --- P2: concurrent reserves never share the same dollars
rm -rf "$XDG_STATE_HOME/session-orchestration/metered"
write_cfg 7 5 60 10
export CREDIT_NOW=$(ep '2026-05-12 10:00:00')
mkdir -p "$tmp/conc1"
for i in 1 2 3 4 5 6; do
  (out=$(sw "$proj_a" reserve api-credit "TASK-$i" --by app --json); rc=$?; printf '%s\t%s\n' "$rc" "$out" > "$tmp/conc1/$i") &
done
wait
sum=$(cat "$tmp"/conc1/* | awk -F'\t' '$1 == 0 { print $2 }' | jq -s 'map(.budget) | add // 0')
n_ok=$(cat "$tmp"/conc1/* | awk -F'\t' '$1 == 0' | wc -l | tr -d ' ')
n_ref=$(cat "$tmp"/conc1/* | awk -F'\t' '$1 == 4' | wc -l | tr -d ' ')
ids_uniq=$(cat "$tmp"/conc1/* | awk -F'\t' '$1 == 0 { print $2 }' | jq -r .id | sort -u | wc -l | tr -d ' ')
[ "$sum" = 7 ] && [ "$n_ok" = 2 ] && [ "$n_ref" = 4 ] && [ "$ids_uniq" = 2 ] ||
  fail "P2 concurrent non-exact: sum=$sum ok=$n_ok ref=$n_ref uniq=$ids_uniq ($(cat "$tmp"/conc1/*))"

# A caller that waits for the lock counts what was taken meanwhile (the race above can pass by timing alone)
rm -rf "$XDG_STATE_HOME/session-orchestration/metered"; mkdir -p "${ledger%/*}"
python3 - "$ledger" "$CREDIT_NOW" "$tmp/held" <<'PY' &
import fcntl, sys, time
with open(sys.argv[1] + ".flock", "a+") as fh:
    fcntl.flock(fh, fcntl.LOCK_EX)
    open(sys.argv[3], "w").close()
    time.sleep(8)
    with open(sys.argv[1], "a") as out:
        out.write('{"at":%s,"id":"api-credit:held","by":"app","project":"p","task":"t","kind":"reserve","usd":7}\n' % sys.argv[2])
PY
until [ -e "$tmp/held" ]; do sleep 0.1; done
out=$(sw "$proj_a" reserve api-credit WAIT-1 --by app --json); rc=$?
wait
[ "$rc" = 4 ] && [ "$(wc -l < "$ledger" | tr -d ' ')" = 1 ] || fail "P2 a reserve didn't wait for the lock: rc=$rc out=$out"

# Two concurrent --exact callers when only 7 is left and each wants 5: exactly one wins (5), one exits 4
rm -rf "$XDG_STATE_HOME/session-orchestration/metered"
mkdir -p "$tmp/conc2"
for i in 1 2; do
  (out=$(sw "$proj_a" reserve api-credit "EXACT-$i" --by app --want 5 --exact --json); rc=$?; printf '%s\t%s\n' "$rc" "$out" > "$tmp/conc2/$i") &
done
wait
n_ok=$(cat "$tmp"/conc2/* | awk -F'\t' '$1 == 0' | wc -l | tr -d ' ')
n_ref=$(cat "$tmp"/conc2/* | awk -F'\t' '$1 == 4' | wc -l | tr -d ' ')
sum=$(cat "$tmp"/conc2/* | awk -F'\t' '$1 == 0 { print $2 }' | jq -s 'map(.budget) | add // 0')
[ "$n_ok" = 1 ] && [ "$n_ref" = 1 ] && [ "$sum" = 5 ] ||
  fail "P2 concurrent exact: ok=$n_ok ref=$n_ref sum=$sum ($(cat "$tmp"/conc2/*))"

}
caps() {
# --- P4: cap reached -> reserve exits 4 with renewal time, status prints used; also balance < cap_month & short pace
rm -rf "$XDG_STATE_HOME/session-orchestration/metered"
write_cfg 50 10 12 10   # balance=12 < cap_month=50 -> left capped at 12
export CREDIT_NOW=$(ep '2026-06-10 08:00:00')
st=$(sw "$proj_a" status api-credit --json)
[ "$(jq -r '[.left,.state] | @tsv' <<<"$st")" = "$(printf '12\troom')" ] || fail "balance < cap_month: $st"
sw "$proj_a" reserve api-credit T1 --by app --want 10 --json >/dev/null || fail "T1 reserve"
# Now left=2; --exact 5 fails with at; non-exact gets 2
ex=$(sw "$proj_a" reserve api-credit T2 --by app --want 5 --exact --json); rc=$?
[ "$rc" = 4 ] && [ "$(jq -r .at <<<"$ex")" = "$(ep '2026-07-10 00:00:00')" ] || fail "exact shortfall: rc=$rc out=$ex"
# --exact exceeding tool cap_task fails without at (renewal won't fix it)
ex2=$(sw "$proj_a" reserve api-credit T2 --by app --want 11 --exact --json); rc=$?
[ "$rc" = 4 ] && [ "$(jq -r 'has("at")' <<<"$ex2")" = false ] || fail "exact over cap_task: rc=$rc out=$ex2"
r_last=$(sw "$proj_a" reserve api-credit T2 --by app --want 5 --json); rc=$?
[ "$rc" = 0 ] && [ "$(jq -r .budget <<<"$r_last")" = 2 ] || fail "final 2 reserve: rc=$rc out=$r_last"
# Now left=0 -> status used, reserve exits 4 with renewal time
st=$(sw "$proj_a" status api-credit --json)
[ "$(jq -r '[.state,.left] | @tsv' <<<"$st")" = "$(printf 'used\t0')" ] || fail "P4 status used: $st"
ref=$(sw "$proj_a" reserve api-credit T3 --by app --json); rc=$?
[ "$rc" = 4 ] && [ "$(jq -r .at <<<"$ref")" = "$(ep '2026-07-10 00:00:00')" ] || fail "P4 reserve at cap: rc=$rc out=$ref"

# short vs room daily pace: 30-day cycle (Jun 10 -> Jul 10), cap=30 -> day 1 share = 1.00
rm -rf "$XDG_STATE_HOME/session-orchestration/metered"
write_cfg 30 10 60 10
export CREDIT_NOW=$(ep '2026-06-10 09:00:00')
sw "$proj_a" record api-credit 1.5 --by manual >/dev/null || fail "record 1.5"
st=$(sw "$proj_a" status api-credit --json)
[ "$(jq -r .state <<<"$st")" = short ] || fail "day 1 should be short: $st"
# Next morning (Jun 11): 28.5 left over 29 days, today_spend=0 -> room again!
export CREDIT_NOW=$(ep '2026-06-11 09:00:00')
st=$(sw "$proj_a" status api-credit --json)
[ "$(jq -r .state <<<"$st")" = room ] || fail "day 2 should be room: $st"
# Negative record correction (Console showed 0.50 less) works and respects cap/reservations
sw "$proj_a" record api-credit -0.5 --by manual >/dev/null || fail "record negative"
st=$(sw "$proj_a" status api-credit --json)
[ "$(jq -r '[.spent,.left] | @tsv' <<<"$st")" = "$(printf '1\t29')" ] || fail "after negative record: $st"
# A correction below 0 would hide later spend from the cap: refused, nothing written
sw "$proj_a" reserve api-credit T-NEG --by app --want 4 --json >/dev/null || fail "reserve before huge neg"
sw "$proj_a" record api-credit -100 --by manual >/dev/null 2>&1; rc=$?
[ "$rc" = 2 ] || fail "record huge negative: rc=$rc"
st=$(sw "$proj_a" status api-credit --json)
[ "$(jq -r '[.spent,.reserved,.left] | @tsv' <<<"$st")" = "$(printf '1\t4\t25')" ] || fail "after a refused correction: $st"

# --- mark out / used / ok and renewal expiry
rm -rf "$XDG_STATE_HOME/session-orchestration/metered"
write_cfg 50 4 60 10
export CREDIT_NOW=$(ep '2026-06-15 10:00:00')
sw "$proj_a" mark api-credit used --why "console balance empty" >/dev/null || fail "mark used"
st=$(sw "$proj_a" status api-credit --json)
[ "$(jq -r .state <<<"$st")" = used ] && [[ $(jq -r .why <<<"$st") == *"console balance empty"* ]] || fail "status after mark used: $st"
ref=$(sw "$proj_a" reserve api-credit T1 --by app --json); rc=$?
[ "$rc" = 4 ] && [ "$(jq -r .at <<<"$ref")" = "$(ep '2026-07-10 00:00:00')" ] || fail "reserve after mark used: rc=$rc out=$ref"
# Past renewal: mark used expires automatically
export CREDIT_NOW=$(ep '2026-07-10 01:00:00')
st=$(sw "$proj_a" status api-credit --json)
[ "$(jq -r .state <<<"$st")" = room ] || fail "mark used should expire at renewal: $st"
# mark out persists past renewal until mark ok
sw "$proj_a" mark api-credit out --why "401 key revoked" >/dev/null || fail "mark out"
export CREDIT_NOW=$(ep '2026-08-15 01:00:00')
st=$(sw "$proj_a" status api-credit --json)
[ "$(jq -r .state <<<"$st")" = out ] && [[ $(jq -r .why <<<"$st") == *"401 key revoked"* ]] || fail "mark out across renewal: $st"
ref=$(sw "$proj_a" reserve api-credit T1 --by app --json); rc=$?
[ "$rc" = 4 ] && [ "$(jq -r 'has("at")' <<<"$ref")" = false ] || fail "reserve while marked out: rc=$rc out=$ref"
sw "$proj_a" mark api-credit ok >/dev/null || fail "mark ok"
st=$(sw "$proj_a" status api-credit --json)
[ "$(jq -r .state <<<"$st")" = room ] || fail "status after mark ok: $st"

}
renewals() {
# --- Renewal days 29, 30, 31 (short months, leap year, year boundary)
rm -rf "$XDG_STATE_HOME/session-orchestration/metered"
check_at() {
  local ren=$1 now_s=$2 want_s=$3 got
  write_cfg 50 4 60 "$ren"
  got=$(CREDIT_NOW=$(ep "$now_s") sw "$proj_a" status api-credit --json | jq -r .at)
  [ "$got" = "$(ep "$want_s")" ] || fail "renews=$ren at $now_s: got $got, want $(ep "$want_s") ($want_s)"
}
check_at 31 '2026-02-27 23:59:00' '2026-02-28 00:00:00'
check_at 31 '2026-02-28 00:00:00' '2026-03-31 00:00:00'
check_at 31 '2028-02-28 12:00:00' '2028-02-29 00:00:00'
check_at 31 '2028-02-29 00:00:00' '2028-03-31 00:00:00'
check_at 31 '2026-04-30 12:00:00' '2026-05-31 00:00:00'
check_at 30 '2026-02-28 12:00:00' '2026-03-30 00:00:00'
check_at 29 '2026-02-28 12:00:00' '2026-03-29 00:00:00'
check_at 15 '2026-12-20 12:00:00' '2027-01-15 00:00:00'
check_at 15 '2027-01-05 12:00:00' '2027-01-15 00:00:00'

# --- P5: project permissions, unset projects, worktrees, plan.providers
rm -rf "$XDG_STATE_HOME/session-orchestration/metered"
export CREDIT_NOW=$(ep '2026-05-15 10:00:00')
write_cfg 50 4 60 10
# proj_b not in projects -> out with reason, reserve exits 4
st=$(sw "$proj_b" status api-credit --json)
[ "$(jq -r .state <<<"$st")" = out ] && [[ $(jq -r .why <<<"$st") == *"not in plan.metered.api-credit.projects"* ]] ||
  fail "P5 unlisted project status: $st"
ref=$(sw "$proj_b" reserve api-credit PROJ-1 --by app --json); rc=$?
[ "$rc" = 4 ] || fail "P5 unlisted project reserve: rc=$rc out=$ref"

# Worktrees (inside and beside proj_a) count as proj_a and share (proj_a, task) cap
for wt in "$proj_a/.worktrees/wt-in" "$tmp/wt-out"; do
  st=$(sw "$wt" status api-credit --json)
  [ "$(jq -r .state <<<"$st")" = room ] || fail "P5 worktree $wt should be room: $st"
done
sw "$proj_a/.worktrees/wt-in" reserve api-credit SHARED-1 --by app --want 3 --json >/dev/null || fail "wt-in reserve"
r_wt=$(sw "$tmp/wt-out" reserve api-credit SHARED-1 --by app --want 4 --json); rc=$?
[ "$rc" = 0 ] && [ "$(jq -r .budget <<<"$r_wt")" = 1 ] || fail "worktree shared task cap: rc=$rc out=$r_wt"

# A project in a subfolder of the repo: its worktree copy is the same project
mkdir -p "$proj_a/app/.claude" "$proj_a/.worktrees/wt-in/app"
cp "$proj_a/.claude/session-status-adapter" "$proj_a/app/.claude/"
jq --arg p "$proj_a/app" '.plan.metered["api-credit"].projects = [$p]' "$ucfg" > "$tmp/u" && mv "$tmp/u" "$ucfg"
st=$(sw "$proj_a/.worktrees/wt-in/app" status api-credit --json)
[ "$(jq -r .state <<<"$st")" != out ] || fail "P5 worktree of a subfolder project: $st"
st=$(sw "$proj_a" status api-credit --json)
[ "$(jq -r .state <<<"$st")" = out ] || fail "P5 the repo root isn't the listed subfolder: $st"

# projects unset -> every project gets out with reason
cat > "$ucfg" <<'EOF'
{"plan":{"metered":{"api-credit":{"provider":"claude","cap_month":50,"cap_task":4,"balance":60,"renews":10,"key":"keychain:api-credit"}}}}
EOF
for d in "$proj_a" "$proj_b"; do
  st=$(sw "$d" status api-credit --json)
  [ "$(jq -r .state <<<"$st")" = out ] && [[ $(jq -r .why <<<"$st") == *"projects is unset"* ]] ||
    fail "P5 projects unset in $d: $st"
done

# projects: "all" allows both projects, and tasks are keyed per project
cat > "$ucfg" <<'EOF'
{"plan":{"metered":{"api-credit":{"provider":"claude","cap_month":50,"cap_task":4,"balance":60,"renews":10,"key":"keychain:api-credit","projects":"all"}}}}
EOF
rm -rf "$XDG_STATE_HOME/session-orchestration/metered"
sw "$proj_a" reserve api-credit SAME-1 --by app --json >/dev/null || fail "proj_a SAME-1"
r_b=$(sw "$proj_b" reserve api-credit SAME-1 --by app --json); rc=$?
[ "$rc" = 0 ] && [ "$(jq -r .budget <<<"$r_b")" = 4 ] || fail "proj_b SAME-1 independent task cap: rc=$rc out=$r_b"

# Project whose plan.providers lacks the entry's provider gets out with reason
cat > "$ucfg" <<'EOF'
{"plan":{"metered":{"google-api":{"provider":"google","cap_month":50,"cap_task":4,"balance":60,"renews":10,"key":"keychain:g-credit","projects":"all"}}}}
EOF
echo '{"plan":{"providers":["claude"]}}' > "$proj_a/.claude/coordination.local.json"
st_a=$(sw "$proj_a" status google-api --json)
st_b=$(sw "$proj_b" status google-api --json)
[ "$(jq -r .state <<<"$st_a")" = out ] && [[ $(jq -r .why <<<"$st_a") == *"plan.providers"* ]] ||
  fail "P5 plan.providers block: $st_a"
[ "$(jq -r .state <<<"$st_b")" = room ] || fail "P5 plan.providers allow in proj_b: $st_b"
ref=$(sw "$proj_a" reserve google-api PROJ-1 --by app --json); rc=$?
[ "$rc" = 4 ] || fail "P5 plan.providers reserve block: rc=$rc out=$ref"
rm -f "$proj_a/.claude/coordination.local.json"

# Line 10: plan.providers itself is unchanged (still refuses any non-claude/google name)
echo '{"plan":{"providers":["claude","claude-api"]}}' > "$proj_a/.claude/coordination.local.json"
out=$( (cd "$proj_a" && bash "$here/swarm" config get plan.providers 2>&1) )
[[ $out == *"is not valid: claude only"* ]] || fail "line 10 plan.providers changed: $out"
rm -f "$proj_a/.claude/coordination.local.json"

}
mistyped() {
export CREDIT_NOW=$(ep '2026-05-15 10:00:00')
# --- P6 & D3: repo committed file can't set plan.metered, mistyped entries turn off with warning, no key ever printed
rm -f "$ucfg"
mkdir -p "$proj_a/.claude/coordination"
cat > "$proj_a/.claude/coordination/coordination.json" <<'EOF'
{"plan":{"metered":{"api-credit":{"provider":"claude","cap_month":50,"cap_task":4,"balance":60,"renews":10,"key":"keychain:api-credit","projects":"all"}}}}
EOF
git -C "$proj_a" add -f .claude/coordination/coordination.json
st=$(sw "$proj_a" status api-credit --json)
[ "$(jq -r .state <<<"$st")" = out ] || fail "P6 committed repo file set plan.metered: $st"
cp "$proj_a/.claude/coordination/coordination.json" "$proj_a/.claude/coordination.local.json"
st=$(sw "$proj_a" status api-credit --json)
[ "$(jq -r .state <<<"$st")" = out ] || fail "P6 project person file set plan.metered: $st"
rm -f "$proj_a/.claude/coordination.local.json"
git -C "$proj_a" rm -q -f .claude/coordination/coordination.json

# Mistyped entries each warn on stderr, status=out, reserve=exit 4
for bad in \
  '{"plan":{"metered":{"api-credit":{"provider":"claud","cap_month":50,"cap_task":4,"renews":10,"key":"keychain:k","projects":"all"}}}}' \
  '{"plan":{"metered":{"api-credit":{"provider":"claude","cap_month":-1,"cap_task":4,"renews":10,"key":"keychain:k","projects":"all"}}}}' \
  '{"plan":{"metered":{"api-credit":{"provider":"claude","cap_month":true,"cap_task":4,"renews":10,"key":"keychain:k","projects":"all"}}}}' \
  '{"plan":{"metered":{"api-credit":{"provider":"claude","cap_month":50,"cap_task":4,"renews":0,"key":"keychain:k","projects":"all"}}}}' \
  '{"plan":{"metered":{"api-credit":{"provider":"claude","cap_month":50,"cap_task":4,"renews":32,"key":"keychain:k","projects":"all"}}}}' \
  '{"plan":{"metered":{"api-credit":{"provider":"claude","cap_month":50,"cap_task":4,"renews":"10","key":"keychain:k","projects":"all"}}}}' \
  '{"plan":{"metered":{"api-credit":{"provider":"claude","cap_mont":50,"cap_task":4,"renews":10,"key":"keychain:k","projects":"all"}}}}' \
  '{"plan":{"metered":{"api-credit":{"provider":"claude","cap_month":50,"cap_task":4,"renews":10,"key":"keychain:k","projects":["rel/path"]}}}}' \
  '{"plan":{"metered":{"api-credit":{"provider":"claude","cap_month":50,"cap_task":4,"renews":10,"key":"keychain:k","auto":"yes","projects":"all"}}}}' \
  '{"plan":{"metered":{"api-credit":{"provider":"claude","cap_month":50,"cap_task":4,"renews":10,"key":"sk-ant-SECRET-MUST-NOT-PRINT","projects":"all"}}}}' \
  '{"plan":{"metered":"nope"}}' \
  '{broken json' \
  '{"plan":{}} {}'
do
  printf '%s\n' "$bad" > "$ucfg"
  out=$(sw "$proj_a" status api-credit --json 2>"$tmp/err")
  err=$(cat "$tmp/err")
  [ "$(jq -r .state <<<"$out")" = out ] && [[ $err == *warning:* ]] || fail "P6 mistyped $bad: out=$out err=$err"
  [[ $out != *SECRET-MUST-NOT-PRINT* && $err != *SECRET-MUST-NOT-PRINT* ]] || fail "D3 mistyped key leaked: out=$out err=$err"
  ref=$(sw "$proj_a" reserve api-credit PROJ-1 --by app --json 2>"$tmp/err"); rc=$?
  [ "$rc" = 4 ] && [[ $(cat "$tmp/err") == *warning:* ]] || fail "P6 mistyped reserve $bad: rc=$rc out=$ref"
done

# Unset key or cap_month=0 turns off cleanly (out, no warning)
cat > "$ucfg" <<'EOF'
{"plan":{"metered":{"api-credit":{"provider":"claude","cap_month":50,"cap_task":4,"renews":10,"projects":"all"}}}}
EOF
out=$(sw "$proj_a" status api-credit --json 2>"$tmp/err")
[ "$(jq -r .state <<<"$out")" = out ] && [ "$(jq -r .why <<<"$out")" = "no key named" ] && [ ! -s "$tmp/err" ] ||
  fail "unset key: out=$out err=$(cat "$tmp/err")"

cat > "$ucfg" <<'EOF'
{"plan":{"metered":{"api-credit":{"provider":"claude","cap_month":0,"cap_task":4,"renews":10,"key":"keychain:k","projects":"all"}}}}
EOF
out=$(sw "$proj_a" status api-credit --json 2>"$tmp/err")
[ "$(jq -r .state <<<"$out")" = out ] && [ "$(jq -r .why <<<"$out")" = "cap_month is off" ] && [ ! -s "$tmp/err" ] ||
  fail "cap_month 0: out=$out err=$(cat "$tmp/err")"

# D3: file:PATH key is never read or printed by any command
keyfile=$tmp/secret-key.txt
echo "SUPER_SECRET_API_KEY_999" > "$keyfile"
cat > "$ucfg" <<EOF
{"plan":{"metered":{"api-credit":{"provider":"claude","cap_month":50,"cap_task":4,"balance":60,"renews":10,"key":"file:$keyfile","projects":"all"}}}}
EOF
rm -rf "$XDG_STATE_HOME/session-orchestration/metered"
all_out=""
all_out+="$(sw "$proj_a" status 2>&1)"$'\n'
all_out+="$(sw "$proj_a" status api-credit --json 2>&1)"$'\n'
r_sec=$(sw "$proj_a" reserve api-credit PROJ-SEC --by app --json 2>&1)
all_out+="$r_sec"$'\n'
all_out+="$(sw "$proj_a" settle "$(jq -r .id <<<"$r_sec")" 1 --json 2>&1)"$'\n'
all_out+="$(sw "$proj_a" record api-credit 1 --by manual --json 2>&1)"$'\n'
all_out+="$(sw "$proj_a" mark api-credit ok --json 2>&1)"$'\n'
all_out+="$( (cd "$proj_a" && bash "$here/swarm" config get plan.metered 2>&1) )"$'\n'
[[ $all_out != *SUPER_SECRET_API_KEY_999* ]] || fail "D3 secret key printed in output: $all_out"

# session-status wrapper compatibility (matches swarm credit status identically)
out_w=$( (cd "$proj_a" && bash "$here/session-status" --credit-status api-credit --json) )
out_s=$(sw "$proj_a" status api-credit --json)
[ "$out_w" = "$out_s" ] && [ "$(jq -r '[.state,.spent,.left] | @tsv' <<<"$out_w")" = "$(printf 'short\t2\t48')" ] ||
  fail "session-status wrapper: wrap=$out_w swarm=$out_s"

}

for g in lifecycle races caps renewals mistyped; do (setup "$g"; "$g") & done
wait
[ ! -e "$top/fails" ] || { echo "$(wc -l < "$top/fails" | tr -d ' ') failed"; exit 1; }
echo ok
