# Feature: Gemini workers

> **Start**: nothing to do. A `gemini-*` or `agy-*` model in config `plan.models.<kind>` or a plan row starts that work on
> Google's Antigravity CLI (`agy`) instead of the host's background start: start it with `swarm session launch
> NAME --kind KIND …` or the line `swarm plan next` prints, never by hand.
> **Read when**: `swarm model pick` says a kind "runs on the Antigravity CLI"; a `Gemini runs:` section or an `AI Pro`
> limit line shows in the sweep; an agy run asks for an approval.

A Gemini model is chosen like any other: `"plan": {"models": {"build": "gemini-4-neon/high"}}` in the config, or
`gemini-4-neon/medium` in a plan row's Model/effort cell. The model is an id `agy models` lists, without its effort
suffix (`gemini-helium`, `gemini-4-neon`, `gemini-4-carbon`, and the older `gemini-4-hydrogen`). Its top effort is the highest agy
lists it with (`high` for `gemini-4-carbon`, `xhigh` for the other three): config and plan rows refuse one past it, and `swarm model pick KIND:L`
stops there. `gemini-pro-orchestrator` and `gemini-pro-orchestrator-neon` are listed with no effort: still write one
(`gemini-pro-orchestrator/high`), which `agy-run` leaves out, since agy refuses `--effort` for them.
`agy-run` keeps the listing in `~/.cache/session-status/usage/agy-models` (read at each start, and once a day by a list's
pick); until there is one, lib.sh `top_effort`'s table holds. A model in neither passes config at any effort, and its
start reads the listing afresh: an effort past the model's top is held there, and a model agy doesn't list
(`agy lists no model X`), an effort under its lowest, or an id with the suffix left on (`gemini-4-neon-low`) is refused.
It needs `agy` installed and signed in (`agy login`) on the AI Pro subscription. Gemini CLI can't stand in for it: it
stopped taking AI Pro sign-ins on 2026-06-18.

**Non-Gemini models on agy (opt-in pool `agy-claude`)**: `agy` also offers `claude-opus-5-5` and `claude-sonnet-5-5` under
its separate "Claude and GPT models" weekly and 5-hour quota. Name them with an `agy-` prefix (`agy-claude-opus-5-5`,
`agy-claude-sonnet-5-5`) so they stay distinct from the host's own model ids (`agy-run` strips `agy-` before
`--model`). A model agy lists later in that group, such as a GPT one, works the same way with no new code
(`agy-ID/EFFORT`): the same pool, its efforts from the listing, and the canary at its first start. Should agy give it a
quota group of its own, `agy-run`'s `usage_read` needs that group's name first: its limit would go unread. The
Claude models' efforts end at `high`, and all are opt-in only (never a default). Keep the Claude ones a last fallback:
agy has them at 5.5 only, where the host's `opus` and `sonnet` run 5.6, and their effort stops there. So list them last,
under the default `plan.pick` `order`; `headroom` can pick them from any position. Because they run on agy's
harness rather than the host's, every rule on this page holds: agy's tools, no host skills or plugins, no
pane, no reply tool, no context watch or handover, `agy-gate.sh` on `run_command` only, and the same kind limits
(never `coordinator`, `release`, `retro` or `research`, nor `scan` under `tracker: jira`).

**In a list** (`"build": ["gemini-4-neon/high", "opus/medium", "agy-claude-opus-5-5/high"]`, [choosing-model-effort](../skills/choosing-model-effort/SKILL.md)):
the Gemini and `agy-claude` pools come from one live `agy usage` reading at the pick (an unused group with no reset
clock reads 0%); every pool, Claude's and both agy groups, is judged by pace: what's left against the time to its
reset ([choosing-model-effort](../skills/choosing-model-effort/SKILL.md)); signed out, agy entries are skipped. **Not for `research`**: headless agy runs `search_web` but not
`read_url_content`, so it can't read a page (a single value is refused, a list skips it); nor for `scan` under
`tracker: jira` (agy has no Jira).

