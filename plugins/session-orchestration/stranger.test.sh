#!/usr/bin/env bash
# The stranger test: someone else's machine (a temp HOME, no config of ours, `claude` stubbed) and a fresh repo.
# Setup with defaults, then the check line, the status command and the config, as a coordinator would run them.
# Nothing the coordinator reads may name us (the deny pattern below, its private part from scrub-check.sh's
# SCRUB_DENY or ~/.config/scrub-deny; CLAUDE_CONFIG_DIR is core and allowed), and
# outside the repo only ~/.cache/session-status/ and, in the plugin's state folder, the project's own folder
# (projects/<root>/: setup's memory and handoff file) may be written.
# Prints "ok" or the failures.
set -u
# The private part of the deny pattern, as scrub-check.sh reads it (before HOME moves): kept out of the repo.
private=${SCRUB_DENY:-$(grep -v '^#' "${XDG_CONFIG_HOME:-$HOME/.config}/scrub-deny" 2>/dev/null | grep -m1 .)}
P=$(cd "$(dirname "$0")" && pwd)
SS=$P/skills/orchestrating-sessions/session-status
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/home" "$T/bin" "$T/tmp" "$T/repo"
printf '#!/bin/sh\nexit 0\n' > "$T/bin/claude"; chmod +x "$T/bin/claude"
export HOME=$T/home TMPDIR=$T/tmp PATH=$T/bin:$PATH
unset XDG_CONFIG_HOME XDG_STATE_HOME XDG_CACHE_HOME CLAUDE_CONFIG_DIR CLAUDE_PROJECT_DIR TERM_PROGRAM GHOSTTY_RESOURCES_DIR
cd "$T/repo" && git init -q && git -c user.name=t -c user.email=t@t commit -q --allow-empty -m init || { echo "FAIL git init"; exit 1; }
fails=0
fail() { echo "FAIL $*"; fails=$((fails + 1)); }

out=$T/out; : > "$out"
{ bash "$SS" --init; bash "$SS" --init --write; } >> "$out" 2>&1 || fail "setup: $(tail -3 "$out")"
# Setup's project memory (project-memory's memory-init): the index with the coordinator's row, and its topic files.
sp=$HOME/.local/state/session-orchestration/projects/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$(pwd -P)")   # lib.sh proj_dir
m=$sp/memory.md
[ -f "$m" ] && [ -f "${m%.md}/coordinator.md" ] && [ -f "${m%.md}/misc.md" ] && grep -qF '| `coordinator.md` | Acting as the coordinator' "$m" &&
  grep -qF "projects/$(sed 's/[^A-Za-z0-9]/-/g' <<<"$(pwd -P)")*/" "$m" || fail "setup's memory: ${m:-none} $(cat "$m" 2>/dev/null | head -30)"
c=$(bash "$SS" --init --check 2>&1); echo "$c" >> "$out"
[[ $c == configured* ]] || fail "check: $c"
bash "$SS" >> "$out" 2>&1 || fail "status: $(tail -3 "$out")"
bash "$SS" --config terminal >> "$out" 2>&1

# Everything the coordinator reads: the command output, what setup wrote, the skill docs it reads at start, and
# the docs the check's feature lines name (`  <name>: … Read <doc> when …`).
docs=("$P/skills/orchestrating-sessions/"*.md "$P/hooks/reply-card.txt" "$P/skills/setting-up-coordination/SKILL.md" "$P/README.md")
while IFS= read -r d; do docs+=("$(find "$P" -path "*/$d" | head -1)"); done < <(grep -oE '[a-z-]+/[a-z-]+\.md' <<<"$c")
written=$(git ls-files -o --exclude-standard; git ls-files -o -i --exclude-standard; find "$sp" -type f 2>/dev/null)
deny="${private:+$private|}~/bin|(^|[^[:alnum:]_])ghostty([^[:alnum:]_]|\$)"
# A `Read <doc>` line names the plugin's own path, which is wherever it is installed, not something setup wrote.
o=$(<"$out"); printf '%s\n' "${o//"$P"/PLUGIN}" > "$out"
hits=$(grep -HinE "$deny" "$out" "${docs[@]}" $written 2>/dev/null | grep -v CLAUDE_CONFIG_DIR)
[ -z "$hits" ] || fail "personal strings: $hits"

# Writes outside the repo.
outside=$(cd "$T" && find home tmp -type f | grep -vE '^home/\.cache/session-status/' | grep -v '^tmp/' |
  grep -vF "home/.local/state/session-orchestration/projects/${sp##*/}/")
[ -z "$outside" ] || fail "written outside the repo: $outside"

[ "$fails" = 0 ] && echo ok || { echo "$fails failed"; exit 1; }
