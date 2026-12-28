---
name: project-memory
description: Project memory, friction cases, skill drafts. Use at task start when CLAUDE.md or the session-start context names it, on "remember this" about the project, when the project cost you a workaround, round trip, whole-tree search or the user's help, or a 3+ step procedure recurs.
---

# Project memory

What one task learned that another needs: decisions the user made, pitfalls, conventions found the hard way. It lives
in the project as an index (`memory.md`) over topic files (`memory/*.md`), and the project's `CLAUDE.md` or the
session-start context names the index with a line like ``Project memory: `docs/claude/memory.md` ``.

## Reading and appending (any session)

Read the index when you start a task. Each topic has a "read when" trigger: read the topic files whose trigger
matches your task, whole, and skip the rest; read one later when the work reaches it. (A project with a single flat
file: read it whole.) When you learn something another task's session would need, append it to the matching topic
file, one line per entry:

```
- <YYYY-MM-DD> <TASK>: <the decision or pitfall, and why, in one line>
```

- Worth an entry: a decision the user made that outlives the task ("feature flags go in config, not env"), a pitfall
  that cost time ("the dev DB resets at 02:00 UTC"), a convention found the hard way, an approach the user rejected,
  or a correction they made, with why. Not: your task's progress, or what a `CLAUDE.md` or doc already says.
- An entry is a prior session's claim, not the repo's state: check it against the code before acting. When it
  conflicts with the repo or the user, they win, and you append a line naming the stale entry so the prune drops it.
- No topic fits: the catch-all topic the index names (`misc.md`), never the index itself: a hook refuses
  an edit that adds a dated entry there, and tells you after a Bash command that did (move the entry then).
- Append only, with `>>` or an edit at the end, leaving other lines as they are: other sessions write it too, and
  deleting, merging and moving entries is the prune's and the [graduate](../graduate/SKILL.md) pass's.
- The user says "remember this" about the project: append it the same way.
- Never paste passwords, tokens, API keys or private keys into memory or cases: CLI writes (`memory-add`, `cases`,
  `memory-init`) and Claude Code's `PreToolUse` hook refuse them and name the secret kind so you can reword
  (`secret-check` beside this file; runtime-expanded shell variables and indirect filter pipelines bypass the hook).
- In a repo with a committed `.claude/coordination/memory.md` (session-orchestration's shared mode), read that team
  memory first, the same way (its index, then its `memory/<topic>.md` files whose trigger matches), then yours, which
  uses the same topic names and wins where they differ. Tag an entry true and useful to a collaborator on another
  machine `[team]` (`- <date> <TASK>: [team] …`); in doubt, leave it untagged. The coordinator's prune carries
  `[team]` lines into the committed files by PR, so leave those files to it.

## Setting it up

`memory-init DIR [--topic FILE TITLE TRIGGER]…` (beside this file) writes the index and a topic file per `--topic`,
plus the catch-all `misc.md`, only where missing; `--dry-run` lists them first. Propose a folder (`docs/claude/` or
wherever the project keeps notes for Claude) and two or three topics from the project's areas, write on the user's
yes, then add the `Project memory:` line to the project's `CLAUDE.md` (its `AGENTS.md` when
`CLAUDE.md` imports or links to that; `CLAUDE.local.md` when the memory is personal). session-orchestration's setup does this for you.

## Pruning

Memory is an inbox, not the home: every session start pays for it, so the index stays short and entries leave once
they've proved themselves. On the user's ask (with session-orchestration, the coordinator does it in passing):
delete an entry that is wrong, superseded, about a task state that has since resolved, or already in a `CLAUDE.md`,
a doc or a skill; merge two about the same trap. A flat file past a screen or so gets split into topics: build the
topic files and the new index as copies, re-check for lines appended meanwhile, and swap the index in with one `mv`,
so no session's append is lost. Moving entries into the docs, and finding and archiving the ones nobody cites, is the
[graduate](../graduate/SKILL.md) pass.

## Project cases (friction)

File a case the moment you tell the user about friction the project caused (its hosts, sign-ins, docs, scripts, setup): you
worked around it, took an extra round trip, misreported because of a file or a script's output, or the user had to
step in. It counts on any task, coding or not, and also when you said nothing: you searched the whole tree for what a
doc should have pointed to, or the user pointed you to something written where you couldn't find it (a rule you just
skipped is your mistake, not a case). A gap you only notice, at no cost yet, is a deferred task. Then carry on.

```
cases add bugfixes 'Dev host sign-in expires hourly' --where scripts/login.sh:12 \
  --found 'a task session; deploying' --evidence 'deploy failed with 401 after an hour' \
  --suggested 'refresh the token before deploying'
```

- `cases` is beside this file; `cases` alone prints its usage. Category: `bugfixes`, `features` or `refactorings`.
  `--where` is the project file at fault, or the step's name. Write it in the project's own terms.
- Exit 3 lists open cases that look the same. If one is, `cases seen FILE` adds today to its `seen:` line (that count
  ranks it); otherwise rerun with `--new`.
- With session-orchestration, use its `feedback add --project …` instead: the same cases, in the store its config
  names.

A case file, in `${XDG_STATE_HOME:-~/.local/state}/session-orchestration/feedback-projects/<project root, encoded>/`
(outside the repo, so a worktree-isolated session can write it, and never committed):

```markdown
# Dev host sign-in expires hourly
- where: scripts/login.sh:12
- found while: a task session; deploying
- project: /home/u/app
- evidence: deploy failed with 401 after an hour
suggested: refresh the token before deploying
- seen: 2026-10-25, 2026-10-27
- status: open
```

`cases list`, `cases count`, `cases mark FILE fixed '<what changed>' | dropped`. The graduate pass turns open cases
into fixes.

## Deferred tasks

An out-of-scope bug, feature or refactor you notice goes to the tasks folder `cases tasks` prints
([defer-task](../defer-task/SKILL.md));
the graduate pass sweeps them too.

## Skill drafts

A procedure sessions keep repeating becomes a skill only on the user's yes. Until then it is a draft in the project's
state folder (`skill-drafts dir`, beside the tasks folder), never in the repo, so no session loads it.

Write a draft when a procedure of three or more steps that no skill or doc covers comes up a second time:

- you ran it twice in this task (the same steps for a second item, or again after a fix), or
- an earlier session left its trace: memory entries that are its steps, a case about it, a doc that gives only part, or
- your memory append makes a topic's entries the steps of one procedure.

First `skill-drafts list`: if a draft already covers it, record the sighting with `skill-drafts seen NAME TASK`, and
Edit its SKILL.md where its steps were wrong or missing. Otherwise write a SKILL.md in your scratch folder (frontmatter
`name:` lowercase-and-hyphens, a `description:` saying when to use it, then the steps as they worked, in the project's
own terms) and run `skill-drafts add FILE TASK`. Leave out one task's keys and any names: approval's scrub catches
only your home path, login, host, git name and email.

`skill-drafts` is beside this file; alone, it prints its usage. The [graduate](../graduate/SKILL.md) pass archives
drafts no one saw for 30 days (`skill-drafts sweep`; `restore` brings one back, nothing is deleted), shows the rest for
the user's yes, and on a yes runs `skill-drafts promote`, which refuses a draft its scrub flags.