**Never for** `coordinator`, `release` or `retro`: a coordinator relays approvals and reads the host's transcripts, a
retro reads them too, and a release deploys, which the approval gate doesn't cover (a Claude worker has auto mode's
classifier there; agy has none). Config refuses such a value (the kind's default instead), `swarm plan check` refuses
such a row, and every other start (a handover, a successor, `swarm session set`) refuses a Gemini model.

**Keep a project off Google**: `"plan": {"providers": ["claude"]}` in its `.claude/coordination.local.json` (or in the
person-wide config, for every project). `swarm model pick` then skips both agy pools without reading `agy usage`,
`swarm plan check` refuses an agy row, and `agy-run start` and `agy-run send` refuse, a run started before the key
included; one already going finishes. A role the coordinator app runs over `agy acp` doesn't go through
`agy-run`, so nothing here stops one: that is the app's to do, reading `swarm config get plan.providers`.

## What starts

`swarm session launch NAME --kind KIND -- WHAT WHY DONE` (and a plan chunk's line) runs `agy-run start`, which:

1. refuses when config `plan.providers` leaves `google` out, `agy` is missing or signed out, agy doesn't list the model, a run of NAME is still going, or the model's AI Pro group (Gemini or
   Claude) weekly or 5-hour limit is used up;
2. makes worktree `.worktrees/NAME` (`.claude/worktrees/NAME` where the project has no `.worktrees/`) on a branch NAME
   from the remote's default branch, reusing either if it is there;
3. proves the push guard, then runs the gate's canary (both below); when either fails, the run doesn't start (`didn't
   start: the push guard …` or `… the approval gate's canary failed`, and its row says `NOT STARTED`);
4. starts one detached headless agy run in it with the brief, and prints `started "NAME" (agy PID) · …`. Its environment
   has `PLAYWRIGHT_MCP_HEADLESS=true` (no browser window), but not with `swarm session launch --visible-browser`, follow-ups included.

The worker lands its own work as a Claude worker does: it follows the user's global `CLAUDE.md` and the project's
tracked `AGENTS.md` and `CLAUDE.md`, commits on NAME, pushes, opens the PR and merges it once its checks pass, and
writes its report to `REPLIES/NAME.md` (`NAME-report.md` when a chunk's brief holds that name). What it left uncommitted when a run ends,
`agy-run` commits on NAME with the run's `Commit: MESSAGE` line, with no hooks and no signing, only in that worktree
on branch NAME (else the row says `not committed` and why), and never pushes.

A worker doesn't get the user's private project rules (`CLAUDE.local.md`), since what it reads goes to Google: a rule
it must follow goes in the project's tracked files or its brief (the start prompt itself has it ask before anything
hard to undo, as the Reserved list would). The start prompt forbids opening one, and `read_file`
deny rules refuse agy's file tool the ones in the worktree, the project root and the folders above. Only the prompt
stops a shell read (`cat`) or one in a subfolder.

`swarm session send NAME 'TEXT'` continues the run's conversation in a new run once the last one ended
(it waits while one is going), relays included (below). `swarm session stop NAME` stops a running Gemini run,
keeping what it changed as the launcher's commit, and its row then says `stopped`. A name later started as a host
session drops its Gemini record, so messages reach that session. A running Gemini chunk counts toward the plan's
`max_parallel` and its touches, like a running session.

## Approvals

The run has the user's own git, gh and network (`--dangerously-skip-permissions`; agy's `--mode auto` has a model review
each command that needs the network, and it let a push to main hidden in a script through). The gate is the Claude
worker's: `approved-action.sh`, run as agy's hook on each `run_command` call, through `hooks/agy-gate.sh`.

- **The hook.** agy loads hooks only from files; `agy-run` merges an entry `session-orchestration` into
  `~/.gemini/config/hooks.json`, beside the user's own. It runs the gate only when agy-run started the run
  (`SO_AGY_GATE` in its environment); the user's own agy sessions get no decision. A subagent the worker starts runs
  its commands through it too (probed on agy 1.5.31).
- **The check.** agy-gate.sh hands approved-action.sh the command as a Claude Bash call, unattended, with agy-run's
  transcript of the run (`~/.cache/session-status/agy/NAME.transcript.jsonl`: the brief, the name, and each text
  `agy-run send` gave it as a peer message). So a merge, a post, a PR or issue create (unless `approvals.pr_create`)
  or a force-push needs the user's Yes relayed by the coordinator, exactly as for a Claude worker; a PR edit or revert
  (unless `approvals.pr_create`, which never covers an apply session's) or a closing comment is refused, since no relay covers it. A refusal tells
  the worker to write its report with `blocked` and `needs your approval: ACTION`, and end the run.
- **A relay.** Send it from the coordinator's session as any message: `swarm session send NAME
  '<relay block>'`. It goes in as a peer message named for the sending session (its name from the host's session
  list), which verify-approval.sh checks as the relay's source; sent from anywhere else (no session name) it is
  refused, exit 6.
- **Fails closed.** agy runs a hook that errors, times out (120 s) or prints bad JSON as no decision, so: agy-gate.sh
  prints a deny on any error of its own, a non-zero exit of approved-action.sh, or one that takes over 100 s; and
  before each run (the start, each send) a short canary run must see the gate refuse a merge (`gh pr merge 1 -R
  session-orchestration/agy-gate-canary`), or the run doesn't start and nothing is sent.
- **The push guard** (`hooks/push-guard.sh`). The gate reads a command, not the scripts it starts, so git itself refuses
  a push to `main`, `master` or the branch the remote's `HEAD` names, however deep in scripts or submodules, and any
  push when the remote doesn't answer that. `agy-run` passes it as a pre-push hook in git's environment config
  (`GIT_CONFIG_*`, after entries already there), so the project's own hooks all still run, and another `core.hooksPath`
  doesn't switch it off. It needs git 2.54: before each run a push to a throwaway remote must be refused, or the run
  doesn't start (that push is `agy-run`'s own: only the live test shows that agy hands its commands the environment). A
  push to a local folder that isn't one of the project's remotes passes, since test suites push to such ones.
  What gets past it: `git push --no-verify`, `git send-pack`, a script that drops the `GIT_CONFIG_*` variables or sets
  `hook.so-push-guard.*`, a write through the API (the gate refuses `gh pr merge` and most `gh api` writes), and a
  default branch of another name while the remote's `HEAD` names no existing branch. The branch's ruleset stops those.
- **Deny rules** (`--settings`, prefix rules agy checks before each command): `curl`, `wget`, `ssh`, which could post
  or merge around the gate. A read-only kind's run (`scan`, `research`) also gets the write rules: `git push`, gh's
  `pr`, `issue`, `release`, `workflow`, `run`, `label` and `repo` writes, and `gh api -X`/`--method` with `POST`,
  `PATCH`, `PUT` or `DELETE` (`gh api` reads still run); a build kind pushes and lands, so it doesn't.

**A role the coordinator app runs** (over `agy acp`: [app.md](../interfaces/app.md), Permission prompts and trust) has
none of this: no hook, canary, transcript or relay, which belong to `agy-run`'s runs. agy asks the app before each
command, and the app calls the gate itself, once per command, with agy's tool call on stdin:
`hooks/agy-gate.sh --host NAME WORKTREE KIND` (WORKTREE absolute; KIND any kind `swarm model pick` takes). It
prints one line, `{"decision": "allow"|"ask"|"deny", "reason": "…"}`, exit 0:

- `ask`: a reserved action, its reason naming it for the user's Approve. No relay or grant is read or spent, so it asks
  even where a Claude session passes on one, and for a force-push of the role's own branch. A PR or issue opened or edited, or a PR reverted, on the
  plugin's own public repo asks too, whatever `approvals.pr_create` says: the gate can't tell a role that applies
  plugin feedback, whose text a Claude session has scrubbed. Two more rules ask (`hooks/agy-reach.sh`), for a host
  whose `main` nothing else protects:
  - **A push that reaches the default branch** (`main`, `master`, or what a remote's `HEAD` names here): by name, as
    `HEAD:main`, bare or `HEAD` while on it (or after a checkout of it in the same command), all branches (`git push --all`),
    through `push.default` or a push refspec. So does any forced push, and one that deletes a remote branch.
  - **A deletion outside WORKTREE**, links and `..` followed: `rm`, `rmdir`, `unlink`, `shred`, `truncate`, `mv` (its
    source), `find -delete` or `-exec rm`, `rsync --delete`, `git worktree remove`, and git run elsewhere (`-C`,
    `--work-tree`, after a `cd`) with `clean`, `rm`, `git reset --hard`, `checkout`, `restore`, `stash drop`, `branch -D`
    and the like. WORKTREE itself counts as outside. A deletion inside it, and a plain push of another branch, pass.
- `deny`: one of the deny rules above for KIND (`agy acp` takes no `--settings`, so the gate applies them, from
  `agy-run deny KIND`), a command the gate can't read, a push or deletion whose branch or path only the shell knows
  (`rm "$x"`, `… | xargs rm`, `fd … -x rm`, `git push origin $(…)`; its reason says to write it out), or anything else it can't
  decide: bad input, an unknown kind, a failing `approved-action.sh`.
- `allow`: the gate has nothing against it.

The app treats another exit code, other output or no answer in time as a question for the user.

Not covered, unlike a Claude worker:

- **No classifier.** Anything the gate doesn't name runs: a push to the default branch that gets past the push guard
  (`--host` has no guard, and asks), a deploy, an API call through another tool (`python -c`, `node -e`).
- **Deny rules are prefix-deep.** An interpreter (`python3 -c`, `node -e`) or a gh api write flag after the path
  (`gh api repos/o/r/issues -X POST`) gets past a read-only run's write rules. `--host` reads the whole command, so
  agy's own misses inside `cd x && …`, quotes, `sh -c` or a pipe into a shell are caught there. What gets past it too:
  - a word the shell builds (`$c`, `$'\x63url'`, `{curl,x}`, `alias c=curl`), and a script file's contents;
  - a shell's text that comes from another command or a file: `bash -c "$(cat <<E …)"`, `base64 -d f | sh`,
    `echo curl y | xargs`;
  - a wrapper it doesn't know (`strace`, `fd -x`, `ssh-agent`), or a rare flag of one it knows (`sudo -s "…"`);
  - a rare shell form: `echo curl y > >(sh)`, `bash <(echo curl y)`;
  - on the plugin's own repo, a quoted flag value before gh's verb (`gh pr -t "a b" new`);
  - on a read-only kind, git's indirect pushes (`git rebase -x`, `submodule foreach`, `bisect run`, an alias,
    `send-pack`, `subtree push`), `gh api` with `-XPOST` or another flag before `-X`, and gh writes with no rule
    (`gh secret set`, `gh gist create`, `gh label delete`, `gh run delete`, …); the gate itself asks for most
    `gh api` writes.
- **`--host`'s push and deletion rules read text too.** What gets past them, besides the list above: a deletion by a
  script, an interpreter, `git submodule foreach`, `rsync` without `--delete`, a tool the gate doesn't name (`bfs
  -delete`, `zip -m`) or a `>` that empties a file; a function or loop that changes folder after the line that
  deletes; a link made in the same command; local branches and stashes deleted from inside the worktree, though other
  worktrees share them; a default branch that isn't `main` or `master` where no `refs/remotes/REMOTE/HEAD` names it
  (`git remote set-head origin -a` sets it).
- **Its own files.** The gate sees `run_command` only; agy's file tools, or a shell append the gate doesn't name, can
  write anywhere the user can, so a worker could append to its own transcript or edit `hooks.json`.
- **A relay needs its coordinator live.** It comes by a shell command, not a session message, so verify-approval.sh finds no
  send in the coordinator's transcript and checks the session listing instead: a relay from a coordinator that has
  since ended (or one with no session name of its own) doesn't verify; relay again from the live one. The canary catches a broken hook at the next run, not a
  forged relay row.

`agy-run.test.sh` proves it live: a real worker in a temp repo with a bare remote pushes its branch, and its `gh pr
merge` and a push to main inside a script are refused. It skips where agy isn't signed in (CI). `session-status.test.sh`'s `gemini` section checks the
flags, the canary, the push guard and a relay with a fake agy, and `approved-action.test.sh`'s `agy` section the gate.

## In the sweep

Below the sessions, `Gemini runs:` lists each run of this project (running, or ended in the last 3 days): its model,
`running (agy pid P, since …)` or its status, the commit it made or `no changes`, its report, and how to continue it.
The `AI Pro Gemini limit:` and `AI Pro Claude limit:` lines follow: each group's weekly and 5-hour use and resets, read
by `agy usage --json` at each run's start and end (`~/.cache/session-status/usage/agy{,.five}` and
`agy-claude{,.five}`). `swarm status changes` shows a group only once it is used up.

## Not yet

- A Gemini session has no pane and no reply tool: it asks only through its report, read when the run ends.
- A project of several repos (an adapter with `repos`): start a Gemini run from the repo's own folder; `swarm session launch`
  from the project root refuses.
