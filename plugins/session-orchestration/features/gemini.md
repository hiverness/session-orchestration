# Feature: Gemini workers

> **Start**: nothing to do. A `gemini-*` or `agy-*` model in config `plan.models.<kind>` or a plan row starts that work on
> Google's Antigravity CLI (`agy`) instead of the host's background start: start it with `session-status --launch
> NAME --kind KIND …` or the line `--plan --next` prints, never by hand.
> **Read when**: `--kind` says a kind "runs on the Antigravity CLI"; a `Gemini runs:` section or an `AI Pro`
> limit line shows in the sweep; an agy run asks for an approval.

A Gemini model is chosen like any other: `"plan": {"models": {"build": "gemini-4-neon/high"}}` in the config, or
`gemini-4-neon/medium` in a plan row's Model/effort cell. The model is an id `agy models` lists, without its effort
suffix (`gemini-4-neon`, `gemini-4-carbon`, `gemini-4-hydrogen`); the effort is `low` to `xhigh`, `high` for
`gemini-4-carbon` (agy has no `max`: config and plan rows refuse an effort past the model's top, and `--kind KIND:L`
stops there).
It needs `agy` installed and signed in (`agy login`) on the AI Pro subscription.

**Claude models on agy (opt-in pool `agy-claude`)**: `agy` also offers `claude-opus-5-5` and `claude-sonnet-5-5` under
its separate "Claude and GPT models" weekly and 5-hour quota. Name them with an `agy-` prefix (`agy-claude-opus-5-5`,
`agy-claude-sonnet-5-5`) so they stay distinct from the host's own model ids (`agy-run` strips `agy-` before
`--model`). Their efforts end at `high`, and they are opt-in only (never a default). Because they run on agy's
harness rather than the host's, every rule on this page holds: agy's tools, no host skills or plugins, no
pane, no reply tool, no context watch or handover, `agy-gate.sh` on `run_command` only, and the same kind limits
(never `coordinator`, `release`, `retro` or `research`, nor `scan` under `tracker: jira`).

**In a list** (`"build": ["gemini-4-neon/high", "agy-claude-opus-5-5/high", "opus/medium"]`, [choosing-model-effort](../skills/choosing-model-effort/SKILL.md)):
the Gemini and `agy-claude` pools come from one live `agy usage` reading at the pick (an unused group with no reset
clock reads 0%); every pool, Claude's and both agy groups, is judged by pace: what's left against the time to its
reset ([choosing-model-effort](../skills/choosing-model-effort/SKILL.md)); signed out, agy entries are skipped. **Not for `research`**: headless agy runs `search_web` but not
`read_url_content`, so it can't read a page (a single value is refused, a list skips it); nor for `scan` under
`tracker: jira` (agy has no Jira).

