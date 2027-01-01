#!/usr/bin/env bash
# PreToolUse on the browser tools (Playwright, Claude in Chrome, Claude Desktop's browser pane; hooks.json's matcher):
# refuses a call naming the live hivemind app's address, where a click starts and stops real sessions and answers the
# user's real approvals, and names the app's fake instead. The app gives its sessions its port in SO_APP_PORT; unset
# (a terminal session), every call passes.
# Every string of the input is read (an address can sit in a tab's url, a batch's step or a script), so text that only
# mentions the live address is refused too.
# One live address passes: the one-time URL of the app's app_login, whole, in a Playwright tool. The app opens it read-only,
# or answers 403 in a browser that has the user's login. Nothing here shows which login a browser has, so any other live
# address is refused after it too, and the URL itself in the user's own browser (Claude in Chrome, Desktop's pane).
# shortcut: a guard against mistakes, not a sandbox. It doesn't see a click in a tab already on the live app, an
# address a script builds or a script file holds (browser_run_code_unsafe's filename), a redirect, another name of this
# machine, or a browser started from Bash; upgrade if one happens
# Self-test: bash live-app-guard.test.sh
input=$(cat)   # first: an exit before it breaks the writer's pipe
[[ ${SO_APP_PORT:-} =~ ^[0-9]+$ ]] || exit 0
[[ $input == *"$SO_APP_PORT"* ]] || exit 0
re='((^|[^a-z0-9-])localhost\.?|(^|[^a-z0-9.-])(127(\.[0-9]+){1,3}|0\.0\.0\.0)|\[::1?\]):0*'$SO_APP_PORT'(?![0-9])'
login='http://(?:127\.0\.0\.1|hivemind\.localhost):'$SO_APP_PORT'/\?a=[0-9a-f]{48}'
login='\A'$login'\z|(["'\''`])'$login'\1'   # the whole string, or a whole quoted string in a script: a URL may hold a quote or a newline
jq -e --arg re "$re" --arg login "$login" '(.tool_name | test("playwright"; "i")) as $pw
  | [.tool_input | .. | strings | if $pw then gsub($login; "") else . end | test($re; "i")] | any' <<<"$input" >/dev/null 2>&1 || exit 0
jq -nc --arg p "$SO_APP_PORT" --arg f "${HIVEMIND_FAKE_PORT:-4478}" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny",
  permissionDecisionReason: "Port \($p) is the live hivemind app: a click there starts and stops real sessions and answers the user'\''s real approvals. Use its fake, the same page with no sessions: run `node dev/fake.ts` in a hivemind checkout, in the background, then open http://127.0.0.1:\($f)/ (HIVEMIND_FAKE_PORT sets another port). Only to look at the live app: if you have the tool mcp__app__app_login, open the one-time read-only URL it returns, unchanged, with Playwright."}}'
cwd=$(jq -r '.cwd // "."' <<<"$input")
( l=$(cd "${0%/*}/.." 2>/dev/null && pwd)/lib.sh; cd "$cwd" 2>/dev/null; . "$l" && usage live-app-guard block "" hooks/live-app-guard.sh ) >/dev/null 2>&1
exit 0
