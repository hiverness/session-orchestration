#!/usr/bin/env bash
# Self-test for memory-secret-guard.sh (PreToolUse hook for project memory and friction case writes).
# All test secrets are fabricated and assembled at runtime. Prints "ok" or the failures.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
H=$here/memory-secret-guard.sh
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; T=$(cd "$T" && pwd -P)
export HOME=$T/home XDG_STATE_HOME=$T/state
mkdir -p "$HOME" "$XDG_STATE_HOME/session-orchestration/projects/-app/memory" \
  "$XDG_STATE_HOME/session-orchestration/feedback-projects/-app/bugfixes" \
  "$T/repo/docs/claude/memory" "$T/repo/.claude/coordination/memory" "$T/repo/src/memory"
printf '# Project memory\n' > "$T/repo/docs/claude/memory.md"
printf '# Memory: misc\n- 2026-12-26 P-1: existing line\n' > "$T/repo/docs/claude/memory/misc.md"
printf -- '- Project memory: `custom/notes.md`\n' > "$T/repo/CLAUDE.md"
mkdir -p "$T/repo/custom/memory"

# Fabricated test secrets (split so static scanners never trip)
s_ghp="ghp""_a1b2c3d4e5f6g7h8i9j0k1l2"
s_aws="AK""IA0123456789ABCDEF"
s_pw="hunter2Fake99"
s_pem="-----BEGIN ""OPENSSH PRIVATE KEY-----"

run_hook() { # TOOL_NAME TOOL_INPUT_JSON [ATTENDED]
  local tool=$1 ti=$2 att=${3:-1}
  local env=(env CLAUDE_CODE_SESSION_ATTENDED="$att")
  [ "$att" != unset ] || env=(env -u CLAUDE_CODE_SESSION_ATTENDED)
  jq -nc --arg t "$tool" --argjson i "$ti" --arg cwd "$T/repo" '{tool_name: $t, cwd: $cwd, tool_input: $i}' |
    "${env[@]}" bash "$H"
}

must_deny() { # LABEL TOOL TI WANT_KIND SECRET [ATTENDED]
  local label=$1 tool=$2 ti=$3 want=$4 secret=$5 att=${6:-1} out dec reason
  out=$(run_hook "$tool" "$ti" "$att")
  [ -n "$out" ] || { echo "FAIL $label: allowed, want deny"; exit 1; }
  dec=$(jq -r .hookSpecificOutput.permissionDecision <<<"$out")
  reason=$(jq -r .hookSpecificOutput.permissionDecisionReason <<<"$out")
  [ "$dec" = deny ] || { echo "FAIL $label: decision=$dec, want deny"; exit 1; }
  [[ $reason == *"$want"* ]] || { echo "FAIL $label: reason '$reason' missing '$want'"; exit 1; }
  if [ -n "$secret" ] && [[ $reason == *"$secret"* ]]; then
    echo "FAIL $label: reason leaked secret"
    exit 1
  fi
}

must_allow() { # LABEL TOOL TI [ATTENDED]
  local label=$1 tool=$2 ti=$3 att=${4:-1} out
  out=$(run_hook "$tool" "$ti" "$att")
  [ -z "$out" ] || { echo "FAIL $label: denied ($out), want allow"; exit 1; }
}

# 1. Write to state-dir memory, standalone memory, CLAUDE.md memory, team memory, and friction case files.
must_deny "Write state memory topic" Write \
  "$(jq -nc --arg p "$XDG_STATE_HOME/session-orchestration/projects/-app/memory/deploys.md" --arg c "- 2026-12-26 P-1: token $s_ghp" '{file_path: $p, content: $c}')" \
  "GitHub token" "$s_ghp" 1

must_deny "Write state memory (background)" Write \
  "$(jq -nc --arg p "$XDG_STATE_HOME/session-orchestration/projects/-app/memory.md" --arg c "$s_pem" '{file_path: $p, content: $c}')" \
  "private key block" "$s_pem" 0

must_deny "Write state memory (attended unset)" Write \
  "$(jq -nc --arg p "$XDG_STATE_HOME/session-orchestration/projects/-app/memory/misc.md" --arg c "password=$s_pw" '{file_path: $p, content: $c}')" \
  "secret assignment" "$s_pw" unset

must_deny "Write standalone memory-init topic" Write \
  "$(jq -nc --arg p "docs/claude/memory/new.md" --arg c "aws $s_aws" '{file_path: $p, content: $c}')" \
  "AWS access key" "$s_aws"

