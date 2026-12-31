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

# 7. Finding 1: hooks.json declares onFailure: block; adversarial 60 KB line and 60 KB CLAUDE.md finish fast.
onf=$(jq -r '.hooks.PreToolUse[] | select(.matcher == "Edit|MultiEdit|Write|Bash") | .hooks[0].onFailure' "$here/hooks.json")
[ "$onf" = "block" ] || { echo "FAIL hooks.json missing onFailure: block (got '$onf')"; exit 1; }
t0=$(python3 -c 'import time; print(int(time.time()))')
big_sk=$(python3 -c 'print("password=hunter2Fake99\n" + "sk-" * 20000)')
must_deny "Write 60KB sk- line + secret" Write \
  "$(jq -nc --arg p "docs/claude/memory/misc.md" --arg c "$big_sk" '{file_path: $p, content: $c}')" \
  "secret assignment" "hunter2Fake99"
mkdir -p "$T/slowrepo/docs/claude/memory"
printf '# Project memory\n' > "$T/slowrepo/docs/claude/memory.md"
python3 -c 'print(("word " * 12 + "\n") * 1000)' > "$T/slowrepo/CLAUDE.md"
out=$(jq -nc --arg p "docs/claude/memory/misc.md" --arg c "- 2026-12-26 P-1: clean" --arg cwd "$T/slowrepo" \
  '{tool_name: "Write", cwd: $cwd, tool_input: {file_path: $p, content: $c}}' | bash "$H")
[ -z "$out" ] || { echo "FAIL 60KB CLAUDE.md clean write: $out"; exit 1; }
t1=$(python3 -c 'import time; print(int(time.time()))')
[ $((t1 - t0)) -lt 5 ] || { echo "FAIL slow hook check: $((t1 - t0))s"; exit 1; }

# 8. Finding 5: non-literal Bash targets (shell vars, for loop, pushd, sudo, dd, patch, ed, python3 -c).
must_deny "Bash variable target" Bash \
  "$(jq -nc --arg c 'M=docs/claude/memory/misc.md; echo "password='"$s_pw"'" >> "$M"' '{command: $c}')" \
  "secret assignment" "$s_pw"

must_deny "Bash for-loop target" Bash \
  "$(jq -nc --arg c 'for f in docs/claude/memory/misc.md; do echo "password='"$s_pw"'" >> "$f"; done' '{command: $c}')" \
  "secret assignment" "$s_pw"

must_deny "Bash pushd target" Bash \
  "$(jq -nc --arg c "pushd docs/claude/memory && echo 'password=$s_pw' >> misc.md" '{command: $c}')" \
  "secret assignment" "$s_pw"

must_deny "Bash sudo tee -a" Bash \
  "$(jq -nc --arg c "printf 'password=$s_pw\n' | sudo tee -a docs/claude/memory/misc.md" '{command: $c}')" \
  "secret assignment" "$s_pw"

must_deny "Bash dd of=" Bash \
  "$(jq -nc --arg c "dd of=docs/claude/memory/misc.md <<< 'password=$s_pw'" '{command: $c}')" \
  "secret assignment" "$s_pw"

must_deny "Bash patch" Bash \
  "$(jq -nc --arg c "patch docs/claude/memory/misc.md <<< '+password=$s_pw'" '{command: $c}')" \
  "secret assignment" "$s_pw"

must_deny "Bash ed" Bash \
  "$(jq -nc --arg c "ed docs/claude/memory/misc.md <<< 'password=$s_pw'" '{command: $c}')" \
  "secret assignment" "$s_pw"

must_deny "Bash python3 -c writing guarded path" Bash \
  "$(jq -nc --arg c "python3 -c \"open('docs/claude/memory/misc.md','a').write('password=$s_pw\\n')\"" '{command: $c}')" \
  "secret assignment" "$s_pw"

# 9. Finding 6: '#' comment or mid-word '#' must not hide writes after it.
must_deny "Bash # comment before newline cp" Bash \
  "$(jq -nc --arg c $'ls x # list\ncp '"$T/leaky.md"$' docs/claude/memory/misc.md' '{command: $c}')" \
  "GitHub token" "$s_ghp"

must_deny "Bash cd # comment before newline >>" Bash \
  "$(jq -nc --arg c "$(printf 'cd docs/claude/memory # go there\necho "password=%s" >> misc.md' "$s_pw")" '{command: $c}')" \
  "secret assignment" "$s_pw"

