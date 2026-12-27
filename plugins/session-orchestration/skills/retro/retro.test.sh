#!/usr/bin/env bash
# Self-check for retro.py (the launcher: retro-run.test.sh): synthetic transcripts in three accounts (~/.claude, ~/.claude-work sharing its
# projects/ by symlink, ~/.claude-other with its own) and a fixed --until window.
# Run: bash retro.test.sh  (prints "ok" or the failed check).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/../../hooks/grants.sh"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
home=$tmp/home; a=$home/.claude/projects/-x-proj b=$home/.claude-other/projects/-x-other
mkdir -p "$a" "$b" "$home/.claude-work" "$tmp/bin"
ln -s "$home/.claude/projects" "$home/.claude-work/projects"

# In the window (until 2026-10-13T12:00:00, 7 days): one human message, two requests, a `!` handoff, an admitted
# mistake, a refused Bash call, a background watcher whose notice comes after the window, and a cron wake.
# Outside it: a 2020 request and one a second after the window.
cat > "$a/aaaaaaaa-1111.jsonl" <<'EOF'
{"type":"agent-name","agentName":"worker"}
{"type":"user","timestamp":"2020-01-01T00:00:00.000Z","message":{"content":"old prompt"}}
{"type":"assistant","timestamp":"2020-01-01T00:00:01.000Z","requestId":"r0","message":{"usage":{"output_tokens":999999}}}
{"type":"user","timestamp":"2026-10-12T10:00:00.000Z","message":{"content":"Work on ABC-1"}}
{"type":"assistant","timestamp":"2026-10-12T10:00:05.000Z","requestId":"r1","message":{"usage":{"input_tokens":10,"output_tokens":1000,"cache_read_input_tokens":40000,"cache_creation_input_tokens":2000},"content":[{"type":"text","text":"Run `! gh auth login` please. My mistake earlier."},{"type":"tool_use","id":"t1","name":"Bash","input":{"command":"gh pr merge 7"}}]}}
{"type":"user","timestamp":"2026-10-12T10:20:00.000Z","permissionDecision":{"decision":"reject","source":"classifier","reasonType":"x"},"message":{"content":[{"type":"tool_result","tool_use_id":"t1","is_error":true,"content":"denied"}]}}
{"type":"assistant","timestamp":"2026-10-12T10:21:00.000Z","requestId":"r2","message":{"usage":{"input_tokens":5,"output_tokens":100,"cache_read_input_tokens":50000},"content":[{"type":"tool_use","id":"t2","name":"Bash","input":{"command":"pr-watch 5","run_in_background":true}}]}}
{"type":"user","timestamp":"2026-10-12T10:21:01.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"t2","content":"Command running in background with ID: bg1"}]}}
{"type":"system","subtype":"scheduled_task_fire","timestamp":"2026-10-13T11:00:00.000Z"}
{"type":"assistant","timestamp":"2026-10-13T11:00:01.000Z","requestId":"r3","message":{"usage":{"output_tokens":10}}}
{"type":"user","timestamp":"2026-10-13T12:00:01.000Z","message":{"content":"<task-notification><task-id>bg1</task-id><status>completed</status> exit code 0</task-notification>"}}
{"type":"assistant","timestamp":"2026-10-13T12:00:02.000Z","requestId":"r4","message":{"usage":{"output_tokens":555555}}}
EOF
# Two watchers whose notices arrive batched in one line (one failed), and a third with no notice in a session active
# 10 minutes before the window's end: still running, not lost.
cat > "$a/cccccccc-3333.jsonl" <<'EOF'
{"type":"assistant","timestamp":"2026-10-13T09:00:00.000Z","requestId":"c1","message":{"usage":{"output_tokens":1},"content":[{"type":"tool_use","id":"u2","name":"Bash","input":{"command":"pr-watch 6","run_in_background":true}},{"type":"tool_use","id":"u3","name":"Bash","input":{"command":"pr-watch 7","run_in_background":true}},{"type":"tool_use","id":"u4","name":"Bash","input":{"command":"pr-watch 8","run_in_background":true}}]}}
{"type":"user","timestamp":"2026-10-13T09:00:01.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"u2","content":"with ID: bg2"},{"type":"tool_result","tool_use_id":"u3","content":"with ID: bg3"},{"type":"tool_result","tool_use_id":"u4","content":"with ID: bg4"}]}}
{"type":"user","timestamp":"2026-10-13T09:30:00.000Z","message":{"content":"<task-notification><task-id>bg2</task-id><status>completed</status> exit code 0</task-notification>\n<task-notification><task-id>bg3</task-id><status>failed</status> exit code 1</task-notification>"}}
{"type":"user","timestamp":"2026-10-13T11:50:00.000Z","message":{"content":"still here"}}
EOF
cat > "$b/bbbbbbbb-2222.jsonl" <<'EOF'
{"type":"user","timestamp":"2026-10-10T09:00:00.000Z","message":{"content":"other account"}}
{"type":"assistant","timestamp":"2026-10-10T09:00:01.000Z","requestId":"q1","message":{"usage":{"output_tokens":40000}}}
EOF

# pmset: the power log waits reads, $tmp/pmset.log when a check writes one (none on Linux, nothing of this Mac's)
printf '#!/bin/sh\ncat "%s/pmset.log" 2>/dev/null\n' "$tmp" > "$tmp/bin/pmset"; chmod +x "$tmp/bin/pmset"
retro() { PATH=$tmp/bin:$PATH TZ=UTC HOME=$home CLAUDE_CONFIG_DIR=$home/.claude-work python3 -I "$here/retro.py" --until 2026-10-13T12:00:00 "$@"; }
fail() { echo "FAIL: $1"; echo "$2"; exit 1; }
row() { awk -F'\t' -v s="$1" '$2 == s' <<<"$out"; }

out=$(retro sessions 7)
[ "$(wc -l <<<"$out")" -eq 4 ] || fail "sessions: header + 3 sessions, the shared tree read once" "$out"
[ "$(row aaaaaaaa | cut -f1-9,12-16)" = $'-x-proj\taaaaaaaa\tworker\t2026-10-12T10:00\t2026-10-13T11:00\t3\t50005\t0\t1110\t0.09\t1\t1\t1\t0' ] \
  || fail "sessions: window, peak, usd, human, denial, bang" "$out"
[ "$(row bbbbbbbb | cut -f6,9)" = $'1\t40000' ] || fail "sessions: the other account's tree" "$out"

# the price table's stamp: the same in every $ output, another one for other rates (RATES), so two totals can be told apart
rates=$(row bbbbbbbb | awk -F'\t' '{print $NF}')
[[ $rates =~ ^[0-9a-f]{8}$ ]] || fail "sessions: the rates stamp" "$out"
[ "$(RATES=1,1,1,1 retro sessions 7 | awk -F'\t' 'NR == 2 {print $NF}')" != "$rates" ] || fail "sessions: other rates, another stamp" "$out"
for c in "triggers aaaaaaaa 7" "chunks 7" "trial 7" "splits" "units 7" "spend 7 $tmp/sp-rates"; do
  # shellcheck disable=SC2086
  grep -q "$rates" <<<"$(retro $c 2>&1)" || fail "$c: names its price table" "$(retro $c 2>&1)"
done

out=$(retro events 7 2>/dev/null)
for k in human bang self deny bash; do grep -q $'\t'"$k"$'\t' <<<"$out" || fail "events: a $k row" "$out"; done
grep -q 'old prompt' <<<"$out" && fail "events: the 2020 line is outside the window" "$out"
grep -q $'deny\tBash: gh pr merge 7\tclassifier/x' <<<"$out" || fail "events: deny row with source/reason" "$out"

out=$(retro waits 7 5 2>&1)
grep -q $'aaaaaaaa\t2026-10-12T10:00\t20\tBash\t.*\t$' <<<"$out" || fail "waits: the 20-minute refused call, untagged" "$out"
grep -q "{'waits': 1, 'minutes': 20, 'sleep': 0, 'sleep_minutes': 0}" <<<"$out" || fail "waits: totals" "$out"

out=$(retro bgtasks pr-watch 7 2>&1)
grep -q $'aaaaaaaa\t2026-10-12T10:21\tSILENT' <<<"$out" || fail "bgtasks: a notice after the window leaves the task silent" "$out"
grep -q $'cccccccc\t2026-10-13T09:00\tcompleted/exit 0\t30m\tpr-watch 6' <<<"$out" \
  && grep -q $'cccccccc\t2026-10-13T09:00\tfailed/exit 1\t30m\tpr-watch 7' <<<"$out" || fail "bgtasks: batched notices read one by one" "$out"
grep -q $'cccccccc\t2026-10-13T09:00\tNO NOTICE YET.*pr-watch 8' <<<"$out" || fail "bgtasks: a task in a live session isn't lost" "$out"
grep -q "{'launched': 4, 'notified': 2, 'silent': 1, 'running': 1}" <<<"$out" || fail "bgtasks: totals" "$out"
out=$(HOME=$home CLAUDE_CONFIG_DIR=$home/.claude-work python3 -I "$here/retro.py" --until 2026-10-13T12:00:05 bgtasks pr-watch 7 2>&1)
grep -q $'aaaaaaaa\t2026-10-12T10:21\tcompleted/exit 0' <<<"$out" || fail "bgtasks: notified once the window covers it" "$out"

out=$(retro triggers aaaaaaaa 7)
grep -q $'aaaaaaaa\tcron\twakes=1\trequests=1' <<<"$out" || fail "triggers: the cron wake" "$out"
grep -q $'aaaaaaaa\thuman\twakes=1\trequests=2' <<<"$out" || fail "triggers: the human wake" "$out"
[ "$(retro triggers worker 7 2>/dev/null | cut -f2,3)" = "$(cut -f2,3 <<<"$out")" ] || fail "triggers: by session name" "$(retro triggers worker 7)"
retro triggers nobody 7 2>/dev/null && fail "triggers: an unknown session fails" ""

# Added after the checks above so their session counts stay put: a watcher notice line with no timestamp, a task
# session that wrote its reply, and one that went idle without writing it (opened with /clear; it wrote only a
# lookalike key's file, and its own reply after the window's end).
cat > "$a/dddddddd-4444.jsonl" <<'EOF'
{"type":"user","timestamp":"2026-10-11T08:00:00.000Z","message":{"content":"Work on DEF-2"}}
{"type":"assistant","timestamp":"2026-10-11T08:00:05.000Z","requestId":"d1","message":{"content":[{"type":"tool_use","id":"w1","name":"Write","input":{"file_path":"/p/replies/DEF-2.md"}},{"type":"tool_use","id":"w2","name":"Bash","input":{"command":"pr-watch 9","run_in_background":true}}]}}
{"type":"user","timestamp":"2026-10-11T08:00:06.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"w2","content":"with ID: bg9"}]}}
{"type":"user","message":{"content":"<task-notification><task-id>bg9</task-id><status>completed</status> exit code 0</task-notification>"}}
EOF
cat > "$a/eeeeeeee-5555.jsonl" <<'EOF'
{"type":"agent-name","agentName":"quiet"}
{"type":"user","timestamp":"2026-10-11T08:59:00.000Z","message":{"content":"<command-name>/clear</command-name>"}}
{"type":"user","timestamp":"2026-10-11T09:00:00.000Z","message":{"content":"Work on https://jira.example/browse/GHI-3"}}
{"type":"assistant","timestamp":"2026-10-11T09:00:05.000Z","requestId":"e1","message":{"content":[{"type":"tool_use","id":"e2","name":"Write","input":{"file_path":"/p/replies/GHI-33.md"}}]}}
{"type":"assistant","timestamp":"2026-10-13T12:30:00.000Z","requestId":"e3","message":{"content":[{"type":"tool_use","id":"e4","name":"Write","input":{"file_path":"/p/replies/GHI-3.md"}}]}}
EOF
out=$(retro bgtasks pr-watch 7 2>&1)
grep -q $'dddddddd\t2026-10-11T08:00\tcompleted/exit 0\t0m\tpr-watch 9' <<<"$out" || fail "bgtasks: a notice with no timestamp" "$out"
out=$(retro replies 7 2>&1)
grep -q $'eeeeeeee\tGHI-3\t2026-10-11T09:00\tquiet' <<<"$out" || fail "replies: the lost one" "$out"
grep -q 'DEF-2' <<<"$out" && fail "replies: a written reply isn't lost" "$out"
grep -q "{'task': 2, 'wrote': 1, 'lost': 1, 'open': 0, 'report': 0}" <<<"$out" || fail "replies: totals" "$out"
grep -q $'\tGHI-3\t.*\tquiet\texpected replies/GHI-3.md$' <<<"$out" || fail "replies: a lost row names the file expected" "$out"
# A prompt that asks for no reply, and only a report written in the project (then fixed): not lost. Lost all the same: one
# asked to reply, one that also edited code, one whose report was refused and so wrote only outside the project.
rp() { # ID KEY PROMPT TOOL PATH [ERR]: a session that ran TOOL on PATH, then wrote and edited the project's docs/w.md
  local w=/x/proj/.worktrees/w e=${6:-false}
  printf '%s\n' "{\"type\":\"user\",\"cwd\":\"$w\",\"timestamp\":\"2026-10-11T08:00:00.000Z\",\"message\":{\"content\":\"Work on $2$3\"}}" \
    "{\"type\":\"assistant\",\"timestamp\":\"2026-10-11T08:00:05.000Z\",\"message\":{\"content\":[{\"type\":\"tool_use\",\"id\":\"$1a\",\"name\":\"$4\",\"input\":{\"file_path\":\"$5\"}},{\"type\":\"tool_use\",\"id\":\"$1b\",\"name\":\"Write\",\"input\":{\"file_path\":\"$w/docs/w.md\"}},{\"type\":\"tool_use\",\"id\":\"$1c\",\"name\":\"Edit\",\"input\":{\"file_path\":\"$w/docs/w.md\"}}]}}" \
    "{\"type\":\"user\",\"timestamp\":\"2026-10-11T08:00:06.000Z\",\"message\":{\"content\":[{\"type\":\"tool_result\",\"tool_use_id\":\"$1a\",\"content\":\"x\"},{\"type\":\"tool_result\",\"tool_use_id\":\"$1b\",\"is_error\":$e,\"content\":\"x\"},{\"type\":\"tool_result\",\"tool_use_id\":\"$1c\",\"is_error\":$e,\"content\":\"x\"}]}}" > "$a/$1-0001.jsonl"; }
rp rp000001 RPT-1 ': weekly check' Write /tmp/notes.txt
rp rp000002 RPT-2 ': weekly check, then reply' Write /tmp/notes.txt
rp rp000003 RPT-3 ': weekly check' Edit /x/proj/.worktrees/w/src/a.py
rp rp000004 RPT-4 ': weekly check' Write /tmp/notes.md true
rp rp000005 RPT-5 ': weekly check. No reply needed.' Write /tmp/notes.txt
rp rp000006 RPT-6 ': weekly check' Edit /x/proj/src/replies/a.py   # code in a folder named replies
rp rp000007 RPT-7 ': weekly check' Write /tmp/notes.txt   # a subagent edited code
mkdir -p "$a/rp000007-0001/subagents"
echo '{"type":"assistant","isSidechain":true,"timestamp":"2026-10-11T08:00:05.000Z","message":{"content":[{"type":"tool_use","id":"s1","name":"Edit","input":{"file_path":"/x/proj/src/a.py"}}]}}' > "$a/rp000007-0001/subagents/agent-1.jsonl"
rp rp000008 RPT-8 ': weekly check' Edit "$tmp/top/lib/a.py"   # started in a subfolder, edited code beside it
mkdir -p "$tmp/top/.git"; sed -i.bak "s#/x/proj/.worktrees/w#$tmp/top/app#g" "$a/rp000008-0001.jsonl"; rm "$a/rp000008-0001.jsonl.bak"
rp ab000009 RPT-9 ': weekly check' Write /tmp/notes.txt   # its successor was asked to reply
rp rp000010 none '. Supersedes: ab000009. When finished: reply' Write /tmp/notes.txt
rp rp000011 RPT-11 ": weekly check. Don't reply until it is done" Write /tmp/notes.txt
out=$(retro replies 7 2>&1); rm -r "$a"/rp0000* "$a/ab000009-0001.jsonl"
grep -qx 'report in the project, no reply asked: rp000001 RPT-1 docs/w.md' <<<"$out" && ! grep -q '^rp000001' <<<"$out" && grep -q "'report': 2}" <<<"$out" &&
  grep -qx 'report in the project, no reply asked: rp000005 RPT-5 docs/w.md' <<<"$out" ||
  fail "replies: a session asked for no reply that wrote only a report isn't lost" "$out"
for n in rp000002 rp000003 rp000004 rp000006 rp000007 rp000008 ab000009 rp000011; do grep -q "^$n" <<<"$out" || fail "replies: $n is lost still" "$out"; done
# A reply written through Bash (sed -i, a python3 heredoc) is a write too; removed again so later counts stay put.
cat > "$a/rrrrrrrr-0001.jsonl" <<'EOF'
{"type":"user","timestamp":"2026-10-11T08:00:00.000Z","message":{"content":"Work on JKL-4"}}
{"type":"assistant","timestamp":"2026-10-11T08:00:05.000Z","requestId":"f1","message":{"content":[{"type":"tool_use","id":"f2","name":"Bash","input":{"command":"sed -i '' 's/coding/PR #3 open/' /p/replies/JKL-4.md"}}]}}
EOF
cat > "$a/rrrrrrrr-0002.jsonl" <<'EOF'
{"type":"user","timestamp":"2026-10-11T08:00:00.000Z","message":{"content":"Work on JKL-5"}}
{"type":"assistant","timestamp":"2026-10-11T08:00:05.000Z","requestId":"f3","message":{"content":[{"type":"tool_use","id":"f4","name":"Bash","input":{"command":"python3 - <<'X'\np = '/p/replies/JKL-5.md'\nopen(p, 'w').write('done')\nX"}}]}}
EOF
# Not writes: a cp on an earlier line, a python3 that only reads the reply.
cat > "$a/rrrrrrrr-0003.jsonl" <<'EOF'
{"type":"user","timestamp":"2026-10-11T08:00:00.000Z","message":{"content":"Work on MNO-6"}}
{"type":"assistant","timestamp":"2026-10-11T08:00:05.000Z","requestId":"f5","message":{"content":[{"type":"tool_use","id":"f6","name":"Bash","input":{"command":"cp a b\ncat /p/replies/MNO-6.md"}}]}}
{"type":"assistant","timestamp":"2026-10-11T08:00:06.000Z","requestId":"f7","message":{"content":[{"type":"tool_use","id":"f8","name":"Bash","input":{"command":"python3 -I x.py /p/replies/MNO-6.md"}}]}}
EOF
# The reply tool's report writes replies/KEY.md itself once sent: with the task's key, or no key (the session's task
# key). Not with another key, nor when the reply came back refused (done's gaps).
cat > "$a/rrrrrrrr-0004.jsonl" <<'EOF'
{"type":"user","timestamp":"2026-10-11T08:00:00.000Z","message":{"content":"Work on JKL-7"}}
{"type":"assistant","timestamp":"2026-10-11T08:00:05.000Z","requestId":"f9","message":{"content":[{"type":"tool_use","id":"f10","name":"mcp__session-orchestration__reply","input":{"text":"JKL-7 done","report":"JKL-7 · b · merged","key":"JKL-7"}}]}}
{"type":"user","timestamp":"2026-10-11T08:00:06.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"f10","content":"sent"}]}}
EOF
cat > "$a/rrrrrrrr-0005.jsonl" <<'EOF'
{"type":"user","timestamp":"2026-10-11T08:00:00.000Z","message":{"content":"Work on PQR-8"}}
{"type":"assistant","timestamp":"2026-10-11T08:00:05.000Z","requestId":"f11","message":{"content":[{"type":"tool_use","id":"f12","name":"mcp__session-orchestration__reply","input":{"text":"x","report":"x","key":"PQR-88"}}]}}
{"type":"user","timestamp":"2026-10-11T08:00:06.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"f12","content":"sent"}]}}
EOF
cat > "$a/rrrrrrrr-0006.jsonl" <<'EOF'
{"type":"user","timestamp":"2026-10-11T08:00:00.000Z","message":{"content":"Work on JKL-9"}}
{"type":"assistant","timestamp":"2026-10-11T08:00:05.000Z","requestId":"f13","message":{"content":[{"type":"tool_use","id":"f14","name":"mcp__session-orchestration__reply","input":{"text":"x","report":"x"}}]}}
{"type":"user","timestamp":"2026-10-11T08:00:06.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"f14","content":"sent"}]}}
EOF
cat > "$a/rrrrrrrr-0007.jsonl" <<'EOF'
{"type":"user","timestamp":"2026-10-11T08:00:00.000Z","message":{"content":"Work on STU-1"}}
{"type":"assistant","timestamp":"2026-10-11T08:00:05.000Z","requestId":"f15","message":{"content":[{"type":"tool_use","id":"f16","name":"mcp__session-orchestration__reply","input":{"text":"x","report":"x","key":"STU-1","done":"pr"}}]}}
{"type":"user","timestamp":"2026-10-11T08:00:06.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"f16","is_error":true,"content":"reply: not sent, done pr doesn't hold yet"}]}}
EOF
# A done reply with a key and no report files its text as replies/KEY.md too; not one sent to a peer session.
cat > "$a/rrrrrrrr-0008.jsonl" <<'EOF'
{"type":"user","timestamp":"2026-10-11T08:00:00.000Z","message":{"content":"Work on JKL-10"}}
{"type":"assistant","timestamp":"2026-10-11T08:00:05.000Z","requestId":"f17","message":{"content":[{"type":"tool_use","id":"f18","name":"mcp__session-orchestration__reply","input":{"text":"JKL-10 done","done":"pr","key":"JKL-10"}}]}}
{"type":"user","timestamp":"2026-10-11T08:00:06.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"f18","content":"sent"}]}}
EOF
cat > "$a/rrrrrrrr-0009.jsonl" <<'EOF'
{"type":"user","timestamp":"2026-10-11T08:00:00.000Z","message":{"content":"Work on PQR-9"}}
{"type":"assistant","timestamp":"2026-10-11T08:00:05.000Z","requestId":"f19","message":{"content":[{"type":"tool_use","id":"f20","name":"mcp__session-orchestration__reply","input":{"text":"x","done":"report","key":"PQR-9","to":"PQR-2-other"}}]}}
{"type":"user","timestamp":"2026-10-11T08:00:06.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"f20","content":"sent"}]}}
EOF
out=$(retro replies 7 2>&1)
grep -q 'JKL-' <<<"$out" && fail "replies: a reply written by sed -i, python3, the reply tool's report or its done reply with a key isn't lost" "$out"
grep -q $'\tMNO-6\t' <<<"$out" || fail "replies: a cp on another line or a python3 read isn't a write" "$out"
grep -q $'\tPQR-8\t' <<<"$out" && grep -q $'\tSTU-1\t' <<<"$out" || fail "replies: a report under another key, or refused, isn't written" "$out"
grep -q $'\tPQR-9\t' <<<"$out" || fail "replies: a done reply to a peer session writes no KEY.md" "$out"
grep -q "'wrote': 6," <<<"$out" || fail "replies: Bash writes and the reply tool's report or done reply count as written" "$out"
rm "$a"/rrrrrrrr-000[1-9].jsonl
# Written by its successor (Supersedes: its id), under the key without the project's prefix (folder ZZ: replies/7.md),
# or by another session during its life; not by one after it ended.
cat > "$a/a0000001-0001.jsonl" <<'EOF'
{"type":"user","timestamp":"2026-10-11T08:00:00.000Z","message":{"content":"Work on VWX-1"}}
EOF
cat > "$a/a0000002-0001.jsonl" <<'EOF'
{"type":"user","timestamp":"2026-10-11T10:00:00.000Z","message":{"content":"Work on VWX-1: continue. Supersedes: a0000001"}}
{"type":"assistant","timestamp":"2026-10-11T10:00:05.000Z","requestId":"g1","message":{"content":[{"type":"tool_use","id":"g2","name":"Write","input":{"file_path":"/p/replies/VWX-1.md"}}]}}
EOF
cat > "$a/a0000003-0001.jsonl" <<'EOF'
{"type":"user","cwd":"/home/u/ZZ/.worktrees/ZZ-7","timestamp":"2026-10-11T08:00:00.000Z","message":{"content":"Work on ZZ-7"}}
{"type":"assistant","timestamp":"2026-10-11T08:00:05.000Z","requestId":"g3","message":{"content":[{"type":"tool_use","id":"g4","name":"Write","input":{"file_path":"/p/replies/7.md"}}]}}
EOF
cat > "$a/a0000004-0001.jsonl" <<'EOF'
{"type":"user","timestamp":"2026-10-11T08:00:00.000Z","message":{"content":"Work on ABC-5"}}
{"type":"user","timestamp":"2026-10-11T09:00:00.000Z","message":{"content":"still on it"}}
EOF
cat > "$a/a0000005-0001.jsonl" <<'EOF'
{"type":"user","timestamp":"2026-10-11T08:00:00.000Z","message":{"content":"Work on ABC-6"}}
{"type":"user","timestamp":"2026-10-11T08:10:00.000Z","message":{"content":"bye"}}
EOF
cat > "$a/a0000006-0001.jsonl" <<'EOF'
{"type":"user","timestamp":"2026-10-11T08:30:00.000Z","message":{"content":"coordinate"}}
{"type":"assistant","timestamp":"2026-10-11T08:30:05.000Z","requestId":"g5","message":{"content":[{"type":"tool_use","id":"g6","name":"Write","input":{"file_path":"/p/replies/ABC-5.md"}},{"type":"tool_use","id":"g7","name":"Write","input":{"file_path":"/p/replies/ABC-6.md"}}]}}
EOF
out=$(retro replies 7 2>&1)
grep -qE $'^a000000[1-4]\t' <<<"$out" && fail "replies: a successor's write, the key without the project prefix, another session's write during its life" "$out"
grep -q $'^a0000005\tABC-6\t' <<<"$out" || fail "replies: another session's write after it ended doesn't count" "$out"
rm "$a"/a000000[1-6]-0001.jsonl

# Added after the counts above too: a headless permission test (-p) with a denial; a review session that posted a
# comment and whose user ran a `!` command; a task session with a merge that ran, one that was denied, and a heredoc
# that only mentions one (an api-request-blob repeats its call with no timestamp); and a fork sharing 10 messages.
cat > "$a/ffffffff-6666.jsonl" <<'EOF'
{"type":"user","entrypoint":"sdk-cli","timestamp":"2026-10-12T08:00:00.000Z","message":{"content":"try rm"}}
{"type":"assistant","timestamp":"2026-10-12T08:00:01.000Z","requestId":"f1","message":{"usage":{"output_tokens":1},"content":[{"type":"tool_use","id":"f2","name":"Bash","input":{"command":"rm -rf x"}}]}}
{"type":"user","timestamp":"2026-10-12T08:00:02.000Z","permissionDecision":{"decision":"reject","source":"config","reasonType":"mode"},"message":{"content":[{"type":"tool_result","tool_use_id":"f2","is_error":true,"content":"denied"}]}}
EOF
cat > "$a/gggggggg-7777.jsonl" <<'EOF'
{"type":"agent-name","agentName":"pr-review-proj-9"}
{"type":"user","timestamp":"2026-10-12T09:00:00.000Z","message":{"content":"Review PR 9"}}
{"type":"assistant","timestamp":"2026-10-12T09:00:01.000Z","requestId":"g1","message":{"usage":{"input_tokens":1000000},"content":[{"type":"tool_use","id":"g2","name":"Bash","input":{"command":"npx bitbucketdc-cli@latest pr comment create 9 --repo app --body-file /p/b.md"}}]}}
{"type":"user","timestamp":"2026-10-12T09:00:02.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"g2","content":"posted"}]}}
{"type":"user","timestamp":"2026-10-12T09:05:00.000Z","message":{"content":"<bash-input>plugin-release rnd-x</bash-input>"}}
EOF
cat > "$a/hhhhhhhh-8888.jsonl" <<'EOF'
{"type":"user","timestamp":"2026-10-12T11:00:00.000Z","message":{"content":"Work on ABC-9"}}
{"type":"assistant","timestamp":"2026-10-12T11:00:01.000Z","requestId":"h1","message":{"usage":{"input_tokens":250000},"content":[{"type":"tool_use","id":"h2","name":"Bash","input":{"command":"npx bitbucketdc-cli@latest pr merge 11 --repo app"}},{"type":"tool_use","id":"h3","name":"Bash","input":{"command":"npx bitbucketdc-cli@latest pr merge 12 --repo app"}},{"type":"tool_use","id":"h4","name":"Bash","input":{"command":"cat > notes.md <<'X'\nnext: npx bitbucketdc-cli@latest pr merge 13 --repo app\nX\ngrep -n 'glab mr merge 13' notes.md"}}]}}
{"type":"user","timestamp":"2026-10-12T11:00:02.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"h2","content":"merged"},{"type":"tool_result","tool_use_id":"h4","content":""}]}}
{"type":"user","timestamp":"2026-10-12T11:00:03.000Z","permissionDecision":{"decision":"reject","source":"hook","reasonType":"hook"},"message":{"content":[{"type":"tool_result","tool_use_id":"h3","is_error":true,"content":"Background session: this compound command\nwill wait on a prompt; split it"}]}}
{"type":"api-request-blob","message":{"role":"assistant","content":[{"type":"tool_use","id":"h5","name":"Bash","input":{"command":"npx jiradc-cli@latest issue transition ABC-9 --to \"Ready for Test\""}}]}}
{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"h5","content":"ok"}]}}
EOF
# Other hosts: a gh merge with -R before the number, a glab merge, a session-status --land (a grep naming one isn't), and a gh review posted from a review session.
cat > "$a/kkkkkkkk-1111.jsonl" <<'EOF'
{"type":"user","timestamp":"2026-10-12T12:00:00.000Z","message":{"content":"Work on ABC-10"}}
{"type":"assistant","timestamp":"2026-10-12T12:00:01.000Z","message":{"content":[{"type":"tool_use","id":"k1","name":"Bash","input":{"command":"gh pr merge -R acme/app 21 --squash"}},{"type":"tool_use","id":"k2","name":"Bash","input":{"command":"glab mr merge 22"}},{"type":"tool_use","id":"k3","name":"Bash","input":{"command":"bash /x/skills/orchestrating-sessions/session-status --land \"acme/app#24\""}},{"type":"tool_use","id":"k5","name":"Bash","input":{"command":"bash /x/skills/orchestrating-sessions/session-status --land main"}},{"type":"tool_use","id":"k4","name":"Bash","input":{"command":"grep -n 'session-status --land acme/app#25' notes.md"}}]}}
{"type":"user","timestamp":"2026-10-12T12:00:02.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"k1","content":"merged"},{"type":"tool_result","tool_use_id":"k2","content":"merged"},{"type":"tool_result","tool_use_id":"k3","content":"merged"},{"type":"tool_result","tool_use_id":"k4","content":""},{"type":"tool_result","tool_use_id":"k5","content":""}]}}
EOF
cat > "$a/llllllll-2222.jsonl" <<'EOF'
{"type":"user","timestamp":"2026-10-12T12:10:00.000Z","message":{"content":"Review acme/app#23"}}
{"type":"assistant","timestamp":"2026-10-12T12:10:01.000Z","message":{"content":[{"type":"tool_use","id":"l1","name":"Bash","input":{"command":"gh pr review 23 -R acme/app --request-changes --body-file /p/r.md"}}]}}
{"type":"user","timestamp":"2026-10-12T12:10:02.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"l1","content":"ok"}]}}
EOF
uu() { for i in 0 1 2 3 4 5 6 7 8 9; do printf '{"type":"user","uuid":"u%s","message":{"content":"x"}}\n' "$i"; done; }
uu > "$a/iiiiiiii-9999.jsonl"; uu > "$a/jjjjjjjj-0000.jsonl"
# No-verdict denials by cause on stderr (a headless session's left out).
cat > "$a/vvvvvvvv-0001.jsonl" <<'EOF'
{"type":"assistant","timestamp":"2026-10-12T08:30:00.000Z","message":{"content":[{"type":"tool_use","id":"v1","name":"Bash","input":{"command":"ls"}},{"type":"tool_use","id":"v2","name":"Bash","input":{"command":"pwd"}},{"type":"tool_use","id":"v3","name":"Edit","input":{"file_path":"/p/x"}}]}}
{"type":"user","timestamp":"2026-10-12T08:30:01.000Z","permissionDecision":{"decision":"reject","source":"config","reasonType":"classifier"},"message":{"content":[{"type":"tool_result","tool_use_id":"v1","is_error":true,"content":"The server-side auto mode classifier gave no verdict for Bash: a hook changed this call's input after auto mode reviewed it"}]}}
{"type":"user","timestamp":"2026-10-12T08:30:02.000Z","permissionDecision":{"decision":"reject","source":"config","reasonType":"classifier"},"message":{"content":[{"type":"tool_result","tool_use_id":"v2","is_error":true,"content":"The server-side auto mode classifier gave no verdict for Bash: another call in this response was changed after auto mode reviewed it"}]}}
{"type":"user","timestamp":"2026-10-12T08:30:03.000Z","permissionDecision":{"decision":"reject","source":"config","reasonType":"classifier"},"message":{"content":[{"type":"tool_result","tool_use_id":"v3","is_error":true,"content":"The server-side auto mode classifier gave no verdict (the response ended before its verdict arrived), so auto mode cannot approve it"}]}}
EOF
[ "$(retro events 7 2>&1 >/dev/null)" = "noverdict hook_changed=1 sibling_changed=1 ended=1 other=0
noverdict_hook hook_changed=1 sibling_changed=1 can't tell: the transcript shows no hook's rewrite" ] ||
  fail "events: no-verdict denials by cause" "$(retro events 7 2>&1 >/dev/null)"
# The hook is named from its recorded output: h.sh rewrote v1's input (v1's own denial and its sibling v2's); same.sh gave
# the input back as it was; far.sh rewrote a call of another response. Neither of those two is named.
hk() { printf '{"type":"attachment","timestamp":"2026-10-12T08:30:00.500Z","attachment":{"type":"hook_success","hookEvent":"PreToolUse","toolUseID":"%s","command":"bash /h/%s","stdout":"{\\"hookSpecificOutput\\":{\\"updatedInput\\":{\\"command\\":\\"%s\\"}}}"}}\n' "$@"; }
v=$a/vvvvvvvv-0001.jsonl
{ sed -n 1p "$v" | sed 's/"message":{/"message":{"id":"m1",/'
  echo '{"type":"assistant","timestamp":"2026-10-12T08:30:00.000Z","message":{"id":"m2","content":[{"type":"tool_use","id":"v9","name":"Bash","input":{"command":"id"}}]}}'
  hk v1 h.sh 'rtk ls'; hk v2 same.sh pwd; hk v9 far.sh 'rtk id'; sed 1d "$v"; } > "$tmp/v"; mv "$tmp/v" "$v"
out=$(retro events 7 2>&1 >/dev/null)
[ "$out" = 'noverdict hook_changed=1 sibling_changed=1 ended=1 other=0
noverdict_hook hook_changed=1 sibling_changed=1 bash /h/h.sh' ] || fail "events: the hook that changed the input, named" "$out"
rm "$v"
out=$(retro events 7 2>/dev/null)
grep -q $'ffffffff\t2026-10-12T08:00\tdeny\tBash: rm -rf x\tconfig/mode: denied\t-p' <<<"$out" || fail "events: a -p session's deny is tagged test" "$out"
grep -q $'aaaaaaaa\t2026-10-12T10:20\tdeny\tBash: gh pr merge 7\tclassifier/x: denied\t$' <<<"$out" || fail "events: a real deny has an empty test column" "$out"
grep -q $'gggggggg\t2026-10-12T09:05\tran\tplugin-release rnd-x' <<<"$out" || fail "events: a ran row for the user's ! command" "$out"
grep -q $'hhhhhhhh\t2026-10-12T11:00\tdeny\tBash: npx bitbucketdc-cli@latest pr merge 12 --repo app\thook/hook: Background session: this compound command will wait' <<<"$out" ||
  fail "events: a deny row carries the hook's message" "$out"
out=$(retro units 7 2>&1)
grep -q $'^merge\tapp#11\thhhhhhhh\t2026-10-12T11:00' <<<"$out" || fail "units: the merge that ran" "$out"
grep -qE $'^merge\t([^\t]*#)?7\t' <<<"$out" && fail "units: a denied merge (gh) doesn't count" "$out"
grep -qE $'^merge\t([^\t]*#)?1[23]\t' <<<"$out" && fail "units: a denied merge or a heredoc mention doesn't count" "$out"
grep -q $'^done\t' <<<"$out" && fail "units: an api-request-blob's call isn't a unit" "$out"
grep -q $'^post\tapp#9\tgggggggg' <<<"$out" || fail "units: a review session's post" "$out"
grep -q $'^merge\tacme/app#21\tkkkkkkkk' <<<"$out" && grep -q $'^merge\t22\tkkkkkkkk' <<<"$out" &&
  grep -q $'^post\tacme/app#23\tllllllll' <<<"$out" || fail "units: gh -R, glab, gh pr review" "$out"
grep -q $'^merge\tacme/app#24\tkkkkkkkk' <<<"$out" && ! grep -qE 'app#25|^merge\tmain' <<<"$out" ||
  fail "units: session-status --land OWNER/REPO#N counts (quoted too), a grep naming one or a branch landing doesn't" "$out"
grep -q 'merge=4 .*post=2 per_post=2.5' <<<"$out" || fail "units: totals, per post over review sessions" "$out"
# A merge by the PR's URL keys OWNER/REPO#N; a review session (review-REPO-N-rK) whose done reply went through and that
# posted nothing counts one post for its PR; one whose done reply was refused, none; a handed-over docs review
# (docs-review-prev-1) names no PR, none. Removed again for later counts.
cat > "$a/mmmmmmm1-0001.jsonl" <<'EOF'
{"type":"user","timestamp":"2026-10-12T12:50:00.000Z","message":{"content":"Work on ABC-13"}}
{"type":"assistant","timestamp":"2026-10-12T12:50:01.000Z","message":{"content":[{"type":"tool_use","id":"m1","name":"Bash","input":{"command":"gh pr merge https://github.com/acme/app/pull/26 --rebase"}}]}}
{"type":"user","timestamp":"2026-10-12T12:50:02.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"m1","content":"merged"}]}}
EOF
for x in 2:review-app-27-r2:false 3:review-app-28-r2:true 4:docs-review-prev-1:false; do IFS=: read -r i p e <<<"$x"
  printf '%s\n' "{\"type\":\"agent-name\",\"agentName\":\"p-$p\"}" \
    '{"type":"user","timestamp":"2026-10-12T12:55:00.000Z","message":{"content":"Review the PR"}}' \
    "{\"type\":\"assistant\",\"timestamp\":\"2026-10-12T12:55:01.000Z\",\"message\":{\"content\":[{\"type\":\"tool_use\",\"id\":\"m$i\",\"name\":\"mcp__session-orchestration__reply\",\"input\":{\"text\":\"approve\",\"done\":\"report\",\"key\":\"p-$p\"}}]}}" \
    "{\"type\":\"user\",\"timestamp\":\"2026-10-12T12:55:02.000Z\",\"message\":{\"content\":[{\"type\":\"tool_result\",\"tool_use_id\":\"m$i\",\"is_error\":$e,\"content\":\"x\"}]}}" \
    > "$a/mmmmmmm$i-0001.jsonl"; done
out=$(retro units 7 2>&1); rm "$a"/mmmmmmm[1-4]-0001.jsonl
grep -q $'^merge\tacme/app#26\tmmmmmmm1' <<<"$out" || fail "units: a merge by the PR's URL" "$out"
grep -q $'^post\tapp#27\tmmmmmmm2\t2026-10-12T12:55\treply done' <<<"$out" && ! grep -qE 'app#28|mmmmmmm4' <<<"$out" ||
  fail "units: a review session's done reply counts its PR's review; a refused one, or a -prev-J name alone, doesn't" "$out"
# --merged: the adapter's `yesterday` merges of a session's key count, whoever merged; one a session ran isn't
# counted twice (app#22 was run as a bare `merge 22`); another key's, or one before the window, isn't counted; another repo's same number (lib#21 beside acme/app#21) is.
printf 'ABC-9\tIn Review\tt\n  1791804600\tapp#30 merged by Rev\n  1791804600\tapp#11 merged\n  1791804600\tapp#22 merged\n  1791804600\tlib#21 merged\n  1000\tapp#31 merged\nZZZ-1\tOpen\tt\n  1791804600\tapp#32 merged\n' > "$tmp/merged.txt"
out=$(retro units 7 --merged "$tmp/merged.txt" --keys "$tmp/keys.txt" 2>&1)
grep -qw 'ABC-9' "$tmp/keys.txt" && [ "$(wc -l < "$tmp/keys.txt")" -eq 1 ] || fail "units: --keys writes the sessions' keys on one line" "$(cat "$tmp/keys.txt")"
grep -q $'^merge\tapp#30\thost\t2026-10-12T11:30\tABC-9' <<<"$out" && grep -q $'^merge\tlib#21\thost' <<<"$out" && ! grep -qE $'^merge\tapp#(11|22|31|32)\thost' <<<"$out" &&
  grep -q 'merge=6 .* merge_ran=4 rates=[0-9a-f]*$' <<<"$out" || fail "units: --merged counts reviewer merges once" "$out"
# The hook's heredoc rule: a body is dropped only after a safe line that ends there.
# A task session whose prompt says review, answering a reviewer on its own PR (--parent-id): no review posted.
cat > "$a/pppppppp-0001.jsonl" <<'EOF'
{"type":"user","timestamp":"2026-10-12T12:20:00.000Z","message":{"content":"Work on ABC-12: answer the review comments"}}
{"type":"assistant","timestamp":"2026-10-12T12:20:01.000Z","message":{"content":[{"type":"tool_use","id":"p1","name":"Bash","input":{"command":"npx bitbucketdc-cli@latest pr comment create 30 --repo app --parent-id 5 --body ok"}}]}}
{"type":"user","timestamp":"2026-10-12T12:20:02.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"p1","content":"posted"}]}}
EOF
# A review session's post beside a --parent-id reply in one command still counts.
cat > "$a/pppppppp-0002.jsonl" <<'EOF'
{"type":"user","timestamp":"2026-10-12T12:30:00.000Z","message":{"content":"Review app#31"}}
{"type":"assistant","timestamp":"2026-10-12T12:30:01.000Z","message":{"content":[{"type":"tool_use","id":"p2","name":"Bash","input":{"command":"npx bitbucketdc-cli@latest pr comment create 31 --repo app --body top && npx bitbucketdc-cli@latest pr comment create 32 --repo app --parent-id 5 --body ok"}}]}}
{"type":"user","timestamp":"2026-10-12T12:30:02.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"p2","content":"posted"}]}}
EOF
out=$(retro units 7 2>&1); rm "$a"/pppppppp-000[12].jsonl
grep -q 'app#3[02]' <<<"$out" && fail "units: a --parent-id reply isn't a review post" "$out"
grep -q $'^post\tapp#31\tpppppppp' <<<"$out" && grep -q ' post=3 ' <<<"$out" || fail "units: post count with --parent-id replies" "$out"
# A start line's kind decides: a task named for a review feature posts nothing; a review start named plainly posts.
us=$tmp/ustate/session-orchestration; mkdir -p "$us"
printf '{"t":1791800000,"k":"start","what":"%s","model":"opus","effort":"high","sess":"%s"}\n' \
  task "$(printf %s fb-review-word | sha256_of | cut -c1-12)" review "$(printf %s scan-2 | sha256_of | cut -c1-12)" > "$us/usage.jsonl"
for x in q:fb-review-word:40 r:scan-2:41; do IFS=: read -r c n p <<<"$x"
  printf '%s\n' "{\"type\":\"agent-name\",\"agentName\":\"$n\"}" \
    '{"type":"user","timestamp":"2026-10-12T12:40:00.000Z","message":{"content":"Session task: PROJ-3"}}' \
    "{\"type\":\"assistant\",\"timestamp\":\"2026-10-12T12:40:01.000Z\",\"message\":{\"content\":[{\"type\":\"tool_use\",\"id\":\"$c\",\"name\":\"Bash\",\"input\":{\"command\":\"gh pr comment $p -R acme/app --body-file /p/c.md\"}}]}}" \
    "{\"type\":\"user\",\"timestamp\":\"2026-10-12T12:40:02.000Z\",\"message\":{\"content\":[{\"type\":\"tool_result\",\"tool_use_id\":\"$c\",\"content\":\"ok\"}]}}" \
    > "$a/${c}${c}${c}${c}${c}${c}${c}${c}-0003.jsonl"; done
out=$(XDG_STATE_HOME=$tmp/ustate retro units 7 2>&1); rm "$a"/qqqqqqqq-0003.jsonl "$a"/rrrrrrrr-0003.jsonl
grep -q $'^post\tacme/app#41\trrrrrrrr' <<<"$out" && ! grep -q 'app#40' <<<"$out" || fail "units: review sessions by their start line's kind" "$out"
python3 -I -B - "$here" <<'PY' || fail "units: heredoc_text_dropped follows the hook" ""
import sys; sys.path.insert(0, sys.argv[1]); from retro import heredoc_text_dropped as d
assert d("cat > f <<'X'\nmerge\nX\ncat f") == "cat > f <<'X'\ncat f"
for c in ("cat <<<X\nmerge\nX", "cat <<X |\nmerge\nX\nbash", "npx -p x sh <<X\nmerge\nX", "{ cat <<X\nmerge\nX\n} | bash",
          "/t/cat <<X\nmerge\nX", "cat > f <<X # c\nmerge\nX", "cat > f <<X\nmerge\nX\nrg --pre sh . f",
          "cat > .git/hooks/pre-commit <<X\nmerge\nX\ngit commit -m m", "A=1 cat <<X\nmerge\nX"):
    assert "merge" in d(c), c
from retro import first_of as f
m, r = "<command-name>/model</command-name>", "<command-name>/retro</command-name>"
assert f(f(f("", m), "Act as a coordinator"), "later") == "Act as a coordinator"   # lib.sh first_prompt's skip
assert f(m, "<bash-input>ls</bash-input>") == m and f(r, "go on") == r and f("", m) == m
assert f(m, "This session is being continued from a previous conversation") == m
PY
[ "$(retro units 7 --project nomatch 2>&1 >/dev/null)" = 'usd=0 review_usd=0.0 merge=0 done=0 post=0 merge_gemini=0 merge_host=0 merge_ran=0 rates='"$rates" ] || fail "units: --project filters" "$(retro units 7 --project nomatch 2>&1)"
out=$(retro context 7 2026-10-12T10:30 other)
grep -q $'^over\thhhhhhhh\t1\t50000\t250000' <<<"$out" || fail "context: the session over 200K" "$out"
grep -q $'^fork\tiiiiiiii\tjjjjjjjj\t10' <<<"$out" || fail "context: the fork" "$out"
grep -qE $'^all\t[0-9]+\t' <<<"$out" && grep -qE $'^since 2026-10-12T10:30\t3\t83333\t0\t1\t50000\t250000\t2$' <<<"$out" && grep -qE $'^project other\t1\t0\t0\t0\t0\t0\t1$' <<<"$out" \
  || fail "context: scopes" "$out"

printf '# T\n\n| a | b |\n|---|---|\n| `x` | **y** |\n\n- one\n  - two\n\n1. first\n   more\n2. second\n\n```\na < b\n  c\n```\n' > "$tmp/r.md"
retro html "$tmp/r.md" "$tmp/r.html"
grep -q '<title>T</title>' "$tmp/r.html" && grep -q '<meta name=generator content=retro.py>' "$tmp/r.html" \
  && grep -q '<td><code>x</code></td><td><strong>y</strong></td>' "$tmp/r.html" \
  && grep -q '<ul><li>one<ul><li>two</li></ul></li></ul>' "$tmp/r.html" \
  && grep -q '<ol><li>first more</li><li>second</li></ol>' "$tmp/r.html" \
  && grep -q '<pre><code>a &lt; b' "$tmp/r.html" || fail "html" "$(cat "$tmp/r.html")"
# a line starting with `#` that isn't a heading: once looped forever
printf 'see PRs\n#3879 and #4490\n\n#3879 alone\n' > "$tmp/h.md"
retro html "$tmp/h.md" "$tmp/h.html"
grep -q '<p>see PRs #3879 and #4490</p><p>#3879 alone</p>' "$tmp/h.html" || fail "html: # line in a paragraph" "$(cat "$tmp/h.html")"
# markup inside a code span stays literal; a quote's lines under a bullet are one box; a \| stays in its cell; a
# relative image is embedded, a relative link links; markup around a code span still matches; no javascript: link,
# no file outside the .md's folder embedded
printf 'x' > "$tmp/x.png"
printf 'run `a **b** c`\n\n- item\n  > q1\n  > q2\n\n| k | v |\n|---|---|\n| `a \\| b` | c |\n\n![shot](x.png)\n\nsee [doc](notes.md)\n\n[`r.py`](https://x/y) **`b`** [j](javascript:alert) ![h](/etc/hosts)\n' > "$tmp/m.md"
retro html "$tmp/m.md" "$tmp/m.html"
grep -qF '<p>run <code>a **b** c</code></p>' "$tmp/m.html" \
  && grep -qF '<li>item<blockquote>q1 q2</blockquote></li>' "$tmp/m.html" \
  && grep -qF '<td><code>a | b</code></td><td>c</td>' "$tmp/m.html" \
  && grep -qF '<figure><img alt="shot" src="data:image/png;base64,eA=="><figcaption>shot</figcaption></figure>' "$tmp/m.html" \
  && grep -qF '<p>see <a href="notes.md">doc</a></p>' "$tmp/m.html" \
  && grep -qF '<p><a href="https://x/y"><code>r.py</code></a> <strong><code>b</code></strong> [j](javascript:alert) <img alt="h" src="/etc/hosts"></p>' "$tmp/m.html" \
  || fail "html: code, quote, pipe, image, link" "$(cat "$tmp/m.html")"

# usage: a press in the window counts; one there since 09-01 with none is unused; a 2026-01-01 line is trimmed; a
# session-status error's --land:2345 counts with --land, and swarm's swarm/land:9 with swarm/land; an old snapshot's
# --overlap is `session overlap` now, so it keeps its first-seen date; both spellings of a command count for one row.
st=$tmp/state/session-orchestration; mkdir -p "$st/inventory"
echo '[["press","attach"],["press","compact"],["flag","--peek"],["flag","--overlap"]]' > "$st/inventory/2026-09-01.json"
printf '%s\n' '{"t":1791799200,"k":"press","what":"attach"}' '{"t":1767225600,"k":"press","what":"compact"}' 'junk' \
  '{"t":1791799200,"k":"error","what":"session-status","v":"1.0","n":2,"at":"--land"}' \
  '{"t":1791799300,"k":"error","what":"session-status","v":"1.0","n":2,"at":"--land"}' '{"t":1791799200,"k":"refuse","what":"bash","v":"1.0"}' \
  '{"t":1791799400,"k":"error","what":"session-status","v":"1.0","n":2,"at":"--land:2345"}' \
  '{"t":1791799500,"k":"error","what":"swarm","v":"1.0","n":2,"at":"swarm/land"}' '{"t":1791799600,"k":"error","what":"swarm","v":"1.0","n":2,"at":"swarm/land:9"}' > "$st/usage.jsonl"
out=$(XDG_STATE_HOME=$tmp/state retro usage)
grep -qx $'press\tattach\t1\t2026-09-01\t' <<<"$out" && grep -qx $'press\tcompact\t0\t2026-09-01\tunused' <<<"$out" \
  && grep -q $'^press\tcopy-command\t0\t'"$(date -u +%F)"$'\t$' <<<"$out" && grep -q $'^flag\tsession peek\t.*\t2026-09-01\t$' <<<"$out" \
  && grep -qx $'flag\tsession overlap\t0\t2026-09-01\tunused' <<<"$out" && grep -qx $'error\tswarm swarm/land 2\t2\t-\t' <<<"$out" \
  && grep -qx $'error\tsession-status --land 2\t3\t-\t' <<<"$out" && grep -qx $'refuse\tbash\t1\t-\t' <<<"$out" \
  && [ "$(wc -l < "$st/usage.jsonl" | tr -d ' ')" = 7 ] && [ -e "$st/inventory/$(date -u +%F).json" ] || fail "usage" "$out"
grep -q $'^tool\treply\t' <<<"$out" && grep -q $'^tool\tphone_answers\t' <<<"$out" || fail "usage: the TOOLS array's tools" "$(grep '^tool' <<<"$out")"
# --project ROOT: a row per skill of ROOT's .claude/skills, loaded by the Skill tool or its slash command
ps=$tmp/ps; pd=$home/.claude/projects/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$ps")
for s in used typed idle; do mkdir -p "$ps/.claude/skills/$s"; touch "$ps/.claude/skills/$s/SKILL.md"; done; mkdir -p "$pd"
printf '%s\n' "{\"type\":\"user\",\"cwd\":\"$ps\",\"timestamp\":\"2026-10-12T08:00:00.000Z\",\"message\":{\"content\":\"<command-name>/typed</command-name>\"}}" \
  '{"type":"assistant","timestamp":"2026-10-12T08:00:01.000Z","message":{"content":[{"type":"tool_use","id":"k1","name":"Skill","input":{"skill":"used"}},{"type":"tool_use","id":"k2","name":"Skill","input":{"skill":"x:idle"}}]}}' > "$pd/ps000001-0001.jsonl"
out=$(XDG_STATE_HOME=$tmp/state retro usage --project "$ps")
[ "$(grep '^project-skill' <<<"$out" | cut -f2,3 | tr '\t\n' ' ;')" = 'idle 0;typed 1;used 1;' ] || fail "usage: the project's own skills" "$out"
XDG_STATE_HOME=$tmp/state retro usage >/dev/null   # a plugin-scope run the same day keeps them in today's snapshot
grep -q '"project-skill", "idle"' "$st/inventory/$(date -u +%F).json" || fail "usage: today's snapshot keeps project skills" "$(cat "$st/inventory/$(date -u +%F).json")"
rm -r "$pd"
# every config() key line, not only the tracker one
grep -q $'^config\ttracker\t' <<<"$out" && grep -q $'^config\tplan.max_parallel\t' <<<"$out" && grep -q $'^config\thandoff.at.chunk\t' <<<"$out" ||
  fail "usage: config keys" "$(grep '^config' <<<"$out")"

# chunks and trial: chunk PROJ-1/1 in two sessions, the first compacted before it handed off (growth 20K, then 10K
# after the compaction; the jump across it doesn't count, nor its summary as a step-in), with a /plug:code-review run
# whose subagent's ReportFindings call has 2 findings, a human message, a `!` command and a merge; its successor
# joins through Supersedes: (+5K). PROJ-2 is the off arm, one $5 session with a merge. Usage log: this chunk's line
# (14:10) and an older build chunk for the ratio.
cat > "$a/abcdef01-1111.jsonl" <<'EOF'
{"type":"user","timestamp":"2026-10-12T13:00:00.000Z","message":{"content":"Session task: PROJ-1\nChunk: PROJ-1/1\nRead the brief."}}
{"type":"assistant","timestamp":"2026-10-12T13:00:01.000Z","requestId":"m1","message":{"model":"claude-opus-5","usage":{"input_tokens":10000},"content":[{"type":"tool_use","id":"m9","name":"Bash","input":{"command":"gh pr merge 31"}}]}}
{"type":"user","timestamp":"2026-10-12T13:00:02.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"m9","content":"merged"}]}}
{"type":"assistant","timestamp":"2026-10-12T13:01:00.000Z","requestId":"m2","message":{"model":"claude-opus-5","usage":{"input_tokens":10,"cache_read_input_tokens":20000,"cache_creation_input_tokens":9990}}}
{"type":"user","timestamp":"2026-10-12T13:02:00.000Z","message":{"content":"<command-name>/plug:code-review</command-name>"}}
{"type":"user","timestamp":"2026-10-12T13:03:00.000Z","message":{"content":"also fix the tests"}}
{"type":"user","timestamp":"2026-10-12T13:04:00.000Z","message":{"content":"<bash-input>git status</bash-input>"}}
{"type":"system","subtype":"compact_boundary","timestamp":"2026-10-12T13:10:00.000Z"}
{"type":"user","isCompactSummary":true,"timestamp":"2026-10-12T13:10:01.000Z","message":{"content":"This session is being continued from a previous conversation."}}
{"type":"assistant","timestamp":"2026-10-12T13:11:00.000Z","requestId":"m3","message":{"model":"claude-opus-5","usage":{"input_tokens":50000}}}
{"type":"assistant","timestamp":"2026-10-12T13:12:00.000Z","requestId":"m4","message":{"model":"claude-opus-5","usage":{"input_tokens":60000}}}
EOF
mkdir -p "$a/abcdef01-1111/subagents"
cat > "$a/abcdef01-1111/subagents/agent-r.jsonl" <<'EOF'
{"type":"assistant","timestamp":"2026-10-12T13:05:00.000Z","message":{"content":[{"type":"tool_use","id":"m8","name":"ReportFindings","input":{"findings":[{"file":"a"},{"file":"b"}]}}]}}
EOF
# A fork review that returns its finding as a JSON block in its last message.
cat > "$a/abcdef01-1111/subagents/agent-s.jsonl" <<'EOF'
{"type":"assistant","timestamp":"2026-10-12T13:06:00.000Z","message":{"content":[{"type":"text","text":"One finding.\n\n```json\n[{\"file\":\"c\",\"failure_scenario\":\"x\"}]\n```"}]}}
EOF
cat > "$a/nnnnnnnn-2222.jsonl" <<'EOF'
{"type":"agent-name","agentName":"retro-cont"}
{"type":"user","timestamp":"2026-10-12T13:30:00.000Z","message":{"content":"Work on PROJ-1: continue. Supersedes: abcdef01 (transcript x)"}}
{"type":"assistant","timestamp":"2026-10-12T13:30:01.000Z","requestId":"n1","message":{"model":"claude-opus-5","usage":{"input_tokens":20000}}}
{"type":"assistant","timestamp":"2026-10-12T14:00:00.000Z","requestId":"n2","message":{"model":"claude-opus-5","usage":{"input_tokens":25000}}}
EOF
cat > "$a/oooooooo-3333.jsonl" <<'EOF'
{"type":"user","timestamp":"2026-10-12T15:00:00.000Z","message":{"content":"Session task: PROJ-2\nDo it."}}
{"type":"assistant","timestamp":"2026-10-12T15:00:01.000Z","requestId":"o1","message":{"model":"claude-opus-5","usage":{"input_tokens":1000000},"content":[{"type":"tool_use","id":"o9","name":"Bash","input":{"command":"gh pr merge 41"}}]}}
{"type":"user","timestamp":"2026-10-12T15:00:02.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"o9","content":"merged"}]}}
EOF
printf '%s\n' '{"t":1791814200,"k":"chunk","what":"build","model":"opus","effort":"medium","est":50,"act":35}' \
  '{"t":1791795600,"k":"chunk","what":"build","model":"opus","effort":"medium","est":20,"act":20}' >> "$st/usage.jsonl"
out=$(XDG_STATE_HOME=$tmp/state retro chunks 7)
[ "$(grep -v '^key' <<<"$out")" = $'PROJ-1\t1\tbuild/opus/medium\t50\t35\t60000\t20000\t0\t0.93\t6\t1\tafter\t60\nrates\t'"$rates"$'\nratio\tbuild\t0.85\tn=2' ] \
  || fail "chunks: two sessions summed, the log line matched, handoff after a compaction, ratio" "$out"
out=$(retro chunks 7 --session nnnnnnnn)
grep -q $'^-\tnnnnnnnn\t?/opus/?\t?\t35\t60000\t' <<<"$out" || fail "chunks --session: summed over its Supersedes: chain, no log" "$out"
# A name prefix; the predecessor, renamed NAME-prev-1 beside NAME, is counted once, in its successor's chain.
cp "$a/abcdef01-1111.jsonl" "$tmp/abcdef01.bak"; echo '{"type":"agent-name","agentName":"retro-cont-prev-1"}' >> "$a/abcdef01-1111.jsonl"
out=$(retro chunks 7 --session retro-); mv "$tmp/abcdef01.bak" "$a/abcdef01-1111.jsonl"
grep -q $'^-\tnnnnnnnn\t?/opus/?\t?\t35\t60000\t' <<<"$out" && [ "$(grep -vc -e '^key' -e '^rat[ei][so]' <<<"$out")" = 1 ] || fail "chunks --session: a name prefix" "$out"
out=$(retro trial 7)
# The off arm also has the `Work on ABC-n` sessions above (ABC-1, ABC-9 with merge 11; kkkkkkkk has no requests).
for m in $'tasks\t1\t3' $'units\t1\t2' $'usd_per_unit_median\t0.93\t3.12' $'usd_per_unit_total\t0.93\t' $'compacts_per_session\t0.5\t' \
  $'handoffs_after\t1\t0' $'findings_per_unit\t3.0\t0.0' $'reviews_per_unit\t1.0\t0.0' $'stepins_per_unit\t2.0\t'; do
  grep -q "^$m" <<<"$out" || fail "trial: $m" "$out"
done

# chunks joins a log line by the t the session's own `--plan --done` printed: PROJ-3/1 (growth 10K) printed A, PROJ-3/2
# (30K, starting inside c1's time window) printed B and quoted A in another tool result. By time and closest act,
# c1 would take B (act 10).
cat > "$a/pppppppp-1111.jsonl" <<'EOF'
{"type":"user","timestamp":"2026-10-12T16:00:00.000Z","message":{"content":"Session task: PROJ-3\nChunk: PROJ-3/1\nGo."}}
{"type":"assistant","timestamp":"2026-10-12T16:00:01.000Z","requestId":"p1","message":{"model":"claude-opus-5","usage":{"input_tokens":10000}}}
{"type":"assistant","timestamp":"2026-10-12T16:10:00.000Z","requestId":"p2","message":{"model":"claude-opus-5","usage":{"input_tokens":20000},"content":[{"type":"tool_use","id":"pd","name":"Bash","input":{"command":"session-status --plan R/PROJ-3.md --done 1"}}]}}
{"type":"user","timestamp":"2026-10-12T16:10:01.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"pd","content":"{\"t\":1791821400,\"k\":\"chunk\",\"what\":\"scan\",\"model\":\"opus\",\"effort\":\"low\",\"est\":11,\"act\":30}"}]}}
EOF
cat > "$a/qqqqqqqq-1111.jsonl" <<'EOF'
{"type":"user","timestamp":"2026-10-12T16:20:00.000Z","message":{"content":"Session task: PROJ-3\nChunk: PROJ-3/2\nGo."}}
{"type":"assistant","timestamp":"2026-10-12T16:20:01.000Z","requestId":"q1","message":{"model":"claude-opus-5","usage":{"input_tokens":10000},"content":[{"type":"tool_use","id":"qc","name":"Bash","input":{"command":"cat R/PROJ-3-build.md"}}]}}
{"type":"user","timestamp":"2026-10-12T16:20:02.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"qc","content":"{\"t\":1791821400,\"k\":\"chunk\",\"what\":\"scan\"}"}]}}
{"type":"assistant","timestamp":"2026-10-12T16:30:00.000Z","requestId":"q2","message":{"model":"claude-opus-5","usage":{"input_tokens":40000},"content":[{"type":"tool_use","id":"qd","name":"Bash","input":{"command":"session-status --plan R/PROJ-3.md --done 2"}}]}}
{"type":"user","timestamp":"2026-10-12T16:30:01.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"qd","content":[{"type":"text","text":"{\"t\":1791822600,\"k\":\"chunk\",\"what\":\"scan\",\"model\":\"opus\",\"effort\":\"low\",\"est\":22,\"act\":10}"}]}]}}
EOF
printf '%s\n' '{"t":1791821400,"k":"chunk","what":"scan","model":"opus","effort":"low","est":11,"act":30}' \
  '{"t":1791822600,"k":"chunk","what":"scan","model":"opus","effort":"low","est":22,"act":10}' >> "$st/usage.jsonl"
out=$(XDG_STATE_HOME=$tmp/state retro chunks 7)
grep -q $'^PROJ-3\t1\tscan/opus/low\t11\t10\t' <<<"$out" && grep -q $'^PROJ-3\t2\tscan/opus/low\t22\t30\t' <<<"$out" ||
  fail "chunks: each log line on the chunk whose --done printed it" "$out"
echo '{"t":1791822700,"k":"escalate","what":"chunk","model":"opus","effort":"high","sess":"abcdefabcdef"}' >> "$st/usage.jsonl"
[ "$(XDG_STATE_HOME=$tmp/state retro chunks 7 | tail -1)" = $'escalations\t1' ] || fail "chunks: escalations line" "$(XDG_STATE_HOME=$tmp/state retro chunks 7 | tail -2)"

# kinds: start lines joined by sha256(name)[:12]. kind-worker (17:00, build) ran in dddddd01 (a nudge, a done reply
# the gate refused) and its successor dddddd02 (done at 17:30); dddddd00, an older session of that name, isn't it.
# kind-scan ran on haiku: $1 for 1M input where opus would be $5. A start without sess stays unjoined.
h() { printf %s "$1" | sha256_of | cut -c1-12; }
cat > "$a/dddddd00-1111.jsonl" <<'EOF'
{"type":"agent-name","agentName":"kind-worker"}
{"type":"user","timestamp":"2026-10-12T16:00:00.000Z","message":{"content":"Work on kind-worker: old"}}
{"type":"assistant","timestamp":"2026-10-12T16:00:01.000Z","requestId":"d0","message":{"model":"claude-opus-5","usage":{"input_tokens":1000000}}}
EOF
cat > "$a/dddddd01-1111.jsonl" <<'EOF'
{"type":"agent-name","agentName":"kind-worker"}
{"type":"user","timestamp":"2026-10-12T17:00:30.000Z","message":{"content":"Work on kind-worker: go"}}
{"type":"assistant","timestamp":"2026-10-12T17:00:31.000Z","requestId":"d1","message":{"model":"claude-opus-5","usage":{"input_tokens":1000000},"content":[{"type":"tool_use","id":"dr","name":"mcp__session-orchestration__reply","input":{"text":"done","done":"pr"}}]}}
{"type":"user","timestamp":"2026-10-12T17:01:00.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"dr","is_error":true,"content":"<tool_use_error>reply: not sent, done pr doesn't hold yet: no PR</tool_use_error>"}]}}
{"type":"user","timestamp":"2026-10-12T17:05:00.000Z","message":{"content":"<cross-session-message from=\"x\">status?</cross-session-message>"}}
{"type":"agent-name","agentName":"kind-worker-prev-1"}
EOF
cat > "$a/dddddd02-1111.jsonl" <<'EOF'
{"type":"agent-name","agentName":"kind-worker"}
{"type":"user","timestamp":"2026-10-12T17:10:00.000Z","message":{"content":"Work on kind-worker: continue. Supersedes: dddddd01 (transcript x)"}}
{"type":"assistant","timestamp":"2026-10-12T17:29:00.000Z","requestId":"d2","message":{"model":"claude-opus-5","usage":{"input_tokens":1000000},"content":[{"type":"tool_use","id":"ds","name":"mcp__session-orchestration__reply","input":{"text":"done","done":"pr"}}]}}
{"type":"user","timestamp":"2026-10-12T17:30:00.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"ds","content":"Sent to c."}]}}
EOF
cat > "$a/dddddd03-1111.jsonl" <<'EOF'
{"type":"custom-title","customTitle":"kind-scan"}
{"type":"user","timestamp":"2026-10-12T17:00:10.000Z","message":{"content":"Work on kind-scan: look"}}
{"type":"assistant","timestamp":"2026-10-12T17:00:11.000Z","requestId":"d3","message":{"model":"claude-haiku-4-5","usage":{"input_tokens":1000000}}}
EOF
printf '%s\n' "{\"t\":1791824400,\"k\":\"start\",\"what\":\"build\",\"model\":\"opus\",\"effort\":\"medium\",\"sess\":\"$(h kind-worker)\"}" \
  "{\"t\":1791824400,\"k\":\"start\",\"what\":\"scan\",\"model\":\"haiku\",\"effort\":\"low\",\"sess\":\"$(h kind-scan)\"}" \
  '{"t":1791824400,"k":"start","what":"build","model":"opus","effort":"medium"}' \
  "{\"t\":1791825000,\"k\":\"escalate\",\"what\":\"task\",\"model\":\"opus\",\"effort\":\"high\",\"sess\":\"$(h kind-worker)\"}" \
  "{\"t\":1791820000,\"k\":\"escalate\",\"what\":\"task\",\"model\":\"opus\",\"effort\":\"high\",\"sess\":\"$(h kind-worker)\"}" >> "$st/usage.jsonl"
out=$(XDG_STATE_HOME=$tmp/state retro kinds 7)
[ "$(grep -v '^kind' <<<"$out")" = $'build\topus\tmedium\t2\t1\t10.0\t10.0\t1.00\t1\t1\t30\t1\t0\t0.0\t-\t-\t'"$rates"$'\nscan\thaiku\tlow\t1\t1\t1.0\t1.0\t0.00\t0\t0\t-\t0\t0\t0.0\t-\t-\t'"$rates" ] ||
  fail "kinds: join by hashed name and Supersedes:, haiku rates, done, handovers, nudges, minutes, escalations after the start" "$out"
# --project: a start joined only to another project's sessions is left out (kind-far, in -y-proj); one joined to none
# (the sess-less build start) stays, unjoined.
mkdir -p "$home/.claude/projects/-y-proj"
printf '%s\n' '{"type":"custom-title","customTitle":"kind-far"}' \
  '{"type":"user","timestamp":"2026-10-12T17:00:10.000Z","message":{"content":"Work on kind-far: go"}}' \
  '{"type":"assistant","timestamp":"2026-10-12T17:00:11.000Z","requestId":"df","message":{"model":"claude-opus-5","usage":{"input_tokens":1000}}}' \
  > "$home/.claude/projects/-y-proj/dddddd09-1111.jsonl"
echo "{\"t\":1791824400,\"k\":\"start\",\"what\":\"far\",\"model\":\"opus\",\"effort\":\"low\",\"sess\":\"$(h kind-far)\"}" >> "$st/usage.jsonl"
out=$(XDG_STATE_HOME=$tmp/state retro kinds 7 --project x-proj)
grep -q $'^build\topus\tmedium\t2\t1\t10.0\t' <<<"$out" && grep -q $'^scan\thaiku\tlow\t1\t1\t' <<<"$out" && ! grep -q '^far' <<<"$out" ||
  fail "kinds --project: another project's starts left out, an unjoined one kept" "$out"
out=$(XDG_STATE_HOME=$tmp/state retro kinds 7 --project y-proj)
[ "$(grep -v '^kind' <<<"$out" | cut -f1-5)" = $'build\topus\tmedium\t1\t0\nfar\topus\tlow\t1\t1' ] ||
  fail "kinds --project: the other project's own start, and the unjoined one" "$out"
rm -rf "$home/.claude/projects/-y-proj"
out=$(RATES=1,1,1,1 XDG_STATE_HOME=$tmp/state retro kinds 7)
grep -q $'^build\topus\tmedium\t2\t1\t2.0\t' <<<"$out" || fail "kinds: RATES prices every model alike" "$out"
# kind-scan started again at 18:00 (review) in dddddd04, on claude-opus-4-1 ($15 for 1M input) with 1M 5-minute cache
# writes ($6.25 at 1.25x input), once more with the split and no total ($6.25), and a split over a zero total ($0),
# then claude-opus-5-5 at its own rates (1M each of input, cache read, output, 1h cache write: 4+0.2+20+8 = $32.2;
# opus 5's would be $40.5): the 17:00 start keeps only dddddd03, the 18:00 one gets dddddd04.
cat > "$a/dddddd04-1111.jsonl" <<'EOF'
{"type":"custom-title","customTitle":"kind-scan"}
{"type":"user","timestamp":"2026-10-12T18:00:10.000Z","message":{"content":"Work on kind-scan: again"}}
{"type":"assistant","timestamp":"2026-10-12T18:00:11.000Z","requestId":"d4","message":{"model":"claude-opus-4-1-20250805","usage":{"input_tokens":1000000}}}
{"type":"assistant","timestamp":"2026-10-12T18:00:12.000Z","requestId":"d5","message":{"model":"claude-opus-4-5-20251101","usage":{"cache_creation_input_tokens":1000000,"cache_creation":{"ephemeral_5m_input_tokens":1000000}}}}
{"type":"assistant","timestamp":"2026-10-12T18:00:12.500Z","requestId":"d5y","message":{"model":"claude-opus-4-5-20251101","usage":{"cache_creation":{"ephemeral_5m_input_tokens":1000000}}}}
{"type":"assistant","timestamp":"2026-10-12T18:00:13.000Z","requestId":"d5z","message":{"model":"claude-opus-4-5-20251101","usage":{"input_tokens":0,"output_tokens":0,"cache_read_input_tokens":0,"cache_creation_input_tokens":0,"cache_creation":{"ephemeral_5m_input_tokens":1000000}}}}
{"type":"assistant","timestamp":"2026-10-12T18:00:14.000Z","requestId":"d5w","message":{"model":"claude-opus-5-5","usage":{"input_tokens":1000000,"cache_read_input_tokens":1000000,"output_tokens":1000000,"cache_creation_input_tokens":1000000,"cache_creation":{"ephemeral_1h_input_tokens":1000000}}}}
EOF
echo "{\"t\":1791828000,\"k\":\"start\",\"what\":\"review\",\"model\":\"opus\",\"effort\":\"xhigh\",\"sess\":\"$(h kind-scan)\",\"size\":\"L\"}" >> "$st/usage.jsonl"
out=$(XDG_STATE_HOME=$tmp/state retro kinds 7)
grep -q $'^scan\thaiku\tlow\t1\t1\t1.0\t' <<<"$out" && grep -q $'^review:L\topus\txhigh\t1\t1\t59.7\t' <<<"$out" ||
  fail "kinds: a reused name joins the later start only; older opus and 5-minute cache-write rates; a split with no total is the total, over a zero total nothing" "$out"
# kind-adv started with a fable advisor (plan.advisor.build): its own request is 1M opus input ($5) plus one advisor
# call of 1M fable input ($8, left out of the request's totals); a subagent's call, logged twice, is 1M sonnet 5.5 ($2).
cat > "$a/dddddd05-1111.jsonl" <<'EOF'
{"type":"custom-title","customTitle":"kind-adv"}
{"type":"user","timestamp":"2026-10-12T17:00:10.000Z","message":{"content":"Work on kind-adv: go"}}
{"type":"assistant","timestamp":"2026-10-12T17:00:11.000Z","requestId":"d6","message":{"model":"claude-opus-5","usage":{"input_tokens":1000000,"iterations":[{"type":"message","input_tokens":1000000},{"type":"advisor_message","model":"claude-fable-5-2","input_tokens":1000000}]}}}
EOF
mkdir -p "$a/dddddd05-1111/subagents"
for i in 1 2; do echo '{"type":"assistant","timestamp":"2026-10-12T17:01:00.000Z","message":{"id":"m7","model":"claude-haiku-5-5","usage":{"iterations":[{"type":"advisor_message","model":"claude-sonnet-5-5","input_tokens":1000000}]}}}'; done > "$a/dddddd05-1111/subagents/agent-x.jsonl"
echo "{\"t\":1791824400,\"k\":\"start\",\"what\":\"build\",\"model\":\"opus\",\"effort\":\"medium\",\"sess\":\"$(h kind-adv)\",\"advisor\":\"fable\"}" >> "$st/usage.jsonl"
out=$(XDG_STATE_HOME=$tmp/state retro kinds 7)
grep -q $'^build+fable\topus\tmedium\t1\t1\t13.0\t13.0\t0.00\t0\t0\t-\t0\t2\t10.0\t-\t-\t[0-9a-f]*$' <<<"$out" && grep -q $'^build\topus\tmedium\t2\t1\t10.0\t' <<<"$out" ||
  fail "kinds: an advisor start is its own arm; fable and sonnet 5.5 rates; advisor calls and cost, subagents' once each" "$out"
# A split retro's section session replies nothing: it is done when its group's status file says done. Removed again.
mkdir -p "$tmp/sr/sections"; echo done > "$tmp/sr/sections/g1.status"
printf '%s\n' '{"type":"custom-title","customTitle":"kind-sec"}' \
  "{\"type\":\"user\",\"timestamp\":\"2026-10-12T17:00:10.000Z\",\"message\":{\"content\":\"Session task: retro run, scope plugin, section group g1, run $tmp/sr. Use the plan.\"}}" \
  '{"type":"assistant","timestamp":"2026-10-12T17:20:00.000Z","requestId":"d8","message":{"model":"claude-sonnet-5-5","usage":{"input_tokens":1000}}}' > "$a/dddddd06-1111.jsonl"
echo "{\"t\":1791824400,\"k\":\"start\",\"what\":\"retro\",\"model\":\"sonnet\",\"effort\":\"high\",\"sess\":\"$(h kind-sec)\"}" >> "$st/usage.jsonl"
out=$(XDG_STATE_HOME=$tmp/state retro kinds 7); rm "$a/dddddd06-1111.jsonl"
grep -q $'^retro\tsonnet\thigh\t1\t1\t[^\t]*\t[^\t]*\t1.00\t' <<<"$out" || fail "kinds: a section session is done by its group's status file" "$out"
# agy runs and model-pool picks: a gemini start joins agy/NAME.meta, .end, report and transcript (done_share from
# `· merged`/`· done`, minutes from meta at to .end at, nudges from peer sends, usd `-`, pool_pct from u1 - u0);
# overlapping runs on the same pool show `~`; alt > 0 counts in fallback, single-value starts stay `-`.
agy=$home/.cache/session-status/agy rep=$tmp/agy-rep; mkdir -p "$agy" "$rep"
echo 'gem-clean · branch gem-clean · merged' > "$rep/gem-clean.md"
printf '{"name":"gem-clean","kind":"build","model":"gemini-4-neon","effort":"high","root":"/x/proj","report":"%s/gem-clean.md","at":1791824410,"u0":4}\n' "$rep" > "$agy/gem-clean.meta"
echo '{"status":"SUCCESS","rc":0,"at":1791825610,"u1":7}' > "$agy/gem-clean.end"
printf '%s\n' '{"type":"user","message":{"content":"brief"}}' '{"type":"agent-name","agentName":"gem-clean"}' \
  '{"type":"user","origin":{"kind":"peer","from":"uds:agy-run","name":"coord","body":"go"},"message":{"content":"go"}}' \
  '{"type":"user","origin":{"kind":"peer","from":"uds:agy-run","name":"coord","body":"yes"},"message":{"content":"yes"}}' > "$agy/gem-clean.transcript.jsonl"
echo 'gem-ov1 · branch gem-ov1 · done' > "$rep/gem-ov1.md"
echo 'gem-ov2 · branch gem-ov2 · blocked' > "$rep/gem-ov2.md"
# a GPT run on agy, over gem-clean's time: the agy-claude pool's, so gem-clean stays un-overlapped (3, not ~)
printf '{"name":"gpt-side","kind":"build","model":"agy-gpt-6","effort":"high","root":"/x/proj","report":"","at":1791824500,"u0":1}\n' > "$agy/gpt-side.meta"
echo '{"status":"SUCCESS","rc":0,"at":1791825000,"u1":2}' > "$agy/gpt-side.end"
printf '{"name":"gem-ov1","kind":"scan","model":"gemini-4-hydrogen","effort":"low","root":"/x/proj","report":"%s/gem-ov1.md","at":1791828010,"u0":10}\n' "$rep" > "$agy/gem-ov1.meta"
echo '{"status":"SUCCESS","rc":0,"at":1791829210,"u1":16}' > "$agy/gem-ov1.end"
printf '{"name":"gem-ov2","kind":"scan","model":"gemini-4-hydrogen","effort":"low","root":"/x/proj","report":"%s/gem-ov2.md","at":1791828610,"u0":12}\n' "$rep" > "$agy/gem-ov2.meta"
echo '{"status":"SUCCESS","rc":0,"at":1791829810,"u1":18}' > "$agy/gem-ov2.end"
printf '%s\n' "{\"t\":1791824400,\"k\":\"start\",\"what\":\"build\",\"model\":\"gemini-4-neon\",\"effort\":\"high\",\"sess\":\"$(h gem-clean)\",\"alt\":0,\"pick\":\"order\"}" \
  "{\"t\":1791828000,\"k\":\"start\",\"what\":\"scan\",\"model\":\"gemini-4-hydrogen\",\"effort\":\"low\",\"sess\":\"$(h gem-ov1)\",\"alt\":1,\"pick\":\"headroom\"}" \
  "{\"t\":1791828600,\"k\":\"start\",\"what\":\"scan\",\"model\":\"gemini-4-hydrogen\",\"effort\":\"low\",\"sess\":\"$(h gem-ov2)\",\"alt\":0,\"pick\":\"headroom\"}" \
  '{"t":1791828700,"k":"start","what":"mechanical","model":"sonnet","effort":"medium","alt":1,"pick":"order"}' >> "$st/usage.jsonl"
out=$(XDG_STATE_HOME=$tmp/state retro kinds 7)
grep -q $'^build\tgemini-4-neon\thigh\t1\t1\t-\t-\t1.00\t0\t2\t20\t0\t-\t-\t0\t3\t[0-9a-f]*$' <<<"$out" &&
  grep -q $'^scan\tgemini-4-hydrogen\tlow\t2\t2\t-\t-\t0.50\t0\t0\t20\t0\t-\t-\t1\t~\t[0-9a-f]*$' <<<"$out" &&
  grep -q $'^mechanical\tsonnet\tmedium\t1\t0\t0\t-\t-\t0\t0\t-\t0\t-\t0.0\t1\t-\t[0-9a-f]*$' <<<"$out" ||
  fail "kinds: agy join, pool_pct, overlap ~, fallback count vs single-value -" "$out"
out=$(XDG_STATE_HOME=$tmp/state retro kinds 7 --project y-proj)
! grep -q 'gemini-4-neon' <<<"$out" || fail "kinds --project: another project's agy start left out" "$out"
# kinds with no usage log, or one that starts after the window: unmeasured (exit 2, why on stderr), not empty rows.
rc=0; out=$(XDG_STATE_HOME=$tmp/nostate retro kinds 7 2>&1) || rc=$?
[ "$rc" = 2 ] && [ "$out" = "unmeasured: no usage log (telemetry off, or nothing logged yet)" ] || fail "kinds, no log: rc $rc" "$out"
rc=0; out=$(TZ=UTC HOME=$home CLAUDE_CONFIG_DIR=$home/.claude-work XDG_STATE_HOME=$tmp/state python3 -I "$here/retro.py" --until 2026-09-01T00:00:00 kinds 7 2>&1) || rc=$?
[ "$rc" = 2 ] && [[ $out == "unmeasured: the usage log starts 2026-"*", after the window's end" ]] || fail "kinds, log after the window: rc $rc" "$out"
# marks, in their own project: e1e1e1e1 on fable grows 10K, 20K, 60K (median 20K, mean 30K), is told to hand off (a
# tool result quoting the hard stop isn't the hook) and runs --handover --self; its successor e2e2e2e2 (dated and [1m]
# ids: one model) starts at 40K (B), edits, is at 90K on the next request (R 50K) and is told to stop. g: median 22.5K,
# mean 27.5K; r = 16/0.2 = 80, so the mark is 90000 + sqrt(50000^2 + 2*50000*(40000 + 27500*80)) = 565920. USD: 720K
# input at $8. The coordinator e3e3e3e3 is left out.
m=$home/.claude/projects/-x-marks; mkdir -p "$m"
cat > "$m/e1e1e1e1-1111.jsonl" <<'EOF'
{"type":"user","timestamp":"2026-10-12T10:00:00.000Z","message":{"content":"Work on mk-1: go"}}
{"type":"assistant","timestamp":"2026-10-12T10:00:01.000Z","requestId":"e1","message":{"model":"claude-fable-5-2","usage":{"input_tokens":100000}}}
{"type":"assistant","timestamp":"2026-10-12T10:00:02.000Z","requestId":"e2","message":{"model":"claude-fable-5-2","usage":{"input_tokens":110000}}}
{"type":"assistant","timestamp":"2026-10-12T10:00:03.000Z","requestId":"e3","message":{"model":"claude-fable-5-2","usage":{"input_tokens":130000},"content":[{"type":"tool_use","id":"eq","name":"Bash","input":{"command":"cat log"}}]}}
{"type":"user","timestamp":"2026-10-12T10:00:04.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"eq","content":"Context is at 300K, past the hard stop"}]}}
{"type":"attachment","timestamp":"2026-10-12T10:00:04.500Z","attachment":{"type":"hook_additional_context","hookEvent":"PostToolUse","content":["Context is at 230K: hand off. Reach your stop point."]}}
{"type":"assistant","timestamp":"2026-10-12T10:00:05.000Z","requestId":"e4","message":{"model":"claude-fable-5-2","usage":{"input_tokens":190000},"content":[{"type":"tool_use","id":"eh","name":"Bash","input":{"command":"session-status --handover --self"}}]}}
EOF
cat > "$m/e2e2e2e2-1111.jsonl" <<'EOF'
{"type":"user","timestamp":"2026-10-12T11:00:00.000Z","message":{"content":"Work on mk-1: continue. Supersedes: e1e1e1e1 (transcript x)"}}
{"type":"assistant","timestamp":"2026-10-12T11:00:01.000Z","requestId":"f1","message":{"model":"claude-fable-5-2[1m]","usage":{"input_tokens":40000}}}
{"type":"assistant","timestamp":"2026-10-12T11:00:02.000Z","requestId":"f2","message":{"model":"claude-fable-5-2-20261201","usage":{"input_tokens":60000},"content":[{"type":"tool_use","id":"fe","name":"Edit","input":{}}]}}
{"type":"assistant","timestamp":"2026-10-12T11:00:03.000Z","requestId":"f3","message":{"model":"claude-fable-5-2","usage":{"input_tokens":90000}}}
{"type":"attachment","timestamp":"2026-10-12T11:00:04.000Z","attachment":{"type":"hook_additional_context","hookEvent":"PostToolUse","content":["Context is at 300K, past the hard stop. Stop now."]}}
EOF
cat > "$m/e3e3e3e3-1111.jsonl" <<'EOF'
{"type":"user","timestamp":"2026-10-12T12:00:00.000Z","message":{"content":"Act as a coordinator. go"}}
{"type":"assistant","timestamp":"2026-10-12T12:00:01.000Z","requestId":"g1","message":{"model":"claude-fable-5-2","usage":{"input_tokens":50000}}}
EOF
# An Opus successor that compacted before its first edit: no re-read (it would be 35000 - 150000 < 0), no mark.
cat > "$m/e4e4e4e4-1111.jsonl" <<'EOF'
{"type":"user","timestamp":"2026-10-12T13:00:00.000Z","message":{"content":"Work on mk-1: continue. Supersedes: e1e1e1e1 (transcript x)"}}
{"type":"assistant","timestamp":"2026-10-12T13:00:01.000Z","requestId":"k1","message":{"model":"claude-opus-5-5","usage":{"input_tokens":150000}}}
{"type":"system","subtype":"compact_boundary","timestamp":"2026-10-12T13:00:02.000Z"}
{"type":"assistant","timestamp":"2026-10-12T13:00:03.000Z","requestId":"k2","message":{"model":"claude-opus-5-5","usage":{"input_tokens":30000},"content":[{"type":"tool_use","id":"ke","name":"Edit","input":{}}]}}
{"type":"assistant","timestamp":"2026-10-12T13:00:04.000Z","requestId":"k3","message":{"model":"claude-opus-5-5","usage":{"input_tokens":35000}}}
EOF
out=$(retro marks 7 --project x-marks); rm -rf "$m"
[ "$(sed -n 2p <<<"$out")" = $'claude-fable-5-2\t2\t5.76\t140000\t190000\t2\t1\t22500\t27500\t1\t40000\t50000\t565920\t'"$rates" ] ||
  fail "marks: model ids joined, hook hits only, growth, a self-handover's successor's B and R, the mark at fable's rates" "$out"
grep -q $'^claude-opus-5-5\t1\t.*\t1\t150000\t-\t-\t[0-9a-f]*$' <<<"$out" || fail "marks: a successor compacted before its edit" "$out"

# handoff: a coordinated root with one open entry (reworded once) and one resolved twice (recurring), whose history
# one session read
hr=$tmp/hroot; mkdir -p "$hr/.claude" "$hr/n/p" "$hr/n/p-archive" "$home/.claude/projects/-x-hroot"
echo '{"pending": {"file": "n/p.md"}}' > "$hr/.claude/coordination.local.json"
printf '# OPEN-1: history\n\n- 2026-10-10 09:00 (aaaaaaaa) 2026-10-10 OPEN-1: decide A or B\n- 2026-10-11 09:00 (aaaaaaaa) 2026-10-10 OPEN-1: decide A or B, your call\n' > "$hr/n/p/OPEN-1.history.md"
printf 'Detail.\n' > "$hr/n/p/OPEN-1.md"
printf '# GONE-2: history\n\n- 2026-10-01 10:00 (u) 2026-10-01 GONE-2: release 0.1\n- 2026-10-02 10:00 (u) resolved: released\n- 2026-10-05 10:00 (u) 2026-10-05 GONE-2: release 0.2\n- 2026-10-07 10:00 (u) resolved: unknown\n' > "$hr/n/p-archive/GONE-2.history.md"
jq -nc --arg c "$hr" '{type: "user", cwd: $c, timestamp: "2026-10-12T09:00:00.000Z", message: {content: "go"}}' > "$home/.claude/projects/-x-hroot/cccccccc-1.jsonl"
jq -nc --arg p "$hr/n/p/OPEN-1.history.md" '{type: "assistant", timestamp: "2026-10-12T09:00:01.000Z", message: {content: [{type: "tool_use", id: "h1", name: "Read", input: {file_path: $p}}]}}' >> "$home/.claude/projects/-x-hroot/cccccccc-1.jsonl"
jq -nc '{type: "user", timestamp: "2026-10-12T09:00:02.000Z", toolUseResult: {file: {content: "0123456789abcdefghijklmnopqrstuvwxyz0123"}}, message: {content: [{type: "tool_result", tool_use_id: "h1"}]}}' >> "$home/.claude/projects/-x-hroot/cccccccc-1.jsonl"
# resolved before the window: left out; resolved and back open: one row, two rounds, read by --pending-history
printf '# OLD-3: history\n\n- 2026-09-01 10:00 (u) OLD-3: x\n- 2026-09-02 10:00 (u) resolved: done\n' > "$hr/n/p-archive/OLD-3.history.md"
printf '# REC-4: history\n\n- 2026-10-07 10:00 (u) REC-4: on you\n- 2026-10-08 10:00 (u) resolved: done\n' > "$hr/n/p-archive/REC-4.history.md"
printf '# REC-4: history\n\n- 2026-10-09 10:00 (u) REC-4: on you again\n- 2026-10-14 10:00 (u) REC-4: after the window\n' > "$hr/n/p/REC-4.history.md"
jq -nc '{type: "assistant", timestamp: "2026-10-12T09:01:00.000Z", message: {content: [{type: "tool_use", id: "h2", name: "Bash", input: {command: "session-status --pending-history REC-4 --last 5"}}]}}' >> "$home/.claude/projects/-x-hroot/cccccccc-1.jsonl"
jq -nc '{type: "user", timestamp: "2026-10-12T09:01:01.000Z", toolUseResult: {stdout: "01234567"}, message: {content: [{type: "tool_result", tool_use_id: "h2"}]}}' >> "$home/.claude/projects/-x-hroot/cccccccc-1.jsonl"
out=$(TZ=UTC retro handoff 7 2> "$tmp/handoff.err")
! grep -q OLD-3 <<<"$out" && [ "$(grep -c REC-4 <<<"$out")" = 1 ] &&
  grep -q $'^hroot\topen\tREC-4\t2026-10-07\t\t5.1\tuser decision\t0\t2\t\t0\t[0-9]*\t1\t2\tcccccccc$' <<<"$out" || fail "handoff window and rounds" "$out"
grep -q $'^hroot\topen\tOPEN-1\t2026-10-10\t\t3.1\tuser decision\t1\t1\t\t8\t[0-9]*\t1\t10\tcccccccc$' <<<"$out" &&
  grep -q $'^hroot\tresolved\tGONE-2\t2026-10-01\t2026-10-07 10:00\t3.0\trelease\t0\t2\tunknown\t0\t' <<<"$out" ||
  fail "handoff rows" "$out"
grep -q "'recurring': 2" "$tmp/handoff.err" && grep -q $'^history read\t2 entries' "$tmp/handoff.err" || fail "handoff totals" "$(cat "$tmp/handoff.err")"
# pending.file unset: the state folder's pending.md, its entries read from their lines (no history files); the
# template's Rules: line under a newer entry ends nothing.
sr=$tmp/sroot; mkdir -p "$sr/.claude" "$home/.claude/projects/-x-sroot"; echo '{}' > "$sr/.claude/coordination.local.json"
sp=$home/.local/state/session-orchestration/projects/$(cd "$sr" && pwd -P | sed 's/[^A-Za-z0-9]/-/g'); mkdir -p "$sp"
printf '# Pending\n\n- 2026-10-14 SR-2: after the window\nRules.\n\n- 2026-10-11 SR-1 (PR 4): waits on your approval\n  continued\n\n## Notes\n- 2026-10-01 NOTE-3: not an entry\n' > "$sp/pending.md"
mkdir -p "$sp/pending"; printf 'Detail.\n' > "$sp/pending/SR-1.md"
jq -nc --arg c "$sr" '{type: "user", cwd: $c, timestamp: "2026-10-12T09:00:00.000Z", message: {content: "go"}}' > "$home/.claude/projects/-x-sroot/ssssssss-1.jsonl"
jq -nc --arg p "$sp/pending/SR-1.md" '{type: "assistant", timestamp: "2026-10-12T09:00:01.000Z", message: {content: [{type: "tool_use", id: "s1", name: "Read", input: {file_path: $p}}]}}' >> "$home/.claude/projects/-x-sroot/ssssssss-1.jsonl"
jq -nc '{type: "user", timestamp: "2026-10-12T09:00:02.000Z", toolUseResult: {file: {content: "01234567"}}, message: {content: [{type: "tool_result", tool_use_id: "s1"}]}}' >> "$home/.claude/projects/-x-sroot/ssssssss-1.jsonl"
out=$(TZ=UTC retro handoff 7 2> "$tmp/handoff.err")
grep -q $'^sroot\topen\tSR-1\t2026-10-11\t\t2.5\tuser decision\t-\t1\t\t8\t0\t1\t2\tssssssss$' <<<"$out" && ! grep -q 'SR-2\|NOTE-3' <<<"$out" ||
  fail "handoff: pending.file unset reads the state folder's pending.md" "$out"
grep -q "'entries': 4," "$tmp/handoff.err" && grep -q $'^history read\t2 entries' "$tmp/handoff.err" && grep -q $'^history unread\t1 entries' "$tmp/handoff.err" ||
  fail "handoff: totals with the state folder's entry, outside the read/unread split" "$(cat "$tmp/handoff.err")"
# a log's heading with no entry above it: its lines are no open entries
printf '# Pending\n\n## Log\n\n- 2026-10-11 LOG-1: done\n' > "$sp/pending.md"
out=$(TZ=UTC retro handoff 7 2> "$tmp/handoff.err"); grep -q $'^hroot\topen\tOPEN-1\t' <<<"$out" && ! grep -q LOG-1 <<<"$out" || fail "handoff: a log with no entry above it was read as open" "$out"
rm -r "$sr" "$sp" "$home/.claude/projects/-x-sroot"

# start and loads: a coordinator's Start (the skill: 6000; the --start digest and approvals.md, 4 and 12 chars: 3900
# split 1:3; a project doc; a schema load; the watcher, whose request after it ends Start, before the typed prompt;
# output 500 is rest; a Start context part's hook cancelled), and a review worker with a card after its first request, a message at a turn's start and one
# mid-turn, a reply schema load and call, and a worker.md read.
p=/home/u/.claude/plugins/cache/session-orchestration/session-orchestration/1.0.0/skills/orchestrating-sessions
cat > "$a/ssssssss-1111.jsonl" <<EOF
{"type":"user","timestamp":"2026-10-12T17:00:00.000Z","message":{"content":"Act as a coordinator"}}
{"type":"attachment","timestamp":"2026-10-12T17:00:00.500Z","attachment":{"type":"hook_cancelled","hookName":"UserPromptSubmit","hookEvent":"UserPromptSubmit","command":"bash \"\${CLAUDE_PLUGIN_ROOT}/hooks/start-inject.sh\" 2"}}
{"type":"assistant","timestamp":"2026-10-12T17:00:01.000Z","requestId":"s1","message":{"usage":{"input_tokens":40000,"output_tokens":100},"content":[{"type":"tool_use","id":"s1a","name":"Skill","input":{"skill":"session-orchestration:orchestrating-sessions"}}]}}
{"type":"user","timestamp":"2026-10-12T17:00:02.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"s1a","content":""}]}}
{"type":"user","isMeta":true,"timestamp":"2026-10-12T17:00:02.000Z","message":{"content":[{"type":"text","text":"Base directory for this skill: $p\n# Coordinating"}]}}
{"type":"assistant","timestamp":"2026-10-12T17:00:03.000Z","requestId":"s2","message":{"usage":{"input_tokens":46100,"output_tokens":100},"content":[{"type":"tool_use","id":"s2a","name":"Bash","input":{"command":"session-status --start"}},{"type":"tool_use","id":"s2b","name":"Read","input":{"file_path":"$p/approvals.md"}}]}}
{"type":"user","timestamp":"2026-10-12T17:00:04.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"s2a","content":"AAAA"},{"type":"tool_result","tool_use_id":"s2b","content":[{"type":"text","text":"BBBBBBBBBBBB"}]}]}}
{"type":"assistant","timestamp":"2026-10-12T17:00:05.000Z","requestId":"s3","message":{"usage":{"input_tokens":50100,"output_tokens":100},"content":[{"type":"tool_use","id":"s3a","name":"Read","input":{"file_path":"/home/u/proj/docs/claude/orchestration/coordinator.md"}}]}}
{"type":"user","timestamp":"2026-10-12T17:00:06.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"s3a","content":"x"}]}}
{"type":"assistant","timestamp":"2026-10-12T17:00:07.000Z","requestId":"s4","message":{"usage":{"input_tokens":52200,"output_tokens":100},"content":[{"type":"tool_use","id":"s4a","name":"ToolSearch","input":{"query":"select:SendMessage"}}]}}
{"type":"user","timestamp":"2026-10-12T17:00:08.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"s4a","content":[{"type":"tool_reference","tool_name":"SendMessage"}]}]}}
{"type":"attachment","timestamp":"2026-10-12T17:00:08.000Z","attachment":{"type":"deferred_tools_record","entries":[{"name":"SendMessage","description":"Send a message"}]}}
{"type":"assistant","timestamp":"2026-10-12T17:00:09.000Z","requestId":"s5","message":{"usage":{"input_tokens":53300,"output_tokens":100},"content":[{"type":"tool_use","id":"s5a","name":"Bash","input":{"command":"session-status --watch","run_in_background":true}}]}}
{"type":"user","timestamp":"2026-10-12T17:00:10.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"s5a","content":"Command running in background with ID: w1"}]}}
{"type":"assistant","timestamp":"2026-10-12T17:00:11.000Z","requestId":"s6","message":{"usage":{"input_tokens":53900,"output_tokens":50}}}
{"type":"user","timestamp":"2026-10-12T17:05:00.000Z","message":{"content":"what's next?"}}
{"type":"assistant","timestamp":"2026-10-12T17:05:01.000Z","requestId":"s7","message":{"usage":{"input_tokens":60000,"output_tokens":50}}}
EOF
cat > "$a/rrrrrrrr-1111.jsonl" <<EOF
{"type":"user","timestamp":"2026-10-12T18:00:00.000Z","message":{"content":"Session task: PROJ-5 review\nReview it."}}
{"type":"assistant","timestamp":"2026-10-12T18:00:01.000Z","requestId":"v1","message":{"usage":{"input_tokens":30000}}}
{"type":"attachment","timestamp":"2026-10-12T18:00:02.000Z","attachment":{"type":"hook_additional_context","content":["Coordinated session (session-orchestration): answer with the reply tool."]}}
{"type":"assistant","timestamp":"2026-10-12T18:00:03.000Z","requestId":"v2","message":{"usage":{"input_tokens":30800}}}
{"type":"user","timestamp":"2026-10-12T18:10:00.000Z","message":{"content":"Another Claude session sent a message:\n<cross-session-message from=\"c\">go</cross-session-message>"}}
{"type":"assistant","timestamp":"2026-10-12T18:10:01.000Z","requestId":"v3","message":{"usage":{"input_tokens":31000},"content":[{"type":"tool_use","id":"v3a","name":"ToolSearch","input":{"query":"select:mcp__session-orchestration__reply"}}]}}
{"type":"user","timestamp":"2026-10-12T18:10:02.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"v3a","content":[{"type":"tool_reference","tool_name":"mcp__session-orchestration__reply"}]}]}}
{"type":"attachment","timestamp":"2026-10-12T18:10:02.000Z","attachment":{"type":"deferred_tools_record","entries":[{"name":"mcp__session-orchestration__reply","description":"Reply"}]}}
{"type":"assistant","timestamp":"2026-10-12T18:10:03.000Z","requestId":"v4","message":{"usage":{"input_tokens":31300},"content":[{"type":"tool_use","id":"v4a","name":"mcp__session-orchestration__reply","input":{"message":"accepted"}},{"type":"tool_use","id":"v4b","name":"Read","input":{"file_path":"$p/worker.md"}}]}}
{"type":"attachment","timestamp":"2026-10-12T18:10:04.000Z","attachment":{"type":"queued_command","prompt":"<cross-session-message from=\"c\">also</cross-session-message>"}}
{"type":"user","timestamp":"2026-10-12T18:10:04.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"v4a","content":"sent"},{"type":"tool_result","tool_use_id":"v4b","content":"w"}]}}
{"type":"assistant","timestamp":"2026-10-12T18:10:05.000Z","requestId":"v5","message":{"usage":{"input_tokens":31500}}}
EOF
sed -i.bak '1s/"type":"user",/"type":"user","entrypoint":"claude-desktop",/' "$a/ssssssss-1111.jsonl"; rm "$a/ssssssss-1111.jsonl.bak"
out=$(retro start 7)
[ "$(grep '^target' <<<"$out" | cut -f3- | tr '\t\n' ' ;')" = 'increment 13900 23000 ok 60%;reqs 6 6 ok 100%;skill 6000 5000 over 120%;coord_docs 2925 3500 ok 84%;feature_docs 0 500 ok 0%;project_docs 2000 6000 ok 33%;schemas 1000 2600 ok 38%;status+rest 1975 7000 ok 28%;start_ctx_cancelled 1 0 over;' ] ||
  fail "start: each median against its target" "$out"
[ "$(grep -E '^(rest|calls)' <<<"$out" | tr '\t\n' ' ;')" = 'rest output 500;rest prompt 0;rest Skill 0;rest unrecorded 0;calls (none) 1.0 1.0;calls Bash session-status --start 1.0 1.0;calls Bash session-status --watch 1.0 1.0;calls Read approvals.md 1.0 1.0;calls Read coordinator.md 1.0 1.0;calls Skill 1.0 1.0;calls ToolSearch 1.0 1.0;' ] ||
  fail "start: rest by tool call and the calls each request made" "$out"
[ "$(grep -v -e '^session' -e '^target' -e '^rest' -e '^calls' <<<"$out")" = $'ssssssss\t2026-10-12T17:00\tclaude-desktop\t6\t40000\t53900\t13900\t6000\t2925\t0\t2000\t1000\t1475\t500\t0\tcancelled\nmedian\tn=1\tall\t6\t40000\t53900\t13900\t6000\t2925\t0\t2000\t1000\t1475\t500\t0' ] ||
  fail "start: the coordinator's Start by part, ended by the watcher" "$out"
# A cli coordinator (base 10K lower): medians per entrypoint too.
sed 's/"claude-desktop"/"cli"/; s/"input_tokens":\([0-9]*\)/"input_tokens":\1-10000/' "$a/ssssssss-1111.jsonl" |
  python3 -c 'import re,sys; print(re.sub(r"(\d+)-10000", lambda m: str(int(m[1]) - 10000), sys.stdin.read()), end="")' > "$a/tttttttt-1111.jsonl"
out=$(retro start 7); rm "$a/tttttttt-1111.jsonl"
grep -q $'^median\tn=2\tall\t' <<<"$out" && grep -q $'^median\tn=1\tclaude-desktop\t6\t40000\t53900\t13900\t' <<<"$out" &&
  grep -q $'^median\tn=1\tcli\t6\t30000\t43900\t13900\t' <<<"$out" || fail "start: medians per entrypoint" "$out"
out=$(retro loads 7)
grep -q $'^review\t1\t1\t2\t1\t0\t0\t1\t1\t0\t1\t0\t1\t-\t25\t300\t325\tok 32%$' <<<"$out" &&
  grep -q $'^coordinator\t1\t0\t0\t0\t1\t0\t0\t0\t1\t0\t0\t0\t6000\t-\t-\t-\t-$' <<<"$out" || fail "loads: per kind" "$out"

# reads, in its own project. A read is carried from the second request after it (the first sends it). A coordinator
# read approvals.md (10 tokens: 26 chars / 2.6) from the plugin cache before the window: carried by 2 of the window's
# requests, not a read; sessions.md (20) read whole twice (a re-read; the second never carried) and edited; the
# compaction puts sessions.md back as a file attachment (20, carried once, not a read), then a read with offset (10,
# not carried); a request after the window carries nothing. A task session read approvals.md in a worktree (the same
# doc), carried once, and a missing doc (an error: no row).
rd=$home/.claude/projects/-x-reads; mkdir -p "$rd"; q=/home/u/proj/.worktrees/br/plugins/session-orchestration/skills/orchestrating-sessions
A=AAAAAAAAAAAAAAAAAAAAAAAAAA
cat > "$rd/rd000001-1111.jsonl" <<EOF
{"type":"user","timestamp":"2026-10-01T09:00:00.000Z","message":{"content":"Act as a coordinator"}}
{"type":"assistant","timestamp":"2026-10-01T09:00:01.000Z","requestId":"e0","message":{"usage":{"cache_read_input_tokens":9999},"content":[{"type":"tool_use","id":"a0","name":"Read","input":{"file_path":"$p/approvals.md"}}]}}
{"type":"user","timestamp":"2026-10-01T09:00:02.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"a0","content":"$A"}]}}
{"type":"assistant","timestamp":"2026-10-12T09:00:01.000Z","requestId":"e1","message":{"usage":{"cache_read_input_tokens":1400},"content":[{"type":"tool_use","id":"b1","name":"Read","input":{"file_path":"$q/sessions.md"}}]}}
{"type":"user","timestamp":"2026-10-12T09:00:02.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"b1","content":[{"type":"text","text":"$A$A"}]}]}}
{"type":"assistant","timestamp":"2026-10-12T09:00:03.000Z","requestId":"e2","message":{"content":[{"type":"tool_use","id":"b2","name":"Read","input":{"file_path":"$q/sessions.md"}}]}}
{"type":"user","timestamp":"2026-10-12T09:00:04.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"b2","content":"$A$A"}]}}
{"type":"assistant","timestamp":"2026-10-12T09:00:05.000Z","requestId":"e3","message":{"content":[{"type":"tool_use","id":"b3","name":"Edit","input":{"file_path":"/home/u/proj/plugins/session-orchestration/skills/orchestrating-sessions/sessions.md"}}]}}
{"type":"system","subtype":"compact_boundary","timestamp":"2026-10-12T09:10:00.000Z"}
{"type":"attachment","timestamp":"2026-10-12T09:10:00.500Z","attachment":{"type":"file","filename":"$q/sessions.md","content":{"type":"text","file":{"filePath":"$q/sessions.md","content":"$A$A"}}}}
{"type":"assistant","timestamp":"2026-10-12T09:10:01.000Z","requestId":"e4","message":{"content":[{"type":"tool_use","id":"b4","name":"Read","input":{"file_path":"$q/sessions.md","offset":5}}]}}
{"type":"user","timestamp":"2026-10-12T09:10:02.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"b4","content":"$A"}]}}
{"type":"assistant","timestamp":"2026-10-12T09:10:03.000Z","requestId":"e5","message":{}}
{"type":"assistant","timestamp":"2026-10-13T12:00:01.000Z","requestId":"e6","message":{}}
EOF
cat > "$rd/rd000002-2222.jsonl" <<EOF
{"type":"user","timestamp":"2026-10-12T10:00:00.000Z","message":{"content":"Work on PROJ-1"}}
{"type":"assistant","timestamp":"2026-10-12T10:00:01.000Z","requestId":"t1","message":{"content":[{"type":"tool_use","id":"c1","name":"Read","input":{"file_path":"$q/approvals.md"}}]}}
{"type":"user","timestamp":"2026-10-12T10:00:02.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"c1","content":"$A"}]}}
{"type":"assistant","timestamp":"2026-10-12T10:00:03.000Z","requestId":"t2","message":{"content":[{"type":"tool_use","id":"c2","name":"Read","input":{"file_path":"/home/u/proj/missing.md"}}]}}
{"type":"user","timestamp":"2026-10-12T10:00:04.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"c2","is_error":true,"content":"File does not exist."}]}}
{"type":"assistant","timestamp":"2026-10-12T10:00:05.000Z","requestId":"t3","message":{}}
EOF
out=$(retro reads 7 --project -x-reads 2>"$tmp/reads.err")
s=session-orchestration/skills/orchestrating-sessions
[ "$out" = "$(printf 'doc\treads\trereads\tfirst_tok\tcarried\tedited\tref\tcoord\tother\n%s\n%s\n%s' \
  "$s/sessions.md	3	1	50	40	40	0	40	0" "$s/approvals.md	1	0	10	30	0	30	20	10" "total	4	1	60	70	40	30	60	10")" ] ||
  fail "reads: per doc first-send, carried, edited/ref, coordinator/other, re-reads, restores, errors" "$out"
grep -qx 'sessions 2 requests 8 cache_read 1400 carried_share 0.05 whole 3 partial 1' "$tmp/reads.err" || fail "reads: totals" "$(cat "$tmp/reads.err")"
rm -r "$rd"

# search: prompts, cross-session messages and own text, masked and capped; not tool calls, subagents, old lines or the
# caller; 3 hits a session, then a count of the rest.
cat > "$a/eeeeeeee-5555.jsonl" <<EOF
{"type":"agent-name","agentName":"searcher"}
{"type":"user","timestamp":"2020-01-01T00:00:00.000Z","message":{"content":"Zebra decision, long ago"}}
{"type":"user","timestamp":"2026-10-12T09:00:00.000Z","message":{"content":"We chose the   zebra plan; mail a@b.co, token=hunter2xyz, key ghp_abcdefghijklmnop, in $home/x/docs/orchestration/replies/rnd-competitors-2026-11-04.md, a basic idea"}}
{"type":"assistant","timestamp":"2026-10-12T09:01:00.000Z","message":{"content":[{"type":"tool_use","id":"z1","name":"Bash","input":{"command":"echo zebra plan"}}]}}
{"type":"assistant","timestamp":"2026-10-12T09:02:00.000Z","isSidechain":true,"message":{"content":[{"type":"text","text":"zebra plan in a subagent"}]}}
{"type":"user","timestamp":"2026-10-12T09:03:00.000Z","message":{"content":"<cross-session-message from=\"x\">the Zebra Plan is approved</cross-session-message>"}}
{"type":"assistant","timestamp":"2026-10-12T09:04:00.000Z","message":{"content":[{"type":"text","text":"$(printf 'x%.0s' {1..300}) zebra plan done, sha 0123456789abcdef0123456789abcdef01234567 $(printf 'y%.0s' {1..300})"}]}}
{"type":"assistant","timestamp":"2026-10-12T09:05:00.000Z","message":{"content":[{"type":"text","text":"zebra plan again"}]}}
{"type":"assistant","timestamp":"2026-10-12T09:06:00.000Z","message":{"content":[{"type":"text","text":"llama: aws wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY gcp AIzaSyD-9tSrke72PouQMnMX-a7eZSW0jkFMBWY, Bearer abc.def123ghi; kept: basic configuration, the bearer of news, author: Bob, context tokens: 45000, ${home}2/y"}]}}
EOF
# The same session under a second account: its hits join the first's.
mkdir -p "$home/.claude-other/projects/-x-proj"
printf '%s\n' '{"type":"user","timestamp":"2026-10-12T08:30:00.000Z","message":{"content":"zebra plan, second login"}}' > "$home/.claude-other/projects/-x-proj/eeeeeeee-5555.jsonl"
printf '%s\n' '{"type":"user","timestamp":"2026-10-12T08:00:00.000Z","message":{"content":"zebra plan from the caller"}}' > "$a/ffffffff-6666.jsonl"
out=$(retro search llama 7)
[ "${out%, *}" = "searcher (eeeeeeee) · 2026-10-12 09:06 · claude: llama: aws <masked> gcp <masked>, Bearer <masked>; kept: basic configuration, the bearer of news, author: Bob, context tokens: 45000" ] && [[ ${out##*, } == *home2/y && ${out##*, } != '~'* ]] ||
  fail "search: keys masked, plain words kept" "$out"
out=$(retro search '~/x/docs' 7)
[[ $out == "searcher (eeeeeeee) · 2026-10-12 09:00 "* && $out != *$'\n'* ]] || fail "search: ~ finds the home path" ""
out=$(CLAUDE_CODE_SESSION_ID=ffffffff-6666 retro search 'Zebra  PLAN' 7)
exp="searcher (eeeeeeee) · 2026-10-12 09:05 · claude: zebra plan again
searcher (eeeeeeee) · 2026-10-12 09:04 · claude: …$(printf 'x%.0s' {1..79}) zebra plan done, sha <masked> $(printf 'y%.0s' {1..110})
searcher (eeeeeeee) · 2026-10-12 09:03 · msg: <cross-session-message from=\"x\">the Zebra Plan is approved</cross-session-message>
… 2 more (sessions: 1): narrow TEXT or days, or --peek ID"
[ "$out" = "$exp" ] || fail "search: newest first, 3 a session, masked, no caller" "$out"
out=$(retro search 'chose the zebra' 7)
[ "$out" = "searcher (eeeeeeee) · 2026-10-12 09:00 · you: We chose the zebra plan; mail <email>, token=<masked>, key <masked>, in ~/x/docs/orchestration/replies/rnd-competitors-2026-11-04.md, a basic idea" ] ||
  fail "search: a prompt, masked" "$out"
retro search hunter2xyz 7 >/dev/null && fail "search: a masked secret isn't found" ""
[ "$(retro search 'no such words' 7)" = "no hits for 'no such words' in 7 days" ] || fail "search: no hits" ""
[ "$(retro search 'second login' 7)" = "searcher (eeeeeeee) · 2026-10-12 08:30 · you: zebra plan, second login" ] ||
  fail "search: a session's second account" "$(retro search "other account" 7)"
rm -r "$a/eeeeeeee-5555.jsonl" "$a/ffffffff-6666.jsonl" "$home/.claude-other/projects/-x-proj"

# usage counts the old name's slash command as a retro use
printf '%s\n' '{"type":"user","timestamp":"2026-10-12T09:00:00.000Z","message":{"content":"<command-name>/session-orchestration:rnd</command-name>"}}' > "$a/rrrrrrrr-7777.jsonl"
out=$(XDG_STATE_HOME=$tmp/state retro usage)
grep -q $'^skill\tretro\t1\t' <<<"$out" && ! grep -q $'^skill\trnd\t' <<<"$out" || fail "usage: /rnd counts as retro" "$(grep '^skill' <<<"$out")"
rm "$a/rrrrrrrr-7777.jsonl"
# --project: a project run reads one project's sessions only. The same task session (a human prompt, a 10-minute
# wait, a silent watcher, no reply) in this project's worktree, in another project and in a lookalike folder.
for d in .claude/projects/-x-proj--worktrees-w:wt000001 .claude-other/projects/-x-other:ot000001 .claude/projects/-x-proj-archive:lk000001; do
  mkdir -p "$home/${d%:*}"
  cat > "$home/${d%:*}/${d#*:}-0001.jsonl" <<'EOF'
{"type":"user","timestamp":"2026-10-11T08:00:00.000Z","message":{"content":"Work on OTH-9"}}
{"type":"assistant","timestamp":"2026-10-11T08:00:05.000Z","requestId":"p1","message":{"usage":{"output_tokens":5},"content":[{"type":"tool_use","id":"p2","name":"Bash","input":{"command":"pr-watch 1","run_in_background":true}},{"type":"tool_use","id":"p3","name":"Bash","input":{"command":"make"}}]}}
{"type":"user","timestamp":"2026-10-11T08:00:06.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"p2","content":"with ID: bgp"}]}}
{"type":"user","timestamp":"2026-10-11T08:10:06.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"p3","content":"done"}]}}
EOF
done
all=$(retro sessions 7)
for s in wt000001 ot000001 lk000001; do grep -q $'\t'$s$'\t' <<<"$all" || fail "sessions: without --project, every project ($s)" "$all"; done
# their 10-minute waits all end at 08:10 in three sessions: the machine woke, counted apart; aaaaaaaa's stays a wait
out=$(retro waits 7 5 2>&1)
for s in wt000001 ot000001 lk000001; do grep -q "^$s"$'\t.*\tsleep$' <<<"$out" || fail "waits: $s woke with the others: sleep" "$out"; done
grep -q $'^aaaaaaaa\t.*\t$' <<<"$out" && grep -q "{'waits': 1, 'minutes': 20, 'sleep': 3, 'sleep_minutes': 30}" <<<"$out" ||
  fail "waits: a lone wait isn't sleep; sleep totals apart" "$out"
# the power log: aaaaaaaa's lone 20-minute wait slept 18 minutes of it (DarkWakes stay asleep): sleep; waits ending
# before the log starts keep the same-minute test
printf '%s\n' $'2026-10-12 10:01:00 +0000 Sleep               \tEntering Sleep state due to \'Clamshell Sleep\'' \
  $'2026-10-12 10:10:00 +0000 DarkWake            \tDarkWake from Deep Idle' $'2026-10-12 10:10:05 +0000 Sleep               \tMaintenance Sleep' \
  $'2026-10-12 10:19:00 +0000 Wake Requests       \t[process=x]' $'2026-10-12 10:19:00 +0000 Wake                \tWake from Deep Idle' > "$tmp/pmset.log"
out=$(retro waits 7 5 2>&1); rm "$tmp/pmset.log"
grep -q $'^aaaaaaaa\t.*\tsleep$' <<<"$out" && grep -q "{'waits': 0, 'minutes': 0, 'sleep': 4, 'sleep_minutes': 50}" <<<"$out" ||
  fail "waits: a wait the power log says the machine slept through is sleep" "$out"
out=$(retro waits 7 5 --project /x/proj 2>&1)
grep -q $'^wt000001\t.*\tsleep$' <<<"$out" && ! grep -qE 'ot000001|lk000001' <<<"$out" ||
  fail "waits --project: woke with other projects' sessions: sleep, their rows left out" "$out"
for c in "sessions 7" "events 7" "waits 7 5" "tools 7" "bgtasks pr-watch 7" "replies 7"; do
  # shellcheck disable=SC2086
  out=$(retro $c --project /x/proj 2>&1)
  grep -q wt000001 <<<"$out" && { [ "$c" = "replies 7" ] || grep -q aaaaaaaa <<<"$out"; } && ! grep -qE 'ot000001|lk000001|bbbbbbbb' <<<"$out" ||
    fail "$c --project /x/proj: the project and its worktree, not another project or a lookalike" "$out"
  # shellcheck disable=SC2086
  out=$(retro $c --project x-other 2>&1)
  grep -q ot000001 <<<"$out" && ! grep -qE 'wt000001|lk000001|aaaaaaaa' <<<"$out" || fail "$c --project RX" "$out"
done
# a session started in a subfolder of the root counts by its cwd; a lookalike root's cwd doesn't
mkdir -p "$home/.claude/projects/-x-proj-sub" "$home/.claude/projects/-x-proj-old"
head -2 "$home/.claude/projects/-x-proj--worktrees-w/wt000001-0001.jsonl" | sed 's/"type":"user",/"type":"user","cwd":"\/x\/proj\/sub",/' > "$home/.claude/projects/-x-proj-sub/sb000001-0001.jsonl"
head -2 "$home/.claude/projects/-x-proj--worktrees-w/wt000001-0001.jsonl" | sed 's/"type":"user",/"type":"user","cwd":"\/x\/proj-old",/' > "$home/.claude/projects/-x-proj-old/ol000001-0001.jsonl"
out=$(retro sessions 7 --project /x/proj)
grep -q sb000001 <<<"$out" && ! grep -q ol000001 <<<"$out" || fail "--project: a subfolder's session by its cwd, not a lookalike root's" "$out"
# ... unless the root moved from there: its state folder's setup.json names it in former_roots (session-status --moved)
mkdir -p "$tmp/state/session-orchestration/projects/-x-proj" && echo '{"former_roots":["/x/proj-old"]}' > "$tmp/state/session-orchestration/projects/-x-proj/setup.json"
out=$(XDG_STATE_HOME=$tmp/state retro sessions 7 --project /x/proj)
grep -q sb000001 <<<"$out" && grep -q ol000001 <<<"$out" && ! grep -q ot000001 <<<"$out" || fail "--project: a former root's session" "$out"
rm -r "$tmp/state/session-orchestration/projects/-x-proj"
retro sessions 7 --project 2>/dev/null && fail "--project without a value fails" ""
# --project ROOT reads task keys by the project's key_pattern; a run that can't see them says so
kp=$tmp/kp; mkdir -p "$kp/.claude/coordination" "$home/.claude/projects/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$kp")"
echo '{"key_pattern":"kp-[[:lower:][:digit:]-]+"}' > "$kp/.claude/coordination/coordination.json"   # POSIX classes too
printf '%s\n' "{\"type\":\"user\",\"cwd\":\"$kp\",\"timestamp\":\"2026-10-11T08:00:00.000Z\",\"message\":{\"content\":\"Work on kp-fix-thing\"}}" \
  > "$home/.claude/projects/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$kp")/kp000001-0001.jsonl"
out=$(retro replies 7 --project "$kp" 2>&1)
grep -q $'\tkp-fix-thing\t' <<<"$out" && grep -q "'task': 1," <<<"$out" || fail "replies --project ROOT: the project's key_pattern" "$out"
# without a ROOT (a regex, or none: plugin scope) each session's keys are its own project's (key_of, by its cwd)
out=$(retro replies 7 --project '-kp$' 2>&1)
grep -q $'\tkp-fix-thing\t' <<<"$out" && grep -q "'task': 1," <<<"$out" || fail "replies: a session's own project's key_pattern without ROOT" "$out"
sed -i.bak 's#"cwd":"[^"]*",##' "$home/.claude/projects/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$kp")/kp000001-0001.jsonl"
out=$(retro replies 7 --project '-kp$' 2>&1)
grep -q "'task': 0," <<<"$out" && grep -q '^note: 1 sessions .*Pass --project ROOT' <<<"$out" || fail "replies: no task by the default keys, a note" "$out"

# units: a project with neither tracker nor host gets one stand-in row per task with a commit that ran (two sessions of a
# task are one; a dry run, a failed commit and a coordinator's are none); with a host, or a --merge regex, none.
kt=$home/.claude/projects/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$kp"); rm "$kt"/*
ct() { # ID NAME PROMPT COMMAND [ERR]
  printf '%s\n' "{\"type\":\"agent-name\",\"agentName\":\"$2\"}" "{\"type\":\"user\",\"cwd\":\"$kp\",\"timestamp\":\"2026-10-11T08:00:00.000Z\",\"message\":{\"content\":\"$3\"}}" \
    "{\"type\":\"assistant\",\"requestId\":\"$1\",\"timestamp\":\"2026-10-11T08:00:05.000Z\",\"message\":{\"usage\":{\"output_tokens\":100000},\"content\":[{\"type\":\"tool_use\",\"id\":\"$1\",\"name\":\"Bash\",\"input\":{\"command\":\"$4\"}}]}}" \
    "{\"type\":\"user\",\"timestamp\":\"2026-10-11T08:00:06.000Z\",\"message\":{\"content\":[{\"type\":\"tool_result\",\"tool_use_id\":\"$1\",\"is_error\":${5:-false},\"content\":\"x\"}]}}" > "$kt/$1-0001.jsonl"; }
ct ct000001 one 'Work on kp-a' 'git add . && git -C /r commit -m x'
ct ct000002 two 'Work on kp-a' 'git commit -m y'
ct ct000003 loose-prev-1 'tidy up' 'git commit -m z'
ct ct000004 dry 'Work on kp-b' 'git commit --dry-run'
ct ct000005 no 'Work on kp-c' 'git commit -m n' true
ct ct000006 kp-coordinator 'Act' 'git commit -m c'
ct ct000007 tree 'Work on kp-d' 'git commit-tree x'
ct ct000008 quoted 'Work on kp-e' "git -C '/a b' -c user.name='x y' commit -m q"
ct ct000009 pager 'Work on kp-f' 'if true; then /usr/bin/git --no-pager commit -m q; fi'
out=$(retro units 7 --project "$kp" 2>&1)
[ "$(grep -c $'^stand-in\t' <<<"$out")" = 4 ] && grep -q $'^stand-in\tkp-a\tct00000[12]\t2026-10-11T08:00\tgit ' <<<"$out" &&
  grep -q $'^stand-in\tloose\tct000003\t' <<<"$out" && grep -q '^usd=.* merge=0 done=0 post=0 ' <<<"$out" &&
  grep -qE '^stand-in \(no tracker, no code host: .*\): tasks=4 per_task=[0-9.]+$' <<<"$out" || fail "units: the stand-in, one per task with a commit" "$out"
# named by its transcript folder, as a retro-brief.md has it, from the project's root
[ "$(cd "$kp" && retro units 7 --project "$(pwd -P | sed 's/[^A-Za-z0-9]/-/g')" 2>&1 | grep -c '^stand-in (')" = 1 ] ||
  fail "units: the stand-in with --project the folder's name" ""
python3 -I - "$here/retro.py" <<'EOF' 2>/dev/null || fail "units: a slow config is no stand-in, not a crash" ""
import importlib.util, subprocess, sys
s = importlib.util.spec_from_file_location("retro", sys.argv[1]); r = importlib.util.module_from_spec(s); s.loader.exec_module(r)
def lib(*a): raise subprocess.TimeoutExpired("bash", 30)
r.ROOT, r.lib = "/", lib
assert r.stands_in({}) is False
EOF
# setup writes host none for a GitLab remote: it has a host all the same
git -C "$kp" init -q; git -C "$kp" remote add origin https://gitlab.com/o/r.git
echo '{"key_pattern":"kp-[[:lower:][:digit:]-]+","host":"none"}' > "$kp/.claude/coordination/coordination.json"
grep -q '^stand-in' <<<"$(retro units 7 --project "$kp" 2>&1)" && fail "units: no stand-in for a GitLab project" ""
rm -rf "$kp/.git"
grep -q '^stand-in' <<<"$(retro units 7 --project "$kp" --merge 'x(y)' 2>&1)" && fail "units: no stand-in beside a --merge regex" ""
echo '{"key_pattern":"kp-[[:lower:][:digit:]-]+","host":"github"}' > "$kp/.claude/coordination/coordination.json"
out=$(retro units 7 --project "$kp" 2>&1)
[ "$(wc -l <<<"$out")" -eq 2 ] && ! grep -q '^stand-in' <<<"$out" || fail "units: no stand-in where the project has a host" "$out"

# sections: a plugin run writes no project-only section, a project run no plugin-only one; retro.sections narrows them
[ "$(retro sections plugin | tr '\n' ' ')" = "units context waste spend feedback protocol features sizing " ] || fail "sections plugin" "$(retro sections plugin)"
[ "$(retro sections project | tr '\n' ' ')" = "units context waste feedback coordinator memory " ] || fail "sections project" "$(retro sections project)"
out=$(retro sections plugin memory units sizing 2>&1)
[ "$out" = $'skipped: memory (not a plugin section)\nunits\nsizing' ] || fail "sections: the listed ones the scope has" "$out"
# app: only where retro.sections lists it (the default set above has none), in a group of its own, never in plugin scope
[ "$(retro sections project units app)" = $'units\napp' ] || fail "sections project: app when listed" "$(retro sections project units app)"
[ "$(retro sections --groups project units app)" = $'units: units\napp: app' ] || fail "sections --groups project: app's group" "$(retro sections --groups project units app)"
out=$(retro sections plugin units app 2>&1)
[ "$out" = $'skipped: app (not a plugin section)\nunits' ] || fail "sections plugin: no app" "$out"
retro sections both 2>/dev/null && fail "sections: one scope per run" ""
# sections --groups: the default plan, narrowed like sections; config retro.groups overrides a scope's plan
[ "$(retro sections --groups project)" = $'units: units context coordinator\nwaste: waste\nfeedback: feedback memory' ] ||
  fail "sections --groups project" "$(retro sections --groups project)"
[ "$(retro sections --groups plugin | tr '\n' '|')" = 'units: units context|waste: waste|spend: spend|protocol: protocol|features: features|sizing: sizing|writer: feedback|' ] ||
  fail "sections --groups plugin" "$(retro sections --groups plugin)"
out=$(retro sections --groups project waste memory 2>&1)
[ "$out" = $'waste: waste\nfeedback: memory' ] || fail "sections --groups: an empty group starts nothing" "$out"
gr=$tmp/groot; mkdir -p "$gr/.claude"
echo '{"retro":{"groups":{"project":{"a":["waste","units"],"b":["units","memory"]}}}}' > "$gr/.claude/coordination.local.json"
out=$(cd "$gr" && retro sections --groups project 2>&1)
[ "$out" = $'a: waste units\nb: memory\nwriter: context feedback coordinator' ] || fail "sections --groups: retro.groups, the rest the writer's" "$out"
echo '{"retro":{"groups":{"project":{"writer":["units"]}}}}' > "$gr/.claude/coordination.local.json"
out=$(cd "$gr" && retro sections --groups project 2>&1)
[[ $out == "warning: config retro.groups="*" is not valid: using the default"$'\nunits: units context coordinator\n'* ]] ||
  fail "sections --groups: a bad retro.groups warns, the default plan" "$out"
[[ $(retro sections --groups 2>&1) == "usage: retro.py sections"* ]] || fail "sections --groups without a scope: the usage" "$(retro sections --groups 2>&1)"
# plugin scope away from feedback.repo_dir's root: project's sections, with the warning
fr=$tmp/froot; mkdir -p "$fr/.claude" "$tmp/fhome/.claude"; echo '{}' > "$fr/.claude/coordination.local.json"
jq -n --arg d "$fr" '{feedback: {repo_dir: $d}}' > "$tmp/fhome/.claude/coordination.local.json"
out=$(cd "$tmp/fhome" && retro sections plugin 2>&1)
[ "$out" = "warning: plugin scope runs only from feedback.repo_dir's root ($(cd "$fr" && pwd -P)): project"$'\nunits\ncontext\nwaste\nfeedback\ncoordinator\nmemory' ] ||
  fail "sections: plugin scope off its root falls back to project" "$out"
[ "$(cd "$fr" && retro sections plugin 2>&1 | head -1)" = units ] || fail "sections: plugin scope at its root" "$(cd "$fr" && retro sections plugin 2>&1)"
# retro-run's run is task retro-SCOPE, the key its successor's `Session task:` marker carries.
echo '{"type":"user","timestamp":"2026-10-12T13:00:00.000Z","message":{"content":"Session task: retro run, scope plugin. Use the retro skill."}}
{"type":"assistant","message":{"id":"m1","usage":{"input_tokens":5}}}' > "$tmp/rr.jsonl"
out=$(cd "$here" && python3 -c 'import sys, retro; print(retro.stat(sys.argv[1])["task"])' "$tmp/rr.jsonl")
[ "$out" = retro-plugin ] || fail "a retro run's task key" "$out"
# a `Work on NAME:` brief is keyed by NAME; prose, a URL or a quoted brief is no name; a tracker key stays the key
out=$(cd "$here" && python3 -c '
import json, sys, retro
for first, key in (("Work on proj-fix-thing: go", "proj-fix-thing"), ("Work on ABC-1-s2: continue. Supersedes: abcdef01", "ABC-1"), ("Work on fix-2-bugs: go", "fix-2-bugs"),
                   ("Work on ABC-1: go", "ABC-1"), ("Work on ABC-1 now", "ABC-1"), ("Work on https://jira.example/browse/ABC-1", ""), ("Work on this: go", ""),
                   ("Work on src/a-b.py:155 now", ""), ("Fix this brief:\nWork on proj-fix-thing: go", "")):
    with open(sys.argv[1], "w") as f:
        for o in ({"type": "user", "timestamp": "2026-10-12T13:00:00.000Z", "message": {"content": first}},
                  {"type": "assistant", "message": {"id": "m1", "usage": {"input_tokens": 5}}}):
            print(json.dumps(o), file=f)
    got = retro.stat(sys.argv[1])["task"]
    assert got == key, (first, got)
print("ok")' "$tmp/rr.jsonl" 2>&1) || true   # set -e would exit before fail
[ "$out" = ok ] || fail "a Work on NAME: brief's task key" "$out"

# list rates by model id: 1M each of input, output, cache read, 1h cache write
out=$(cd "$here" && env -u RATES python3 -c '
import retro
for m, usd in (("opus-5-6", 32.2), ("opus-5-5", 32.2), ("opus-5", 40.5), ("sonnet-5-6", 16.1), ("sonnet-5-5", 16.1), ("sonnet-5", 16.2), ("sonnet-4-6", 24.3),
               ("fable-5-2", 64.2), ("fable-5-1", 80.25), ("fable-5", 81), ("fable-5-20260601", 81), ("fable-5-1-20260901", 80.25), ("fable-5-2-20261201[1m]", 64.2),
               ("mythos-5-2", 64.2), ("mythos-5-1", 80.25), ("mythos-5", 81)):
    got = retro.usd(10**6, 10**6, 10**6, 10**6, "claude-" + m)
    assert round(got, 3) == usd, (m, got)
print("ok")' 2>&1) || true   # set -e would exit before fail
[ "$out" = ok ] || fail "rates by model id" "$out"

# spend's command readers: suite runs (full or by section), gh calls, handovers, rate limits
out=$(cd "$here" && python3 -c '
import retro
T = "plugins/x/session-status.test.sh"
assert retro.suite_runs(f"bash {T}") == ["session-status.test.sh:full"]
assert retro.suite_runs(f"cd /w && bash {T} pane start 2>&1 | tail -5") == ["session-status.test.sh:2"]
assert retro.suite_runs(f"t={T}; bash \"$t\" > /tmp/o 2>&1; echo $?") == ["session-status.test.sh:full"]
assert retro.suite_runs(f"./retro.test.sh && bash -x {T} NAME") == ["retro.test.sh:full", "session-status.test.sh:1"]
assert retro.suite_runs(f"cd /w\nbash {T}") == ["session-status.test.sh:full"]
assert retro.suite_runs(f"grep -n section {T} | head") == [] and retro.suite_runs(f"sed -n 1,9p {T}") == []
assert retro.suite_runs(f"git diff --stat -- {T}; wc -l {T}") == [] and retro.suite_runs(f"t={T}; grep -c section \"$t\"") == []
assert retro.GH.search("cd x && gh pr view 3 --json state").group(1, 2) == ("pr", "view")
assert retro.GH.search("[ \"$(gh pr view 3)\" = MERGED ]") and retro.GH.search("until gh pr checks 3; do sleep 9; done")
assert not retro.GH.search("echo \"the gh calls that fail\"") and not retro.GH.search("grep -n \"gh pr merge\" hook.sh")
assert retro.HANDOVER.search("/p/skills/orchestrating-sessions/session-status --handover --escalate")
assert retro.HANDOVER.search("S=/p/session-status; \"$S\" --handover KEY")
assert not retro.HANDOVER.search("grep -n -e --owner -e \"--handover\" session-status.test.sh")
assert retro.HANDOVER.search("bash /p/session-status --successor --account ~/.claude-work").group(1) == "successor"
assert not retro.HANDOVER.search("/p/session-status --successor --started boss") and not retro.HANDOVER.search("/p/session-status --successor --done")
assert retro.HANDOVER.search("cd /p && SS=1 \"/p/session-status\" --successor") and retro.HANDOVER.search("x=$(/p/session-status --handover --self)")
assert not retro.HANDOVER.search("git commit -q -m \"x: a session that runs session-status --successor counts\"")
assert not retro.HANDOVER.search("grep -n \"session-status --successor\\|--await\" retro.py")
assert not retro.HANDOVER.search("gh pr create --title \"x: a session running session-status --successor\"")
assert retro.HANDOVER.search("env -u CLAUDECODE /p/sdm-status --handover KEY")
H = lambda c: (retro.HANDOVER.search(c) or [None, None])[1]
assert H("/p/swarm session handover --self -- x") == "handover" and H("bash /p/swarm coord successor --account ~/x") == "successor"
assert H("sdm-status coord successor") == "successor" and H("cd /p && \"/p/swarm\" session handover KEY") == "handover"
assert not any(map(H, ("/p/swarm coord successor started boss", "/p/swarm coord successor done", "docker swarm session handover x",
                       "grep \"swarm coord successor\" retro.py", "swarm session peek handover")))
U = lambda c: retro.re.search(retro.UNITS["merge"], c)
T_ = retro.swarm_map()
assert retro.swarm_uses("x=$(/p/swarm session queue list) && swarm status PROJ-1; bash \"/p/swarm\" plan done /r/a.md", T_) == {"session queue list", "status", "plan done"}
assert retro.swarm_uses("/p/session-status --launch --list | head; session-status --plan /r/a.md --done; session-status --kind chunk x", T_) == {"session queue list", "plan done", "model pick"}
assert not retro.swarm_uses("cat swarm.tsv session-status.test.sh; echo swarms land", T_)
assert retro.PLAN_CHECK.search("/p/swarm plan check /r/PROJ-1.md")[2] == "PROJ-1" and retro.PLAN_DONE.search("swarm plan done /r/a.md") and retro.PLAN_DONE.search("\"$SS\" plan done /r/a.md 3") and not retro.PLAN_DONE.search("swarm plan next a.md")
assert U("bash /p/swarm land acme/app#24") and U("/p/session-status --land acme/app#24")
assert not U("docker swarm land acme/app#24") and not U("/p/swarm land main") and not U("grep \"swarm land a/b#1\" f")
assert retro.LAND.search("/p/swarm land main") and not retro.LAND.search("grep land f")
assert retro.I_GATED.match("/p/swarm land o/r#5") and not retro.I_GATED.match("docker swarm land x")
C = lambda c: retro.coord_of("", "Bash", c) == "flags"
assert C("/p/swarm coord start") and C("swarm status watch --every 9") and C("sdm-status status changes") and C("session-status --owner K")
assert not C("docker swarm join --watch") and not C("swarm status PROJ-1") and not C("swarm session peek x")
assert retro.WATCH_RUN.search("/p/swarm status watch") and not retro.WATCH_RUN.search("/p/swarm status changes")
assert retro.SUP.search("Act as a coordinator. You succeed \"boss\" (0123abcd). First run x").group(1) == "0123abcd"
assert retro.SUP.search("You succeed \"boss\" (0123abcd).").group(1) == "0123abcd"
assert not retro.SUP.search("Work on X: test that You succeed \"boss\" (0123abcd) verifies")
assert retro.strip_action("sessionId is not a UUID (merge o/r#2 (x (y)))") == "sessionId is not a UUID"
assert retro.strip_action("no (paren) end") == "no (paren) end" and retro.strip_action("a b)") == "a b)"
assert retro.RATE.search("GraphQL: API rate limit already exceeded for user ID 1")
print("ok")' 2>&1)
[ "$out" = ok ] || fail "spend: suite_runs, GH, HANDOVER, RATE" "$out"
out=$(retro spend 7 "$tmp/sp" 2>&1) && grep -q '^# Spend' <<<"$out" && [ -s "$tmp/sp/spend-req.tsv" ] || fail "spend: runs on the fixture" "$out"
out=$(TZ=UTC HOME=$tmp/empty python3 -I "$here/retro.py" --until 2026-10-13T12:00:00 spend 7 "$tmp/sp0" 2>&1) || fail "spend: no transcripts" "$out"
# A coordinator handed over on Desktop: the old one (boss, renamed boss-prev-1) ran --successor (exit 2, the
# start_session call), its successor's prompt is `You succeed "boss" (c0de0001)`. Its relays: one verified, one rejected.
cat > "$a/c0de0001-1111.jsonl" <<'EOF'
{"type":"agent-name","agentName":"boss"}
{"type":"user","timestamp":"2026-10-12T08:00:00.000Z","message":{"content":"Act as a coordinator"}}
{"type":"assistant","timestamp":"2026-10-12T08:00:01.000Z","requestId":"cd1","message":{"usage":{"output_tokens":10},"content":[{"type":"tool_use","id":"cdb","name":"Bash","input":{"command":"bash /p/session-status --successor"}}]}}
{"type":"user","timestamp":"2026-10-12T08:00:02.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"cdb","is_error":true,"content":"Exit code 2\ncall mcp__ccd_session__start_session"}]}}
{"type":"agent-name","agentName":"boss-prev-1"}
EOF
out=$(retro triggers boss 7 2>&1)
grep -q '^1 sessions: c0de0001$' <<<"$out" || fail "triggers: a name says how many sessions it summed, one too" "$out"
cat > "$a/c0de0002-1111.jsonl" <<'EOF'
{"type":"agent-name","agentName":"boss"}
{"uuid":"u2a","type":"user","timestamp":"2026-10-12T09:00:00.000Z","message":{"content":"Act as a coordinator. You succeed \"boss\" (c0de0001). First run x"}}
{"uuid":"u2b","type":"assistant","timestamp":"2026-10-12T09:00:01.000Z","requestId":"cd2","message":{"usage":{"output_tokens":10}}}
{"type":"attachment","timestamp":"2026-10-12T09:01:00.000Z","attachment":{"type":"hook_additional_context","content":["relay verified: merge o/r#1 (boss)\nrelay rejected: source session isn't running, and its transcript never names it boss (merge o/r#2 (x (y)))"]}}
EOF
out=$(retro triggers boss 7 2>&1)
grep -q $'^boss\thuman\twakes=2\trequests=2' <<<"$out" && grep -q '^2 sessions: c0de0001 c0de0002$' <<<"$out" ||
  fail "triggers: a name sums its renamed predecessors" "$out"
# A task's edit script quoting `session-status --successor` after a backtick: no coordinator handover
cat > "$a/c0de0009-1111.jsonl" <<'EOF'
{"type":"user","timestamp":"2026-10-12T09:30:00.000Z","message":{"content":"Work on ABC-9: docs"}}
{"type":"assistant","timestamp":"2026-10-12T09:30:01.000Z","requestId":"cd9","message":{"usage":{"output_tokens":10},"content":[{"type":"tool_use","id":"cd9b","name":"Bash","input":{"command":"echo 'an old one runs `/p/session-status --successor` first' >> doc.md"}}]}}
{"type":"user","timestamp":"2026-10-12T09:30:02.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"cd9b","content":""}]}}
EOF
out=$(retro spend 7 "$tmp/sp" 2>&1)
grep -q '^1 handover calls (0 escalations, 1 coordinator --successor, 0 failed)' <<<"$out" ||
  fail "spend: a Desktop --successor is a handover, not a failure" "$(grep handover <<<"$out")"
grep -q $'^-x-proj\tdddddd03\tkind-scan\t[^\t]*\tkind-scan\t' "$tmp/sp/spend-sess.tsv" || fail "spend: a Work on NAME: brief's task" "$(grep dddddd03 "$tmp/sp/spend-sess.tsv")"
grep -q $'^-x-proj\tc0de0002\tboss\t.*\tc0de0001\t' "$tmp/sp/spend-sess.tsv" || fail "spend: You succeed is a Supersedes" "$(grep c0de0 "$tmp/sp/spend-sess.tsv")"
# A failed --successor keeps its reason: the first line of its output, its path cut to the file (issue 459)
cat > "$a/c0de000a-1111.jsonl" <<'EOF'
{"type":"user","timestamp":"2026-10-12T09:40:00.000Z","message":{"content":"Act as a coordinator"}}
{"type":"assistant","timestamp":"2026-10-12T09:40:01.000Z","requestId":"cda","message":{"usage":{"output_tokens":10},"content":[{"type":"tool_use","id":"cdab","name":"Bash","input":{"command":"/p/session-status --successor"}}]}}
{"type":"user","timestamp":"2026-10-12T09:40:02.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"cdab","is_error":true,"content":"Exit code 3\n~/a/very/long/state/path/replies/coordinator-handover.md is missing or older than this session's start: Read it"}]}}
EOF
out=$(retro spend 7 "$tmp/sp" 2>&1)
grep -q $'^c0de000a\t.*\thandover\tsuccessor\t.*\tcoordinator-handover.md is missing or older than this session' "$tmp/sp/spend-ev.tsv" &&
  grep -q 'coordinator-handover.md is missing or older than this session.*| 1' <<<"$out" ||
  fail "spend: a failed handover keeps its reason" "$(grep c0de000a "$tmp/sp/spend-ev.tsv"; grep -A4 'by reason' <<<"$out")"
rm "$a/c0de000a-1111.jsonl"
# A coordinator chain longer than 50 (~20 a week): one chain, its whole length; chunks --session sums every session (60 turns)
for i in $(seq 10 69); do
  m=$(printf %02d $((i - 10)))
  { [ "$i" = 10 ] || printf '{"type":"user","timestamp":"2026-10-12T10:%s:00.000Z","message":{"content":"You succeed \\"ch\\" (c4a1e0%s). Go"}}\n' "$m" "$((i - 1))"
    printf '{"type":"user","timestamp":"2026-10-12T10:%s:00.000Z","message":{"content":"Act as a coordinator"}}\n{"type":"assistant","timestamp":"2026-10-12T10:%s:01.000Z","requestId":"ch%s","message":{"usage":{"output_tokens":10}}}\n' "$m" "$m" "$i"
  } > "$a/c4a1e0$i-1111.jsonl"
done
out=$(retro spend 7 "$tmp/sp2" 2>&1) || fail "spend: a chain over 50: rc $?" "$out"
grep -q '^Chains through Supersedes: .*longest: [^,]* (60)' <<<"$out" || fail "spend: a chain over 50 is one chain" "$(grep -m1 '^Chains' <<<"$out")"
out=$(retro chunks 7 --session c4a1e069 2>&1) || fail "chunks --session: a chain over 50: rc $?" "$out"
[ "$(awk -F'\t' '$2 == "c4a1e069" {print $10}' <<<"$out")" = 60 ] || fail "chunks --session: a chain over 50 keeps every session" "$out"
rm "$a"/c4a1e0*-1111.jsonl
# A resume that copied c0de0002's history (same uuids and request) under boss-next: counted once, found by any form of the name
cat > "$a/c0de0003-1111.jsonl" <<'EOF'
{"type":"agent-name","agentName":"boss-next"}
{"uuid":"u2a","type":"user","timestamp":"2026-10-12T09:00:00.000Z","message":{"content":"Act as a coordinator. You succeed \"boss\" (c0de0001). First run x"}}
{"uuid":"u2b","type":"assistant","timestamp":"2026-10-12T09:00:01.000Z","requestId":"cd2","message":{"usage":{"output_tokens":10}}}
EOF
out=$(retro triggers boss-next 7 2>&1)
grep -q $'^boss-next\thuman\twakes=2\trequests=2' <<<"$out" && grep -q '^3 sessions: c0de0001 c0de0002 c0de0003$' <<<"$out" ||
  fail "triggers: a suffixed name finds the chain, copied history counted once" "$out"
# waste: a classifier refusal, the denied call's own bash row, then the same opening again: one retry
mkdir -p "$tmp/w"
printf '%s\n' $'session\tts\tkind\tdetail\tdetail2\ttest' \
  $'s1\t2026-10-12T10:00:00\tdeny\tBash: gh pr merge 7 --rebase\tconfig/classifier: no\t' \
  $'s1\t2026-10-12T10:00:00\tbash\tgh pr merge 7 --rebase\t\t' \
  $'s1\t2026-10-12T10:01:00\tbash\tgh pr merge 7 --rebase\t\t' > "$tmp/w/events.tsv"
printf '%s\n' $'session\tts\tminutes\ttool\tdecision\tinput\tsleep' $'s1\t2026-10-12T10:00:00\t9\tBash\t\tgh pr checks 7 --watch\t' > "$tmp/w/waits.tsv"
# An Edit refused as unread, then its Read and the edit again (2 calls); a self-handover before any edit (its two
# requests' tokens, the streamed one counted at its final usage); one after an edit and one quoted in a grep: not counted
cat > "$a/ed170001-1111.jsonl" <<'EOF'
{"type":"assistant","timestamp":"2026-10-12T10:00:00.000Z","requestId":"e1","message":{"usage":{"output_tokens":5},"content":[{"type":"tool_use","id":"e1a","name":"Edit","input":{"file_path":"/r/a.md"}}]}}
{"type":"user","timestamp":"2026-10-12T10:00:01.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"e1a","is_error":true,"content":"<tool_use_error>File has not been read yet. Read it first before writing to it.</tool_use_error>"}]}}
{"type":"assistant","timestamp":"2026-10-12T10:00:02.000Z","requestId":"e2","message":{"usage":{"output_tokens":5},"content":[{"type":"tool_use","id":"e2a","name":"Read","input":{"file_path":"/r/a.md"}}]}}
{"type":"assistant","timestamp":"2026-10-12T10:00:03.000Z","requestId":"e3","message":{"usage":{"output_tokens":5},"content":[{"type":"tool_use","id":"e3a","name":"Edit","input":{"file_path":"/r/a.md"}}]}}
{"type":"assistant","timestamp":"2026-10-12T10:00:04.000Z","requestId":"e4","message":{"usage":{"output_tokens":5},"content":[{"type":"tool_use","id":"e4a","name":"Bash","input":{"command":"/p/session-status --handover --self"}}]}}
{"type":"assistant","timestamp":"2026-10-12T10:00:05.000Z","requestId":"e5","message":{"usage":{"output_tokens":5},"content":[{"type":"tool_use","id":"e5a","name":"Read","input":{"file_path":"/r/retro.py"}}]}}
{"type":"user","timestamp":"2026-10-12T10:00:06.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"e5a","is_error":true,"content":"... \"File has not been read yet\" in str(...)"}]}}
EOF
cat > "$a/ed170003-1111.jsonl" <<'EOF'
{"type":"assistant","timestamp":"2026-10-01T10:00:00.000Z","requestId":"g1","message":{"usage":{"output_tokens":5},"content":[{"type":"tool_use","id":"g1a","name":"Write","input":{"file_path":"/r/c.md"}}]}}
{"type":"assistant","timestamp":"2026-10-12T10:00:00.000Z","requestId":"g2","message":{"usage":{"output_tokens":5},"content":[{"type":"tool_use","id":"g2a","name":"Bash","input":{"command":"/p/session-status --handover --self"}}]}}
EOF
cat > "$a/ed170002-1111.jsonl" <<'EOF'
{"type":"assistant","timestamp":"2026-10-12T10:00:00.000Z","requestId":"f1","message":{"usage":{"output_tokens":1,"cache_read_input_tokens":1000000},"content":[{"type":"tool_use","id":"f1a","name":"Read","input":{"file_path":"/r/b.md"}}]}}
{"type":"assistant","timestamp":"2026-10-12T10:00:00.000Z","requestId":"f1","message":{"usage":{"output_tokens":1000,"cache_read_input_tokens":1000000},"content":[{"type":"text","text":"x"}]}}
{"type":"assistant","timestamp":"2026-10-12T10:00:01.000Z","requestId":"f2","message":{"usage":{"output_tokens":1,"cache_read_input_tokens":999999},"content":[{"type":"tool_use","id":"f2a","name":"Bash","input":{"command":"grep -n 'session-status --handover --self' doc.md; cd /p && \"/p/session-status\" --handover --self"}}]}}
EOF
out=$(retro waste "$tmp/w" 2>&1)
grep -q '^edits refused as unread 1 (their Read and repeated edit: 2 calls)$' <<<"$out" &&
  grep -q '^self-handovers before any edit 1 sessions, tokens 2.0M usd .*: ed170002$' <<<"$out" ||
  fail "waste: edits refused as unread, self-handovers before any edit" "$(grep -e unread -e self-handover <<<"$out")"
rm "$a"/ed17000*-1111.jsonl
grep -q "^deny 1 {'refusal': 1}" <<<"$out" && grep -q "^retries 1 " <<<"$out" && grep -q "^waits 1 minutes 9 \[('ci-watch', 1, 9)\]" <<<"$out" ||
  fail "waste: deny class, retry, waits by class" "$out"
# its $ carry the stamp of the run that priced sessions.tsv; one from before the stamp says so
retro sessions 7 > "$tmp/w/sessions.tsv"; grep -q "^sessions .* rates $rates$" <<<"$(retro waste "$tmp/w" 2>&1)" || fail "waste: rates" "$out"
rm "$tmp/w/sessions.tsv"
grep -q '^relays verified 1 rejected 1 sessions 1 (with a rejection: 1)$' <<<"$out" &&
  grep -q "^relay rejections by reason: \[(\"source session isn't running, and its transcript never\", 1)\]$" <<<"$out" &&
  grep -q '^relays per session (verified/rejected): c0de0002:1/1$' <<<"$out" || fail "waste: relays verified/rejected" "$(grep relay <<<"$out")"
# merges: units' merge rows against the host's PR list
printf '%s\n' $'kind\tid\tsession\tts\tcommand' $'merge\to/r#5\ts1\t2026-10-12T10:00:00\tgh pr merge 5' \
  $'merge\to/r#5\ts1\t2026-10-12T10:05:00\tgh pr merge 5' $'merge\to/r#6\ts1\t2026-10-12T11:00:00\tgh pr merge 6' \
  $'merge\to/other#5\ts1\t2026-10-12T11:00:00\tgh pr merge 5 -R o/other' > "$tmp/w/units.tsv"
echo '[{"number":5,"createdAt":"2026-10-12T09:00:00Z","mergedAt":"2026-10-12T10:30:00Z"},{"number":6,"createdAt":"2026-10-12T09:00:00Z","mergedAt":null}]' > "$tmp/w/prs.json"
out=$(retro merges "$tmp/w" "$tmp/w/prs.json" 7 o/r 2>&1)
grep -q '^merge rows 3 distinct 2 dup \[5\] not merged \[6\]' <<<"$out" && grep -q '^host: merged in window 1 opened 2' <<<"$out" ||
  fail "merges: distinct, dup, not merged, host counts" "$out"
# merges quality. #5 (task session dddddddd): a CI failure after it opened (one before it, and one after its merge, don't
# count), changes requested once on the host and a re-review session at round 3 (2 rounds; another repo's at round 2
# doesn't count), its branch came back as #8. #7 (a reviewer merged it): green on a flake's rerun, follow-up fix #9;
# #10's "fixture" and #13 (after the window) are no follow-ups. #11 (dddddddd too): a fork's PR, CI unmeasured;
# dddddddd's $4 splits over its two PRs. zzzzzzzz has no transcript.
mkdir -p "$tmp/q"
printf '%s\n' $'kind\tid\tsession\tts\tcommand' $'merge\to/r#5\tdddddddd\t2026-10-12T10:00:00\tgh pr merge 5' \
  $'merge\to/r#7\thost\t2026-10-12T11:00:00\to/r: merged on the code host' \
  $'merge\to/r#11\tdddddddd\t2026-10-12T11:00:00\tgh pr merge 11' $'merge\to/r#12\tzzzzzzzz\t2026-10-12T11:00:00\tgh pr merge 12' > "$tmp/q/units.tsv"
printf '%s\n' $'session\tname\tstart\tusd\tfirst_prompt' $'dddddddd\ta\t2026-10-12T08:00\t4\tWork on ABC-1' \
  $'rrrr0001\tx-review-r-5-r3\t2026-10-12T09:30\t0\tReview o/r#5' $'rrrr0002\tx-review-other-7-r2\t2026-10-12T09:30\t0\tReview o/other#7' > "$tmp/q/sessions.tsv"
cat > "$tmp/q/prs.json" <<'EOF'
[{"number":5,"createdAt":"2026-10-12T09:00:00Z","mergedAt":"2026-10-12T10:30:00Z","headRefName":"t-a","title":"a","reviews":[{"state":"CHANGES_REQUESTED"},{"state":"APPROVED"}]},
 {"number":7,"createdAt":"2026-10-12T09:00:00Z","mergedAt":"2026-10-12T11:30:00Z","headRefName":"t-b","title":"b","reviews":[]},
 {"number":11,"createdAt":"2026-10-12T09:00:00Z","mergedAt":"2026-10-12T11:30:00Z","headRefName":"main","isCrossRepository":true,"title":"e","reviews":[]},
 {"number":12,"createdAt":"2026-10-12T09:00:00Z","mergedAt":"2026-10-12T11:30:00Z","headRefName":"t-f","title":"f","reviews":[]},
 {"number":8,"createdAt":"2026-10-13T09:00:00Z","mergedAt":null,"headRefName":"t-a","title":"a again","reviews":[]},
 {"number":9,"createdAt":"2026-10-13T09:00:00Z","mergedAt":null,"headRefName":"t-c","title":"c","body":"Fixes #7's parser","reviews":[]},
 {"number":10,"createdAt":"2026-10-13T09:00:00Z","mergedAt":null,"headRefName":"t-d","title":"d","body":"Adds a fixture for #7","reviews":[]},
 {"number":13,"createdAt":"2026-10-14T09:00:00Z","mergedAt":null,"headRefName":"t-g","title":"Reverts #5","reviews":[]}]
EOF
cat > "$tmp/q/runs.json" <<'EOF'
[{"headBranch":"t-a","conclusion":"failure","createdAt":"2026-10-12T08:00:00Z"},{"headBranch":"t-a","conclusion":"failure","createdAt":"2026-10-12T09:01:00Z"},
 {"headBranch":"t-a","conclusion":"success","createdAt":"2026-10-12T09:20:00Z"},{"headBranch":"t-a","conclusion":"failure","createdAt":"2026-10-13T09:01:00Z"},
 {"headBranch":"t-b","conclusion":"cancelled","createdAt":"2026-10-12T09:01:00Z"},{"headBranch":"t-b","conclusion":"success","attempt":2,"createdAt":"2026-10-12T09:05:00Z"},
 {"headBranch":"main","conclusion":"failure","createdAt":"2026-10-12T09:30:00Z"}]
EOF
out=$(retro merges "$tmp/q" "$tmp/q/prs.json" 7 o/r "$tmp/q/runs.json" 2>&1)
grep -q '^Claude \$ per Claude-merged PR .*, rates unknown, n=' <<<"$out" || fail "merges: a sessions.tsv with no stamp" "$out"
grep -q $'^quality\t#5\ttask\t1\t0\t0\t2\t#8$' <<<"$out" && grep -q $'^quality\t#7\thost\t0\t1\t0\t0\t#9$' <<<"$out" &&
  grep -q $'^quality\t#11\ttask\t-\t-\t-\t0\t-$' <<<"$out" && grep -q $'^quality\t#12\tunknown\t-\t-\t-\t0\t-$' <<<"$out" &&
  grep -q '^quality task n=2: first-try green 0/1, green on a flake.s rerun 0, red 1, changes requested 2 in 1 PRs, follow-up 1, merging session.s \$ per PR merged median 2.00$' <<<"$out" &&
  grep -q '^quality host n=1: first-try green 0/1, green on a flake.s rerun 1, red 0, changes requested 0 in 0 PRs, follow-up 1, merging session.s \$ per PR merged median -$' <<<"$out" ||
  fail "merges: per-PR quality (CI fails, flakes, review rounds, follow-up) and per kind" "$out"
out=$(retro merges "$tmp/q" "$tmp/q/prs.json" 7 o/r 2>&1)
grep -q $'^quality\t#7\thost\t-\t-\t-\t0\t#9$' <<<"$out" && grep -q 'task n=2: first-try green 0/0' <<<"$out" ||
  fail "merges: quality without RUNS_JSON leaves CI unmeasured" "$out"

# writer: a split run whose units group is done (drafts: one already an open case, one also drafted by spend, one like
# it but a different case, and prose that names feedback add), whose waste failed, ctx failed with no reason, and whose
# feedback session ended with a blank status; the real feedback CLI files into a fresh case store.
w=$tmp/w/retro/project-4 fs=$tmp/w/state; mkdir -p "$w/sections" "$tmp/w/proj/.claude"
echo '{"scope":"project","n":4,"groups":{"units":{"sections":["units","context"],"name":"retro-project-x-units","id":"aaaa1111-2"},
  "waste":{"sections":["waste"],"name":"retro-project-x-waste","id":"bbbb2222-3"},"spend":{"sections":["spend"],"name":"s","id":"c"},
  "ctx":{"sections":["coordinator"],"name":"c2","id":"e"},
  "feedback":{"sections":["feedback","memory"],"name":"retro-project-x-feedback","id":"dddd4444-5"}}}' > "$w/run.json"
printf '%s\n' '## Units' 'change: the writer should run feedback add for each draft' \
  '- `feedback add bugfixes "reply drops the held flag" --where skills/x/reply:3 --found "worker; done" --evidence "s1"` (from s1)' \
  "../orchestrating-sessions/feedback add features 'retro spend table misses waits' --where skills/retro/retro.py:9 --found 'retro; spend' --evidence s2" \
  "feedback add features 'retro spend table double-counts merges' --where skills/retro/retro.py:40 --found 'retro; spend' --evidence s3" > "$w/sections/units.md"
echo done > "$w/sections/units.status"; echo 'failed: no events.tsv (retro.py events exited 1)' > "$w/sections/waste.status"
grep 'misses waits' "$w/sections/units.md" > "$w/sections/spend.md"; echo 'done: cut at mark' > "$w/sections/spend.status"
echo failed > "$w/sections/ctx.status"; echo > "$w/sections/feedback.status"
fb() { (cd "$tmp/w/proj" && HOME=$home XDG_STATE_HOME=$fs "$here/../orchestrating-sessions/feedback" "$@"); }
old=$(fb add bugfixes 'reply drops the held flag' --where skills/x/reply:3 --found 'worker; done' --evidence s0)
wr() { (cd "$tmp/w/proj" && HOME=$home XDG_STATE_HOME=$fs python3 -I "$here/retro.py" writer "$w" "$@"); }
cases() { find "$fs" -name '*.md' | wc -l | tr -d ' '; }
out=$(wr 2>&1)
grep -qx 'waste: failed: no events.tsv (retro.py events exited 1)' <<<"$out" && grep -qx 'feedback: missing' <<<"$out" &&
  grep -A1 -x '## Waste' <<<"$out" | grep -qx 'no data: no events.tsv (retro.py events exited 1)' &&
  grep -A1 -x '## Coordinator' <<<"$out" | grep -qx 'no data: the section failed and gave no reason' &&
  grep -A1 -x '## Memory' <<<"$out" | grep -qx 'no data: section session retro-project-x-feedback (dddd4444) ended without a result' &&
  ! grep -qx '## Units' <<<"$out" && ! grep -qx '## Spend' <<<"$out" && [ "$(grep -c '^draft ' <<<"$out")" = 3 ] &&
  grep -q "^draft 1 (units): feedback add bugfixes 'reply drops the held flag' .* --evidence s1$" <<<"$out" ||
  fail "writer: states, no-data headings of the failed and missing groups, drafts once each, no prose" "$out"
out=$(wr --file 1 x 2>&1) && fail "writer --file: a bad K" "$out"
[ "$(cases)" = 1 ] || fail "writer --file: a bad K files nothing" "$out"
out=$(wr --file 2>&1)
grep -qx "seen 1 $old" <<<"$out" && grep -q '^filed 2 .*/features/.*-retro-spend-table-misses-waits.md$' <<<"$out" &&
  grep -q '^similar 3: .*retro-spend-table-misses-waits.md (the same case' <<<"$out" &&
  [ "$(cases)" = 2 ] || fail "writer --file: no duplicate case (the open one seen, the new one filed once, a similar one left to the writer)" "$out"
before=$(cat "$old")
out=$(wr --file 1 2 2>&1)
grep -q '^filed 1 .* (already)$' <<<"$out" && grep -q '^filed 2 .*retro-spend-table-misses-waits.md (already)$' <<<"$out" &&
  [ "$(cases)" = 2 ] && [ "$(cat "$old")" = "$before" ] || fail "writer --file K: a rerun files nothing new" "$out"

# cases: whether the file an open case names changed since it was last seen (here: today)
cr=$tmp/cr; mkdir -p "$cr/.claude" "$cr/d" "$cr/gone"; git -C "$cr" init -q
cg() { GIT_COMMITTER_DATE="$1T12:00:00Z" git -C "$cr" -c user.name=t -c user.email=t@t.invalid -c commit.gpgsign=false commit -q --no-verify -am "$2"; }
echo a > "$cr/d/old.sh"; echo a > "$cr/new.sh"; echo a > "$cr/gone/x.sh"; git -C "$cr" add -A; cg 2020-01-01 one
echo b > "$cr/new.sh"; rm -r "$cr/gone"; cg 2037-01-01 two
# a fix committed on a branch before the case was seen, merged after it
git -C "$cr" checkout -q -b fix; echo a > "$cr/merged.sh"; git -C "$cr" add merged.sh; cg 2020-01-02 fix; git -C "$cr" checkout -q -
GIT_COMMITTER_DATE=2037-01-03T12:00:00Z git -C "$cr" -c user.name=t -c user.email=t@t.invalid -c commit.gpgsign=false merge -q --no-ff --no-verify -m m fix
 echo a > "$cr/loose.txt"; touch -t 203701011200 "$cr/loose.txt"
for x in 'old d/old.sh:3' 'new new.sh (the retry)' 'gone gone/x.sh' 'loose loose.txt' 'host the sign-in page' \
  'prose d says nothing of sign-in' 'comma new.sh, step 2' 'part (new.sh#top)' 'merged merged.sh'; do
  (cd "$cr" && HOME=$home XDG_STATE_HOME=$tmp/crs "$here/../orchestrating-sessions/feedback" add --new --project bugfixes "case ${x%% *}" --where "${x#* }" --found 'worker; x' --evidence e) > /dev/null; done
rc() { HOME=$home XDG_STATE_HOME=$tmp/crs python3 -I "$here/retro.py" cases "$@"; }
out=$(rc --project "$cr" 2>&1)
got=$(awk -F'\t' 'NR > 1 { sub(/ [0-9a-f]+$/, " SHA", $2); print $5 "=" $2 }' <<<"$out" | sort)
[ "$got" = 'case comma=2037-01-01 SHA
case gone=2037-01-01 SHA
case host=unknown
case loose=2037-01-01 (not in git)
case merged=2037-01-03 SHA
case new=2037-01-01 SHA
case old=no
case part=2037-01-01 SHA
case prose=unknown' ] || fail "cases: changed since last seen" "$out"
# seen again after the change: not fixed by it
f=$(awk -F'\t' '$5 == "case new" { print $4 }' <<<"$out"); sed -i.bak 's/^- seen: .*/&, 2037-01-02/' "$f"; rm "$f.bak"
out=$(rc --project "$cr" 2>&1)
grep -q $'^2\tno\tnew.sh (the retry)\t' <<<"$out" || fail "cases: counted from the last day it was seen" "$out"
rc 2>/dev/null && fail "cases: needs a ROOT" ""

# tools: one row per call with its verdict; a subagent's call, one started before the window and their results are
# left out; a call whose result comes after the window's end (or never) is open
cat > "$a/tt000001-4444.jsonl" <<'EOF'
{"type":"agent-name","agentName":"tracer"}
{"type":"assistant","timestamp":"2020-01-01T00:00:00.000Z","message":{"content":[{"type":"tool_use","id":"k0","name":"Bash","input":{"command":"old"}}]}}
{"type":"assistant","timestamp":"2026-10-12T09:00:00.000Z","message":{"content":[{"type":"tool_use","id":"k1","name":"Bash","input":{"command":"ls\tx"}},{"type":"tool_use","id":"k2","name":"Bash","input":{"command":"git push"}}]}}
{"type":"user","timestamp":"2026-10-12T09:00:01.500Z","permissionDecision":{"decision":"accept","source":"hook","reasonType":"hook"},"message":{"content":[{"type":"tool_result","tool_use_id":"k1","content":"x"}]}}
{"type":"user","timestamp":"2026-10-12T09:00:02.000Z","permissionDecision":{"decision":"reject","source":"hook","reasonType":"hook","reasonCode":"hook:PreToolUse"},"message":{"content":[{"type":"tool_result","tool_use_id":"k2","is_error":true,"content":"blocked"}]}}
{"type":"user","timestamp":"2026-10-12T09:00:03.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"k0","content":"x"}]}}
{"type":"assistant","isSidechain":true,"timestamp":"2026-10-12T09:01:00.000Z","message":{"content":[{"type":"tool_use","id":"k3","name":"Bash","input":{"command":"sub"}}]}}
{"type":"assistant","timestamp":"2026-10-12T09:02:00.000Z","message":{"content":[{"type":"tool_use","id":"k4","name":"Read","input":{"file_path":"/x/f"}}]}}
{"type":"user","timestamp":"2026-10-12T09:02:00.250Z","message":{"content":[{"type":"tool_result","tool_use_id":"k4","is_error":true,"content":"no such file"}]}}
{"type":"assistant","timestamp":"2026-10-12T09:03:00.000Z","message":{"content":[{"type":"tool_use","id":"k5","name":"Bash","input":{"command":"rm -rf build"}}]}}
{"type":"user","timestamp":"2026-10-12T09:03:30.000Z","permissionDecision":{"decision":"accept","source":"user_temporary","grantScope":"once","reasonCode":"safetyCheck"},"message":{"content":[{"type":"tool_result","tool_use_id":"k5","content":"ok"}]}}
{"type":"assistant","timestamp":"2026-10-12T09:04:00.000Z","message":{"content":[{"type":"tool_use","id":"k6","name":"Bash","input":{"command":"gh repo delete x"}},{"type":"tool_use","id":"k7","name":"ToolSearch","input":{"query":"select:Monitor"}}]}}
{"type":"user","timestamp":"2026-10-12T09:04:01.000Z","permissionDecision":{"decision":"reject","source":"config","reasonType":"classifier","reasonCode":"classifier:auto-mode","classifierCategory":"destructive_or_unwanted_actions"},"message":{"content":[{"type":"tool_result","tool_use_id":"k6","is_error":true,"content":"denied"}]}}
{"type":"assistant","timestamp":"2026-10-12T09:05:00.000Z","message":{"content":[{"type":"tool_use","id":"k9","name":"Bash","input":{"command":"git diff"}}]}}
{"type":"user","timestamp":"2026-10-12T09:05:01.000Z","permissionDecision":{"decision":"accept","source":"user_permanent","reasonType":"rule","ruleSource":"userSettings"},"message":{"content":[{"type":"tool_result","tool_use_id":"k9","content":"diff"}]}}
{"type":"assistant","timestamp":"2026-10-13T11:59:00.000Z","message":{"content":[{"type":"tool_use","id":"k8","name":"Bash","input":{"command":"sleep 120"}}]}}
{"type":"user","timestamp":"2026-10-13T12:01:00.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"k8","content":"done"}]}}
{"type":"api-request-blob","hash":"h","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"k4","is_error":true,"content":"no such file"},{"type":"tool_result","tool_use_id":"k8","content":"done"}]}}
EOF
exp=$(printf '%s\n' $'tt000001\t2026-10-12T09:00:00\tBash\t1.5\tok\taccept\thook\thook\t\t\t\tls x' \
  $'tt000001\t2026-10-12T09:00:00\tBash\t2.0\tdeny\treject\thook\thook\thook:PreToolUse\t\t\tgit push' \
  $'tt000001\t2026-10-12T09:02:00\tRead\t0.2\terr\t\t\t\t\t\t\t/x/f' \
  $'tt000001\t2026-10-12T09:03:00\tBash\t30.0\tok\taccept\tuser_temporary\t\tsafetyCheck\t\tyes\trm -rf build' \
  $'tt000001\t2026-10-12T09:04:00\tBash\t1.0\tdeny\treject\tconfig\tclassifier\tclassifier:auto-mode\tdestructive_or_unwanted_actions\t\tgh repo delete x' \
  $'tt000001\t2026-10-12T09:04:00\tToolSearch\t\topen\t\t\t\t\t\t\t{"query": "select:Monitor"}' \
  $'tt000001\t2026-10-12T09:05:00\tBash\t1.0\tok\taccept\tuser_permanent\trule\t\t\t\tgit diff' \
  $'tt000001\t2026-10-13T11:59:00\tBash\t\topen\t\t\t\t\t\t\tsleep 120')
out=$(retro tools 7 --session tracer)
[ "$(tail -n +2 <<<"$out")" = "$exp" ] || fail "tools --session NAME: each call's duration, outcome and verdict" "$out"
[ "$(retro tools --session tt00 | tail -n +2)" = "$exp" ] || fail "tools --session ID: days default to 7" "$(retro tools --session tt00)"
out=$(retro tools 7)
grep -qx $'aaaaaaaa\t2026-10-12T10:00:05\tBash\t1195.0\tdeny\treject\tclassifier\tx\t\t\t\tgh pr merge 7' <<<"$out" &&
  grep -q '^tt000001' <<<"$out" || fail "tools: every session's calls" "$out"
# an api-request-blob repeats k4's result (counted once) and k8's, which came after the window (not counted)
out=$(retro context 7)
[ "$(grep $'^tool\ttt000001\t' <<<"$out" | cut -f3,4 | grep -e Read -e $'Bash\t4$')" = $'Read\t12\nBash\t4' ] ||
  fail "context: a blob's untimed copies aren't results" "$(grep tt000001 <<<"$out")"
out=$(retro tools 7 --sesion tt00 2>&1) && fail "tools: a misspelt option is refused, not read as every session" "$out"

# injections, in a project of its own: a coordinator and a task session before the split (2026-12-11T19:15), one each
# after it. Before: the pane prompt goes unread; relaying.md is read after the answer; the task's relay goes unread
# and its hook rejects it, its first action (a merge) is denied, and so is a post after it; a second coordinator's
# pane line follows another line in a plugin prompt. After: the hooks' texts cover the pane prompt, the answer and the
# relay (whose hook verifies it), and a denied merge carries the posting rules; a grep that quotes that marker is no
# injection; the next merge passes. A third task's --land is denied without them: the approvals rules it got don't
# cover it. A session started before --since isn't read.
i=$home/.claude/projects/-x-inj; mkdir -p "$i"
P='{"type":"user","origin":{"kind":"plugin"},"timestamp":"%s","message":{"content":"The session-orchestration plugin sent a message:\\n%s"}}\n'
B='{"type":"assistant","timestamp":"%s","message":{"content":[{"type":"tool_use","id":"%s","name":"Bash","input":{"command":"%s"}}]}}\n'
R='{"type":"user","timestamp":"%s","message":{"content":[{"type":"tool_result","tool_use_id":"%s","is_error":%s,"content":"%s"}]}}\n'
H='{"type":"attachment","timestamp":"%s","attachment":{"type":"hook_additional_context","hookEvent":"UserPromptSubmit","content":["%s"]}}\n'
RELAY='{"type":"user","origin":{"kind":"peer"},"timestamp":"%s","message":{"content":"<cross-session-message from=\\"c\\">\\nAPPROVAL relayed from the user\\nQuote: yes\\nAction: merge"}}\n'
DENY='PreToolUse:Bash hook error: Blocked: name the repository'
MARK='The rules for these commands (worker.md, sent once per context):'
{ printf '{"type":"user","timestamp":"2026-12-01T10:00:00Z","message":{"content":"Act as a coordinator"}}\n'
  printf "$P" 2026-12-01T10:01:00Z 'Coordinator pane: the user ran the command session ab handed over for k (x)'
  printf "$B" 2026-12-01T10:02:00Z b1 'touch x'; printf "$R" 2026-12-01T10:02:01Z b1 false ok
  printf "$P" 2026-12-01T10:03:00Z 'Approval pane answer for k: Yes'
  printf '{"type":"assistant","timestamp":"2026-12-01T10:04:00Z","message":{"content":[{"type":"tool_use","id":"b2","name":"Read","input":{"file_path":"/p/relaying.md"}}]}}\n'
  printf "$B" 2026-12-01T10:05:00Z b3 '/p/session-status --relay k'; printf "$R" 2026-12-01T10:05:01Z b3 false ok
} > "$i/ii000001-0000.jsonl"
{ printf '{"type":"user","timestamp":"2026-12-02T10:00:00Z","message":{"content":"Work on K-1"}}\n'
  printf "$RELAY" 2026-12-02T10:01:00Z
  printf "$H" 2026-12-02T10:01:30Z 'relay rejected: no quote (merge)'
  printf "$B" 2026-12-02T10:02:00Z b4 'gh pr merge 5'; printf "$R" 2026-12-02T10:02:01Z b4 true "$DENY"
  printf "$B" 2026-12-02T10:03:00Z b5 'gh pr comment 5 --body-file b.md'; printf "$R" 2026-12-02T10:03:01Z b5 true "$DENY"
} > "$i/ii000002-0000.jsonl"
{ printf '{"type":"user","timestamp":"2026-12-12T10:00:00Z","message":{"content":"Act as a coordinator"}}\n'
  printf "$P" 2026-12-12T10:01:00Z 'Coordinator pane: the user ran the command session ab handed over for k (x)'
  printf "$H" 2026-12-12T10:01:01Z 'pane.md, sent once per context:\n\n# pane'
  printf "$B" 2026-12-12T10:02:00Z b6 'touch x'; printf "$R" 2026-12-12T10:02:01Z b6 false ok
  printf "$P" 2026-12-12T10:03:00Z 'Approval pane answer for k: Yes'
  printf "$H" 2026-12-12T10:03:01Z 'From /p/relaying.md (the rest: Grants), sent once per context:\n\n## Answers'
  printf "$B" 2026-12-12T10:05:00Z b7 '/p/session-status --relay k'; printf "$R" 2026-12-12T10:05:01Z b7 false ok
} > "$i/ii000003-0000.jsonl"
{ printf '{"type":"user","timestamp":"2026-12-12T10:00:00Z","message":{"content":"Work on K-2"}}\n'
  printf "$RELAY" 2026-12-12T10:01:00Z
  printf "$H" 2026-12-12T10:01:01Z 'From /p/worker.md, the rules for a relayed approval (sent once per context):\n\n## Approvals'
  printf "$H" 2026-12-12T10:01:30Z 'relay verified: merge'
  printf "$B" 2026-12-12T10:02:00Z b8 'git push'; printf "$R" 2026-12-12T10:02:01Z b8 false ok
  printf "$B" 2026-12-12T10:03:00Z b9 "grep -n 'sent once' f"; printf "$R" 2026-12-12T10:03:01Z b9 false "$MARK"
  printf "$B" 2026-12-12T10:04:00Z c1 'gh pr merge 5'; printf "$R" 2026-12-12T10:04:01Z c1 true "$DENY\\n\\n$MARK\\n\\n## Posting and merging"
  printf "$B" 2026-12-12T10:05:00Z c2 'gh pr merge 5 -R a/b'; printf "$R" 2026-12-12T10:05:01Z c2 false ok
} > "$i/ii000004-0000.jsonl"
sed 's/2026-12-01/2026-11-01/' "$i/ii000001-0000.jsonl" > "$i/ii000005-0000.jsonl"
{ printf '{"type":"user","timestamp":"2026-12-12T11:00:00Z","message":{"content":"Work on K-3"}}\n'
  printf "$RELAY" 2026-12-12T11:01:00Z
  printf "$H" 2026-12-12T11:01:01Z 'From /p/worker.md, the rules for a relayed approval (sent once per context):\n\n## Approvals'
  printf "$B" 2026-12-12T11:02:00Z c3 '/p/session-status --land o/r#5'; printf "$R" 2026-12-12T11:02:01Z c3 true "$DENY"
} > "$i/ii000006-0000.jsonl"
{ printf '{"type":"user","timestamp":"2026-12-03T10:00:00Z","message":{"content":"Act as a coordinator"}}\n'
  printf "$P" 2026-12-03T10:01:00Z 'Some line\nCoordinator pane: the user pressed a project action, Deploy'
  printf "$B" 2026-12-03T10:02:00Z c4 'touch x'; printf "$R" 2026-12-03T10:02:01Z c4 false ok
} > "$i/ii000007-0000.jsonl"
inj() { TZ=UTC HOME=$home CLAUDE_CONFIG_DIR=$home/.claude python3 -I "$here/retro.py" injections "$@" --project x-inj; }
out=$(inj --since 2026-11-20 --until 2026-12-13)
pick() { awk -F'\t' -v k="$1" -v c="$2" -v s="$3" '$1 == k && $2 == c && $3 == s' <<<"$out" | cut -f4-; }
head -1 <<<"$out" | grep -q 'sessions before 3 after 3,' || fail "injections: three sessions each side of the split, the older one left out" "$out"
for x in "before|pane.md after a Coordinator pane prompt|2	0	0	0%	0%" \
         "after|pane.md after a Coordinator pane prompt|1	0	1	0%	100%" \
         "before|relaying.md after an Approval pane answer prompt|1	1	1	100%	100%" \
         "after|relaying.md before the first --relay|1	0	1	0%	100%" \
         "before|worker.md after a relay block arrives [prompt]|1	0	0	0%	0%" \
         "after|worker.md after a relay block arrives [prompt]|2	0	2	0%	100%" \
         "before|worker.md before gh pr merge|1	0	0	0%	0%" \
         "after|worker.md before gh pr merge|1	0	1	0%	100%" \
         "after|worker.md at the first denied gated call|2	0	1	0%	50%" \
         "before|worker.md before a gh comment / --body-file post|1	0	0	0%	0%"; do
  IFS='|' read -r c s want <<<"$x"
  [ "$(pick coverage "$c" "$s")" = "$want" ] || fail "injections coverage: $c $s" "$out"
done
[ "$(pick outcome after 'repeat deny')" = $'covered\t1\t0\t0%\nnot\t1\t0\t0%' ] || fail "injections outcome: after repeat deny, by group" "$out"
for x in "before|repeat deny|not	1	1	100%" \
         "before|relay rejected (worker hook)|all	1	1	100%" "after|relay rejected (worker hook)|all	1	0	0%" \
         "before|relay written by hand|covered	1	0	0%" \
         "before|first action failed or approval re-asked|not	1	1	100%" "after|first action failed or approval re-asked|covered	2	1	50%" \
         "after|pressed again in 15 min or a hook denial|covered	1	0	0%" "before|post from --body-file /abs|not	1	1	100%"; do
  IFS='|' read -r c s want <<<"$x"
  [ "$(pick outcome "$c" "$s")" = "$want" ] || fail "injections outcome: $c $s" "$out"
done
# A post the hook timed out on is no denial: a row of its own, no denial to cover.
{ printf '{"type":"user","timestamp":"2026-12-12T12:00:00Z","message":{"content":"Work on K-4"}}\n'
  printf "$B" 2026-12-12T12:01:00Z c5 'gh pr comment 6 --body-file b.md'
  printf "$R" 2026-12-12T12:01:01Z c5 true "$DENY (hook timed out; blocking because onFailure is block)"
} > "$i/ii000008-0000.jsonl"
slow=$(inj --since 2026-11-20 --until 2026-12-13); rm "$i/ii000008-0000.jsonl"
grep -q $'^outcome\tafter\tgated call blocked by a hook timeout\tall\t3\t1\t33%$' <<<"$slow" &&
  grep -q $'^coverage\tafter\tworker.md at the first denied gated call\t2\t' <<<"$slow" || fail "injections: a hook timeout isn't a denial" "$slow"
[ "$(grep -c $'^bytes\tafter\t' <<<"$out")" = 4 ] && [ "$(pick bytes after worker.md#posting | cut -f1,3)" = $'1\t1' ] &&
  [ "$(pick bytes after worker.md#approvals | cut -f1,3)" = $'2\t2' ] &&
  grep -q $'^gate\tposting\t50%\t2\t0%\t-\twait$' <<<"$out" || fail "injections: bytes per doc (the grep isn't one) and a gate under n=30 waits" "$out"
out=$(inj --since 2026-11-20 --until 2026-12-12T10:02 | grep $'^coverage\tafter\t')
grep -q 'denied' <<<"$out" && fail "injections: --until cuts the transcript (the denial after it isn't seen)" "$out"
out=$(inj --sinc 2026-11-20 2>&1) && fail "injections: a misspelt option is refused" "$out"
out=$(cd "$here" && python3 -I -c 'import sys; sys.argv = ["r"]; sys.path.insert(0, "."); import retro as r
v = r.i_verdict
print(v(6, 40, 40, 40, 0, 40, 0), v(8, 40, 37, 29, 0, 40, 0), v(8, 40, 37, 40, 0, 40, 0), v(8, 40, 38, 40, 4, 40, 2),
      v(8, 40, 38, 40, 20, 40, 2), v(8, 40, 38, 40, 9, 40, 5), v(8, 40, 38, 40, 4, 0, 0), sep="|")')
[ "$out" = "wait|wait|fail: coverage|pass (check no new feedback case)|fail: outcome|pass (check no new feedback case)|wait: no baseline" ] ||
  fail "injections: the gate's verdicts (days, n, coverage, a baseline, a worse outcome only when over 5 points and significant)" "$out"

# Subagents and forks, in a home of their own: p0000001 (1M output, handed over before any edit) has a subagent whose
# request streams twice (2M final) and a fork subagent that copies p0000001's request beside its own (0.5M); the
# session fork p0000002 (made later) copies p0000001's lines beside its own request (0.3M). Each request counts once,
# in its own session: 3.5M and 0.3M, not 4.5M and 1.3M. context: p0000001's tool results by bytes, not the fork's copy.
h2=$tmp/h2; s2=$h2/.claude/projects/-x-proj; mkdir -p "$s2/p0000001-1111/subagents"
P1='{"uuid":"a1","type":"user","timestamp":"2026-10-12T14:00:00.000Z","message":{"content":"Work on SUB-1"}}'
P2='{"uuid":"a2","type":"assistant","timestamp":"2026-10-12T14:00:01.000Z","requestId":"pr1","message":{"usage":{"output_tokens":1000000},"content":[{"type":"tool_use","id":"ph","name":"Bash","input":{"command":"/p/session-status --handover --self"}},{"type":"tool_use","id":"pr","name":"Read","input":{"file_path":"/p/big.md"}}]}}'
P3="{\"uuid\":\"a3\",\"type\":\"user\",\"timestamp\":\"2026-10-12T14:00:02.000Z\",\"message\":{\"content\":[{\"type\":\"tool_result\",\"tool_use_id\":\"ph\",\"content\":\"$(printf 'y%.0s' {1..300})\"},{\"type\":\"tool_result\",\"tool_use_id\":\"pr\",\"content\":[{\"type\":\"text\",\"text\":\"$(printf 'x%.0s' {1..5000})\"}]}]}}"
printf '%s\n' "$P1" "$P2" "$P3" > "$s2/p0000001-1111.jsonl"
printf '%s\n' '{"uuid":"s1","type":"assistant","timestamp":"2026-10-12T14:01:00.000Z","requestId":"sr1","message":{"usage":{"output_tokens":10}}}' \
  '{"uuid":"s2","type":"assistant","timestamp":"2026-10-12T14:01:00.000Z","requestId":"sr1","message":{"usage":{"output_tokens":2000000}}}' > "$s2/p0000001-1111/subagents/agent-x.jsonl"
printf '%s\n' "$P1" "$P2" '{"uuid":"f1","type":"assistant","timestamp":"2026-10-12T14:02:00.000Z","requestId":"sr2","message":{"usage":{"output_tokens":500000}}}' > "$s2/p0000001-1111/subagents/agent-f.jsonl"
printf '%s\n' "$P1" "$P2" "$P3" '{"uuid":"g1","type":"assistant","timestamp":"2026-10-12T15:00:00.000Z","requestId":"fr1","message":{"usage":{"output_tokens":300000}}}' > "$s2/p0000002-2222.jsonl"
touch -t 202610120000 "$s2/p0000001-1111.jsonl"; touch -t 202610120100 "$s2/p0000002-2222.jsonl"   # the parent is the older (birth time, or mtime on Linux)
retro2() { TZ=UTC HOME=$h2 CLAUDE_CONFIG_DIR=$h2/.claude python3 -I "$here/retro.py" --until 2026-10-13T12:00:00 "$@"; }
mkdir -p "$tmp/w2"; retro2 sessions 7 > "$tmp/w2/sessions.tsv"; out=$(cat "$tmp/w2/sessions.tsv")
[ "$(row p0000001 | cut -f9)" = 3500000 ] && [ "$(row p0000002 | cut -f9)" = 300000 ] || fail "sessions: subagents' requests once each, a fork's copy not again" "$out"
out=$(retro2 waste "$tmp/w2" 7)
grep -q '^sessions 2 usd [0-9.]* out 3.8M ' <<<"$out" && grep -q '^self-handovers before any edit 1 sessions, tokens 3.5M .*: p0000001$' <<<"$out" ||
  fail "waste: subagents counted, a fork's copied handover and requests not" "$out"
retro2 spend 7 "$tmp/sp2" > /dev/null
out=$(awk -F'\t' 'NR > 1 {print $1, $2, $8}' "$tmp/sp2/spend-req.tsv" | sort)
[ "$out" = $'p0000001 0 1000000\np0000001 1 2000000\np0000001 1 500000\np0000002 0 300000' ] || fail "spend: subagents' requests once each, a fork's copy not again" "$out"
out=$(retro2 context 7)
grep -q $'^tools\tRead\t1\t5000$' <<<"$out" && grep -q $'^tools\tBash\t1\t300$' <<<"$out" &&
  [ "$(grep $'^tool\t' <<<"$out")" = $'tool\tp0000001\tRead\t5000\t/p/big.md\ntool\tp0000001\tBash\t300\tsession-status --handover --self' ] ||
  fail "context: tool results by bytes, per tool and each session's biggest" "$out"
# app: the coordinator app's own files in a state folder of its own (--state). Release aaaaaaa from before the window,
# bbbbbbb from 10-10, a rollback to aaaaaaa on 10-12; SECRET stands wherever a file holds text or an input. An unknown
# kind, an unknown field, a torn line and a row of the wrong shape are passed over.
as=$tmp/appstate; mkdir -p "$as/app" "$as/replies"
ts() { python3 -I -c 'import sys; from datetime import datetime; print(int(datetime.fromisoformat(sys.argv[1] + "+00:00").timestamp() * 1000))' "$1"; }
old=$(ts 2026-09-01T00:00:00) d10=$(ts 2026-10-10T12:00:00) d12=$(ts 2026-10-12T12:00:00)
printf '%s\n' "{\"t\":$old,\"k\":\"hello\",\"schema\":1,\"rel\":\"aaaaaaa\",\"why\":\"start\",\"acts\":[\"nav.never\"]}" > "$as/app/2026-09-01.jsonl"
u='"actor":"user","tab":"T1"'
{ echo "{\"t\":$d10,\"k\":\"hello\",\"schema\":1,\"rel\":\"bbbbbbb\",\"prev\":\"aaaaaaa\",\"why\":\"update\",\"acts\":[\"inbox.card.approve\",\"nav.never\",\"nav.new\"]}"
  r() { echo "{\"t\":$((d10 + $1)),\"rel\":\"bbbbbbb\",$2}"; }
  r 1000 "$u,\"k\":\"visit\",\"view\":\"sessions\",\"ms\":60000,\"shown\":[\"inbox.card.approve\",\"tree.role.open\"],\"used\":[\"tree.role.open\"],\"new_field\":\"SECRET\""
  r 2000 "$u,\"k\":\"visit\",\"view\":\"docs\",\"ms\":900,\"shown\":[\"SECRET words\"],\"used\":[]"
  r 3000 "$u,\"k\":\"visit\",\"view\":\"sessions\",\"ms\":120000,\"shown\":[\"inbox.card.approve\"],\"used\":[\"inbox.card.approve\"]"
  r 4000 "$u,\"k\":\"act\",\"act\":\"tree.role.open\",\"via\":\"key\""
  r 5000 "$u,\"k\":\"act\",\"act\":\"tree.role.close\",\"via\":\"mouse\""
  r 5500 "$u,\"auto\":true,\"k\":\"act\",\"act\":\"tree.role.open\",\"via\":\"mouse\""
  r 6000 "\"actor\":\"agent\",\"as\":\"scout\",\"k\":\"act\",\"act\":\"tree.role.open\",\"via\":\"mouse\""
  r 20000 "$u,\"k\":\"card\",\"id\":\"c1\",\"step\":\"seen\""
  r 25000 "$u,\"k\":\"card\",\"id\":\"c1\",\"step\":\"expand\""
  r 31000 "\"actor\":\"user\",\"k\":\"api\",\"action\":\"decide\",\"ms\":12,\"ok\":true,\"status\":200"
  r 32000 "\"actor\":\"user\",\"k\":\"api\",\"action\":\"decide\",\"ms\":40,\"ok\":false,\"status\":500"
  r 33000 '"actor":"anon","k":"refused","action":"send"'
  r 34000 '"actor":"user","k":"unread","role":"x-worker","kind":"worker","waited_ms":600000,"how":"opened"'
  r 35000 '"k":"error","line":"SECRET stack"'
  r 36000 "$u,\"k\":\"abandon\",\"what\":\"palette\",\"len\":\"1 to 20\",\"text\":\"SECRET\""
  r 37000 "$u,\"k\":\"dead\",\"path\":\"div#log > span\",\"moved\":true"
  r 38000 "$u,\"k\":\"from-a-newer-app\",\"text\":\"SECRET\""
  r 39000 "$u,\"k\":\"visit\",\"view\":[1],\"ms\":\"SECRET\",\"shown\":\"SECRET\""
  echo '{"t":"SECRET","k":"act"}'; echo '[1]'; echo '{"t":17,"k":'; } > "$as/app/2026-10-10.jsonl"
printf '%s\n' "{\"t\":$d12,\"k\":\"hello\",\"schema\":1,\"rel\":\"aaaaaaa\",\"why\":\"rollback\",\"acts\":[\"nav.never\"]}" \
  "{\"t\":$((d12 + 1000)),\"k\":\"api\",\"actor\":\"user\",\"action\":\"send\",\"ms\":5,\"ok\":true,\"status\":200,\"rel\":\"aaaaaaa\"}" > "$as/app/2026-10-12.jsonl"
c='"project":"/x","session":"s","sha256":"0","input":"SECRET"'
printf '%s\n' "{\"at\":\"2026-10-08T10:10:00.000Z\",\"asked\":\"2026-10-08T10:00:00.000Z\",\"tool\":\"AskUserQuestion\",\"allow\":true,\"answers\":{\"q\":\"SECRET\"},$c}" \
  "{\"id\":\"c1\",\"actor\":\"user\",\"at\":\"2026-10-10T12:00:30.000Z\",\"asked\":\"2026-10-10T12:00:10.000Z\",\"tool\":\"Bash\",\"allow\":false,\"text\":\"SECRET\",$c}" \
  "{\"at\":\"2026-10-10T13:00:00.000Z\",\"tool\":\"Bash\",\"allow\":false,\"text\":\"aborted\",$c}" \
  "{\"at\":\"2026-09-10T13:00:00.000Z\",\"asked\":\"2026-09-10T12:00:00.000Z\",\"tool\":\"Bash\",\"allow\":true,$c}" 'torn' > "$as/decisions.jsonl"
printf '\n## 2026-10-11T09:00:00.000Z · proj · sessions · no session · `div#log > b` "SECRET"\n\nSECRET words\n' > "$as/replies/ui-feedback.md"
out=$(retro app 7 --state "$as" 2>"$tmp/app.err") || fail "app: exit 0" "$(cat "$tmp/app.err")"
for want in $'card\tall\t2\t1\t310\t600\t1\t1\t1\t10\t10\t0\t1\t0' $'card\tpermission\t1\t0\t20\t20\t0\t1\t1\t10\t10\t0\t1\t0' \
  $'card\tquestion\t1\t1\t600\t600\t1\t0\t0\t-\t-\t0\t0\t0' $'act\ttree.role.open\t1\t1\t1\t2\t100\t' $'act\tinbox.card.approve\t2\t1\t0\t0\t-\t' \
  $'act\tnav.never\t0\t0\t0\t0\t-\t' $'view\tsessions\t2\t3.0\t90\t0' $'view\tdocs\t1\t0.0\t1\t1' $'unread\tworker\t1\t10\t10\t1\t0' \
  $'api\tdecide\t2\t0\t1\t26\t40' $'friction\trefused\tsend\t0\t1\t-\t' $'friction\tabandon\tpalette\t1\t0\t-\tlen 1-20' \
  $'friction\tdead\tdiv#log > span\t1\t0\t-\tunkeyed' $'friction\tundo-pair\ttree.role.open > tree.role.close\t1\t0\t1000\t' \
  $'release\tbbbbbbb\t2026-10-10\t1\tupdate 1\t2.00\t1\t0.50\t4\t0\t0.00' $'feedback\t2026-10-11T09:00\tproj\tsessions\t-\tdiv#log > b'; do
  grep -qxF "$want" <<<"$out" || fail "app: a row: $want" "$out"
done
grep -q SECRET <<<"$out$(cat "$tmp/app.err")" && fail "app: recorded text printed" "$out"
grep -q '^size: day files 0.00 MB (3 in .*/appstate/app), decisions.jsonl 0.00 MB$' "$tmp/app.err" || fail "app: the files' sizes" "$(cat "$tmp/app.err")"
grep -qx "running: aaaaaaa at the window's end" "$tmp/app.err" || fail "app: the running release, after a rollback" "$(cat "$tmp/app.err")"
# never and unshown need the page's rows for 30 days before: with one from 09-01 they show, in a 7-day window they don't
echo "{\"t\":$((old + 1)),\"rel\":\"aaaaaaa\",$u,\"k\":\"tab\"}" >> "$as/app/2026-09-01.jsonl"
for i in 1 2 3 4 5 6 7 8 9 10; do echo "{\"t\":$((d10 + 50000 + i)),\"rel\":\"bbbbbbb\",$u,\"k\":\"visit\",\"view\":\"v\",\"ms\":1,\"shown\":[\"top.idle\"],\"used\":[]}"; done >> "$as/app/2026-10-10.jsonl"
out=$(retro app 30 --state "$as" 2>/dev/null)
grep -qxF $'act\ttop.idle\t10\t0\t0\t0\t-\tnever' <<<"$out" && grep -qxF $'act\tnav.never\t0\t0\t0\t0\t-\tunshown' <<<"$out" || fail "app: never and unshown over 30 days" "$out"
grep -q $'^act\tnav.new\t.*unshown$' <<<"$out" && fail "app: a control newer than the window isn't unshown" "$out"
cp -R "$as" "$tmp/appdel"; echo "{\"t\":$((d12 + 2000)),\"k\":\"deleted\",\"actor\":\"user\",\"from\":$old,\"to\":$d10}" >> "$tmp/appdel/app/2026-10-12.jsonl"
out=$(retro app 30 --state "$tmp/appdel" 2>/dev/null); grep -q $'\tnever$\|\tunshown$' <<<"$out" && fail "app: no flag once rows were deleted" "$out"
out=$(retro app 7 --state "$as" 2>/dev/null); grep -q $'\tnever$\|\tunshown$' <<<"$out" && fail "app: no flag on 7 days" "$out"
# --since-rel: from bbbbbbb's start, without the rollback's rows (send) or the card before it
out=$(retro app 7 --state "$as" --since-rel bbbbbbb0123 2>/dev/null)
grep -q $'^card\tall\t1\t0\t20\t' <<<"$out" && ! grep -q $'^api\tsend\|^release\taaaaaaa' <<<"$out" || fail "app: --since-rel" "$out"
# unmeasured: exit 2 and why, never a zero; the cards still print where they can
unm() { local rc=0; out=$(retro app "${@:2}" 2>&1) || rc=$?; [ "$rc" = 2 ] && grep -q "^unmeasured: $1" <<<"$out" || fail "app: unmeasured: $1" "$rc $out"; }
unm 'no hello from release ccccccc' 7 --state "$as" --since-rel ccccccc; grep -q '^card' <<<"$out" && fail "app: no cards without the release" "$out"
unm 'no row in the window' 0.01 --state "$as"
echo "{\"t\":$((old + 2)),\"k\":\"pause\",\"actor\":\"user\"}" >> "$as/app/2026-09-01.jsonl"
unm 'recording was paused for the whole window' 7 --state "$as"; grep -q $'^card\tall\t2\t' <<<"$out" && ! grep -q '^api\|^release' <<<"$out" || fail "app: paused: the cards only" "$out"
echo "{\"t\":$((d12 + 5000)),\"k\":\"hello\",\"schema\":2,\"rel\":\"ddddddd\"}" >> "$as/app/2026-10-12.jsonl"
unm 'journal schema 2' 7 --state "$as"
rm -r "$as/app"; unm 'no day files in ' 7 --state "$as"; grep -q $'^card\tall\t2\t1\t310\t600\t1\t1\t-\t-\t-\t-\t-\t-$' <<<"$out" || fail "app: the cards without day files" "$out"
rm "$as/decisions.jsonl" "$as/replies/ui-feedback.md"; unm 'no day files in ' 7 --state "$as"; grep -q 'not measured: card' <<<"$out" && ! grep -q '^#' <<<"$out" || fail "app: nothing there" "$out"
# the Update lag, from a first offer before the window, ends with its release, whose visit may close after the restart;
# a paused stretch isn't a release's day; a schema 2 stretch before the window is passed over
al=$tmp/applag; mkdir -p "$al/app"; H=3600000
lag() { # HOURS-FROM-d10 JSON
  echo "{\"t\":$((d10 + $1 * H)),$2}"; }
top="$u,\"k\":\"visit\",\"view\":\"v\",\"shown\":[\"top.update\"]"
{ lag -960 '"k":"hello","schema":2,"rel":"eeeeeee"'; lag -950 "$top,\"ms\":1,\"used\":[]"
  lag -940 '"k":"hello","schema":1,"rel":"aaaaaaa"'; lag -240 "$top,\"ms\":0,\"used\":[]"; lag -200 "$top,\"ms\":0,\"used\":[]"
  lag 0 '"k":"hello","schema":1,"rel":"bbbbbbb"'; lag 1 "$top,\"ms\":$((2 * H)),\"used\":[\"top.update\"]"
  lag 2 '"k":"pause","actor":"user"'; lag 26 '"k":"resume","actor":"user"'; lag 30 '"k":"error","line":"x"'; lag 31 '"k":"error","line":"x"'
  lag 40 "$top,\"ms\":0,\"used\":[]"; lag 48 '"k":"hello","schema":1,"rel":"ccccccc"'
  lag 50 "$top,\"ms\":0,\"used\":[]"; lag 51 "$top,\"ms\":0,\"used\":[\"top.update\"]"; } > "$al/app/2026-10-10.jsonl"
out=$(retro app 7 --state "$al" 2>&1) || fail "app: an old schema 2 stretch is passed over" "$out"
# lags of 241 h and 1 h: their median is 121 h
grep -qxF $'friction\tupdate-lag\ttop.update\t2\t0\t435600000\t' <<<"$out" || fail "app: the Update lag" "$out"
grep -q $'^release\tbbbbbbb\t.*\t1.00\t2\t2.00\t' <<<"$out" || fail "app: errors a day without the paused day" "$out"
# with no --state: the app's folder in the home, the day files beside the plugin's usage log, every project's replies
hs=$home/.local/state; mkdir -p "$hs/session-orchestration/app" "$hs/session-orchestration/projects/-x/replies"
echo "{\"t\":$d12,\"k\":\"hello\",\"schema\":1,\"rel\":\"aaaaaaa\",\"why\":\"start\"}" > "$hs/session-orchestration/app/2026-10-12.jsonl"
printf '## 2026-10-12T13:00:00.000Z · docs · r1 · `a`\n' > "$hs/session-orchestration/projects/-x/replies/ui-feedback.md"
out=$(XDG_STATE_HOME= HIVEMIND_STATE= HIVEMIND_REPLIES= retro app 2>/dev/null) || fail "app: the default folders" "$out"
grep -q $'^release\taaaaaaa\t' <<<"$out" && grep -qxF $'feedback\t2026-10-12T13:00\t-\tdocs\tr1\ta' <<<"$out" || fail "app: the default folders" "$out"
rm -r "$hs/session-orchestration"
grep -q 'decisions\.jsonl\|ui-feedback\|session-orchestration/app' "$here/waste-batch.py" && fail "waste-batch.py reads the app's files" ""

# A fork's copy of a refused 20-minute gh call and of a verified relay: each counted once, in the parent.
h4=$tmp/h4; s4=$h4/.claude/projects/-x-proj; mkdir -p "$s4"
cat > "$s4/k0000001-1111.jsonl" <<'EOF'
{"uuid":"k1","type":"user","timestamp":"2026-10-12T14:00:00.000Z","message":{"content":"Work on SUB-2"}}
{"uuid":"k2","type":"assistant","timestamp":"2026-10-12T14:00:01.000Z","requestId":"kr1","message":{"usage":{"output_tokens":10},"content":[{"type":"tool_use","id":"kg","name":"Bash","input":{"command":"gh pr merge 7"}}]}}
{"uuid":"k3","type":"user","timestamp":"2026-10-12T14:20:01.000Z","permissionDecision":{"decision":"reject","source":"hook","reasonType":"hook"},"message":{"content":[{"type":"tool_result","tool_use_id":"kg","is_error":true,"content":"blocked"}]}}
{"uuid":"k4","type":"attachment","timestamp":"2026-10-12T14:21:00.000Z","attachment":{"type":"hook_additional_context","content":["relay verified: merge o/r#1 (boss)"]}}
EOF
cp "$s4/k0000001-1111.jsonl" "$s4/k0000002-2222.jsonl"
echo '{"uuid":"k5","type":"user","timestamp":"2026-10-12T15:00:00.000Z","message":{"content":"go on"}}' >> "$s4/k0000002-2222.jsonl"
touch -t 202610120000 "$s4/k0000001-1111.jsonl"; touch -t 202610120100 "$s4/k0000002-2222.jsonl"
retro4() { TZ=UTC HOME=$h4 CLAUDE_CONFIG_DIR=$h4/.claude python3 -I "$here/retro.py" --until 2026-10-13T12:00:00 "$@"; }
mkdir -p "$tmp/w4"; retro4 events 7 > "$tmp/w4/events.tsv" 2>/dev/null; retro4 waits 7 5 > "$tmp/w4/waits.tsv" 2>/dev/null; retro4 sessions 7 > "$tmp/w4/sessions.tsv"
[ "$(cut -f1,3 "$tmp/w4/events.tsv" | grep deny)" = $'k0000001\tdeny' ] && grep -q $'^k0000002\t.*\thuman\tgo on' "$tmp/w4/events.tsv" ||
  fail "events: a fork's copied lines count once, its own stay" "$(cat "$tmp/w4/events.tsv")"
[ "$(grep -c '^k000' "$tmp/w4/waits.tsv")" = 1 ] || fail "waits: a fork's copied wait counts once" "$(cat "$tmp/w4/waits.tsv")"
out=$(retro4 waste "$tmp/w4" 7)
grep -q '^relays verified 1 rejected 0 sessions 1 ' <<<"$out" || fail "waste: a fork's copied relay counts once" "$out"
retro4 spend 7 "$tmp/sp4" > /dev/null
[ "$(grep -c $'\tgh\t' "$tmp/sp4/spend-ev.tsv")" = 1 ] || fail "spend: a fork's copied gh call counts once" "$(cat "$tmp/sp4/spend-ev.tsv")"

# Gemini runs, a coordinator app's sessions and merges on the host, in a home of their own. Each session costs $4 (1M
# opus 5.5 input): m made o/proj#1 and o/other#5, r reviewed Gemini's #2, c coordinates in the app, f did a task started
# as Gemini, a1 and a2 are app builds (one ends on `done:`, one says DONE and has a `done:` line in the middle).
h3=$tmp/h3; s3=$h3/.claude/projects/-x-proj; g3=$h3/.cache/session-status/agy; mkdir -p "$s3" "$g3" "$h3/state/session-orchestration"
retro3() { TZ=UTC HOME=$h3 CLAUDE_CONFIG_DIR=$h3/.claude XDG_STATE_HOME=$h3/state python3 -I "$here/retro.py" --until 2026-10-13T12:00:00 "$@"; }
# ses ID NAME ENTRY PROMPT: a session's name and first prompt; req ID HH:MM TOKENS STOP CONTENT_JSON: a request of it
ses() { jq -nc --arg n "$2" '{type: "agent-name", agentName: $n}'
  jq -nc --arg e "$3" --arg p "$4" '{type: "user", entrypoint: $e, cwd: "/x/proj", timestamp: "2026-10-12T12:00:10.000Z", message: {content: $p}}'; } > "$s3/$1-1111.jsonl"
req() { jq -nc --arg r "$1-$2" --arg t "2026-10-12T$2:00.000Z" --argjson n "$3" --arg s "$4" --argjson c "$5" \
  '{type: "assistant", timestamp: $t, requestId: $r, effort: "medium", message: {model: "claude-opus-5-5", stop_reason: $s, usage: {input_tokens: $n}, content: $c}}' >> "$s3/$1-1111.jsonl"; }
res() { jq -nc --arg t "2026-10-12T$2:30.000Z" --arg i "$3" --argjson e "$4" --argjson c "$5" --argjson u "${6:-null}" \
  '{type: "user", timestamp: $t, toolUseResult: $u, message: {content: [{type: "tool_result", tool_use_id: $i, is_error: $e, content: $c}]}}' >> "$s3/$1-1111.jsonl"; }
bash_() { jq -nc --arg i "$1" --arg c "$2" '[{type: "tool_use", id: $i, name: "Bash", input: {command: $c}}]'; }
ses m0000001 proj-fix-thing cli 'Work on ABC-1'
req m0000001 12:01 1000000 tool_use "$(bash_ m1 'gh pr merge 1 -R o/proj')"; res m0000001 12:01 m1 false '"merged"'
req m0000001 12:02 0 tool_use "$(bash_ m2 'gh pr merge 5 -R o/other')"; res m0000001 12:02 m2 false '"merged"'
req m0000001 12:03 0 tool_use "$(bash_ m3 'gh pr view 9 -R o/proj')"; res m0000001 12:03 m3 true '"Exit code 1\nGraphQL: no pull request /home/u/deep/er/x.md"'
req m0000001 12:04 0 tool_use "$(bash_ m4 'gh pr checks 9 -R o/proj')"; res m0000001 12:04 m4 true '"Exit code 8"'
req m0000001 12:05 0 tool_use "$(bash_ m5 '/p/session-status --relay ABC-1')"; res m0000001 12:05 m5 false '"ok"'
req m0000001 12:06 0 tool_use "$(bash_ m6 'cat /home/u/.local/state/session-orchestration/projects/-x-proj/pending.md')"; res m0000001 12:06 m6 false '"oooooooooooooooooooooooooooooo"'
req m0000001 12:07 0 tool_use '[{"type":"tool_use","id":"m7","name":"Read","input":{"file_path":"/home/u/a/long/folder/of/screenshots/that/fills/sixty/characters/shot-1.png"}}]'
res m0000001 12:07 m7 false "$(jq -nc --arg d "$(printf 'A%.0s' {1..9000})" '[{type: "image", source: {data: $d}}]')" '{"file":{"dimensions":{"originalWidth":1000,"originalHeight":750}}}'
ses r0000001 x-review-proj-2-r1-prev-3 cli 'Review the PR'
req r0000001 12:01 1000000 tool_use '[{"type":"tool_use","id":"r1","name":"mcp__session-orchestration__reply","input":{"text":"approve","done":"report"}}]'; res r0000001 12:01 r1 false '"sent"'
ses c0000001 boss sdk-ts 'Act as a coordinator'
jq -nc --arg x "Start context, part 1: $(printf 'c%.0s' {1..2373})" '{type: "attachment", timestamp: "2026-10-12T12:00:11.000Z", attachment: {type: "hook_additional_context", content: [$x]}}' >> "$s3/c0000001-1111.jsonl"
req c0000001 12:01 400000 tool_use "$(bash_ c1 ls)"; res c0000001 12:01 c1 false '"x"'
req c0000001 12:02 500000 end_turn '[{"type":"text","text":"Started."}]'
echo '{"type":"user","timestamp":"2026-10-12T12:03:00.000Z","message":{"content":"Another Claude session sent a message:\n<cross-session-message from=\"m\">hi</cross-session-message>"}}' >> "$s3/c0000001-1111.jsonl"
req c0000001 12:04 100000 end_turn '[{"type":"text","text":"ok"}]'
# d's first turn is one request; v reviews another repo's #2, w ours by number alone; e, started in another folder, merges o/proj#9
ses d0000001 boss2 sdk-ts 'Act as a coordinator'; req d0000001 12:01 0 end_turn '[{"type":"text","text":"Started."}]'
req d0000001 12:05 0 end_turn '[{"type":"text","text":"ok"}]'
ses v0000001 x-review-other-2 cli 'Review the PR'; req v0000001 12:01 0 end_turn '[{"type":"text","text":"x"}]'
ses w0000001 x-review-2-prev-1 cli 'Review the PR'; req w0000001 12:01 0 end_turn '[{"type":"text","text":"x"}]'
ses e0000001 far cli 'Work on ABC-9'
sed 's#"/x/proj"#"/x/org"#' "$s3/e0000001-1111.jsonl" > "$tmp/e" && mv "$tmp/e" "$s3/e0000001-1111.jsonl"
req e0000001 12:01 0 tool_use "$(bash_ e1 'gh pr merge 9 -R o/proj')"; res e0000001 12:01 e1 false '"merged"'
ses f0000001 gem-fell cli 'Work on ABC-2'; req f0000001 12:01 1000000 end_turn '[{"type":"text","text":"x"}]'
ses i0000001 gem-idle cli 'Work on ABC-3'
ses a1000001 app-ok sdk-ts 'Build it'; req a1000001 12:01 1000000 end_turn '[{"type":"text","text":"Merged.\ndone: PR 1"}]'
ses a2000001 app-no sdk-ts 'Fix the thing'; req a2000001 12:01 1000000 end_turn "$(jq -c '. + [{type: "text", text: "DONE\ndone: tests\nstill open: the fix"}]' <<<"$(bash_ a2 '/p/session-status --start')")"
# gem-a's report links its PR after another; gem-b's doesn't, its transcript names the merge last (its root is a parent folder); gem-c says merged of the PR m merged.
# Pool: gem-a 4 to 7 and gem-b 5 to 9 overlap (5 points, not 7); gem-c 1 to 2 after the weekly reset (1 more).
gem() { printf 'x · branch x · merged\n%s\n' "$2" > "$g3/$1.md"
  jq -nc --arg n "$1" --arg r "$g3/$1.md" --argjson at "$3" --argjson u "$4" '{name: $n, kind: "build", model: "gemini-4-neon", effort: "high", root: "/x/proj", report: $r, at: $at, u0: $u}' > "$g3/$1.meta"
  echo "{\"status\":\"SUCCESS\",\"rc\":0,\"at\":$5,\"u1\":$6}" > "$g3/$1.end"; }
gem gem-a $'Follows https://github.com/o/proj/pull/30\nPR: https://github.com/o/proj/pull/2' 1791806400 4 1791807600 7
gem gem-b '' 1791807000 5 1791808200 9
printf '{"type":"assistant","message":{"content":"Approval ask\\nAction: merge o/proj#%s"}}\n' 1 3 > "$g3/gem-b.transcript.jsonl"
jq -c '.root = "/x" | .wt = "/x/proj/.worktrees/gem-b"' "$g3/gem-b.meta" > "$g3/b" && mv "$g3/b" "$g3/gem-b.meta"
gem gem-c 'https://github.com/o/proj/pull/1' 1791810000 1 1791811200 2
echo '{"type":"user","origin":{"kind":"peer","from":"uds:agy-run","name":"coord","body":"yes"},"message":{"content":"yes"}}' > "$g3/gem-c.transcript.jsonl"
# ABC-1-gem ended on `done`, its PR #10 merged on the host; gem-old was killed long before the window, with no end
gem ABC-1-gem '' 1791810000 null 1791811200 null; printf 'x · branch x · done\n' > "$g3/ABC-1-gem.md"
gem gem-old '' 1788000000 null 0 0; rm "$g3/gem-old.end"
# gem-num's first line numbers its PR (m's #1 too), after a link to another
gem gem-num 'Follows https://github.com/o/proj/pull/30' 1788000000 null 1791811200 null
sed 's/· merged$/· PR #1 merged/' "$g3/gem-num.md" > "$g3/b" && mv "$g3/b" "$g3/gem-num.md"
for x in gem-fell:gemini-4-neon:high gem-idle:gemini-4-neon:high app-ok:opus:low app-no:opus:low; do IFS=: read -r n m e <<<"$x"
  echo "{\"t\":1791806400,\"k\":\"start\",\"what\":\"build\",\"model\":\"$m\",\"effort\":\"$e\",\"sess\":\"$(h "$n")\"}"; done > "$h3/state/session-orchestration/usage.jsonl"
# Merged on the host: #4 from m's branch, #5 from its key's; not another branch's (#6), one before the window (#7) or a
# fork's (#8). #1 to #3 are counted already.
jq -nc '[[1, "proj-fix-thing"], [2, "gem-a"], [3, "proj-fix-thing"], [4, "proj-fix-thing"], [5, "ABC-1-more"], [6, "other"], [7, "proj-fix-thing", "2026-09-01"], [8, "proj-fix-thing", null, true], [9, "far-off"], [10, "ABC-1-gem"]]
  | map({number: .[0], headRefName: .[1], title: "t", reviews: [], isCrossRepository: (.[3] // false), createdAt: "2026-08-31T12:00:00Z", mergedAt: "\(.[2] // "2026-10-12")T12:30:00Z"})' > "$tmp/prs3.json"
mkdir -p "$tmp/w3"; retro3 sessions 7 > "$tmp/w3/sessions.tsv"
retro3 units 7 --prs "$tmp/prs3.json" --repo o/proj > "$tmp/w3/units.tsv" 2> "$tmp/w3/units.txt" || true
out=$(cat "$tmp/w3/units.tsv" "$tmp/w3/units.txt")
[ "$(grep $'^merge\t' <<<"$out" | cut -f2,3 | sort | tr '\t\n' ' ;')" = 'o/other#5 m0000001;o/proj#1 m0000001;o/proj#10 gemini;o/proj#2 gemini;o/proj#3 gemini;o/proj#4 host;o/proj#5 host;o/proj#9 e0000001;' ] ||
  fail "units: merges a Gemini run's report (or its approval's Action) says, and the host's from a session's branch, each once" "$out"
grep -q '^usd=24 .*merge=8 per_claude_merge=4.8 .*merge_gemini=3 merge_host=2 merge_ran=3 rates=[0-9a-f]*$' <<<"$out" || fail "units: Gemini's merges don't divide the Claude \$" "$out"
out=$(retro3 merges "$tmp/w3" "$tmp/prs3.json" 7 o/proj 2>&1) || true
grep -qF 'Claude $ per Claude-merged PR (sessions started in proj): 6.00 ($24.00, rates '"$rates"', n=4, 1 of them in other repos; 1 more merged by sessions started elsewhere, left out with their $)' <<<"$out" &&
  grep -qF "Gemini, apart: merged 3, runs 5, weekly pool used ~6% (read on 3); its Claude-side overhead, inside the Claude \$ above: reviewing \$4.00 (2 sessions), coordinating a share of the coordinators' \$4.00" <<<"$out" &&
  grep -q '^quality gemini n=3: ' <<<"$out" || fail "merges: Claude \$ per Claude-merged PR, Gemini apart with its pool share and overhead" "$out"
out=$(retro3 kinds 7)
grep -q $'^build\tgemini-4-neon>opus\tmedium\t1\t1\t4.0\t' <<<"$out" && grep -q $'^build\tgemini-4-neon\thigh\t1\t0\t' <<<"$out" && ! grep -qF '>?' <<<"$out" ||
  fail "kinds: a Gemini start a Claude session did is Claude's; one whose session made no request is unjoined" "$out"
grep -q $'^build\topus\tlow\t2\t2\t8.0\t4.0\t0.50\t' <<<"$out" || fail "kinds: an app session's done line counts (not DONE)" "$out"
out=$(retro3 start 7)
[ "$(grep -v -e '^target' -e '^rest' -e '^calls' <<<"$out" | awk -F'\t' '{print $1, $4, $6, $(NF-1), $NF}' | sed -n '1,/^median/p' | grep -v '^median')" = $'session reqs after_start injected start_ctx\nc0000001 2 500000 1000 injected\nd0000001 1 0 0 none' ] ||
  fail "start: the injected context's tokens, an app coordinator's Start ends with its first turn (one request too), a named worker is no coordinator" "$out"
out=$(retro3 context 7)
grep -q $'^tool\tm0000001\tRead\t2600\t….*/shot-1.png$' <<<"$out" && grep -q $'\tBash\t30\tcat pending.md$' <<<"$out" ||
  fail "context: an image by its tokens, a path's end kept" "$out"
out=$(retro3 spend 7 "$tmp/sp3")
grep -q '^| GraphQL: no pull request x.md | 1' <<<"$out" && grep -q '^| Exit code 8, no output | 1' <<<"$out" || fail "spend: why gh calls failed" "$out"
out=$(retro3 usage 30)
grep -q $'^flag\tapproval relay\t1\t' <<<"$out" && ! grep -q $'^doc\tpending.md\t[1-9]' <<<"$out" || fail "usage: an approval relay row; the state folder's files are no docs" "$out"
# every button name register.tsx logs as a literal (logPress's, or claimAndSubmit's label) has its row
names=$(grep -E "(logPress|claimAndSubmit)\(\\$" "$here/../../hooks/register.tsx" | sed -E 's/.*(logPress|claimAndSubmit)\(\$//' |
  grep -oE "'[A-Z][^']*'" | tr -d "'" | sort -u)
grep -qx 'Withdraw feature' <<<"$names" && grep -qx 'Approval answer all' <<<"$names" || fail "usage: register.tsx's button names not found" "$names"
while IFS= read -r x; do slug=$(tr 'A-Z ' 'a-z-' <<<"$x")
  grep -q $'^press\t'"$slug"$'\t' <<<"$out" || fail "usage: no press row for $x (register.tsx USAGE_EXTRA)" "$(grep '^press' <<<"$out")"
done <<<"$names"

# splits: SPLIT-1's own session ran `--plan --check` (split: yes, 10:01) and led; c2 ran 10:02 to 10:26, part 1 waited
# 10:25 to 10:27 around its end and opened the PR at 10:30: 30 min and $10 ($5 a part; the $5 after the PR left out), one
# session est. 30 + 24 - 2 = 52. SPLIT-9 printed yes and never started c2; SPLIT-8 printed no.
sp=$home/.claude/projects/-x-splits; mkdir -p "$sp"
split() {   # split N SEAM: task SPLIT-N's two transcripts
  local d=2026-10-12T10 m='{"model":"claude-opus-5","usage":{"input_tokens":1000000}'
  call() { printf '{"type":"assistant","timestamp":"%s:%s:00.000Z","requestId":"%s","message":%s,"content":[{"type":"tool_use","id":"%s","name":"Bash","input":{"command":"%s"}}]}}\n' "$d" "$1" "$2" "$3" "$2" "$4"; }
  res() { printf '{"type":"user","timestamp":"%s:%s:00.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"%s","content":"%s"}]}}\n' "$d" "$1" "$2" "$3"; }
  { printf '{"type":"user","timestamp":"%s:00:00.000Z","message":{"content":"Session task: SPLIT-%s"}}\n' "$d" "$1"
    call 01 "a$1" "$m" "session-status --plan R/SPLIT-$1.md --check"; res 01 "a$1" 'split: yes · 2 parts (60K, 50K)'
    res 25 x x; res 27 x x
    call 29 "b$1" '{"usage":{}' 'git push && gh pr create --fill'; res 30 "b$1" "https://github.com/x/y/pull/$1"
    printf '{"type":"assistant","timestamp":"%s:50:00.000Z","requestId":"c%s","message":%s,"content":[{"type":"text","text":"Seam findings: %s"}]}}\n' "$d" "$1" "$m" "$2"
  } > "$sp/5111111$1-1.jsonl"
  { printf '{"type":"user","timestamp":"%s:02:00.000Z","message":{"content":"Session task: SPLIT-%s\\nChunk: SPLIT-%s/2"}}\n' "$d" "$1" "$1"
    call 26 "d$1" "$m" ls; } > "$sp/5222222$1-1.jsonl"
}
split 1 2; split 9 0; rm "$sp/52222229-1.jsonl"; split 8 0; sed -i.bak 's/split: yes/split: no/' "$sp/51111118-1.jsonl"; rm "$sp"/*.bak
out=$(retro splits)
[ "$(grep -v -e '^key' -e '^replay' -e '^rates' <<<"$out")" = $'SPLIT-1\t2026-10-12T10:00\t30.0\t10.00\t52.0\t42%\t2\t51111111\t52222221\nmedian\t-\t30.0\t10.00\t-\t42%\t2\t-\t-\ntrial: 1 of 5 splits with a PR, no recommendation yet' ] ||
  fail "splits: one split measured to its PR" "$out"
for n in 2 3 4 5; do split $n 3; done
sed -i.bak 's/Seam findings: 3/done/' "$sp/51111115-1.jsonl"; rm "$sp"/*.bak
out=$(retro splits); grep -q '^recommend: keep the split rule .*; 1 of 5 without a seam count$' <<<"$out" || fail "splits: 5 splits, keep" "$out"
for n in 1 2 3 4 5; do split $n 4; done
out=$(retro splits); grep -q '^recommend: remove ' <<<"$out" || fail "splits: 5 splits, more seam findings than the replay's" "$out"
# A design session of the same task that ended before the check, a coordinator's check, and a part 2 that commits at 10:10
# and answers a message at 10:40, change nothing but part 2's end (part 1 waits 10:09 to 10:11): 30 + 8 - 2 = 36. A part 2 on Gemini is named, not counted.
rm "$sp"/*; split 1 2
printf '{"type":"user","timestamp":"2026-10-11T10:00:00.000Z","message":{"content":"Session task: SPLIT-1"}}\n{"type":"assistant","timestamp":"2026-10-11T11:00:00.000Z","requestId":"e1","message":{"usage":{"input_tokens":1000000}}}\n' > "$sp/53333331-1.jsonl"
sed -i.bak 's/"Session task: SPLIT-1"/"Session task: SPLIT-1\\nSupersedes: 53333331"/' "$sp/51111111-1.jsonl"
d=2026-10-12T10 call 10 g1 '{"usage":{}' 'git add -A && git commit -qm x' >> "$sp/52222221-1.jsonl"; sed -i.bak 's/T10:26:00/T10:40:00/' "$sp/52222221-1.jsonl"; rm "$sp"/*.bak
{ d=2026-10-12T10 res 09 x x; d=2026-10-12T10 res 11 x x; } >> "$sp/51111111-1.jsonl"
split 7 0; rm "$sp/52222227-1.jsonl"; agyd=$home/.cache/session-status/agy; mkdir -p "$agyd"
echo '{"name":"SPLIT-7-c2","at":1791799400,"root":"/x","model":"gemini-4-neon"}' > "$agyd/SPLIT-7-c2.meta"
out=$(retro splits)
grep -q $'^SPLIT-1\t2026-10-12T10:00\t30.0\t5.00\t36.0\t17%\t2\t51111111\t52222221$' <<<"$out" || fail "splits: a design stage and part 2's idle time left out" "$out"
grep -q $'^SPLIT-7\t2026-10-12T10:01\t-\t-\t-\t-\t-\t51111117\tgemini$' <<<"$out" && grep -q '^trial: 1 of 5 .*; 1 more with a part on Gemini, not measured$' <<<"$out" ||
  fail "splits: a part on Gemini is named" "$out"
rm "$agyd/SPLIT-7-c2.meta"
# The session that ran the check hands over at 10:20 to one that opens the PR: both are part 1, which starts with the first.
rm "$sp"/*; split 1 2; s1=$sp/51111111-1.jsonl
{ printf '{"type":"user","timestamp":"2026-10-12T10:20:00.000Z","message":{"content":"Session task: SPLIT-1\\nSupersedes: 51111111"}}\n'; sed 1,5d "$s1"; } > "$sp/54444441-1.jsonl"
sed -i.bak '6,$d' "$s1"; rm "$sp"/*.bak
out=$(retro splits)
grep -q $'^SPLIT-1\t2026-10-12T10:00\t30.0\t10.00\t.*\t[^\t]*51111111[^\t]*\t52222221$' <<<"$out" && grep -q 54444441 <<<"$out" || fail "splits: the session that ran the check handed over, and is part 1 still" "$out"
rm -r "$sp"
echo ok
