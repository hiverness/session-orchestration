---
name: probing-claude-code-in-a-scratch-session
description: Use when a design or fix depends on how Claude Code itself behaves (a hook verdict, a CLI flag, a tool, cross-session delivery, base context size) and the docs and types don't settle it, so you run a throwaway session and read its transcript.
---

# Probing Claude Code in a scratch session

1. **Read what's written first.** `claude --help`, `claude agents --help`, and the engine's types
   (`plugins/session-orchestration/.claude-plugin/types/`). Claude Desktop's tool descriptions are readable offline in
   `/Applications/Claude.app/Contents/Resources/app.asar` (a Python regex over its bytes; `grep -o` hits ugrep's
   complexity limit). Probe only what they leave open.
2. **A scratch folder** that the probe may write in: `$CLAUDE_JOB_DIR/tmp/<probe>` when it must not be a git repo, or
   `.worktrees/spike-<x>` when it needs the plugin from your worktree (`--plugin-dir <worktree>/plugins/<plugin>`).
   Another account: set `CLAUDE_CONFIG_DIR` on the command.
3. **One answer:** `claude -p --model haiku --output-format json --disallowedTools=Agent,AskUserQuestion,ScheduleWakeup
   '<exact steps>'`, then jq its `.result`, `.usage` or `.session_id`. A task session may run this.
   **What a session loads** (an Agent SDK session too, without the SDK: it spawns the CLI so): `claude -p
   --output-format stream-json --verbose 'Reply with exactly: OK'` and read its `system/init` line (`apiKeySource`,
   plugins, tools, MCP servers, skills, `slash_commands`). **What a plugin costs a plain session:** that prompt with
   `--output-format json` in an empty non-git folder, with the plugin on and off (`--settings
   '{"enabledPlugins":{"<plugin>@<marketplace>":false}}'`), and diff input + cache_creation + cache_read; split it by
   part by diffing the two transcripts' rendered `api-request-blob` text.
   **Several turns, or a hook firing:** `claude --bg -n spike-<x> --model sonnet --permission-mode auto [--plugin-dir …]
   'Throwaway probe, change nothing else. In ONE response, make exactly these calls: …'`. A task session in a
   coordinated project can't start one (the coordinator guard refuses `claude --bg`): put what to probe and why in
   your report, and the coordinator starts it.
4. **Wait** in the background until it has finished its turn:
   `for i in $(seq 200); do f=$(ls "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/projects/*/<id8>*.jsonl 2>/dev/null | head -1);
   [ -n "$f" ] && grep -q '"stop_reason":"end_turn"' "$f" && break; sleep 3; done; echo "$f"` (about 10 minutes at
   most: a probe that errored never ends its turn). `claude logs <id8>` shows the screen.
5. **Read the transcript**, not the probe's own summary: its calls,
   `jq -r 'select(.type=="assistant") | .message.content[]? | select(.type=="tool_use") | "\(.name) \(.input|tostring|.[0:200])"' "$f"`,
   and what came back (the `tool_result` parts of `user` records, with any hook message or denial).
6. **Clean up:** `claude stop <id8>`, `claude rm <id8>`, `rm -rf` the scratch folder (`git worktree prune` for a
   spike worktree); `claude agents --json | jq '.[] | select(.name | startswith("spike-"))'` shows none left.
7. **Keep the finding:** one line in the project memory (what Claude Code does, and how you saw it), so the next
   session doesn't probe again.
