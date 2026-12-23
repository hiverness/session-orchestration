# Feature: agent settings (`swarm session set`)

> **Start**: nothing to do.
> **Read when**: a running session should change its model, effort or permission mode; a `needs your approval: set …`
> or `needs your approval: hand over …` line; an `Approval pane answer for settings-…` prompt; the user asks what a
> lead may change by itself, or how to give a session `bypassPermissions`.

`swarm session set` changes a session's model, effort or permission mode and keeps its conversation. A handover
alone would start a new session that has to read its task back in, so use `swarm session set` for these changes.

```
swarm session set ID [--model M] [--effort E] [--mode P] [--up|--down] [--how auto|live|resume|fresh]
                        [--why TEXT] [--dry-run] [-- 'NEXT']
swarm session set ID --clear [--why TEXT]
```

ID is the session's id or its first 8 or more characters, in any account; a session name doesn't work. Every change
starts from what the session runs on now: the override file's values (below), else the `--model` and `--effort` it was
started with (its job state, below), else its transcript's last reply.
`--up` and `--down` move the model and effort one rung together. Up is the rung `swarm session handover --escalate` takes. Down
takes the first of these that applies: `max` to `xhigh` on the same model, `fable` to `opus` at the same effort, one
effort step down, then at `low` `opus` to `sonnet` and `sonnet` to `haiku`. (Cache cost: [choosing-model-effort](../skills/choosing-model-effort/SKILL.md), Stepping down.)
A `[1m]` suffix is kept, except on the
step to `haiku`, which has no 1M window. Only what changes is written: when a rung keeps the model, the model isn't
set. A coordinator's own `--up`, once applied, also logs the `escalate` line to the usage log that `--handover
--escalate` writes, so `retro.py kinds` and `chunks` count it; a pane's Up never does, since the pane applies it with
explicit flags and it is the user's choice, not a repeated failure. `--why` is the reason, given to the session and kept in the log.

## Tiers

`--how auto`, the default, picks `resume` when `--mode` is given and `live` otherwise.

- **live** writes the override file, the change merged over the fields it has. The plugin's `turn.step` hook in the
  session reads it before each request. A new model applies from the next request, even mid-turn. A new effort
  applies from the next turn, meaning the next step that carries input: the host doesn't switch effort on a step of
  tool results alone. The session can be busy, waiting on a prompt, interactive or not running. A mode can't change
  live. It prints each change with its timing, for example `"NAME" (ID8): model sonnet from its next request, effort
  low from its next turn (live, once it runs a plugin version with live settings)`, or `"NAME" (ID8): model sonnet,
  effort low when it next runs (live, …)` for a session that isn't running. The hook is in the session's own plugin
  version, so a session started before live settings shipped applies the override only once it reloads the plugin.
  The override takes precedence over `/model` and `/effort` typed in that session, until it is cleared or a resume or
  a handover folds it in. `swarm session set ID --clear` removes it, logs that, and prints `"NAME" (ID8): live override
  cleared`, or `"NAME" (ID8): no live override` when there is none. `--clear` with a change is a usage error.
- **resume** stops the session while it is idle and resumes it with flags. The host then starts a copy under a new
  id: it holds the whole conversation and runs on exactly the flags passed. So `swarm session set` passes every option the
  session was started with, from the host's job state for it ([Files](#files)). It reads that state and never
  writes it. Each saved option stays, in order and with
  its value, a value with spaces too, except those the copy gets anew: `--model` and `--effort` (the change, else the
  override file's, else the saved ones, else the transcript's), `--permission-mode` (the new mode, else the session's
  own where it carries: [below](#who-may-change-what)) and `-n` with the session's name. `--dangerously-skip-permissions` and
  `--allow-dangerously-skip-permissions` are left out, since they would outrank the mode, and so are `--resume`,
  `--session-id`, `--fork-session` and `--bg`. The resume prompt names who changed what and why, tells the copy it is
  a copy of the session with its whole conversation, carries `Supersedes: ID (a settings copy)`, and tells it to
  carry on, or to end its turn without a message if it had finished. It prints `"NAME" (ID8): CHANGES, resumed as a
  copy NEW8 with its whole conversation (resume)`. A session that isn't running isn't stopped: its copy starts at
  once. It takes the same lock as `swarm session compact`, so the two never stop and resume one session at once.
  The copy supersedes the old id, as a handover's successor does: the copy owns the task, the old id reads
  `superseded by NEW8`, `swarm session send` and `swarm session handover` point to the copy, and `swarm session set` on the old id exits 2
  naming it. The old id stays stopped, its job state and transcript kept. Its override file is folded into the copy's
  flags and removed once the copy has started. If the copy doesn't start, nothing changes, the override file stays,
  and the output says whether the session was stopped. A pane grant to the old id's prefix doesn't reach the copy,
  but one to its name does, since the copy has the same name
  ([relaying.md](../skills/orchestrating-sessions/relaying.md#grants)). A relay the old id used is used in the copy
  too: the copy holds the same rows.
  It is refused with nothing stopped when the session is mid-turn, waiting on a prompt, otherwise not idle,
  interactive or locked (exit 3), holds more than `SESSION_STATUS_MAX_RESUME` (200000) tokens of context (exit 4),
  which a resume would read in again, or has no job state (exit 1). A live or resume change of the model (and the
  dry run of either) is also refused with exit 4, before anything is written or stopped, when the context is over
  the new model's window: 1M for a name ending `[1m]`, else 200K. `--how fresh` starts empty, so it has no such limit.
  **Risk:** the job state is an undocumented file of the host's. If an update changes its shape, a resume fails
  closed: exit 1 with nothing stopped, pointing to `--how fresh`.
- **fresh** hands the task to a new session on the new values: `swarm session handover` with what changes (`--model`,
  `--effort`, `--mode`), and NEXT as the new session's brief. `swarm session handover` reads the override file itself, and
  checks who may make the change (below). Use it for a session too big to resume.

## Who may change what

Any session that runs `swarm session set` or `swarm session handover`, the coordinator included, is a lead. A lead may set what the person's
policy allows. Anything else waits for the user's Yes on a pane ask, and so do `plan` and `bypassPermissions`
always: no policy lists them. No flag or caller stands in for that Yes.

The policy is three person keys, in `.claude/coordination.local.json` or
`~/.config/session-orchestration/config.json`. The repo file can't set them, and `--shared` never puts them in a
team file.

| Key | Value | Unset |
|---|---|---|
| `policy.models` | a JSON list of model names: a lead may set a model equal to one or starting with one | any model |
| `policy.max_effort` | `low`, `medium`, `high`, `xhigh` or `max`: the highest effort a lead may set | `max` |
| `policy.modes` | a JSON list of the modes a lead may set, never `bypassPermissions` or `plan` | `default`, `manual` |

A lead may tighten a session's permission mode, and loosen it only within `policy.modes`. It never takes a session out
of a mode the policy doesn't list (`plan`, `dontAsk`, `bypassPermissions`) to a looser one: that waits for the user's
Yes too. The modes, loosest last: `plan`, `dontAsk`, `default` and `manual` (equal), `acceptEdits`, `auto`,
`bypassPermissions`. The session's current mode is the last `permissionMode` of its transcript's main thread, else its
saved `--permission-mode`, else (with job state) the account's default mode. A session whose mode isn't known counts as
one the policy doesn't list.

A handover with no `--mode`, and a resume's copy that doesn't change the mode, carry the session's own mode: that
transcript row, else its saved `--permission-mode` (`--dangerously-skip-permissions` counts as `bypassPermissions`),
never the account's default. They carry it only when it is no looser than `default` (`plan`, `dontAsk`, `default`,
`manual`) or `policy.modes` lists it, so never `bypassPermissions`: a session can write that transcript row itself.
Otherwise the new session starts in the account's default mode (`default` where that is `plan`), and the command
prints `mode X not carried: …` before its success line.

To let leads loosen to `acceptEdits` or `auto` too, the user widens `policy.modes` in one of those two files:

```json
{"policy":{"modes":["default","manual","acceptEdits","auto"]}}
```

A model named in `policy.models` that isn't available (`fable` without `fable.accounts`) keeps the policy valid: it
refuses only a change that sets that model. Fable is checked against the account the session under change runs under.

A value that isn't valid refuses every lead change until it is fixed: each `swarm session set` and `swarm session handover` that checks the
policy prints a `warning: config policy.… is not valid` line, and the refusal says `policy.KEY is not valid: fix it
in your personal config`. Only what changes is checked: a `--down` that keeps the model doesn't need that model in
`policy.models`.

Each change has an action, built from ID8 (the session id's first 8 characters) and CHANGES (the parts given, in this
order, joined by `, `: `model M`, `effort E`, `mode P`): `set ID8 to CHANGES`, `clear the live override of ID8`, or
`hand over ID8 with CHANGES` for `swarm session handover` and `--how fresh`. Outside the policy, `swarm session set` changes nothing and
exits 5 with the reason, how to queue the ask, and the approval line last, for example:

```
mode auto is not in policy.modes
queue it: ask_approval with key settings-1a2b3c4d, action "set 1a2b3c4d to mode auto" and session SID; on the user's Yes, run this --set again
needs your approval: set 1a2b3c4d to mode auto
```

SID is the caller's own session id, as the host gives it: the ask names the coordinator as the session that runs
the change. The user's Yes on it writes a grant, as for any ask with `action` and `session`
([relaying.md](../skills/orchestrating-sessions/relaying.md#grants)), and `swarm session set` takes that grant itself: once per
Yes, for that exact action, within 24 h, and only while the coordinator's transcript holds that Yes with no later pane
answer for the key that voids it, as for the hook's grants: an unused grant (an Up's) outlives a later Yes for another
action under the same key (a Down's), for its 24 h, and a No voids them all. A second Yes in the same words is a new
Yes; a copy of a used grant's file is not. A grant file a session writes, or a caller that says it is the user, gets
nothing. `swarm session set` takes it only once nothing else refuses, just before it writes or stops anything, so a refusal (busy,
locked, too big) leaves the Yes for the next try, and a change that fails afterwards puts the grant back. A change made
on a grant is recorded `by: pane` in the override file and the log; any other, `by: lead`.

On a settings ask's Yes, run the `swarm session set` its Action names, one flag per part: `model M` is `--model M`, `effort E` is
`--effort E`, `mode P` is `--mode P`; `clear the live override of ID8` is `swarm session set ID8 --clear`; `hand over ID8 with …`
is the same `swarm session handover` again.

A card's **Up a rung** (`j`) and **Down a rung** (`v`) in the pane never run the change. Each runs `swarm session set ID --up|--down
--dry-run` as the coordinator, to learn the action. **Up** queues a settings ask for the user's Yes, so a rung up asks
first. **Down** queues the same ask and answers its Yes at once, so a rung down is sent to the coordinator without a
second click. Either way the coordinator applies it with the `swarm session set` its Action names, as above, and the change is
recorded as the user's. The card shows it at the next activity refresh after that `swarm session set`.

`swarm session handover` checks its `--model`, `--effort` and `--mode` the same way, a rung's changed half in place of the first
two under `--escalate`, once nothing else refuses and before it stops anything. Its action is `hand over ID8 with
CHANGES`, and its queue-it line ends `run this --handover again`.

`--dry-run` prints the change's action as its last line, `action: ACTION` (before it, the policy's reason when outside
the policy, then `the live override is the user's (set on the pane)` over the user's pane override, below, live or
resume only), and exits 0 when a lead may make the change, else 5. It writes nothing and takes no grant, so it always
answers for a lead. With `--how fresh`, the action is the handover's.

