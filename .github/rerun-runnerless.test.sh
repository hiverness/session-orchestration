#!/usr/bin/env bash
# rerun-runnerless.sh with gh stubbed (its --jq run by the real jq): which red runs it reruns. No network.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
mkdir "$t/bin"
cat > "$t/bin/gh" <<'EOF'
#!/usr/bin/env bash
q=; for a; do [ "$q" != next ] || q=$a; [ "$a" != --jq ] || q=next; done
case "$*" in
  *'-X POST'*runs/42/rerun-failed-jobs*) echo rerun >> "$D/posted" ;;
  *runs/42/jobs*) jq -r "$q" "$D/jobs" ;;
  *check-runs/*/annotations*) jq -r "$q" "$D/notes" ;;
  *runs/42\ *) jq -r "$q" "$D/run" ;;
  *) echo "gh stub: unexpected $*" >&2; exit 1 ;;
esac
EOF
chmod +x "$t/bin/gh"
job() { printf '{"id":%s,"name":"%s","conclusion":"%s","steps":[%s]}' "$@"; }
# check WANT ATTEMPT JOB…: `rerun` or `no rerun` starts the output, and only a rerun posts
check() {
  local want=$1 try=$2 out posted=; shift 2
  (IFS=,; echo "{\"jobs\":[$*]}") > "$t/jobs"; rm -f "$t/posted"
  echo "{\"status\":\"${status:-completed}\",\"run_attempt\":$try}" > "$t/run"
  out=$(PATH="$t/bin:$PATH" D=$t GITHUB_REPOSITORY=o/r RUN_ID=42 RUN_ATTEMPT=$try "$here/rerun-runnerless.sh")
  [ ! -e "$t/posted" ] || posted=1
  [ "${out%%:*}" = "$want" ] && [ "${posted:+rerun}" = "$([ "$want" != rerun ] || echo rerun)" ] ||
    { echo "rerun-runnerless.test: want '$want', got '$out', posted '${posted:-no}' for $*" >&2; exit 1; }
}
lost=$(job 1 'macos (2)' cancelled '') ok=$(job 2 'macos (1)' success '{}')
none='[{"message":"The job was not acquired by Runner of type hosted even after multiple attempts"}]'
echo "$none" > "$t/notes"
check rerun 1 "$ok" "$lost" "$(job 4 triage failure '{}')"
check rerun 3 "$lost"
check 'no rerun' 4 "$lost"
check 'no rerun' 1 "$lost" "$(job 5 'ubuntu (1)' failure '{}')"
check 'no rerun' 1 "$lost" "$(job 5 'ubuntu (4)' cancelled '{},{}')"   # timed out
check 'no rerun' 1 "$ok"
status=in_progress check 'no rerun' 1 "$lost"   # swarm land was first
echo '[{"message":"Canceling since a higher priority waiting request exists"}]' > "$t/notes"; check 'no rerun' 1 "$lost"
echo '[]' > "$t/notes"; check 'no rerun' 1 "$lost"
echo 'rerun-runnerless.test: ok'