must_deny "Write CLAUDE.md custom flat memory file" Write \
  "$(jq -nc --arg p "custom/notes.md" --arg c "token $s_ghp" '{file_path: $p, content: $c}')" \
  "GitHub token" "$s_ghp"

ln -s "$T/repo/docs/claude/memory/dangling.md" "$T/repo/dangling-link.md"
must_deny "Write through dangling symlink into memory/" Write \
  "$(jq -nc --arg p "dangling-link.md" --arg c "token $s_ghp" '{file_path: $p, content: $c}')" \
  "GitHub token" "$s_ghp"

must_deny "Write team memory" Write \
  "$(jq -nc --arg p ".claude/coordination/memory/deploys.md" --arg c "API_KEY=$s_pw" '{file_path: $p, content: $c}')" \
  "secret assignment" "$s_pw"

must_deny "Write friction case file directly" Write \
  "$(jq -nc --arg p "$XDG_STATE_HOME/session-orchestration/feedback-projects/-app/bugfixes/2026-12-26-x.md" --arg c "- evidence: $s_ghp" '{file_path: $p, content: $c}')" \
  "GitHub token" "$s_ghp"

# Clean writes pass (commit shas, session ids, paths).
must_allow "Write clean memory entry" Write \
  "$(jq -nc --arg p "$XDG_STATE_HOME/session-orchestration/projects/-app/memory/misc.md" \
    --arg c "- 2026-12-26 P-1: commit 02bf34f0b3a5818006ef6300d4addf8933417539 session 5cd9d4e1-c126-42c1-b814-84e52498fcec at /home/u/app/login.sh:12" \
    '{file_path: $p, content: $c}')"

# 2. Edit: adding a secret is denied; deleting or leaving an existing secret untouched in context is allowed.
must_deny "Edit adding secret" Edit \
  "$(jq -nc --arg p "docs/claude/memory/misc.md" --arg o "- 2026-12-26 P-1: existing line" \
    --arg n $'- 2026-12-26 P-1: existing line\n- 2026-12-26 P-2: key '"$s_ghp" '{file_path: $p, old_string: $o, new_string: $n}')" \
  "GitHub token" "$s_ghp"

# Partial-line Edit completing a secret on an existing placeholder line on disk must be denied.
printf '# Memory: partial\n- 2026-12-26 P-1: api_key=<placeholder>\n' > "$T/repo/docs/claude/memory/partial.md"
must_deny "Edit completing secret on existing line" Edit \
  "$(jq -nc --arg p "docs/claude/memory/partial.md" --arg o "<placeholder>" --arg n "$s_pw" '{file_path: $p, old_string: $o, new_string: $n}')" \
  "secret assignment" "$s_pw"

must_allow "Edit removing pre-existing secret" Edit \
  "$(jq -nc --arg p "docs/claude/memory/misc.md" --arg o "- 2026-12-26 P-1: leaked $s_ghp" \
    --arg n "- 2026-12-26 P-1: use the env token" '{file_path: $p, old_string: $o, new_string: $n}')"

must_allow "Edit nearby line with pre-existing secret in context" Edit \
  "$(jq -nc --arg p "docs/claude/memory/misc.md" --arg o $'- 2026-12-26 P-1: leaked '"$s_ghp"$'\n- 2026-12-26 P-2: old' \
    --arg n $'- 2026-12-26 P-1: leaked '"$s_ghp"$'\n- 2026-12-26 P-2: updated note' '{file_path: $p, old_string: $o, new_string: $n}')"

# 3. MultiEdit: secret in any edit is denied.
must_deny "MultiEdit adding secret" MultiEdit \
  "$(jq -nc --arg p "docs/claude/memory/misc.md" --arg s "password=$s_pw" \
    '{file_path: $p, edits: [{old_string: "a", new_string: "b"}, {old_string: "c", new_string: $s}]}')" \
  "secret assignment" "$s_pw"

# 4. Bash inline writes (>>, heredoc with apostrophe, tee, cd && >>, cp, sed -i) vs read-only Bash.
must_deny "Bash >> append" Bash \
  "$(jq -nc --arg c "echo '- 2026-12-26 P-1: token $s_ghp' >> docs/claude/memory/misc.md" '{command: $c}')" \
  "GitHub token" "$s_ghp"

