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
  *workflows/test.yml/runs*branch=b*) jq -r "$q" <<<"{\"workflow_runs\":[{\"id\":$(cat "$D/newest")}]}" ;;
  *) echo "gh stub: unexpected $*" >&2; exit 1 ;;
esac
EOF
chmod +x "$t/bin/gh"
job() { printf '{"id":%s,"name":"%s","conclusion":"%s","steps":[%s]}' "$@"; }
# check WANT ATTEMPT JOB…: `rerun` or `no rerun` starts the output, and only a rerun posts
check() {
  local want=$1 try=$2 out posted=; shift 2
  (IFS=,; echo "{\"jobs\":[$*]}") > "$t/jobs"; rm -f "$t/posted"
  out=$(PATH="$t/bin:$PATH" D=$t GITHUB_REPOSITORY=o/r RUN_ID=42 RUN_ATTEMPT=$try BRANCH=b "$here/rerun-runnerless.sh")
  [ ! -e "$t/posted" ] || posted=1
  [ "${out%%:*}" = "$want" ] && [ "${posted:+rerun}" = "$([ "$want" != rerun ] || echo rerun)" ] ||
    { echo "rerun-runnerless.test: want '$want', got '$out', posted '${posted:-no}' for $*" >&2; exit 1; }
}
lost=$(job 1 'macos (2)' cancelled '') ok=$(job 2 'macos (1)' success '{}') sum=$(job 3 'shell (macos-latest)' failure '{}')
none='[{"message":"The job was not acquired by Runner of type hosted even after multiple attempts"}]'
echo "$none" > "$t/notes"; echo 42 > "$t/newest"
check rerun 1 "$ok" "$lost" "$sum" "$(job 4 triage failure '{}')"
check rerun 3 "$lost" "$sum"
check 'no rerun' 4 "$lost" "$sum"
check 'no rerun' 1 "$lost" "$sum" "$(job 5 'ubuntu (1)' failure '{}')"
check 'no rerun' 1 "$lost" "$sum" "$(job 5 'ubuntu (4)' cancelled '{},{}')"   # timed out
check 'no rerun' 1 "$ok" "$sum"
echo 43 > "$t/newest"; check 'no rerun' 1 "$lost" "$sum"; echo 42 > "$t/newest"
echo '[{"message":"Canceling since a higher priority waiting request exists"}]' > "$t/notes"; check 'no rerun' 1 "$lost" "$sum"
echo '[]' > "$t/notes"; check 'no rerun' 1 "$lost" "$sum"
echo 'rerun-runnerless.test: ok'
