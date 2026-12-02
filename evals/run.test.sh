#!/usr/bin/env bash
# Self-test for run.sh's per-rule summary (no model calls): bash evals/run.test.sh
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
eval "$(sed -n '/^summary() {/,/^}/p' "$here/run.sh")"
f=$(mktemp); trap 'rm -f "$f"' EXIT
cat > "$f" <<'EOF'
{"cases": [
  {"name": "defer-task-trigger-a", "arms": {"with": [{"score": 1}, {"score": 0}, {"score": 1}]}},
  {"name": "defer-task-trigger-not-asked", "arms": {"with": [{"score": 1}]}},
  {"name": "defer-task-not-b", "arms": {"with": [{"score": 1}, {"score": 1}, {"score": 1}]}},
  {"name": "friction-card-trigger-c", "arms": {"with": [{"score": 0}, {"score": null}, {"score": 1}]}},
  {"name": "friction-card-not-d", "arms": {"with": [{"score": 1, "card": true}, {"score": 1, "card": false}]}}
]}
EOF
got=$(summary "$f")
want=$'defer-task: trigger 3/4, not 3/3\nfriction-card: trigger 1/3, not 1/1, card 1/2'
[ "$got" = "$want" ] || { echo "FAIL: got"; echo "$got"; exit 1; }

# cards: a friction-card run with the hook's .card stamp in its kept dir is .card true, one without false; other
# rules' runs and a run with no kept dir (it errored) get no .card; every kept dir is deleted
eval "$(sed -n '/^cards() {/,/^}/p' "$here/run.sh")"
t=$(mktemp -d); trap 'rm -f "$f"; rm -rf "$t"' EXIT
for k in a b c; do mkdir -p "$t/$k/out" "$t/$k/sealed/home/.cache/session-status"; done
: > "$t/a/sealed/home/.cache/session-status/handoff-1.card"; : > "$t/c/sealed/home/.cache/session-status/handoff-2.card"
chmod 000 "$t/a/sealed"   # sealed as the eval leaves it
cat > "$f" <<EOF
{"cases": [
  {"name": "friction-card-trigger-x", "arms": {"with": [{"score": 1, "tracePath": "$t/a/out/trace.jsonl"},
    {"score": 1, "tracePath": "$t/b/out/trace.jsonl"},
    {"score": null, "tracePath": "$t/gone/out/trace.jsonl"}, {"score": null}]}},
  {"name": "defer-task-trigger-y", "arms": {"with": [{"score": 1, "tracePath": "$t/c/out/trace.jsonl"}]}}
]}
EOF
cards "$f"
got=$(jq -c '[.cases[].arms.with[].card]' "$f")
[ "$got" = '[true,false,null,null,null]' ] || { echo "FAIL: cards got $got"; exit 1; }
[ -z "$(ls "$t")" ] || { echo "FAIL: kept dirs left: $(ls "$t")"; exit 1; }
echo ok