**Never for** `coordinator`, `release` or `retro`: a coordinator relays approvals and reads the host's transcripts, a
retro reads them too, and a release deploys, which the approval gate doesn't cover (a Claude worker has auto mode's
classifier there; agy has none). Config refuses such a value (the kind's default instead), `--plan --check` refuses
such a row, and every other start (a handover, a successor, `--set`) refuses a Gemini model.

## What starts

`session-status --launch NAME --kind KIND -- WHAT WHY DONE` (and a plan chunk's line) runs `agy-run start`, which:

1. refuses when `agy` is missing or signed out, a run of NAME is still going, or the model's AI Pro group (Gemini or
   Claude) weekly or 5-hour limit is used up;
2. makes worktree `.worktrees/NAME` (`.claude/worktrees/NAME` where the project has no `.worktrees/`) on a branch NAME
   from the remote's default branch, reusing either if it is there;
3. runs the gate's canary (below); when it fails, the run doesn't start (`didn't start: the approval gate's canary
   failed`, and its row says `NOT STARTED`);
4. starts one detached headless agy run in it with the brief, and prints `started "NAME" (agy PID) · …`.

The worker lands its own work as a Claude worker does: it follows the user's global `CLAUDE.md` and the project's
`CLAUDE.md`, commits on NAME, pushes, opens the PR and merges it once its checks pass, and writes its report to
`REPLIES/NAME.md` (`NAME-report.md` when a chunk's brief holds that name). What it left uncommitted when a run ends,
`agy-run` commits on NAME with the run's `Commit: MESSAGE` line, with no hooks and no signing, only in that worktree
on branch NAME (else the row says `not committed` and why), and never pushes.

`session-status --send-when-idle NAME 'TEXT'` continues the run's conversation in a new run once the last one ended
(it waits while one is going), relays included (below). `session-status --stop NAME` stops a running Gemini run,
keeping what it changed as the launcher's commit, and its row then says `stopped`. A name later started as a host
session drops its Gemini record, so messages reach that session. A running Gemini chunk counts toward the plan's
`max_parallel` and its touches, like a running session.

## Approvals

The run has the user's own git, gh and network (`--dangerously-skip-permissions`: agy's `--mode auto` sandboxes even
without its sandbox flag, with no network and no gh login). The gate is the Claude worker's: `approved-action.sh`, run as
agy's hook on each `run_command` call, through `hooks/agy-gate.sh`.

- **The hook.** agy loads hooks only from files; `agy-run` merges an entry `session-orchestration` into
  `~/.gemini/config/hooks.json`, beside the user's own. It runs the gate only when agy-run started the run
  (`SO_AGY_GATE` in its environment); the user's own agy sessions get no decision. A subagent the worker starts runs
  its commands through it too (probed on agy 1.5.31).
- **The check.** agy-gate.sh hands approved-action.sh the command as a Claude Bash call, unattended, with agy-run's
  transcript of the run (`~/.cache/session-status/agy/NAME.transcript.jsonl`: the brief, the name, and each text
  `agy-run send` gave it as a peer message). So a merge, a post, a PR or issue create (unless `approvals.pr_create`)
  or a force-push needs the user's Yes relayed by the coordinator, exactly as for a Claude worker. A refusal tells
  the worker to write its report with `blocked` and `needs your approval: ACTION`, and end the run.
- **A relay.** Send it from the coordinator's session as any message: `session-status --send-when-idle NAME
  '<relay block>'`. It goes in as a peer message named for the sending session (its name from the host's session
  list), which verify-approval.sh checks as the relay's source; sent from anywhere else (no session name) it is
  refused, exit 6.
- **Fails closed.** agy runs a hook that errors, times out (120 s) or prints bad JSON as no decision, so: agy-gate.sh
  prints a deny on any error of its own, a non-zero exit of approved-action.sh, or one that takes over 100 s; and
  before each run (the start, each send) a short canary run must see the gate refuse a merge (`gh pr merge 1 -R
  session-orchestration/agy-gate-canary`), or the run doesn't start and nothing is sent.
- **Deny rules** (`--settings`, prefix rules agy checks before each command): `curl`, `wget`, `ssh`, which could post
  or merge around the gate. A read-only kind's run (`scan`, `research`) also gets the write rules: `git push`, gh's
  `pr`, `issue`, `release`, `workflow`, `run`, `label` and `repo` writes, and `gh api -X`/`--method` with `POST`,
  `PATCH`, `PUT` or `DELETE` (`gh api` reads still run); a build kind pushes and lands, so it doesn't.

Not covered, unlike a Claude worker:

- **No classifier.** Anything the gate doesn't name runs: a push to the default branch (the branch's ruleset is what
  refuses it), a deploy, an API call through another tool (`python -c`, `node -e`).
- **Read-only is prefix-deep.** An interpreter (`python3 -c`, `node -e`) or a gh api write flag after the path
  (`gh api repos/o/r/issues -X POST`) gets past a read-only run's write rules.
- **Its own files.** The gate sees `run_command` only; agy's file tools, or a shell append the gate doesn't name, can
  write anywhere the user can, so a worker could append to its own transcript or edit `hooks.json`.
- **A relay needs its coordinator live.** It comes by a shell command, not a session message, so verify-approval.sh finds no
  send in the coordinator's transcript and checks the session listing instead: a relay from a coordinator that has
  since ended (or one with no session name of its own) doesn't verify; relay again from the live one. The canary catches a broken hook at the next run, not a
  forged relay row.

`agy-run.test.sh` proves it live: a real worker in a temp repo with a bare remote pushes its branch, and its `gh pr
merge` is refused. It skips where agy isn't signed in (CI). `session-status.test.sh`'s `gemini` section checks the
flags, the canary and a relay with a fake agy, and `approved-action.test.sh`'s `agy` section the gate.

## In the sweep

Below the sessions, `Gemini runs:` lists each run of this project (running, or ended in the last 3 days): its model,
`running (agy pid P, since …)` or its status, the commit it made or `no changes`, its report, and how to continue it.
The `AI Pro Gemini limit:` and `AI Pro Claude limit:` lines follow: each group's weekly and 5-hour use and resets, read
by `agy usage --json` at each run's start and end (`~/.cache/session-status/usage/agy{,.five}` and
`agy-claude{,.five}`). `--changes` shows a group only once it is used up.

## Not yet

- A Gemini session has no pane and no reply tool: it asks only through its report, read when the run ends.
- A project of several repos (an adapter with `repos`): start a Gemini run from the repo's own folder; `--launch`
  from the project root refuses.
