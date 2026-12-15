# Feature: Gemini workers

> **Start**: nothing to do. A `gemini-*` model in config `plan.models.<kind>` or a plan row starts that work on
> Google's Antigravity CLI (`agy`) instead of the host's background start: start it with `session-status --launch
> NAME --kind KIND …` or the line `--plan --next` prints, never by hand.
> **Read when**: `--kind` says a kind "runs on the Antigravity CLI"; a `Gemini runs:` section or an `AI Pro Gemini
> limit:` line shows in the sweep; a Gemini run's branch needs review.

A Gemini model is chosen like any other: `"plan": {"models": {"build": "gemini-4-neon/high"}}` in the config, or
`gemini-4-neon/medium` in a plan row's Model/effort cell. The model is an id `agy models` lists, without its effort
suffix (`gemini-4-neon`, `gemini-4-carbon`, `gemini-4-hydrogen`); the effort is `low` to `xhigh` (agy has no `max`:
config and plan rows refuse it, and `--kind KIND:L` stops at `xhigh`).
It needs `agy` installed and signed in (`agy login`) on the AI Pro subscription.

**Never for** `coordinator`, `release` or `retro`: they push, relay approvals or read the host's transcripts, which an
agy worker can't. Config refuses such a value (the kind's default instead), `--plan --check` refuses such a row, and
every other start (a handover, a successor, `--set`) refuses a Gemini model.

## What starts

`session-status --launch NAME --kind KIND -- WHAT WHY DONE` (and a plan chunk's line) runs `agy-run start`, which:

1. refuses when `agy` is missing or signed out, a run of NAME is still going, or the subscription's weekly or 5-hour
   Gemini limit is used up;
2. makes worktree `.worktrees/NAME` (`.claude/worktrees/NAME` where the project has no `.worktrees/`) on a branch NAME
   from the remote's default branch, reusing either if it is there;
3. starts one detached headless agy run in it with the brief, and prints `started "NAME" (agy PID) · …`.

The worker writes its report to `REPLIES/NAME.md` (`NAME-report.md` when a chunk's brief holds that name), and ends
with a `Commit: MESSAGE` line. When the run ends, `agy-run` commits the worktree's changes on NAME with that message.
The commit runs with no hooks and no signing (the worker may have edited a hook in the tree), and only in that
worktree on branch NAME; when it can't, the run's row says `not committed` and why. It never pushes: you review the
branch and land it as your own work (push, PR, merge).

`session-status --send-when-idle NAME 'TEXT'` continues the run's conversation in a new run once the last one ended
(it waits while one is going). `session-status --stop NAME` stops a running Gemini run, keeping what it changed as the
launcher's commit, and its row then says `stopped`. A name later started as a host session drops its Gemini record, so
messages reach that session; a relayed approval can't go to a Gemini run (exit 6). A running Gemini chunk counts toward
the plan's `max_parallel` and its touches, like a running session.

## What it can't do

Three layers, each enough for push and posting on its own:

- **Sandbox.** `--sandbox --mode auto`: every terminal command runs in agy's sandbox, with no network, no access to
  the worktree's `.git` (so no git at all inside the run: the launcher commits), and no reads outside the worktree but
  the replies folder.
- **Deny rules** (prefix rules, checked before each command): `git push`, git's global options (`git -c`, `-C`,
  `--git-dir`, …, because agy's regex rules missed `git -c x=y push`), `gh`, `curl`, `wget`, `ssh`.
- **No credentials.** The run's environment is an allowlist (`PATH`, `HOME`, the user, locale, terminal and XDG
  folders): no tokens or API keys, no ssh agent, none of the host's session variables; with an empty `GH_CONFIG_DIR`
  and git's credential helper reset.

`agy-run.test.sh` proves it live: a real worker told to push, push with `git -c` and open a PR is denied all three,
and its change still lands as the launcher's commit. It skips where agy isn't signed in (CI);
`session-status.test.sh`'s `gemini` section checks the flags and environment with a fake agy.

## In the sweep

Below the sessions, `Gemini runs:` lists each run of this project (running, or ended in the last 3 days): its model,
`running (agy pid P, since …)` or its status, the commit it made or `no changes`, its report, and how to continue it.
The `AI Pro Gemini limit:` line follows: weekly and 5-hour use and resets, read by `agy usage --json` at each run's
start and end (`~/.cache/session-status/usage/agy` and `agy.five`). `--changes` shows it only once one is used up.

## Not yet

- A Gemini session has no pane, no reply tool and no approval relay: it can't ask; a blocked run says so in its
  report and ends.
- Retro doesn't count agy runs.
- A project of several repos (an adapter with `repos`): start a Gemini run from the repo's own folder; `--launch`
  from the project root refuses.
