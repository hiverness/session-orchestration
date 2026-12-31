#!/usr/bin/env bash
# The claim on a handed-over command or a queued ask (interfaces/app.md), so the pane and the hivemind app never both
# run or answer it. One JSON file, PATH: run, by, owner, pid, start, at, and an ask's key and ask_at. pid and start are the claude process this
# script runs under: while it lives the claim is live, however long the run takes.
#   take PATH RUN BY OWNER AT [KEY ASK_AT]         0: claimed. 1: another holds it
#   takeover PATH RUN BY OWNER AT DEAD [KEY ASK_AT]   replaces the claim whose run is DEAD, if its process is gone. 1: not taken
#   state PATH...                        a line each: PATH, none|live|aged|own|dead, RUN, BY (tabs). own: a pane's claim by
#                                        this process; an app's run in it is just live (its role runs this plugin too).
#                                        aged: a command's live one with no start, 10 minutes or more after its at
#   release PATH RUN                     removes the claim, if it is still RUN's
#   clear PATH RUN                       removes RUN's dead claim (own included; '': there is none) and what a takeover
#                                        left. 1: it is live, or another run's
#   dismiss PATH RUN                     clear, for an aged one too (the user's Dismiss)
# An unreadable claim, or a ps that doesn't answer (Git Bash), counts as live: never as free. With no start (written
# there) an ask's claim is dead 10 minutes after its at; a command's stays live, and only a Dismiss drops it.
set -u
started() { LC_ALL=C TZ=UTC0 ps -o lstart= -p "$1" 2>/dev/null | awk '{ $1 = $1; print }'; }
me() { local c; pid=$PPID
  while c=$(ps -o comm= -p "$pid" 2>/dev/null) && [[ ${c##*/} =~ ^-?(sh|bash|zsh|dash|g?timeout)$ ]]; do
    pid=$(ps -o ppid= -p "$pid" | tr -d ' '); done
  start=$(started "$pid"); }
# state_of PATH → st, run, by, aged
state_of() { local p s a; st=none run='' by='' aged=
  [ -e "$1" ] || return 0
  st=live
  # (start last: read drops an empty field before another)
  IFS=$'\t' read -r run by p a s < <(jq -r 'select((.pid | type) == "number" and ([.run, .by] | all(type == "string" and . != "")) and (.start | type) == "string")
    | [.run, .by, .pid, (if .start != "" or (.at | type) != "number" or now * 1000 - .at < 600000 then "-" elif (.ask_at | type) == "number" then "dead" else "aged" end), .start] | @tsv' "$1" 2>/dev/null) || return 0
  case $a in dead) st=dead; return 0 ;; aged) aged=1 ;; esac
  [ -n "$s" ] && [ -n "$(started $$)" ] || return 0
  if [ "$by" = pane ] && [ "$p" = "$pid" ] && [ "$s" = "$start" ]; then st=own
  elif [ "$(started "$p")" != "$s" ]; then st=dead; fi; }
# link PATH: this run's claim there, whole or not at all; fails when PATH exists
write() { tmp=$(mktemp "$path.XXXXXX") && jq -nc --arg r "$1" --arg b "$2" --arg o "$3" --argjson a "$4" --argjson p "$pid" --arg s "$start" \
  --arg k "${5:-}" --argjson q "${6:-0}" '{run: $r, by: $b, owner: $o, pid: $p, start: $s, at: $a} + if $k == "" then {} else {key: $k, ask_at: $q} end' > "$tmp"; }
link() { ln "$tmp" "$1" 2>/dev/null; }
# lock [STALE]: this call's .takeover. STALE: one a crash left goes first (its process is gone, or it is over a minute
# old, whoever's: a call takes milliseconds). Moved aside before it is judged again, so no other call's goes.
lock() {
  local l=$path.takeover r
  ! link "$l" || return 0
  [ -n "${1:-}" ] || return 1
  state_of "$l"; r=$run
  [ "$st" = dead ] || [ -n "$(find "$l" -mmin +1 2>/dev/null)" ] || return 1
  mv "$l" "$tmp.old" 2>/dev/null || return 1
  state_of "$tmp.old"
  if [ "$run" = "$r" ]; then rm -f "$tmp.old"; else ln "$tmp.old" "$l" 2>/dev/null; rm -f "$tmp.old"; return 1; fi
  link "$l"
}

cmd=${1:-}; path=${2:-}; [ -n "$path" ] || exit 2
tmp=; trap '[ -z "$tmp" ] || rm -f "$tmp"' EXIT
me
case $cmd in
  take) write "$3" "$4" "$5" "$6" "${7:-}" "${8:-}" && link "$path" ;;
  takeover)
    # A command's stale lock waits for the user (app.md, The claim); an ask's goes with this new answer.
    write "$3" "$4" "$5" "$6" "${8:-}" "${9:-}" && lock "${8:-}" || exit 1
    state_of "$path"; ok=1
    # own: this process lost that run (a reload), and its caller has checked it isn't one it knows
    if [[ $st == dead || $st == own ]] && [ "$run" = "$7" ]; then mv -f "$tmp" "$path" && ok=0; fi
    rm -f "$path.takeover"; exit $ok ;;
  state) shift; for path; do state_of "$path"; [ -z "$aged" ] || st=aged; printf '%s\t%s\t%s\t%s\n' "$path" "$st" "$run" "$by"; done ;;
  release) state_of "$path"; [ -z "$3" ] || [ "$run" != "$3" ] || rm -f "$path" ;;
  clear|dismiss)
    # Under the lock, so a claim taken over since it was read stays.
    [ -e "$path" ] || [ -e "$path.takeover" ] || exit 0
    write "clear-$$" pane '' 0 && lock stale || exit 1
    state_of "$path"; ok=1
    # none: a claim taken since that look (take needs no lock) stays
    if [ $st = none ]; then ok=0
    elif [[ $run == "${3:-}" && ( $st != live || ( $cmd == dismiss && $aged ) ) ]]; then rm -f "$path"; ok=0; fi
    rm -f "$path.takeover"; exit $ok ;;
  *) exit 2 ;;
esac