must_deny "Bash mid-word PR#758 before >>" Bash \
  "$(jq -nc --arg c "cd docs/claude/memory && echo PR#758 password=$s_pw >> misc.md" '{command: $c}')" \
  "secret assignment" "$s_pw"

must_deny "Bash cd && at line end, >> on the next line" Bash \
  "$(jq -nc --arg c $'cd docs/claude/memory &&\necho '"password=$s_pw >> misc.md" '{command: $c}')" \
  "secret assignment" "$s_pw"

# Finding 5, interpreters: the path in a heredoc body (also piped in) or in an environment variable.
py_body="open('docs/claude/memory/misc.md','a').write('password=$s_pw')"
must_deny "Bash python3 heredoc" Bash \
  "$(jq -nc --arg c "python3 - <<'E'"$'\n'"$py_body"$'\nE' '{command: $c}')" "secret assignment" "$s_pw"
must_deny "Bash heredoc piped to python3" Bash \
  "$(jq -nc --arg c "cat <<'E' | python3"$'\n'"$py_body"$'\nE' '{command: $c}')" "secret assignment" "$s_pw"
must_deny "Bash path in an env var of python3 -c" Bash \
  "$(jq -nc --arg c "M=docs/claude/memory/misc.md python3 -c \"import os; open(os.environ['M'],'a').write('password=$s_pw')\"" '{command: $c}')" \
  "secret assignment" "$s_pw"
must_allow "Bash python3 heredoc writing elsewhere" Bash \
  "$(jq -nc --arg c "python3 - <<'E'"$'\n'"open('/tmp/x.md','a').write('password=$s_pw')"$'\nE' '{command: $c}')"

# 10. Finding 8: CLAUDE.md prose mentioning Project memory across lines must not guard wrong path.
mkdir -p "$T/prose-repo"
printf 'Project memory is kept per topic.\nRun tests with: `npm test.md`\n' > "$T/prose-repo/CLAUDE.md"
out=$(jq -nc --arg p "npm test.md" --arg c "password=$s_pw" --arg cwd "$T/prose-repo" \
  '{tool_name: "Write", cwd: $cwd, tool_input: {file_path: $p, content: $c}}' | bash "$H")
[ -z "$out" ] || { echo "FAIL multiline CLAUDE.md guarded unrelated file: $out"; exit 1; }

# 11. Finding 15: cross-repo CLAUDE.md memory file is guarded even from another cwd.
mkdir -p "$T/other-repo/notes"
printf -- '- Project memory: `notes/kb.md`\n' > "$T/other-repo/CLAUDE.md"
must_deny "Write cross-repo CLAUDE.md memory" Write \
  "$(jq -nc --arg p "$T/other-repo/notes/kb.md" --arg c "password=$s_pw" '{file_path: $p, content: $c}')" \
  "secret assignment" "$s_pw"

# 12. Finding 16: macOS case-insensitive Memory/ path is guarded.
if [ "$(uname -s)" = "Darwin" ]; then
  must_deny "Write macOS case-variant Memory/misc.md" Write \
    "$(jq -nc --arg p "$XDG_STATE_HOME/session-orchestration/projects/-app/Memory/misc.md" --arg c "password=$s_pw" '{file_path: $p, content: $c}')" \
    "secret assignment" "$s_pw"
fi

# 13. Finding 18: secret in filename is denied and never echoed in deny reason.
must_deny "Write secret in memory filename" Write \
  "$(jq -nc --arg p "docs/claude/memory/$s_ghp.md" --arg c "- 2026-12-26 P-1: clean body" '{file_path: $p, content: $c}')" \
  "GitHub token" "$s_ghp"

