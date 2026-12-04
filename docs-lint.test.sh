#!/usr/bin/env bash
# docs-lint.py on small fixture trees: a clean one passes, and each check fails on its own bad fixture.
set -u
lint=$(cd "$(dirname "$0")" && pwd)/docs-lint.py
fails=0
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# clean tree: a doc naming a script's flag, linking a file that exists, the rule only in its home
fixture() {
  rm -rf "$tmp/t" && mkdir -p "$tmp/t/plugins/p/skills/s"
  printf '#!/bin/sh\ncase $1 in --real) ;; esac\n' >"$tmp/t/plugins/p/tool"
  printf 'Run `tool --real`; see [b](skills/s/b.md). Gh: `gh pr merge --auto`.\nThe magic number is 1.35.\n' >"$tmp/t/plugins/p/a.md"
  printf 'Another doc.\n' >"$tmp/t/plugins/p/skills/s/b.md"
  printf 'plugins/p/a.md\t1\\.35\n' >"$tmp/t/docs-lint-rules.txt"
  : >"$tmp/t/docs-lint-allow.txt"
}
expect() { # expect NAME STATUS GREP: run the lint on $tmp/t, check its exit status and that its output has GREP
  out=$(python3 "$lint" "$tmp/t" 2>&1); st=$?
  if [ "$st" = "$2" ] && grep -qF -- "$3" <<<"$out"; then echo "ok   $1"; else echo "FAIL $1 (exit $st): $out"; fails=1; fi
}

fixture
expect clean 0 ok

fixture
printf 'Also 1.35 here.\n' >>"$tmp/t/plugins/p/skills/s/b.md"
expect rule-outside-home 1 $'rule\t1\\.35 stated in plugins/p/skills/s/b.md'

fixture
printf -- '-\t1\\.35\n' >"$tmp/t/docs-lint-rules.txt"
expect rule-scripts-only 1 $'rule\t1\\.35 stated in plugins/p/a.md (its home: -)'

fixture
sed -i.bak 's/1\.35/one/' "$tmp/t/plugins/p/a.md"
expect rule-gone-from-home 1 $'rule\t1\\.35 not in its home plugins/p/a.md'

fixture
printf 'Run `tool --gone`.\n```\ntool --also-gone\n```\n' >>"$tmp/t/plugins/p/skills/s/b.md"
expect flag-missing 1 $'flag\tplugins/p/skills/s/b.md: --gone'
expect flag-missing-in-block 1 $'flag\tplugins/p/skills/s/b.md: --also-gone'

fixture
printf 'Others: `FOO=1 gh pr merge --zzz`, `cd x && gh pr view --yyy`.\n````\n```\ntool --in-inner-fence\n```\n````\n' >>"$tmp/t/plugins/p/a.md"
expect flag-other-tools 1 $'flag\tplugins/p/a.md: --in-inner-fence'
grep -qF -e '--zzz' -e '--yyy' <<<"$out" && { echo "FAIL flag-other-tools: checked another tool's flag: $out"; fails=1; }

fixture
printf 'See [x](../nowhere.md#top) and [web](https://example.com) and [here](#a).\n' >>"$tmp/t/plugins/p/skills/s/b.md"
expect link-broken 1 $'link\tplugins/p/skills/s/b.md: ../nowhere.md#top'

fixture
printf 'A [t](gone.md "title"), [e](b%%20c.md).\n\n[r]: gone2.md\n' >>"$tmp/t/plugins/p/a.md"
: >"$tmp/t/plugins/p/b c.md"
expect link-titled 1 $'link\tplugins/p/a.md: gone.md'
expect link-reference 1 $'link\tplugins/p/a.md: gone2.md'
grep -qF 'b%20c' <<<"$out" && { echo "FAIL link-encoded: $out"; fails=1; }

fixture
printf 'It prints more (from the release after the widget).\n' >>"$tmp/t/plugins/p/skills/s/b.md"
expect release-note 1 $'release\tplugins/p/skills/s/b.md: It prints more (from the release after the widget).'

fixture
printf 'It prints more, from the\nrelease after the widget.\n' >>"$tmp/t/plugins/p/skills/s/b.md"
expect release-note-wrapped 1 $'release\tplugins/p/skills/s/b.md: It prints more, from the'

fixture
printf '| m1 | the release after x | from the release after x |\n' >"$tmp/t/plugins/p/skills/s/migrations.md"
expect release-migrations-exempt 0 ok

fixture
dup='A session that ends its turn waiting on CI sends no report until the run is green or red again'
printf '%s.\n' "$dup" >>"$tmp/t/plugins/p/a.md"
printf 'Note: %s, always.\n' "$dup" >>"$tmp/t/plugins/p/skills/s/b.md"
expect dup-text 1 $'dup\tplugins/p/a.md | plugins/p/skills/s/b.md: a session that ends its turn'
dupline=$(grep '^dup' <<<"$out")
# listed without a reason: still fails
printf '%s\n' "$dupline" >"$tmp/t/docs-lint-allow.txt"
expect dup-allowed-no-reason 1 'has no # line saying why'
# listed with a reason: passes
printf '# a fixture\n%s\n' "$dupline" >"$tmp/t/docs-lint-allow.txt"
expect dup-allowed 0 ok

fixture
dup2='the second passage is shared by three docs and runs on well past the first one by several words'
printf 'Alpha one two three four five six seven %s.\n' "$dup2" >>"$tmp/t/plugins/p/a.md"
printf 'Alpha one two three four five six seven %s and more.\n' "${dup2% by several words}" >>"$tmp/t/plugins/p/skills/s/b.md"
printf 'Zed %s.\n' "$dup2" >"$tmp/t/plugins/p/c.md"
expect dup-overlapping 1 $'dup\tplugins/p/a.md | plugins/p/c.md: the second passage'

