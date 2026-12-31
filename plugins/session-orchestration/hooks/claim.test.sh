#!/usr/bin/env bash
# claim.sh on real files: one winner among many at once, a live run however old, a dead one only by takeover.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
fail() { echo "FAIL $*"; exit 1; }
c() { bash "$here/claim.sh" "$@"; }
st() { c state "$1" | cut -f2; }
p=$t/a.claim
other() { jq -nc --arg r "$1" --argjson p "$2" --arg s "$3" '{run: $r, by: "app", owner: "s", pid: $p, start: $s, at: 1}' > "$p"; }

[ "$(st "$p")" = none ] || fail 'no claim'
race() { local ps=; rm -f "$t"/won.*; for i in $(seq 12); do { "$@" "$i" && : > "$t/won.$i"; } & ps="$ps $!"; done; wait $ps || :; set -- "$t"/won.*; [ -e "$1" ] && [ $# = 1 ] || fail "$# won"; }
t1() { c take "$p" "r$1" pane sess 5; }; race t1
w=$(cd "$t" && echo won.*); [ "$(jq -r .run "$p")" = "r${w#won.}" ] || fail 'the claim is not the winner'"'"'s'
[ "$(st "$p")" = own ] || fail "own claim: $(st "$p")"
c release "$p" someone-else; [ -e "$p" ] || fail "released another run's claim"
c release "$p" "r${w#won.}"; [ ! -e "$p" ] || fail 'not released'

# the app's run in this same process is live, not lost: a withdraw here must not free it
c take "$p" a app sess 5; [ "$(st "$p")" = live ] || fail "the app's run here: $(st "$p")"
! c clear "$p" a || fail "cleared the app's run"
c release "$p" a
c take "$p" q pane sess 5 PROJ-1 7; [ "$(jq -c '[.key, .ask_at]' "$p")" = '["PROJ-1",7]' ] || fail 'an ask claim'; c release "$p" q

# a live runner: another process, its claim's `at` long past
sleep 300 & s=$!; trap 'kill $s 2>/dev/null; rm -rf "$t"' EXIT
other x "$s" "$(LC_ALL=C TZ=UTC0 ps -o lstart= -p $s | awk '{ $1 = $1; print }')"
[ "$(st "$p")" = live ] || fail 'a long run is live'
! c takeover "$p" n pane sess 5 x || fail 'took over a live run'
! c clear "$p" x || fail 'cleared a live run'
# its pid reused by a process that started at another time, then gone
other x "$s" 'Thu Jan 1 00:00:00 1970'; [ "$(st "$p")" = dead ] || fail 'a reused pid is dead'
! c take "$p" n pane sess 5 || fail 'a dead claim was taken without a takeover'
! c takeover "$p" n pane sess 5 y || fail 'took over a run it was not shown'
t2() { c takeover "$p" "n$1" pane sess 5 x; }; race t2
[[ $(jq -r .run "$p") == n* ]] && [ ! -e "$p.takeover" ] || fail 'the takeover'
echo '{' > "$p"; [ "$(st "$p")" = live ] || fail 'an unreadable claim is held'
other x "$s" 'Thu Jan 1 00:00:00 1970'; cp "$p" "$p.takeover"
! c clear "$p" y && [ -e "$p" ] || fail 'cleared a run it was not shown'
c clear "$p" x; [ -z "$(ls "$t" | grep claim)" ] || fail "left behind: $(ls "$t")"
# clear works under the takeover lock: another call's live one keeps it out
other x "$s" 'Thu Jan 1 00:00:00 1970'; cp "$p" "$t/dead"
other k "$s" "$(LC_ALL=C TZ=UTC0 ps -o lstart= -p $s | awk '{ $1 = $1; print }')"; mv "$p" "$p.takeover"; cp "$t/dead" "$p"
! c clear "$p" x && [ -e "$p" ] && [ -e "$p.takeover" ] || fail 'cleared under a live takeover'
# a lock a crash left: a command's stays for the user, an ask's goes with the new answer
cp "$t/dead" "$p.takeover"
! c takeover "$p" n pane sess 5 x || fail "took a command over past a crashed takeover"
c takeover "$p" n pane sess 5 x PROJ-1 7 && [ "$(jq -r .run "$p")" = n ] && [ ! -e "$p.takeover" ] || fail "an ask's crashed takeover"
c release "$p" n
# no start time (Git Bash): an ask's claim is dead at 10 minutes; a command's stays live, aged from then on
nostart() { jq -nc --argjson at "$1" --argjson a "$2" '{run: "g", by: "pane", owner: "s", pid: 1, start: "", at: $at} + $a' > "$p"; }
now=$(($(date +%s) * 1000))
nostart $((now - 601000)) '{"key": "K", "ask_at": 1}'; [ "$(st "$p")" = dead ] || fail 'an old ask claim with no start'
nostart $((now - 570000)) '{"key": "K", "ask_at": 1}'; [ "$(st "$p")" = live ] || fail 'a new ask claim with no start'
nostart $((now - 570000)) '{}'; [ "$(st "$p")" = live ] || fail 'a new command claim with no start'
! c dismiss "$p" g || fail 'dismissed a claim under 10 minutes old'
nostart $((now - 601000)) '{}'; [ "$(st "$p")" = aged ] || fail 'an old command claim with no start'
! c takeover "$p" n pane sess 5 g && ! c take "$p" n pane sess 5 && ! c clear "$p" g || fail 'an aged claim was run or cleared'
! c dismiss "$p" other && [ -e "$p" ] || fail 'dismissed a run it was not shown'
c dismiss "$p" g; [ -z "$(ls "$t" | grep claim)" ] || fail "dismiss left: $(ls "$t")"
nostart "$now" '{}'; c release "$p" g; [ ! -e "$p" ] || fail 'no release without a start'
# with a start, a live run however old
other x "$s" "$(LC_ALL=C TZ=UTC0 ps -o lstart= -p $s | awk '{ $1 = $1; print }')"; ! c dismiss "$p" x || fail 'dismissed a live run'
# a lock left over a minute ago goes, whoever holds it: a call takes milliseconds
other x "$s" 'Thu Jan 1 00:00:00 1970'; cp "$p" "$t/dead"
other k "$s" "$(LC_ALL=C TZ=UTC0 ps -o lstart= -p $s | awk '{ $1 = $1; print }')"; mv "$p" "$p.takeover"; cp "$t/dead" "$p"
touch -t 202001010000 "$p.takeover"
c clear "$p" x && [ ! -e "$p" ] && [ ! -e "$p.takeover" ] || fail "another live process's old lock"
# clear with no claim takes only the lock: a claim taken since it looked stays (rm here: another take wins just before)
mkdir "$t/bin"; printf '#!/bin/sh\ncase "$*" in "-f %s"|"-f %s.takeover") mv "%s" "%s" 2>/dev/null ;; esac\nexec /bin/rm "$@"\n' "$p" "$p" "$t/dead" "$p" > "$t/bin/rm"; chmod +x "$t/bin/rm"
cp "$t/dead" "$p.takeover"   # (its mv of $t/dead works once)
PATH=$t/bin:$PATH c clear "$p" '' && [ -e "$p" ] || fail 'clear removed a claim taken meanwhile'
rm -f "$p" "$p.takeover"
# an unreadable claim is nobody's to release
echo '{' > "$p"; c release "$p" ''; [ -e "$p" ] || fail 'released an unreadable claim'
rm "$p"
echo ok
