#!/usr/bin/env bash
# Trigger evals for the description-triggered rules: defer-task, project-memory and the reply card's friction
# clause (tell anyone of a workaround…: `feedback add`). By hand only, never in CI: each run is a real model call (about $0.10-0.30).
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
  # Bash is gated: granted only for the plugin's `feedback add` and `feedback seen` (the friction-card graders look
  # for one; it writes into the run's sandboxed home), so any other command is refused but still shows in the trace
  local fb=$dir/plugins/session-orchestration/skills/orchestrating-sessions/feedback
  # shortcut: a run that fails before cards() leaves its kept /tmp/e-* dirs (other evals' share the prefix, so no trap
  # deletes by name); delete them by hand when that happens
  (cd "$dir" && claude plugin eval . --ablation none --runs 3 -j 4 --model "$model" --no-publish --trust-plugin \
    --allow-tools "Bash($fb add:*)" "Bash($fb seen:*)" --keep-temp --json "$json" "$@") || [ $? -eq 1 ]
  # exit 1 is also a usage or sign-in error: only a written result counts
  jq -e .cases "$json" >/dev/null 2>&1 || { echo "run.sh: no eval result in $json" >&2; exit 1; }
  cards "$json"
}
# cards JSON: marks each friction-card run .card true/false, then deletes every kept run dir. The card is the
# context-watch hook's additionalContext, which the eval trace doesn't hold, so no grader sees it: its .card stamp
# in the run's sealed home does, as a proxy (the hook claims it just before it emits the card; it writes .kind
# detached, and a session that ends first never gets the card). A run with no kept dir (it errored) gets no .card.
cards() {
  local json=$1 p k got=$1.cards
  : > "$got"
  while IFS= read -r p; do
    k=${p%/out/trace.jsonl}; [ "$k" != "$p" ] && [ -d "$k" ] || continue
    chmod -R u+rwX "$k" 2>/dev/null || true   # the eval seals home/ and tmp/ (mode 000)
    if [ -n "$(find "$k/sealed/home/.cache/session-status" -name 'handoff-*.card' 2>/dev/null)" ]; then
      echo "1 $p"; else echo "0 $p"; fi >> "$got"
    rm -rf "$k"
  done < <(jq -r '.cases[].arms.with[].tracePath // empty' "$json")
  jq --rawfile d "$got" '($d | split("\n") | map(select(. != "") | {key: .[2:], value: startswith("1")}) | from_entries)
    as $d | .cases[] |= if (.name | startswith("friction-card-")) then .arms.with[] |= (if $d[.tracePath // ""] == null
    then . else .card = $d[.tracePath] end) else . end' "$json" > "$json.tmp"
  mv "$json.tmp" "$json"; rm -f "$got"
}
# summary JSON: per rule, passed/total runs of its trigger-* and not-* cases (a run passes when it scores 1). A run
# marked .card false never got the card, so it measures nothing and doesn't count; `card N/M` says how many did.
summary() {
  jq -r '[.cases[] | (.name | capture("^(?<rule>.+?)-(?<kind>trigger|not)-")) as $n
      | {rule: $n.rule, kind: $n.kind, runs: [.arms.with[] | select(.card != false) | .score == 1],
         cards: [.arms.with[] | .card | select(. != null)]}]
    | group_by(.rule)[] | . as $g | $g[0].rule + ": " + ([ "trigger", "not" ] | map(. as $k
      | [$g[] | select(.kind == $k) | .runs[]] | "\($k) \(map(select(.)) | length)/\(length)") | join(", "))
      + ([$g[].cards[]] | if length > 0 then ", card \(map(select(.)) | length)/\(length)" else "" end)' "$1"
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
    friction-card) perl -0pi -e 's/ The moment you tell\s+anyone of a workaround.*?feedback add`\.//s' \
      "$t/plugins/session-orchestration/hooks/reply-card.txt"
      # set -e ignores a `!` pipeline, so fail by hand when the cut matched nothing (the clause is the card's only
      # `feedback add`)
      if grep -q 'feedback add' "$t/plugins/session-orchestration/hooks/reply-card.txt"; then
        echo "run.sh: the friction-card cut matched nothing in reply-card.txt" >&2; exit 1
      fi ;;
  esac
  eval_suite "$t" "$out/cut-$rule-$stamp.json" --case "$rule-trigger-*"
  echo "cut $rule ($model):"; summary "$out/cut-$rule-$stamp.json"
  rm -rf "$t"
done