fixture
so=$tmp/t/plugins/session-orchestration
mkdir -p "$so/interfaces" "$so/hooks"
printf 'Config `start.sidebar`, guard `coordinator-guard-sidebar`, flag {{?local_sec}}; Claude alone.\n' >"$so/a.md"
printf 'Start with `claude --bg`, message by `SendMessage`.\n' >"$so/interfaces/cli.md"
printf 'UserPromptSubmit card.\n' >"$so/hooks/card.txt"
expect host-allowed 0 ok
printf 'Run `claude --bg -n x`, then SendMessage; ids `local_…`; the sidebar.\n' >>"$so/a.md"
expect host-word 1 $'host\tplugins/session-orchestration/a.md: claude --bg'
for w in SendMessage '`local_' sidebar; do
  grep -qF "a.md: $w" <<<"$out" || { echo "FAIL host-words: $w not flagged: $out"; fails=1; }
done
grep -qF -e 'interfaces/' -e 'hooks/' -e 'start.sidebar' <<<"$out" && { echo "FAIL host-exempt: $out"; fails=1; }

# interface: a README with a two-section skeleton, one verb, one event, one capability, and a host doc that fills it
ifixture() {
  fixture
  ifd=$tmp/t/plugins/session-orchestration/interfaces
  mkdir -p "$ifd"
  printf '# Interfaces\n\n## Verbs\n\n| Verb | Call |\n|--|--|\n| Start a worker | x |\n\n## Events\n\n| Event | Runs |\n|--|--|\n| Turn end | y |\n\n## Capabilities\n\n- **Module**: m.\n\n## Host doc skeleton\n\n| Section | Question |\n|--|--|\n| Capabilities | c |\n| Verbs | v |\n| Events | e |\n| Accounts | a |\n' >"$ifd/README.md"
  printf '# Interface: h\n\n> **Start**: s.\n> **Read when**: r.\n\nHost.\n\n## Capabilities\n\n- **Module**: yes.\n\n## Verbs\n\n| Verb | Call |\n|--|--|\n| Start a worker | z |\n\n## Events\n\n| Event | Hook |\n|--|--|\n| Turn end | Stop |\n\n## Accounts\n\nOne.\n' >"$ifd/h.md"
  printf 'See your host doc'"'"'s\nAccounts.\n' >"$tmp/t/plugins/session-orchestration/core.md"
}
ifixture
expect interface-clean 0 ok

ifixture
sed -i.bak '/^## Accounts/,$d' "$ifd/h.md" && rm "$ifd/h.md.bak"
expect interface-no-section 1 $'interface\tplugins/session-orchestration/interfaces/h.md: no section Accounts'

ifixture
printf '# Interface: h\n\n> **Start**: s.\n> **Read when**: r.\n\n## Verbs\n\n| Verb | Call |\n|--|--|\n| Start a worker | z |\n\n## Capabilities\n\n- **Module**: yes.\n\n## Events\n\n| Event | Hook |\n|--|--|\n| Turn end | Stop |\n\n## Accounts\n\nOne.\n' >"$ifd/h.md"
expect interface-order 1 $'interface\tplugins/session-orchestration/interfaces/h.md: sections out of the skeleton\'s order'

ifixture
sed -i.bak 's/^| Start a worker | z |$/| Stop a session | z |/' "$ifd/h.md" && rm "$ifd/h.md.bak"
expect interface-no-row 1 $'interface\tplugins/session-orchestration/interfaces/h.md: no Verbs row Start a worker'

ifixture
printf 'Or your host doc'"'"'s Tasks section.\n' >>"$tmp/t/plugins/session-orchestration/core.md"
expect interface-bad-pointer 1 $'interface\tplugins/session-orchestration/core.md: points at host doc section Tasks, not in the skeleton'

ifixture
printf '| Install and update | i |\n' >>"$ifd/README.md"
printf '\n## Install and update\n\nSo.\n' >>"$ifd/h.md"
printf 'And your host doc'"'"'s Install and\nupdate.\n' >>"$tmp/t/plugins/session-orchestration/core.md"
expect interface-multiword-pointer 0 ok

ifixture
sed -i.bak 's/^# Interface: h$/# Interface: claude-cli/' "$ifd/h.md" && rm "$ifd/h.md.bak"
expect interface-header 1 $'interface\tplugins/session-orchestration/interfaces/h.md: no \'# Interface: <file name>\''

ifixture
sed -i.bak 's/^- \*\*Module\*\*: yes\.$/Module: yes./' "$ifd/h.md" && rm "$ifd/h.md.bak"
expect interface-no-capability 1 $'interface\tplugins/session-orchestration/interfaces/h.md: no capability Module'

ifixture
printf '\n## Accounts\n\nTwo.\n' >>"$ifd/h.md"
expect interface-twice 1 $'interface\tplugins/session-orchestration/interfaces/h.md: section Accounts twice'

fixture
printf -- 'no tab here\n' >"$tmp/t/docs-lint-rules.txt"
expect rules-malformed 1 'bad docs-lint-rules.txt line 1'

fixture
printf '# a fixture\nflag\tplugins/p/a.md: --never\n' >"$tmp/t/docs-lint-allow.txt"
expect allow-stale 1 $'stale docs-lint-allow.txt line: flag\tplugins/p/a.md: --never'

exit $fails
