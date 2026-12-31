---
name: probing-the-approval-hook
description: Use when changing or reviewing approved-action.sh (or another PreToolUse hook) and you need its verdict on a batch of commands, old hook against new, before writing them into its test.
---

# Probing the approval hook

The hook only decides; it never runs the command, so probing it is safe.

1. **A coordinated temp project** (only those are gated): `d=$(mktemp -d); mkdir -p "$d/.claude";
   echo '{}' > "$d/.claude/coordination.local.json"`, plus an empty transcript file (`: > "$d/t.jsonl"`).
   `unset XDG_CONFIG_HOME XDG_STATE_HOME XDG_CACHE_HOME` and a temp home (`mkdir -p "$d/home/.claude"`, passed in
   step 2), so the hook reads no real config and writes no real usage log or cache; stub the CLIs the hook calls on a
   temp `PATH` dir (`claude` printing `[]`, `gh` exiting 1).
2. **One call:** `jq -nc --arg c "$cmd" --arg cwd "$d" --arg tp "$d/t.jsonl"
   '{tool_input:{command:$c}, cwd:$cwd, transcript_path:$tp, session_id:"s1"}' |
   (cd "$d" && HOME=$d/home CLAUDE_CONFIG_DIR=$d/home/.claude CLAUDE_CODE_SESSION_ATTENDED=0 bash
   <worktree>/plugins/session-orchestration/hooks/approved-action.sh)` (as `approved-action.test.sh`'s `run` does).
   The verdict: `jq -r '.hookSpecificOutput.permissionDecision // empty'` on its output (empty: it passes), with the rc
   and the reason. `ATTENDED=1` probes an attended session.
3. **Why it decided:** add `bash -x` and send stderr to a trace file; grep the trace for the branch that decided.
4. **A batch:** a probe script that loops over a cases file, one command per record separated by `\x1e`, so quotes
   and newlines survive. Run each case through the installed hook
   (`~/.claude/plugins/cache/<marketplace>/<plugin>/<version>/hooks/approved-action.sh`) and through yours, and
   print both verdicts side by side.
5. **Or splice the test's own fixtures:** the head of `approved-action.test.sh` (everything before its first
   `check`) plus your `check "<cmd>" deny|pass "<label>"` lines, written to a temp test beside it, run, then
   deleted.
6. **Keep what mattered:** each case that showed the bug or the boundary becomes a `check` line in
   `approved-action.test.sh`; run the section it is in (prove the new checks as in proving-a-test-catches-the-bug).