must_deny "Bash heredoc with apostrophe" Bash \
  "$(jq -nc --arg c $'cat <<\'EOF\' >> docs/claude/memory/misc.md\n- 2026-12-26 P-1: don\'t paste '"$s_aws"$'\nEOF' '{command: $c}')" \
  "AWS access key" "$s_aws"

must_deny "Bash tee -a" Bash \
  "$(jq -nc --arg c "printf '%s\n' 'password=$s_pw' | tee -a docs/claude/memory/misc.md" '{command: $c}')" \
  "secret assignment" "$s_pw"

must_deny "Bash cd then >>" Bash \
  "$(jq -nc --arg c "cd docs/claude && echo 'password=$s_pw' >> memory/misc.md" '{command: $c}')" \
  "secret assignment" "$s_pw"

must_deny "Bash cd -P into memory then >>" Bash \
  "$(jq -nc --arg c "cd -P docs/claude/memory && echo 'password=$s_pw' >> misc.md" '{command: $c}')" \
  "secret assignment" "$s_pw"

must_deny "Bash \$XDG_STATE_HOME >>" Bash \
  "$(jq -nc --arg c 'echo "token='"$s_pw"'" >> "$XDG_STATE_HOME/session-orchestration/projects/-app/memory/misc.md"' '{command: $c}')" \
  "secret assignment" "$s_pw"

printf '%s\n' "leaked $s_ghp" > "$T/leaky.md"
must_deny "Bash cp leaky file into memory" Bash \
  "$(jq -nc --arg c "cp $T/leaky.md docs/claude/memory/misc.md" '{command: $c}')" \
  "GitHub token" "$s_ghp"

must_deny "Bash cp leaky file into memory/ dir" Bash \
  "$(jq -nc --arg c "cp $T/leaky.md docs/claude/memory/" '{command: $c}')" \
  "GitHub token" "$s_ghp"

must_deny "Bash cp -t memory/ dir" Bash \
  "$(jq -nc --arg c "cp -t docs/claude/memory $T/leaky.md" '{command: $c}')" \
  "GitHub token" "$s_ghp"

must_deny "Bash cat leaky file >> memory" Bash \
  "$(jq -nc --arg c "cat $T/leaky.md >> docs/claude/memory/misc.md" '{command: $c}')" \
  "GitHub token" "$s_ghp"

must_deny "Bash input redirect < leaky file >> memory" Bash \
  "$(jq -nc --arg c "cat < $T/leaky.md >> docs/claude/memory/misc.md" '{command: $c}')" \
  "GitHub token" "$s_ghp"

must_deny "Bash perl -i" Bash \
  "$(jq -nc --arg c "perl -i -pe 's/old/$s_ghp/' docs/claude/memory/misc.md" '{command: $c}')" \
  "GitHub token" "$s_ghp"

must_deny "Bash sed -i" Bash \
  "$(jq -nc --arg c "sed -i.bak 's/old/$s_ghp/' docs/claude/memory/misc.md" '{command: $c}')" \
  "GitHub token" "$s_ghp"

must_allow "Bash clean >> append" Bash \
  "$(jq -nc --arg c "echo '- 2026-12-26 P-1: commit e95df80 session 5cd9d4e1-c126-42c1-b814-84e52498fcec' >> docs/claude/memory/misc.md" '{command: $c}')"

must_allow "Bash read-only grep on memory" Bash \
  "$(jq -nc --arg c "grep -n 'password=$s_pw' docs/claude/memory/misc.md" '{command: $c}')"

# 5. Unrelated repo files are never blocked (fast-path and slow-path).
must_allow "Write unrelated code file" Write \
  "$(jq -nc --arg p "src/auth.ts" --arg c "const fake = '$s_ghp';" '{file_path: $p, content: $c}')"

must_allow "Write unrelated src/memory/README.md (no memory.md index)" Write \
  "$(jq -nc --arg p "src/memory/README.md" --arg c "example $s_ghp" '{file_path: $p, content: $c}')"

must_allow "Write plugin file under project-memory/" Write \
  "$(jq -nc --arg p "plugins/project-memory/hooks/other.sh" --arg c "password=$s_pw" '{file_path: $p, content: $c}')"

# 6. Malformed JSON matching fast-path fails closed.
out=$(printf '{not json memory.md' | bash "$H")
[ "$(jq -r .hookSpecificOutput.permissionDecision <<<"$out")" = deny ] || { echo "FAIL malformed JSON: $out"; exit 1; }

echo ok
