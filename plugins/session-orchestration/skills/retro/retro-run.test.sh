#!/usr/bin/env bash
# Self-check for retro-run and its old entry points: a fake claude, launchctl and crontab in ~/.local/bin (retro-run
# puts that first on its PATH), RETRO_NOW for the clock, TZ=UTC. Run: bash retro-run.test.sh  (prints "ok").
set -euo pipefail; unset XDG_CONFIG_HOME CLAUDE_CONFIG_DIR
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT; trap 'echo "failed at line $LINENO: $BASH_COMMAND" >&2' ERR
fail() { echo "FAIL: $1"; [ -z "${2:-}" ] || echo "$2"; exit 1; }
export HOME=$tmp XDG_STATE_HOME=$tmp/state RETRO_LOG=$tmp/log TZ=UTC
bin=$tmp/.local/bin; mkdir -p "$bin" "$tmp/.claude-work"
# claude --bg's own line; with $tmp/claude.fail present it fails the way a refused start does, with $tmp/claude.slow
# it takes a second. `claude agents --json` prints $tmp/agents.json: every start's id 1234abcd alive, until a test
# empties it (the sessions ended).
printf '#!/bin/sh\n[ "$1" = agents ] && { cat %q; exit 0; }\n[ -e %q ] && { echo "error: no account" >&2; exit 1; }\n[ -e %q ] && sleep 1\necho "$@" >> %q\necho "backgrounded · 1234abcd"\n' \
  "$tmp/agents.json" "$tmp/claude.fail" "$tmp/claude.slow" "$tmp/claude.calls" > "$bin/claude"
