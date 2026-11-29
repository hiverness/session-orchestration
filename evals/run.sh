#!/usr/bin/env bash
# Trigger evals for the description-triggered rules: defer-task, project-memory and the reply card's
# "Friction: file a case". By hand only, never in CI: each run is a real model call (about $0.10-0.30).
#   evals/run.sh            the baseline: every case, 3 runs, one arm (--ablation none)
#   evals/run.sh --cut      per rule, its should-trigger cases against a copy with that rule cut
# Prints one line per rule: should-trigger and should-not-trigger runs passed. MODEL pins the model under test
# (default claude-opus-5-5) so a model rollout doesn't read as a description change.
# Cases: evals/<rule>/<trigger-*|not-*>/case.yaml, named <rule>-trigger-… or <rule>-not-…; results/ is gitignored.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
model=${MODEL:-claude-opus-5-5}
out=$repo/evals/results; mkdir -p "$out"; stamp=$(date +%Y%m%dT%H%M%S)

# eval DIR JSON [--case GLOB]: run DIR's suite, write its result to JSON (exit 1 = a case below 1.0, not an error)
eval_suite() {
  local dir=$1 json=$2; shift 2
  (cd "$dir" && claude plugin eval . --ablation none --runs 3 -j 4 --model "$model" --no-publish --trust-plugin \
    --json "$json" "$@") || [ $? -eq 1 ]
  # exit 1 is also a usage or sign-in error: only a written result counts
  jq -e .cases "$json" >/dev/null 2>&1 || { echo "run.sh: no eval result in $json" >&2; exit 1; }
}
# summary JSON: per rule, passed/total runs of its trigger-* and not-* cases (a run passes when it scores 1)
summary() {
  jq -r '[.cases[] | (.name | capture("^(?<rule>.+?)-(?<kind>trigger|not)-")) as $n
      | {rule: $n.rule, kind: $n.kind, runs: [.arms.with[] | .score == 1]}]
    | group_by(.rule)[] | . as $g | $g[0].rule + ": " + ([ "trigger", "not" ] | map(. as $k
      | [$g[] | select(.kind == $k) | .runs[]] | "\($k) \(map(select(.)) | length)/\(length)") | join(", "))' "$1"
}

case ${1:-} in ''|--cut) ;; *) echo "usage: evals/run.sh [--cut]" >&2; exit 2 ;; esac
if [ "${1:-}" != --cut ]; then
  eval_suite "$repo" "$out/baseline-$stamp.json"
  echo "baseline ($model):"; summary "$out/baseline-$stamp.json"
  exit
fi
t=; trap 'rm -rf "$t"' EXIT
for rule in defer-task project-memory friction-card; do
  t=$(mktemp -d); cp -R "$repo/plugins" "$repo/evals" "$t/"; rm -rf "$t/evals/results"
  case $rule in
    defer-task) rm -r "$t/plugins/project-memory/skills/defer-task" ;;
    project-memory) rm -r "$t/plugins/project-memory/skills/project-memory" ;;
    # the card's friction clause only: the project-memory skill's own description stays
    friction-card) perl -0pi -e 's/; and the moment you tell anyone.*?\(Friction: file a case\)//s' \
      "$t/plugins/session-orchestration/hooks/reply-card.txt"
      # set -e ignores a `!` pipeline, so fail by hand when the cut matched nothing
      if grep -q 'Friction: file a case' "$t/plugins/session-orchestration/hooks/reply-card.txt"; then
        echo "run.sh: the friction-card cut matched nothing in reply-card.txt" >&2; exit 1
      fi ;;
  esac
  eval_suite "$t" "$out/cut-$rule-$stamp.json" --case "$rule-trigger-*"
  echo "cut $rule ($model):"; summary "$out/cut-$rule-$stamp.json"
  rm -rf "$t"
done
