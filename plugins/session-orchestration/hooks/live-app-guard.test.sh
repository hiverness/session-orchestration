#!/usr/bin/env bash
# Self-check for live-app-guard.sh. Run: bash live-app-guard.test.sh  (prints "ok" or the failure).
# Feeds the hook JSON only: it opens no browser and no port.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
unset HIVEMIND_FAKE_PORT
fail() { echo "FAIL $1"; exit 1; }
# The hook as hooks.json registers it: its matcher, tested on each tool name below.
matcher=$(jq -r '.hooks.PreToolUse[] | select(any(.hooks[]; .command | contains("live-app-guard.sh"))) | .matcher' "$here/hooks.json")
[ -n "$matcher" ] || fail 'hooks.json does not register live-app-guard.sh'
matches() { jq -ne --arg t "$1" --arg m "$matcher" '$t | test("^(" + $m + ")$")' >/dev/null; }
# fire PORT TOOL INPUT: the refusal's reason, empty when the call passes (PORT - : SO_APP_PORT unset)
fire() {
  matches "$2" || return 0
  jq -nc --arg t "$2" --argjson i "$3" --arg c "$tmp" '{session_id: "s1", cwd: $c, hook_event_name: "PreToolUse", tool_name: $t, tool_input: $i}' |
    ( if [ "$1" = - ]; then unset SO_APP_PORT; else export SO_APP_PORT=$1; fi
      HOME=$tmp XDG_STATE_HOME=$tmp/state XDG_CONFIG_HOME=$tmp/config bash "$here/live-app-guard.sh" ) |
    jq -r '.hookSpecificOutput | select(.permissionDecision == "deny") | .permissionDecisionReason'
}
pw=mcp__playwright__browser_navigate
url() { jq -nc --arg u "$1" '{url: $u}'; }

for u in http://127.0.0.1:4477 http://127.0.0.1:4477/ 'http://localhost:4477/?view=docs#x' localhost:4477 LOCALHOST:4477/a \
  'http://[::1]:4477/' http://0.0.0.0:4477 127.0.0.1:4477 ws://127.0.0.1:4477/ws http://127.1:4477 http://app.localhost:4477; do
  r=$(fire 4477 $pw "$(url "$u")")
  [[ $r == *'Port 4477 is the live'*'node dev/fake.ts'*'http://127.0.0.1:4478/'* ]] || fail "the live address $u is refused, naming the fake: $r"
done
for u in http://127.0.0.1:4478/ http://localhost:4478 http://localhost:3000/ http://127.0.0.1:44771/ http://localhost:14477/ \
  http://localhost/4477 https://example.com/ https://example.com:4477/ http://notlocalhost:4477/ \
  http://10.127.0.1:4477/ http://192.168.127.5:4477/ http://10.0.0.0:4477/ about:blank; do
  r=$(fire 4477 $pw "$(url "$u")"); [ -z "$r" ] || fail "$u passes: $r"
done
for p in - '' x; do
  for u in http://127.0.0.1:4477/ http://localhost:3000/; do
    r=$(fire "$p" $pw "$(url "$u")"); [ -z "$r" ] || fail "SO_APP_PORT '$p': $u passes: $r"
  done
done
[ -z "$(fire 5000 $pw "$(url http://127.0.0.1:4477/)")" ] && [ -n "$(fire 5000 $pw "$(url http://127.0.0.1:5000/)")" ] || fail 'the port is SO_APP_PORT, not 4477'
[[ $(HIVEMIND_FAKE_PORT=4999 fire 4477 $pw "$(url localhost:4477)") == *'http://127.0.0.1:4999/'* ]] || fail 'HIVEMIND_FAKE_PORT names the fake'

# The other places an address sits, and the other browser servers
while read -r tool in; do
  [ -n "$(fire 4477 "$tool" "$in")" ] || fail "$tool $in is refused"
  [ -z "$(fire 4477 "$tool" "${in//4477/4478}")" ] || fail "$tool on the fake passes"
done <<'CALLS'
mcp__playwright__browser_tabs {"action":"new","url":"http://localhost:4477"}
mcp__playwright__browser_run_code_unsafe {"code":"async (page) => { await page.goto('http://127.0.0.1:4477/'); }"}
mcp__playwright__browser_evaluate {"function":"() => { location.href = \"http://localhost:4477\" }"}
mcp__plugin_playwright_playwright__browser_navigate {"url":"http://localhost:4477"}
mcp__claude-in-chrome__navigate {"url":"localhost:4477","tabId":1}
mcp__claude-in-chrome__browser_batch {"actions":[{"name":"navigate","input":{"url":"http://127.0.0.1:4477"}}]}
mcp__Claude_in_Chrome__navigate {"url":"localhost:4477","tabId":1}
mcp__Claude_Browser__navigate {"url":"http://localhost:4477"}
mcp__Claude_Preview__navigate {"url":"http://localhost:4477"}
mcp__remote-devices__Claude_Browser__navigate {"url":"http://localhost:4477"}
mcp__claude-device__chrome_navigate {"url":"http://localhost:4477"}
CALLS
# app_login's one-time URL: whole, on Playwright only, and no other live address beside it
code=$(printf 'a1b2c3d4%.0s' 1 2 3 4 5 6)
goto() { jq -nc --arg c "async (page) => { await page.goto('$1'); $2 }" '{code: $c}'; }
for o in http://127.0.0.1:4477 http://hivemind.localhost:4477; do
  login="$o/?a=$code"
  r=$(fire 4477 $pw "$(url "$login")"); [ -z "$r" ] || fail "the login URL $login passes: $r"
  r=$(fire 4477 mcp__playwright__browser_run_code_unsafe "$(goto "$login" '')"); [ -z "$r" ] || fail "the login URL $login in a script passes: $r"
  [ -n "$(fire 4477 mcp__playwright__browser_run_code_unsafe "$(goto "$login" "await page.goto('$o/')")")" ] || fail "$o/ after the login URL is refused"
  for u in "$o" "$o/" "$o/?a=" "${login%?}" "${login}0" "$login&t=1" "$login'&t=1" "$login\"&t=1" "$login\`&t=1" "$login)&t=1" "$login &t=1" "$login"$'\n&t=1' "$login#x" "$login/x" "$o/?t=$code" "$o/x?a=$code" "$o/?a=${code//a/A}"; do
    [ -n "$(fire 4477 $pw "$(url "$u")")" ] || fail "$u is no login URL: refused"
  done
  for t in mcp__claude-in-chrome__navigate mcp__Claude_Browser__navigate; do
    [ -n "$(fire 4477 $t "$(url "$login")")" ] || fail "$t: the login URL $login is refused in the user's browser"
  done
done
for h in localhost evil-hivemind.localhost evil.hivemind.localhost hivemind.localhost. x@hivemind.localhost; do
  [ -n "$(fire 4477 $pw "$(url "http://$h:4477/?a=$code")")" ] || fail "a login URL on $h is refused"
done
for t in Bash Read SendMessage mcp__session-orchestration__reply; do ! matches $t || fail "$t is no browser tool"; done
echo ok