alive='[{"sessionId":"1234abcd-0000-0000-0000-000000000000","name":"retro","state":"busy","status":"busy","kind":"background","pid":1,"cwd":"/"}]'
echo "$alive" > "$tmp/agents.json"
printf '#!/bin/sh\necho "$@" >> %q\n' "$tmp/launchctl.calls" > "$bin/launchctl"
root=$(mkdir -p "$tmp/proj/.claude" && cd "$tmp/proj" && pwd -P)
# an old line for this root, one for another root whose path starts the same, and one unrelated
printf '#!/bin/sh\n[ "$1" = -l ] && printf "%%s\\n" "0 12 * * 1 /x/skills/rnd/rnd-weekly %s" "0 12 * * 1 /x/skills/retro/retro-weekly %s2" "5 * * * * backup"\n' "$root" "$root" > "$bin/crontab"
chmod +x "$bin"/*
echo '{"features":{"retro":true},"retro":{"scope":"both","schedule":"mon 12:00"}}' > "$root/.claude/coordination.local.json"
replies=$XDG_STATE_HOME/session-orchestration/projects/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$root")
mkdir -p "$replies/replies"
at() { python3 -I -c 'import sys,calendar,time; print(calendar.timegm(time.strptime(sys.argv[1], "%Y-%m-%d %H:%M")))' "$1"; }
calls() { [ -f "$tmp/claude.calls" ] && wc -l < "$tmp/claude.calls" | tr -d ' ' || echo 0; }
run() { "$here/retro-run" "$@"; }

# Due: the newest report (rnd-run-3, 11-09) is older than Monday 11-16 12:00, so the first load catches up at once
# and `both` starts two runs: one session per section group (3 project, 6 plugin).
touch -t 202611090900 "$replies/replies/rnd-run-3.md"
export RETRO_NOW; RETRO_NOW=$(at '2026-11-16 13:00')
out=$(run "$root" --dry-run)
grep -q '^due: project' <<<"$out" && grep -q '^due: plugin' <<<"$out" && grep -q 'claude --bg --model opus --effort xhigh --disallowedTools=Agent.*ScheduleWakeup --settings=[^ ]*PLAYWRIGHT_MCP_HEADLESS[^ ]* -n retro-plugin-' <<<"$out" &&
  [ "$(calls)" = 0 ] && [ ! -e "$replies/retro-project.stamp" ] || fail "--dry-run: both due, nothing started, no stamp" "$out"
# ... with the run's folder, the group plan, each group's start and the writer's, and no folder made
grep -qx "run: $replies/replies/retro/project-4 (baseline rnd-run-3.md)" <<<"$out" && grep -qx 'units: units context coordinator' <<<"$out" &&
  grep -q -- '-n retro-project-....-..-..-units Session\\ task:.*scope\\ project.*section\\ group\\ units.*run\\ ' <<<"$out" &&
  grep -qx 'writer: feedback, when 6 groups are done' <<<"$out" && grep -q -- '-n retro-plugin-....-..-.. Session\\ task:.*write\\ the\\ report' <<<"$out" &&
  [ ! -e "$replies/replies/retro" ] || fail "--dry-run: the group plan" "$out"
# The dry run shows --kind's --advisor too (plan.advisor.retro), only where it pairs.
cp "$root/.claude/coordination.local.json" "$tmp/cfg.bak"
echo '{"features":{"retro":true},"retro":{"scope":"both","schedule":"mon 12:00"},"plan":{"advisor":{"retro":"opus"}}}' > "$root/.claude/coordination.local.json"
out=$(run "$root" --dry-run); grep -q 'claude --bg --model opus --effort xhigh --advisor opus --disallowedTools=Agent.*ScheduleWakeup --settings=[^ ]*PLAYWRIGHT_MCP_HEADLESS[^ ]* -n retro-plugin-' <<<"$out" || fail "--dry-run: the advisor" "$out"
echo '{"features":{"retro":true},"retro":{"scope":"both","schedule":"mon 12:00"},"plan":{"advisor":{"retro":"sonnet"}}}' > "$root/.claude/coordination.local.json"
out=$(run "$root" --dry-run); grep -q 'claude --bg --model opus --effort xhigh --disallowedTools=Agent.*ScheduleWakeup --settings=[^ ]*PLAYWRIGHT_MCP_HEADLESS[^ ]* -n retro-plugin-' <<<"$out" || fail "--dry-run: no advisor below the model" "$out"
cp "$tmp/cfg.bak" "$root/.claude/coordination.local.json"
run "$root" --scheduled
[ "$(calls)" = 9 ] && grep -q '^--bg --model opus --effort xhigh --disallowedTools=Agent,AskUserQuestion,ScheduleWakeup --settings=[^ ]*PLAYWRIGHT_MCP_HEADLESS[^ ]* -n retro-project-.*-units Session task: retro run, scope project, section group units, run ' "$tmp/claude.calls" &&
  grep -q -- '-n retro-plugin-.*-features .*scope plugin, section group features' "$tmp/claude.calls" || fail "due: one session per group of both scopes" "$(cat "$tmp/claude.calls")"
[ "$(cat "$replies/retro-project.stamp")" = "$RETRO_NOW" ] && [ "$(cat "$replies/retro-plugin.stamp")" = "$RETRO_NOW" ] || fail "a start stamps its scope" ""
# Not due: a second call (RunAtLoad, a wake, a leftover cron line) in the same week starts nothing.
RETRO_NOW=$(at '2026-11-20 08:00') run "$root" --scheduled
[ "$(calls)" = 9 ] && grep -q 'not due: plugin .* next 2026-11-23 12:00' "$tmp/log" || fail "not due: no second run" "$(cat "$tmp/log")"
# Due again the next Monday after 12:00, not before.
RETRO_NOW=$(at '2026-11-23 11:59') run "$root" --scheduled; [ "$(calls)" = 9 ] || fail "not due before the time" ""
RETRO_NOW=$(at '2026-11-23 12:00') run "$root" --scheduled --scope project
[ "$(calls)" = 12 ] && tail -1 "$tmp/claude.calls" | grep -q 'retro-project-.*/project-5\.'|| fail "due at the time; --scope picks one" "$(cat "$tmp/claude.calls")"
# --now skips the check, and stdout says what started (a caller seeing nothing started a duplicate).
out=$(RETRO_NOW=$(at '2026-11-23 12:01') run "$root" --now --scope plugin); [ "$(calls)" = 18 ] || fail "--now" ""
[ "$(grep -c '^started "retro-plugin-....-..-..-[a-z]*" (1234abcd) · retro opus/xhigh$' <<<"$out")" = 6 ] &&
  [ "$(tail -1 <<<"$out")" = "writer: starts when 6 groups are done (retro-run --status $root)" ] || fail "--now prints the started lines" "$out"