The coordinator guard hook (`hooks/coordinator-guard.sh`) reads each simple command of a Bash call (split at `;`, `&`,
`|`, parentheses, backticks and newlines, past leading `NAME=value` words, `env`, `sudo` and the like, `eval` and `bash
-c`) and refuses:

- in every session, the host's start command with `bypassPermissions`, `--dangerously-skip-permissions`,
  `--allow-dangerously-skip-permissions` or `--permission-mode plan`;
- in a task, chunk or review session, a `swarm` command (or `bash` running it) with a `swarm session set` word. Another
  command's `--set` (`helm`, `az`) is no business of the guard. But bash runs a backtick span even inside double
  quotes, so the guard splits there too: a commit message that shows such a command goes in a file (`git commit -F
  FILE`), or in single quotes without backticks. A worker keeps `swarm session handover --self`;
- in every session, a call that names the settings override folder (`~/.cache/session-status/settings/`) or the
  session kind cache (`~/.cache/session-status/handoff-ID.*`, or a `handoff-ID.kind` name in any folder), a read too:
  [resuming.md](../skills/orchestrating-sessions/resuming.md#permission-prompts-and-trust) has the rule, beside the
  grants and store rules.

The guard checks the command's text, quotes and backslashes removed, so quoted text counts as words: a `swarm session set` or
`bypassPermissions` inside a quoted prompt or message can be refused. Put that text in a file, or reword it. Keeping a
quoted string as one word would hide a start command inside `bash -c '…'` unless the guard parsed `-c` bodies
again, and a false refusal is the cheaper failure. The path rules refuse a command that only names the path (`grep`,
`cat`, a commit message) and the Read tool too, on purpose: telling a read from a write needs a shell parser the guard
doesn't have. Search for `status/settings` instead, or let `swarm` read the file.

`swarm session set` itself checks the caller too, which catches a script file, and so does `swarm session handover` given `--model`,
`--effort`, `--mode` or `--escalate`. It reads the kind its caller's session has cached, by the caller's session id: a
task, chunk or review session asks its coordinator, so none of them may run `swarm session set` or pass those flags, and a
sub-coordinator asks its parent coordinator for a `swarm session set`. A sub-coordinator's `swarm session handover` keeps those flags, since it
escalates its own sessions ([subcoordinator.md](../skills/orchestrating-sessions/subcoordinator.md)), within the
policy like any lead's. The check prints one line saying so and exits 6, even with `--dry-run`. Inside a host
session, a caller with no valid session id exits 6 too, since it can't be checked; in a person's own terminal it
passes. A plain `swarm session handover --self` isn't checked.

The guard and the caller check guard against mistakes; they are not a sandbox. A script file, a command built from a
variable or a path to the start command gets past the guard. A session gets past both if it writes its own kind file some other
way, sets another session's id, unsets both the host's session marker and the id, or edits the host's files (the transcript row
its current mode and a carried mode are read from included), and it can change what a handover or copy carries by
pointing `XDG_CONFIG_HOME`, through which `policy.modes` is read from the person's config, at a config of its own.