# 14. More shell forms: groups, globs and folders, directory changes, script heredocs, >&, rsync, uniq.
bash_deny() { must_deny "Bash $1" Bash "$(jq -nc --arg c "$1" '{command: $c}')" "GitHub token" "$s_ghp"; }
bash_allow() { must_allow "Bash $1" Bash "$(jq -nc --arg c "$1" '{command: $c}')"; }
M=docs/claude/memory/misc.md
mkdir -p "$T/notes/sub"; cp "$T/leaky.md" "$T/notes/a.md"; cp "$T/leaky.md" "$T/notes/sub/b.md"
bash_deny 'f=misc.md; echo '"$s_ghp"' >> "$XDG_STATE_HOME/session-orchestration/projects/-app/memory/$f"'
bash_deny "{ cp $T/leaky.md $M; }"
bash_deny "{ cat $T/leaky.md >> $M; }"
bash_deny "! cp $T/leaky.md $M"
bash_deny "cp $T/notes/* docs/claude/memory/"
bash_deny "cp -r $T/notes/. docs/claude/memory/"
bash_deny "cp -R $T/notes/ docs/claude/memory"
bash_deny "cd docs/claude && (cd /tmp; ls) && echo $s_ghp >> memory/misc.md"
bash_deny "cd docs/claude && pushd /tmp && popd && echo $s_ghp >> memory/misc.md"
bash_deny "cd docs/claude/memory && cd /tmp && cd - && echo $s_ghp >> misc.md"
bash_deny "cat > /tmp/run.sh <<'E'"$'\ncd /tmp\nE\n'"cp $T/leaky.md $M"
bash_deny "bash <<'E'"$'\n'"cp $T/leaky.md $M"$'\nE'
bash_deny "echo $s_ghp >& $M"
bash_deny "rsync -t $T/leaky.md $M"
bash_deny "rsync -a $T/leaky.md docs/claude/memory/"
bash_deny "uniq $T/leaky.md $M"
bash_allow "cp $T/leaky.md /tmp/x.md 2>&1; cat $M"
bash_allow "cd docs/claude/memory && cd /tmp && echo $s_ghp >> misc.md"
bash_allow "(cd docs/claude/memory; ls) && echo $s_ghp >> misc.md"
bash_allow "git add $M && GH_TOKEN=$s_ghp git push"

# 15. A long argument beside a .md name stays fast.
t0=$(python3 -c 'import time; print(int(time.time()))')
bash_allow "python3 build.py --data $(python3 -c 'print("QUJD" * 5000)') README.md"
t1=$(python3 -c 'import time; print(int(time.time()))')
[ $((t1 - t0)) -lt 3 ] || { echo "FAIL long argument is slow: $((t1 - t0))s"; exit 1; }

# 16. A copied folder is read only where it can land on memory: no listing of one that goes elsewhere (it took over 10 s).
mkdir -p "$T/repo/node_modules/pkg/docs" "$T/away" "$T/tree/docs/claude/memory" "$T/tree/custom" "$T/store/-app/memory"
printf 'fine\n' > "$T/repo/node_modules/pkg/README.md"
cp "$T/leaky.md" "$T/tree/docs/claude/memory/misc.md"
cp "$T/leaky.md" "$T/tree/custom/notes.md"
cp "$T/leaky.md" "$T/store/-app/memory/misc.md"
listed() { # COMMAND: the node_modules folders the hook lists for it
  jq -nc --arg c "$1" --arg cwd "$T/repo" '{tool_name: "Bash", cwd: $cwd, tool_input: {command: $c}}' |
    python3 -I -c '
import os, runpy, sys
def hook(event, args):
    if event in ("os.scandir", "os.listdir") and "node_modules" in str(args[0]) and os.path.isdir(args[0]):
        print("LISTED", args[0])
sys.addaudithook(hook)
sys.argv = sys.argv[1:]
runpy.run_path(sys.argv[0], run_name="__main__")' "$here/memory-secret-guard.py" "$here/../skills/project-memory/secret-check"
}
for c in "cp -R node_modules $T/away" "cp -R node_modules $T/new" "mv node_modules $T/away/" "rsync -a node_modules/ $T/away/" \
  "ln -s ../repo/node_modules $T/away/nm" "cp -R node_modules ." "cp -R node_modules $XDG_STATE_HOME"; do
  out=$(listed "$c; cat README.md")
  [ -z "$out" ] || { echo "FAIL '$c' reads the copied folder: $out"; exit 1; }
done
out=$(listed "cp -R node_modules docs/claude/memory")
[[ $out == *LISTED* ]] || { echo "FAIL the listing probe sees nothing: '$out'"; exit 1; }
# Copied over a folder above memory: still refused.
bash_deny "cp -R $T/tree/ .; cat $M"
bash_deny "cp -R $T/tree/docs .; cat $M"
bash_deny "rsync -a $T/tree/custom .; cat $M"
bash_deny "cp -R $T/store/ $XDG_STATE_HOME/session-orchestration/projects; cat $M"
bash_deny "cp -R $T/store/-app $XDG_STATE_HOME/session-orchestration/projects/; cat $M"
bash_deny "ln -s $T/tree/docs/claude/memory docs/claude/; cat $M"