# A failed start: its didn't-start line, exit 1, and the stamp given back.
cp "$replies/retro-plugin.stamp" "$tmp/stamp.bak"; touch "$tmp/claude.fail"
rc=0; out=$(RETRO_NOW=$(at '2026-11-23 12:02') run "$root" --now --scope plugin) || rc=$?
rm "$tmp/claude.fail"
[ "$rc" = 1 ] && [ "$(grep -c '^"retro-plugin-....-..-..-[a-z]*" didn'"'"'t start: error: no account$' <<<"$out")" = 6 ] && [ "$(wc -l <<<"$out")" -eq 6 ] &&
  cmp -s "$tmp/stamp.bak" "$replies/retro-plugin.stamp" && [ ! -e "$replies/replies/retro/plugin-3" ] ||
  fail "a failed start: didn't-start lines, exit 1, stamp kept, no run folder" "rc=$rc $out"
# Another call holding the lock: a busy line and exit 1, not silence.
mkdir "$replies/retro-plugin.stamp.lock"
rc=0; out=$(run "$root" --now --scope plugin) || rc=$?
rmdir "$replies/retro-plugin.stamp.lock"
[ "$rc" = 1 ] && [ "$(calls)" = 18 ] && grep -q "didn't start: busy" <<<"$out" || fail "busy: a didn't-start line, exit 1" "rc=$rc $out"

# A new project (no report, no stamp) waits for its first scheduled time.
rm "$replies"/*.stamp "$replies/replies/rnd-run-3.md"
RETRO_NOW=$(at '2026-11-25 10:00') run "$root" --scheduled; [ "$(calls)" = 18 ] || fail "new project: not due at once" ""
RETRO_NOW=$(at '2026-11-30 12:05') run "$root" --scheduled; [ "$(calls)" = 27 ] || fail "new project: due at its first time" ""
# A report of the scope's own series counts as well (retro-project-<N>).
rm "$replies"/*.stamp; touch -t 202611240900 "$replies/replies/retro-project-4.md"
out=$(RETRO_NOW=$(at '2026-12-01 10:00') run "$root" --status)
grep -q 'project: last start none (counts from 2026-11-24 09:00) · next due now (missed 2026-11-30 12:00)' <<<"$out" && ! grep -q overdue <<<"$out" || fail "--status: a missed run" "$out"
# The newest report over 8 days old: an overdue line (RETRO_NOW is UTC, the report's time local: 8 or 9 days)
out=$(RETRO_NOW=$(at '2026-12-03 10:00') run "$root" --status)
grep -qE '^  project: retro overdue: newest report [89] days old$' <<<"$out" || fail "--status: an overdue run" "$out"

# A split run, no schedule (always due): one session per group, the run's folder and run.json, the writer once every
# group has ended. A hand-named folder ending in digits (project-3-partial-2136) numbers nothing and is no open run.
mkdir -p "$replies/replies/retro/project-3-partial-2136"; echo '{"n":2136}' > "$replies/replies/retro/project-3-partial-2136/run.json"
echo '{"features":{"retro":true},"retro":{"scope":"project"}}' > "$root/.claude/coordination.local.json"
out=$(RETRO_NOW=$(at '2026-12-01 10:00') run "$root")
[ "$(calls)" = 30 ] && [ "$(grep -c '^started "retro-project-....-..-..-[a-z]*" (1234abcd) · retro opus/xhigh$' <<<"$out")" = 3 ] &&
  [ "$(tail -1 <<<"$out")" = "writer: starts when 3 groups are done (retro-run --status $root)" ] || fail "split: one start per group" "$out"
d=$(tail -1 "$tmp/claude.calls" | sed -n 's/.*, run \(.*\)\. Use the .*/\1/p')
[ "$d" = "$replies/replies/retro/project-7" ] &&
  [ "$(jq -c '[(.groups | map(.id)), .until, .baseline]' "$d/run.json")" = '[["1234abcd","1234abcd","1234abcd"],"2026-12-01T10:00:00Z","retro-project-4.md"]' ] ||
  fail "split: run.json" "$d $(cat "$d/run.json" 2>/dev/null)"
out=$(run "$root" --status)
grep -qF "  run project-7: units running (1234abcd) · waste running (1234abcd) · feedback running (1234abcd) · writer not started (retro-run --join $d)" <<<"$out" &&
  ! grep -q 'partial' <<<"$out" || fail "split: --status lists the open run" "$out"
# A group's join while others run: says which, starts nothing.
echo done > "$d/sections/units.status"
out=$(run --join "$d"); [ "$(calls)" = 30 ] && grep -q '^writer waits for: waste running (1234abcd), feedback running (1234abcd)$' <<<"$out" || fail "split: join waits" "$out"
# The sessions ended: a group without a status file is missing.
echo done > "$d/sections/waste.status"; echo '[]' > "$tmp/agents.json"
out=$(run "$root" --status); grep -qF 'run project-7: units done · waste done · feedback missing (session ended) · writer not started' <<<"$out" || fail "split: a missing group" "$out"
# A group with no id yet (its start still running) or a listed session that stopped: never read as ended or running.
cp "$d/run.json" "$tmp/run.bak"; jq '.groups.feedback.id = null' "$tmp/run.bak" > "$d/run.json"
out=$(run --join "$d"); [ "$(calls)" = 30 ] && grep -q '^writer waits for: feedback unknown (no session id)$' <<<"$out" || fail "split: no id yet" "$out"
cp "$tmp/run.bak" "$d/run.json"; sed 's/"busy"/"stopped"/g' <<<"$alive" > "$tmp/agents.json"
out=$(run "$root" --status); grep -qF 'feedback missing (session ended)' <<<"$out" || fail "split: a stopped session" "$out"
echo '[]' > "$tmp/agents.json"
# Two joins at once: one writer start.
touch "$tmp/claude.slow"
run --join "$d" > "$tmp/j1" & run --join "$d" > "$tmp/j2" & wait
rm "$tmp/claude.slow"
[ "$(calls)" = 31 ] && tail -1 "$tmp/claude.calls" | grep -q -- "-n retro-project-....-..-.. Session task: retro run, scope project, write the report, run .*/retro/project-7\. " &&
  [ "$(cat "$tmp/j1" "$tmp/j2" | grep -c '^started "retro-project-....-..-.." (1234abcd)')" = 1 ] && [ "$(cat "$tmp/j1" "$tmp/j2" | grep -c 'started already')" = 1 ] &&
  [ "$(cat "$d/writer.started")" = 1234abcd ] || fail "split: two joins, one writer" "$(cat "$tmp/j1" "$tmp/j2")"
out=$(run "$root" --status); grep -qF 'run project-7: units done · waste done · feedback missing (session ended) · writer started (1234abcd), no report yet' <<<"$out" ||
  fail "split: --status, writer started" "$out"
# The report written: the run isn't open any more.
touch -t 202611250900 "$replies/replies/retro-project-7.md"
out=$(run "$root" --status); ! grep -q 'run project-7' <<<"$out" || fail "split: a reported run isn't listed" "$out"
# The next run joins the older open runs whose sessions all ended (project-5, project-6): their writers start.
rm -f "$replies/retro-project.stamp"
out=$(RETRO_NOW=$(at '2026-12-01 10:05') run "$root")
[ -e "$replies/replies/retro/project-5/writer.started" ] && [ -e "$replies/replies/retro/project-6/writer.started" ] && [ "$(calls)" = 36 ] ||
  fail "split: auto-join of ended runs" "$out"
echo "$alive" > "$tmp/agents.json"; rm "$replies/retro-project.stamp"

# The LaunchAgent: off or without a schedule it starts nothing.
echo '{"features":{"retro":false},"retro":{"schedule":"mon 12:00"}}' > "$root/.claude/coordination.local.json"
RETRO_NOW=$(at '2026-12-01 10:00') run "$root" --scheduled; [ "$(calls)" = 36 ] && grep -q "skip $root: features.retro off" "$tmp/log" || fail "--scheduled: feature off" ""
run --install "$root" 2>/dev/null && fail "--install refuses with the feature off" ""

# --install: the plist's content, loaded with bootstrap, and the cron-line hint.
echo '{"features":{"retro":true},"retro":{"scope":"project","schedule":"sun 07:05","account":"~/.claude-work"}}' > "$root/.claude/coordination.local.json"
out=$(run --install "$root")
pf=$(ls "$tmp"/Library/LaunchAgents/session-orchestration.retro.proj-*.plist)
lb=$(basename "$pf" .plist)
[[ $lb =~ ^session-orchestration\.retro\.proj-[0-9a-f]{6}$ ]] || fail "label: slug and 6 hex" "$lb"
p=$(cat "$pf")
for want in "<key>Label</key><string>$lb</string>" "<string>$here/retro-run</string>" "<string>--scheduled</string>" "<string>$root</string>" \
  "<key>CLAUDE_CONFIG_DIR</key><string>$tmp/.claude-work</string>" "<key>Weekday</key><integer>0</integer><key>Hour</key><integer>7</integer><key>Minute</key><integer>5</integer>" \
  '<key>RunAtLoad</key><true/>' "<key>StandardOutPath</key><string>$tmp/log</string>" "<key>XDG_STATE_HOME</key><string>$XDG_STATE_HOME</string>" \
  "<key>RETRO_LOG</key><string>$tmp/log</string>"; do
  grep -qF -- "$want" <<<"$p" || fail "plist has $want" "$p"
done
grep -q "^bootstrap gui/$(id -u) $pf$" "$tmp/launchctl.calls" || fail "--install bootstraps the plist" "$(cat "$tmp/launchctl.calls")"
[ "$(grep -c 'crontab -l | grep -vxF' <<<"$out")" = 1 ] || fail "--install prints the removal of this root's cron line only" "$out"
rm_cmd=$(sed -n 's/^  \(crontab -l | grep -vxF .*\) | crontab -$/\1/p' <<<"$out")
[ "$(PATH=$bin:$PATH bash -c "$rm_cmd")" = "$(printf '%s\n' "0 12 * * 1 /x/skills/retro/retro-weekly ${root}2" "5 * * * * backup")" ] || fail "the removal keeps the other lines" "$(PATH=$bin:$PATH bash -c "$rm_cmd")"
# --status lists the agent with its schedule and account.
out=$(RETRO_NOW=$(at '2026-12-01 10:00') run --status)
grep -qF "$lb · $root · loaded · schedule sun 07:05 · account $tmp/.claude-work" <<<"$out" && grep -q 'project: last start none .* next due now (missed 2026-11-29 07:05)' <<<"$out" ||
  fail "--status" "$out"
# Installed from the versioned cache, the plist names no version: it resolves installPath at each start.
c=$tmp/.claude-work/plugins/cache/mk/session-orchestration/9.9.9
mkdir -p "${c%/*}"; cp -R "$here/../.." "$c"
CLAUDE_CONFIG_DIR=$tmp/.claude-work "$c/skills/retro/retro-run" --install "$root" >/dev/null
p=$(cat "$pf")
# -F: as a regex, 9.9.9 matched the label's random hex (proj-9a9f9c) about once in 2000 runs
! grep -qF /9.9.9 <<<"$p" && grep -q '<string>/bin/bash</string>' <<<"$p" || fail "cache install: no versioned path" "$p"
script=$(sed -n 's/^    <string>\(d=.*\)<\/string>$/\1/p' <<<"$p" | sed 's/&lt;/</g; s/&gt;/>/g; s/&amp;/\&/g')
echo "{\"plugins\":{\"session-orchestration@mk\":[{\"installPath\":\"$c\"}]}}" > "$tmp/.claude-work/plugins/installed_plugins.json"
out=$(CLAUDE_CONFIG_DIR=$tmp/.claude-work bash -c "$script" retro-run --dry-run --now "$root")
grep -q '^due: project' <<<"$out" || fail "the plist's resolve runs the installed launcher" "$out"
# --bug-hunt: one weekly agent over multiple repos with per-repo cap, refusal report, coordinator inbox,
# fault isolation across repos, missed-week catch-up once, and restart without double-sending (no real API call).
out=$(run --install --bug-hunt "$root" 2>&1) && fail "--install --bug-hunt without settings" "$out"
grep -q 'retro.bug_hunt.schedule is unset' <<<"$out" || fail "--install --bug-hunt names missing schedule" "$out"
r1=$tmp/bh-repo1; r2=$tmp/bh-repo2
# real dates, not RETRO_NOW's: a first hunt reads the last 7 days by the real clock
ago() { python3 -I -c 'import sys, time; print(int(time.time()) - int(sys.argv[1]) * 86400, "+0000")' "$1"; }
for r in "$r1" "$r2"; do
  git init -q -b main "$r"; mkdir -p "$r/src" "$r/.claude"; echo .claude >> "$r/.git/info/exclude"   # a committed adapter would need trust
  printf '#!/bin/sh\n' > "$r/.claude/session-status-adapter"; chmod +x "$r/.claude/session-status-adapter"
  echo 'export function f(x) { return x }' > "$r/src/a.ts"
  git -C "$r" -c user.name=t -c user.email=t@example.invalid add -A
  GIT_AUTHOR_DATE=$(ago 30) GIT_COMMITTER_DATE=$(ago 30) git -C "$r" -c user.name=t -c user.email=t@example.invalid commit -qm init
  echo 'export function f(x) { if (!x) throw x; return x }' > "$r/src/a.ts"
  GIT_AUTHOR_DATE=$(ago 2) GIT_COMMITTER_DATE=$(ago 2) git -C "$r" -c user.name=t -c user.email=t@example.invalid commit -qam "change"
  git -C "$r" update-ref refs/remotes/origin/main HEAD
done
r1=$(cd "$r1" && pwd -P); r2=$(cd "$r2" && pwd -P)
# r2 overrides cap to $0.01 so it is refused while r1 runs under the schedule's $5 cap.
echo '{"retro":{"bug_hunt":{"cap":0.01}}}' > "$r2/.claude/coordination.local.json"
echo "{\"features\":{\"retro\":true},\"retro\":{\"scope\":\"project\",\"schedule\":\"sun 07:05\",\"account\":\"~/.claude-work\",\"bug_hunt\":{\"schedule\":\"mon 07:00\",\"cap\":5,\"repos\":[\"$r1\",\"$r2\"]}}}" > "$root/.claude/coordination.local.json"
out=$(XDG_CONFIG_HOME=$tmp/.config run --install --bug-hunt "$root")
bpf=$(ls "$tmp"/Library/LaunchAgents/session-orchestration.bug-hunt.proj-*.plist); blb=$(basename "$bpf" .plist); p=$(cat "$bpf")
grep -q 'installed .*mon 07:00 · cap \$5 · 2 repos' <<<"$out" && ! grep -q crontab <<<"$out" || fail "--install --bug-hunt output" "$out"
grep -q '<key>Weekday</key><integer>1</integer><key>Hour</key><integer>7</integer><key>Minute</key><integer>0</integer>' <<<"$p" &&
  [ "$(grep -A2 -- '<string>--bug-hunt</string>' <<<"$p" | tr -d ' \n')" = "<string>--bug-hunt</string><string>--scheduled</string><string>$root</string>" ] &&
  grep -qF "<key>XDG_CONFIG_HOME</key><string>$tmp/.config</string>" <<<"$p" || fail "bug-hunt plist" "$p"
grep -q "^bootstrap gui/$(id -u) $bpf$" "$tmp/launchctl.calls" && [ -f "$pf" ] || fail "--install --bug-hunt loads its own agent" ""
for out in "$(RETRO_NOW=$(at '2026-12-01 10:00') run --status --bug-hunt "$root")" "$(RETRO_NOW=$(at '2026-12-01 10:00') run --status --bug-hunt)"; do
  grep -qF "$blb · $root · loaded · schedule mon 07:00 · cap \$5" <<<"$out" &&
    grep -qF "$r1 (cap \$5):" <<<"$out" && grep -qF "$r2 (cap \$0.01):" <<<"$out" || fail "--status --bug-hunt" "$out"
done
! grep -qF "$blb" <<<"$(run --status)" || fail "--status lists weekly retro agents alone" ""
# Offline stub around the real bug-batch.py: no network, no API key; FAKE_MODE=stop kills during wait to test resume.
mkdir -p "$tmp/bh-box"
cat > "$tmp/fake-bb.py" <<'Y'
import importlib.util, json, os, sys
spec = importlib.util.spec_from_file_location("bb", os.environ["REAL_BB"])
bb = importlib.util.module_from_spec(spec); spec.loader.exec_module(bb)
box, mode, bb.POLL = os.environ["FAKE_BOX"], os.environ.get("FAKE_MODE", "go"), 0
def api(url, body=None):
    if body is not None:
        n = len(os.listdir(box)); json.dump(body, open(f"{box}/b{n}", "w"))
        return json.dumps(dict(id=f"b{n}", processing_status="in_progress"))
    b = url.split("/")[-1]
    if b != "results":
        if mode == "stop":
            raise KeyboardInterrupt
        return json.dumps(dict(processing_status="ended", results_url=f"{url}/results"))
    reqs = json.load(open(f"{box}/{url.split('/')[-2]}"))["requests"]
    lines = []
    for q in reqs:
        ans = {"findings": [dict(title="throws on falsy", file="src/a.ts", line=1, input="0", result="throws", why="src/a.ts:1",
               severity="medium", confidence=0.8, changes=["abc"], related=[], unseen="")]} if q["custom_id"].startswith("area") \
              else {"verdict": "real", "proof": "src/a.ts:1 throws", "same_as": ""}
        lines.append(json.dumps(dict(custom_id=q["custom_id"], result=dict(type="succeeded", message=dict(
            usage=dict(input_tokens=10000, output_tokens=500), content=[dict(type="text", text=json.dumps(ans))])))))
    return "\n".join(lines)
bb.wb.api = api
bb.main(sys.argv[1:])
Y
# Seed an old stamp on both repos to simulate a missed week (Mac asleep on Monday 2026-11-30 07:00).
p1=$XDG_STATE_HOME/session-orchestration/projects/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$r1")
p2=$XDG_STATE_HOME/session-orchestration/projects/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$r2")
mkdir -p "$p1" "$p2"
at '2026-11-23 07:05' > "$p1/bug-hunt.stamp"; at '2026-11-23 07:05' > "$p2/bug-hunt.stamp"
# First scheduled call is killed during r1's wait (r2 is still refused over cap and writes its refusal report).
rc=0
RETRO_NOW=$(at '2026-12-01 10:00') SCRUB_DENY=acmecorp REAL_BB=$here/bug-batch.py FAKE_BOX=$tmp/bh-box FAKE_MODE=stop \
  BUG_BATCH=$tmp/fake-bb.py run --bug-hunt --scheduled "$root" || rc=$?
[ "$rc" = 1 ] || fail "killed r1 should exit 1" "$rc"
[ "$(ls "$tmp/bh-box" | wc -l)" -eq 1 ] || fail "r1 sent one batch, r2 sent none"
ls "$p2/replies"/bug-hunt-*.md >/dev/null && grep -q 'Refused: the estimate .* is over the cap \$0\.01' "$p2/replies"/bug-hunt-*.md &&
  grep -q 'Bug hunt: refused: .* over the cap \$0\.01' "$p2/replies/coordinator-inbox.md" || fail "r2 refusal report and inbox despite r1 failure"
touch -t 202612011000 "$p1"/bug-hunt/runs/*/run.json   # RETRO_NOW's clock: a resumed run is stamped with its start
# Second scheduled call (restart after wake): resumes r1 without re-sending its hunt batch, skips already-stamped r2.
RETRO_NOW=$(at '2026-12-01 10:05') SCRUB_DENY=acmecorp REAL_BB=$here/bug-batch.py FAKE_BOX=$tmp/bh-box FAKE_MODE=go \
  BUG_BATCH=$tmp/fake-bb.py run --bug-hunt --scheduled "$root"
[ "$(ls "$tmp/bh-box" | wc -l)" -eq 2 ] || fail "restart sent check batch only, never hunt batch twice"
ls "$p1/replies"/bug-hunt-*.md >/dev/null && grep -q 'throws on falsy' "$p1/replies"/bug-hunt-*.md &&
  grep -q 'Bug hunt: 1 likely bugs' "$p1/replies/coordinator-inbox.md" || fail "r1 report and inbox after resume"
# Third scheduled call in the same week: missed week ran once, now a no-op for both repos.
RETRO_NOW=$(at '2026-12-02 09:00') SCRUB_DENY=acmecorp REAL_BB=$here/bug-batch.py FAKE_BOX=$tmp/bh-box FAKE_MODE=go \
  BUG_BATCH=$tmp/fake-bb.py run --bug-hunt --scheduled "$root"
[ "$(ls "$tmp/bh-box" | wc -l)" -eq 2 ] || fail "same week is a no-op"
# One repo missing, or one whose fetch keeps failing (retried, then told), does not stop the other repo from running.
printf '#!/bin/sh\necho >> %q\n' "$tmp/sleeps" > "$bin/sleep"; chmod +x "$bin/sleep"
git -C "$r2" remote add origin "$tmp/no-such-origin"
echo 'export const z = 2' >> "$r1/src/a.ts"
GIT_AUTHOR_DATE=$(ago 1) GIT_COMMITTER_DATE=$(ago 1) git -C "$r1" -c user.name=t -c user.email=t@example.invalid commit -qam "more"
git -C "$r1" update-ref refs/remotes/origin/main HEAD
echo "{\"retro\":{\"bug_hunt\":{\"schedule\":\"mon 07:00\",\"cap\":5,\"repos\":[\"$tmp/no-such-repo\",\"$r2\",\"$r1\"]}}}" > "$root/.claude/coordination.local.json"
rc=0
RETRO_NOW=$(at '2026-12-07 08:00') SCRUB_DENY=acmecorp REAL_BB=$here/bug-batch.py FAKE_BOX=$tmp/bh-box FAKE_MODE=go \
  BUG_BATCH=$tmp/fake-bb.py run --bug-hunt --scheduled "$root" || rc=$?
[ "$rc" = 1 ] && [ "$(ls "$tmp/bh-box" | wc -l)" -eq 4 ] || fail "a missing and an unreachable repo stopped the last one"
rm "$bin/sleep"
git -C "$r2" remote remove origin
[ "$(wc -l < "$tmp/sleeps")" -eq 19 ] && grep -q 'Bug hunt: failed, nothing sent: git fetch' "$p2/replies/coordinator-inbox.md" || fail "an unreachable origin is retried, then told"
# the cap: a repo's own invalid one never falls back to ROOT's; ROOT's beats the person-wide file's; settings.json's lower one wins
bh() { RETRO_NOW=$(at "$1") SCRUB_DENY=acmecorp REAL_BB=$here/bug-batch.py FAKE_BOX=$tmp/bh-box FAKE_MODE=go BUG_BATCH=$tmp/fake-bb.py run --bug-hunt "${@:2}" "$root"; }
bhcfg() { echo "{\"retro\":{\"bug_hunt\":{\"schedule\":\"mon 07:00\",\"cap\":5,\"repos\":[$1]}}}" > "$root/.claude/coordination.local.json"; }
bhcfg "\"$r1\",\"$r2\""; n=$(ls "$tmp/bh-box" | wc -l)
echo '{"retro":{"bug_hunt":{"cap":0}}}' > "$r2/.claude/coordination.local.json"
out=$(bhcfg "\"$r2\""; bh '2026-12-14 08:00' --now 2>&1) && fail "a cap of 0 sent" "$out"
grep -q "its own retro.bug_hunt.cap isn't one" <<<"$out" && [ "$(ls "$tmp/bh-box" | wc -l)" -eq "$n" ] || fail "a cap of 0" "$out"
echo '{}' > "$r2/.claude/coordination.local.json"; mkdir -p "$tmp/pw/session-orchestration" "$p1/bug-hunt"
echo '{"retro":{"bug_hunt":{"cap":20}}}' > "$tmp/pw/session-orchestration/config.json"; echo '{"cap":2}' > "$p1/bug-hunt/settings.json"
bhcfg "\"$r1\",\"$r2\""; out=$(XDG_CONFIG_HOME=$tmp/pw bh '2026-12-14 08:00' --status)
grep -qF "$r1 (cap \$2):" <<<"$out" && grep -qF "$r2 (cap \$5):" <<<"$out" || fail "which cap holds" "$out"
rm "$p1/bug-hunt/settings.json"
# an old open run finished late isn't this week's hunt: both are done in one call
bhcfg "\"$r1\""; echo 'export const y = 3' >> "$r1/src/a.ts"; git -C "$r1" -c user.name=t -c user.email=t@example.invalid commit -qam "late"
git -C "$r1" update-ref refs/remotes/origin/main HEAD
d=$(ls -d "$p1"/bug-hunt/runs/* | head -1); rm "$d/done"; touch -t 202611230700 "$d/run.json"
bh '2026-12-01 09:00' --scheduled
[ -e "$d/done" ] && [ "$(ls "$tmp/bh-box" | wc -l)" -eq $((n + 2)) ] || fail "the due hunt after a resumed one" "$(tail -5 "$RETRO_LOG")"
# a repo listed after the install is hunted at its first due time; one there at the install waits for the next
r3=$tmp/bh-repo3; git clone -q "$r1" "$r3" 2>/dev/null; r3=$(cd "$r3" && pwd -P); p3=$XDG_STATE_HOME/session-orchestration/projects/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$r3")
bhcfg "\"$r3\""; touch -t 202612091200 "$root/.claude/coordination.local.json"
out=$(bh '2026-12-14 07:01' --status); grep -q 'next due now' <<<"$out" || fail "a repo listed since the last due time" "$out"
RETRO_NOW=$(at '2026-12-14 07:01') run --install --bug-hunt "$root" >/dev/null
[ "$(cat "$p3/bug-hunt.stamp")" = "$(at '2026-12-14 07:01')" ] || fail "the install stamps a new repo"
# a repo with no coordinator inbox: the paid hunt counts as done
out=$(bh '2026-12-14 07:01' --now --scheduled 2>&1) || fail "no inbox made the hunt fail" "$out"
grep -q 'not told: Bug hunt: 1 likely' <<<"$out" || fail "a hunt with no inbox says so" "$out"
# --uninstall --bug-hunt removes only the bug-hunt agent, leaving the weekly retro agent intact.
run --uninstall --bug-hunt "$root" >/dev/null
[ ! -e "$bpf" ] && [ -f "$pf" ] && grep -q "^bootout gui/$(id -u)/$blb$" "$tmp/launchctl.calls" || fail "--uninstall --bug-hunt" ""
# --waste: its own agent, daily, needing both keys and not features.retro; the weekly one stays as it was.
out=$(run --install --waste "$root" 2>&1) && fail "--install --waste with no cap" "$out"
grep -q 'retro.waste.cap is unset' <<<"$out" || fail "--install --waste names the missing key" "$out"
out=$(run --waste "$root" 2>&1) && fail "--waste with no list" "$out"
grep -q 'nothing sent: no allowed projects' <<<"$out" || fail "--waste with no list says why" "$out"
echo '{"retro":{"waste":{"projects":["~/proj"]}}}' > "$root/.claude/coordination.local.json"
out=$(run --waste "$root" 2>&1) && fail "--waste with no cap" "$out"
grep -q 'nothing sent: no cap' <<<"$out" || fail "--waste with no cap says why" "$out"
echo '{"retro":{"waste":{"cap":5,"projects":["~/proj"]}}}' > "$root/.claude/coordination.local.json"
out=$(XDG_CONFIG_HOME=$tmp/.config run --install --waste "$root")
wpf=$(ls "$tmp"/Library/LaunchAgents/session-orchestration.waste.proj-*.plist); wlb=$(basename "$wpf" .plist); p=$(cat "$wpf")
grep -q 'The first run starts now unless one is recorded .*under \$5\.' <<<"$out" && ! grep -q crontab <<<"$out" || fail "--install --waste says it sends" "$out"
grep -q '<dict><key>Hour</key><integer>12</integer><key>Minute</key><integer>0</integer></dict>' <<<"$p" && ! grep -q Weekday <<<"$p" &&
  [ "$(grep -A2 -- '<string>--waste</string>' <<<"$p" | tr -d ' \n')" = "<string>--waste</string><string>--scheduled</string><string>$root</string>" ] &&
  grep -qF "<key>XDG_CONFIG_HOME</key><string>$tmp/.config</string>" <<<"$p" || fail "the waste plist" "$p"
grep -q "^bootstrap gui/$(id -u) $wpf$" "$tmp/launchctl.calls" && [ -f "$pf" ] || fail "--install --waste loads its own agent" "$(cat "$tmp/launchctl.calls")"
for out in "$(run --status --waste "$root")" "$(run --status --waste)"; do
  grep -qF "$wlb · $root · loaded · cap \$5 · projects $HOME/proj" <<<"$out" && grep -q 'last run: none' <<<"$out" || fail "--status --waste" "$out"
done
! grep -qF "$wlb" <<<"$(run --status)" || fail "--status lists the weekly agents alone" ""
run --uninstall --waste "$root" >/dev/null
[ ! -e "$wpf" ] && [ -f "$pf" ] && grep -q "^bootout gui/$(id -u)/$wlb$" "$tmp/launchctl.calls" || fail "--uninstall --waste removes its own agent alone" ""
# --uninstall
run --uninstall "$root" >/dev/null
[ ! -e "$pf" ] && grep -q "^bootout gui/$(id -u)/$lb$" "$tmp/launchctl.calls" || fail "--uninstall" ""

# The old entry points (a crontab line names retro-weekly): with no schedule there's no due check, and the log names the
# install command.
echo '{}' > "$root/.claude/coordination.local.json"
"$here/retro-weekly" "$root" >/dev/null
if [ "$(uname)" = Darwin ]; then hint="retro-run --install $root"; else hint="point the cron line at .*retro-run"; fi
[ "$(calls)" = 39 ] && tail -1 "$tmp/claude.calls" | grep -q 'retro-project-' && grep -q "called as retro-weekly: .*$hint" "$tmp/log" ||
  fail "retro-weekly shim starts a project run and logs the install" "$(cat "$tmp/log")"
"$here/retro-weekly" "$tmp/nope" 2>/dev/null && fail "a missing root fails" ""
grep -q "no project root $tmp/nope" "$tmp/log" || fail "a missing root is logged" ""
echo ok