A change the user made on the pane (`by: pane` in the override file) can't be changed or cleared by a lead without the
user's Yes. A `swarm session set` that would write or remove that file, a live change, a `--clear` or a resume that folds it in,
exits 5 with `the live override is the user's (set on the pane)` before the queue-it line. The Yes is the same grant as
for any change, for the action as built above, and the change then stays `by: pane`. A `swarm session handover` needs it only when
its own `--model`, `--effort` or `--escalate` changes a field that override set.

## Exit codes

| Code | Meaning |
|---|---|
| 0 | done |
| 1 | the session listing, the stop or the copy failed (a failed copy says whether the session was stopped), or a resume found no job state |
| 2 | usage error, no such session, a value the CLI wouldn't take, or a session a handover's successor or a settings copy superseded |
| 3 | busy, waiting on a prompt, otherwise not idle, locked, or interactive when the change needs a resume |
| 4 | too big: over the resume limit, or over the new model's window. Use `--how fresh` |
| 5 | needs the user's approval: outside the policy, or `plan` or `bypassPermissions`, with no grant for it, or a lead changing what the user set on the pane |
| 6 | the caller may not run `swarm session set`: a task, chunk, review or sub-coordinator session (nor, a task, chunk or review session, `swarm session handover` with a change flag), or, inside a host session, a caller with no session id |

## Files

- **The override file** is `~/.cache/session-status/settings/ID.json` (under `$XDG_CACHE_HOME` when that is set):
  `{"model"?, "effort"?, "by", "why", "at"}`, written to a temporary file and moved into place. A live change merges
  into it; a copy that started, a handover and `--clear` remove it.
- **The job state** is the host's own record of how the session was started (where: your host doc), read only. A
  change reads its saved `--model` and `--effort`, and a resume reads every saved option, once it has checked that
  `sessionId` is the session's and that `respawnFlags` is a list of strings, before it stops anything.
- **The log** is `settings.jsonl` in the project's state folder,
  `~/.local/state/session-orchestration/projects/<project>/`. It gets one line per change made:
  `{"at", "id", "name", "by", "why", "tier", "ctx", "idle_s", "old": {"model", "effort"}, "new": {"model", "effort",
  "mode"}}`: `ctx` is the session's tokens of context and `idle_s` the seconds since its transcript was written (both 0
  when unknown), so retro can measure what a switch cost. A resume adds `"new_id"`, the copy's id. A `--clear` logs `"tier": "live"` and `"new": {}`, with `why` `cleared`
  unless `--why` gives one.
