# project-memory

What one Claude Code session learns, the next one knows. Works in any project, with or without a coordinator
([session-orchestration](../session-orchestration/README.md) depends on it and uses it for all of this).

- **Project memory** (`project-memory` skill): an index (`memory.md`) over topic files, each with a "read when"
  trigger. Sessions read the index when they start a task, read only the topics that match, and append one line per
  decision or pitfall another task would need. `memory-init` sets it up.
- **`/graduate`** (`graduate` skill): proposes, item by item, moving proven memory entries into the docs that own
  them, dropping stale ones (`unused` lists the entries no session cited in 14 days, no LLM call; archived ones stay
  restorable), turning open project cases into fixes, resolving deferred tasks (ticket it, fix it or drop it) and
  making skill drafts skills, then applies what you approve.
- **Project cases** (`cases`): friction the project caused a session (a host's sign-in, a misleading doc, a script
  that fails on a case it should handle), filed the moment it happens, deduplicated and counted, kept outside the
  repo in `~/.local/state` until a fix lands.
- **Secret check** (`secret-check`, `memory-add`, `cases`, `memory-init` and PreToolUse hook): refuses writes to project
  memory and friction cases that look like a password, token, API key or private key before reaching disk, naming only
  the secret kind. Direct-edit coverage relies on Claude Code's `PreToolUse` hook and cannot inspect runtime-expanded
  shell variables or indirect filter pipelines.
- **Index guard** (the same hook): refuses an edit that adds a dated entry to an index with topic files, and tells the
  session after a (foreground) Bash command that did, naming the topic files to use. Entries already there stay, and can be
  reworded or pruned.
- **Deferred tasks** (`defer-task` skill): an out-of-scope bug, feature, refactor or docs/setup gap (coding task or not) noticed mid-task goes to
  `<bugfixes|features|refactorings>/` in the project's tasks folder (`cases tasks`: under `~/.local/state`, outside the
  repo) instead of derailing the task.
- **Skill drafts** (`skill-drafts`): a procedure of three or more steps that comes up a second time, with no skill or
  doc covering it, is written up as a draft SKILL.md in the project's state folder, never the repo. `/graduate` shows
  each draft for your yes; only then is it scrubbed (your home path, login, host, git name and email) and copied into
  the project's `.claude/skills/`. A draft no session has seen in 30 days is archived, never deleted.
- **Background-session guards** (hooks): in every `--bg` session, in every project, the question box, plan mode, an
  `EnterWorktree` outside the session's own `.claude/worktrees/`, and a compound Bash command about to raise a
  permission prompt are denied with what to do instead ([hooks/background-sessions.md](hooks/background-sessions.md)),
  except the question box in a hivemind app session, which shows it as a question card (session-orchestration's
  `interfaces/app.md`).
  Each would otherwise wait on a dialog nobody sees (the app does show a compound command's, but split, most parts
  never need it). Interactive sessions are never affected
  (`CLAUDE_CODE_SESSION_ATTENDED` is 1 there).

## Install

```
claude plugin marketplace add hiverness/session-orchestration
claude plugin install project-memory@session-orchestration
```

Third-party marketplaces do not auto-update by default: turn on auto-update in `/plugin` → **Marketplaces** →
`session-orchestration`, or run `claude plugin marketplace update session-orchestration` and
`claude plugin update project-memory@session-orchestration`. Weekly release notes live in
[CHANGELOG.md](../../CHANGELOG.md).

Then ask a session to "set up project memory": it proposes a folder and topics, writes them on your yes, and adds the
`Project memory:` line to your `CLAUDE.md` (or the `AGENTS.md` it imports).

## Requirements

bash, git, jq, python3; macOS or Linux (Windows through WSL).

## License

MIT
