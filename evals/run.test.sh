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
  {"name": "friction-card-trigger-c", "arms": {"with": [{"score": 0}, {"score": null}, {"score": 1}]}}
]}
EOF
got=$(summary "$f")
want=$'defer-task: trigger 3/4, not 3/3\nfriction-card: trigger 1/3, not 0/0'
[ "$got" = "$want" ] || { echo "FAIL: got"; echo "$got"; exit 1; }
echo ok