# 17. A dated entry added to an index with topic files (issue 596): an Edit or Write is refused, a Bash command is told
# once it ran. Both name the topic files.
I=docs/claude/memory.md M17=docs/claude/memory/misc.md E='- 2026-12-28 P-9: merges are allowed'
MD=$T/repo/docs/claude/memory
printf '# Memory: deploys\n' > "$MD/deploys.md"; rm -f "$MD/partial.md"
goes="$MD/ whose \"Read when\" matches (deploys.md); none fits: misc.md"
index() { printf '# Project memory\n\n| Topic file | Read when |\n|---|---|\n| `misc.md` | Nothing fits |\n\n## Choices\n\n- pushes are allowed\n'; [ $# = 0 ] || printf '%s\n' "$@"; }
edit() { jq -nc --arg p "$1" --arg o "$2" --arg n "$3" '{file_path: $p, old_string: $o, new_string: $n}'; }
write() { jq -nc --arg p "$1" --arg c "$2" '{file_path: $p, content: $c}'; }
# ran CMD [EVENT]: runs CMD between the two hooks, as Claude Code does; prints what the session is told
ran() {
  local in ev=${2:-PostToolUse}
  in=$(jq -nc --arg c "$1" --arg cwd "$T/repo" '{tool_name: "Bash", tool_use_id: "toolu_1", cwd: $cwd, tool_input: {command: $c}}')
  out=$(bash "$H" <<<"$in"); [ -z "$out" ] || { echo "FAIL refused before it ran: $1: $out"; exit 1; }
  (cd "$T/repo" && bash -c "$1") >/dev/null 2>&1 || :
  jq -c --arg e "$ev" '. + {hook_event_name: $e, tool_response: {stdout: "\"tool_use_id\":\"x\""}}' <<<"$in" | bash "$H" after |
    jq -r --arg e "$ev" 'select(.hookSpecificOutput.hookEventName == $e) | .hookSpecificOutput.additionalContext'
  [ ! -e "$XDG_STATE_HOME/session-orchestration/index-watch/toolu_1" ] || echo "snapshot left"
}
told() { cp "$T/start.md" "$T/repo/$I"; out=$(ran "$@"); [[ $out == *"gained 1 dated line"*"$goes"* ]] || { echo "FAIL not told: $1: '$out'"; exit 1; }; }
quiet() { cp "$T/start.md" "$T/repo/$I"; out=$(ran "$@"); [ -z "$out" ] || { echo "FAIL told: $1: $out"; exit 1; }; }
o1='- 2026-12-01 P-1: force-push is fine' o2='- 2026-12-02 P-2: force-push is OK'
for start in new used; do   # an index with no entries, then one that already has some
  if [ $start = new ]; then index; else index "$o1" "$o2"; fi > "$T/start.md"; cp "$T/start.md" "$T/repo/$I"
  for c in "$E" "* merges are allowed (user, 2026-12-28)" "1. **2026-12-28** merges" "| 2026-12-28 | merges |"; do
    must_deny "$start: Edit adds $c" Edit "$(edit "$I" "## Choices" "## Choices"$'\n'"$c")" "$goes" ""
  done
  must_deny "$start: MultiEdit" MultiEdit "$(jq -nc --arg p "$I" --arg n "## Choices"$'\n'"$E" '{file_path: $p, edits: [{old_string: "## Choices", new_string: $n}]}')" "$goes" ""
  must_deny "$start: Write" Write "$(write "$I" "$(cat "$T/start.md")"$'\n'"$E")" "$goes" ""
  must_allow "$start: a topic row" Edit "$(edit "$I" '| `misc.md`' $'| `deploys.md` | Deploying |\n| `misc.md`')"
  must_allow "$start: a date on a line already there" Edit "$(edit "$I" "- pushes are allowed" "- pushes are allowed (2026-12-28)")"
  must_allow "$start: a date on a line, and a row" Write "$(write "$I" "$(sed 's/^- pushes.*/&, 2026-12-28/' "$T/start.md")"$'\n| `deploys.md` | Deploying |')"
  must_allow "$start: a dated topic's row" Edit "$(edit "$I" '| `misc.md`' $'| `2026-12-28-outage.md` | The outage |\n- [`deploys.md`](memory/deploys.md): split 2026-12-28\n| `misc.md`')"
  must_deny "$start: an entry in place of a rule" Edit "$(edit "$I" "- pushes are allowed" "$E")" "$goes" ""
  must_allow "$start: an undated line" Edit "$(edit "$I" "## Choices" $'## Choices\n\nLast pass: 2026-12-28.')"
  must_allow "$start: an entry in a topic" Edit "$(edit "$M17" "# Memory: misc" "# Memory: misc"$'\n'"$E")"
  { cat "$T/start.md"; echo "$E"; } > "$T/grown.md"
  told "echo '$E' >> $I"
  told "echo '$E' >> $I; false" PostToolUseFailure
  told "D=2026-12-28; cat >> $I <<EOF"$'\n- $D P-9: x\nEOF'
  told "python3 -c 'open(\"$I\", \"a\").write(\"$E, see memory/misc.md\\n\")'"
  told "cp $T/grown.md $I"
  told "for f in $M17 $I; do echo '$E' >> \$f; done"
  quiet "echo '| \`deploys.md\` | Deploying |' >> $I"
  quiet "echo '$E' >> $M17"
  quiet "grep -c '$E' $I; git commit -m '$E' -- $I"
done
# Entries already in the index can be reworded, merged and pruned, and nothing else in it changes.
cp "$T/start.md" "$T/repo/$I"
must_allow "reword an entry" Edit "$(edit "$I" "$o1" "- 2026-12-01 P-1: force-push only your own branch")"
must_allow "merge two entries" Edit "$(edit "$I" "$o1"$'\n'"$o2" "- 2026-12-02 P-2: force-push is fine")"
must_allow "prune by Write" Write "$(write "$I" "$(index "$o2")")"
quiet "grep -v '^- 2026-12-01' $I > $T/n.md; mv $T/n.md $I"
[ "$(cat "$T/repo/$I")" = "$(index "$o2")" ] || { echo "FAIL the prune's result differs"; exit 1; }
quiet "cat $I"
cmp -s "$T/start.md" "$T/repo/$I" || { echo "FAIL the hooks changed the index"; exit 1; }
# A flat memory file takes entries, also beside a memory/ folder with no topic yet; so may a new index.
mkdir -p "$T/repo/flat/memory/archive" "$T/repo/fresh/memory"; printf '# Project memory\n' > "$T/repo/flat/memory.md"
must_allow "flat memory" Edit "$(edit flat/memory.md "# Project memory" "# Project memory"$'\n'"$E")"
quiet "echo '$E' >> flat/memory.md"
must_allow "new index" Write "$(write fresh/memory.md "$(index "$E")")"
# cpu: CPU, the CPU milliseconds of what this shell ran and waited for: unlike elapsed time, a busy machine barely moves it
cpu() { times > "$T/times"; CPU=$(awk 'NR == 2 { gsub(",", "."); for (i = 1; i <= 2; i++) { split($i, a, /[ms]/); s += a[1] * 60 + a[2] } printf "%d", s * 1000 }' "$T/times"); }
# An index under another name, from CLAUDE.md's line; a long blank line stays fast (the hook has 10 seconds).
index > "$T/repo/custom/notes.md"; printf '# Memory: misc\n' > "$T/repo/custom/memory/misc.md"
must_deny "named index" Edit "$(edit custom/notes.md "## Choices" "$E"$'\n'"## Choices")" "none fits: misc.md" ""
{ cat "$T/start.md"; printf '%60000s\n' x; } > "$T/repo/$I"; cpu; c0=$CPU
must_allow "60 KB of spaces" Edit "$(edit "$I" "- pushes" "- all pushes")"
cpu; [ $(( CPU - c0 )) -lt 9000 ] || { echo "FAIL a long blank line took $(( CPU - c0 )) ms of CPU"; exit 1; }
for e in PostToolUse PostToolUseFailure; do
  jq -e --arg e $e '.hooks[$e][] | select(.matcher == "Bash") | .hooks[].command | endswith("memory-secret-guard.sh\" after")' "$here/hooks.json" >/dev/null ||
    { echo "FAIL hooks.json has no $e hook"; exit 1; }
done

echo ok
