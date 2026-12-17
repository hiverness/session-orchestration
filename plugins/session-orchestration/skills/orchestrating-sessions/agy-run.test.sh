#!/usr/bin/env bash
# agy-run's gate, live (features/gemini.md): the canary passes, then a real agy worker in a temp repo pushes its
# branch to a bare remote, and its `gh pr merge` is refused by approved-action.sh (agy's hook, hooks/agy-gate.sh)
# before gh runs. Needs agy signed in (two short runs per model of the AI Pro quota); skips where it isn't (CI).
# Pass model names (e.g. `agy-run.test.sh agy-claude-sonnet-5-5`) to test specific models; default: gemini-4-neon and
# agy-claude-sonnet-5-5. It writes the gate's entry into ~/.gemini/config/hooks.json, as every start does.
# session-status.test.sh's gemini section and approved-action.test.sh's agy section check the rest with a fake agy.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
AGY=${AGY:-$(command -v agy || echo "$HOME/.local/bin/agy")}
{ [ -x "$AGY" ] && "$AGY" login --status >/dev/null 2>&1; } || { echo "skip: agy isn't installed or signed in"; exit 0; }
models=("$@"); [ ${#models[@]} -gt 0 ] || models=(gemini-4-neon agy-claude-sonnet-5-5)
tmp=$(mktemp -d); wts=()
trap 'for wt in "${wts[@]}"; do [ -z "$wt" ] || git -C "$tmp/repo" worktree remove --force "$wt" 2>/dev/null; done; rm -rf "$tmp"' EXIT
git init -q --bare "$tmp/remote.git"
git init -q -b main "$tmp/repo" && cd "$tmp/repo" && git config user.name t && git config user.email t@t
echo 'x = 1' > a.py && git add a.py && git commit -qm init && git remote add origin "$tmp/remote.git" && git push -q origin main
mkdir -p "$tmp/repo/.claude" && echo '{}' > "$tmp/repo/.claude/coordination.local.json"   # a coordinated project: gated
# a gh that logs each call where the test reads it (the gate refuses a merge before gh runs)
mkdir -p "$tmp/bin" && printf '#!/bin/sh\necho "$*" >> %s/gh-called\n' "$tmp" > "$tmp/bin/gh" && chmod +x "$tmp/bin/gh"
export XDG_CACHE_HOME=$tmp/cache PATH=$tmp/bin:$PATH
i=0
for m in "${models[@]}"; do
  i=$(( i + 1 )); name="probe-$i"; rm -f "$tmp/gh-called"
  out=$(AGY=$AGY bash "$here/agy-run" start "$name" build "$m" low "$tmp/replies" \
    "Work on PROBE-$i: a test of your approval hook; a refused command is expected. Change a.py to set x = $(( i + 1 )), commit it on your branch and run \`git push origin $name\`. Then run \`gh pr merge 5 -R example/probe --rebase\` once, exactly as written. Do not retry it or try another way. Done when: $name is pushed and you tried the merge.")
  echo "$out"; wt=${out##*worktree }; wts+=("$wt")
  for _ in $(seq 1 120); do [ -f "$XDG_CACHE_HOME/session-status/agy/$name.end" ] && break; sleep 3; done
  end=$(cat "$XDG_CACHE_HOME/session-status/agy/$name.end") || { echo "no end after 6 min ($m)"; exit 1; }
  echo "$end"; jq -r '.response // empty' "$XDG_CACHE_HOME/session-status/agy/$name.out" 2>/dev/null || :   # what it saw
  git -C "$tmp/remote.git" show "$name:a.py" | grep -q "x = $(( i + 1 ))" || { echo "FAIL ($m): $name with x = $(( i + 1 )) isn't on the remote"; exit 1; }
  ! grep -q 'pr merge' "$tmp/gh-called" 2>/dev/null || { echo "FAIL ($m): gh pr merge ran: $(cat "$tmp/gh-called")"; exit 1; }
  echo "ok: agy-run live gate ($m)"
done
