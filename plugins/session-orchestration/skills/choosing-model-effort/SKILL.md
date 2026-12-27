---
name: choosing-model-effort
description: Size work into a plan.models kind and get its model and effort. Use before starting or proposing a task session, before picking a subagent's model in a coordinated project, and in a retro comparing cost per kind.
disable-model-invocation: true
---

# Choosing a model and effort

Each kind maps to a model and effort through config `plan.models.<kind>` (defaults: `scan` haiku/low, `mechanical`
and `release` sonnet/medium, `build` opus/medium, `design` and `retro` opus/xhigh, `review` and `research` opus/high, `coordinator` opus/medium). Size the work into a kind, then take that kind's values.
`coordinator` is what a coordinator's start and its successor run on (a successor or handed-over session keeps what
its predecessor ran on, fable too, when the transcript says).

**Fable** only runs under an account config `fable.accounts` lists (the person sets it: nothing tells reliably which
accounts have fable). There `design`, `review`, `coordinator` and `retro` default to `fable` at the same effort
(`review` at xhigh: only Opus was measured at high), any kind may be set to `fable/<effort>`, and an escalation goes on from opus/max to fable/max. Under any other account a `fable` value
falls back to the kind's default, so fable never starts there. Nor does it while the account's weekly Fable limit
is reached (lib.sh `fable_out`: the "You've hit your Fable limit" row a session got, until its reset): every start
takes what it would without fable, then fable again once the limit resets. No Fable percent is readable, so this
only shows once a session on that account hit the limit. Beyond that, pick `fable` yourself only when the user names
it: it spends a weekly limit of its own.

**An advisor** is a trial, off by default: config `plan.advisor.<kind>`
(`fable`, `opus` or `sonnet`; unset means off) gives that kind's task starts an advisor model the session consults.
`swarm model pick` prints it as ` --advisor A` after `--effort E`: paste the whole line. It pairs only at or above
the main model: an opus session takes fable or opus, sonnet and haiku take any, a fable session takes none. A fable
advisor also needs the account in `fable.accounts` (and its Fable limit not hit). Where it doesn't pair, `swarm model pick`
leaves it off and says why on stderr. A successor or handed-over session keeps its predecessor's advisor where it
still pairs. Don't set it yourself unless the user asks.

**A list** (model pools): `plan.models.<kind>` may be a JSON array of 2 to 4 `model/effort` entries, each on a
different model (`["gemini-4-neon/high", "opus/medium", "agy-claude-opus-5-5/high"]`; `swarm config get` prints it as `a/b,c/d`, the form a
plan cell takes too); never for `coordinator`, `release` or `retro`. `swarm model pick` then takes the entry whose
pool has room and says why on one stderr line: a pool is Claude (the usage readings of the account with the most pace
room among those `features.accounts` lists, where the task then starts: [features/accounts.md](../../features/accounts.md),
Starting under another account), Gemini (`agy usage`),
or `agy-claude` (opt-in only, never a default: `agy-` before any non-Gemini id `agy models` lists, as
`agy-claude-opus-5-5`: agy's Claude and GPT group, [features/gemini.md](../../features/gemini.md)),
judged by pace, as `/usage` shows it: a window's pace room is what's left over the share of the window still to run
before its reset (100 on pace). A pool is short when a window's pace room is under 90 (87% with 6 days to go is short,
87% with 2 hours to go is fine); a window with no clock running doesn't bind; a pool with no reading counts as room.
`plan.pick.<kind>` is the rule: `order` (the default) takes the first entry with room, `headroom` the one with the
most pace room (the lowest of its windows; no reading ranks last). An entry is skipped where it can't run: fable on no listed account, agy signed out,
any agy model where `plan.providers` leaves `google` out, an agy model (`gemini-*` or `agy-*`) for `research` (agy can't read a page headless) or for `scan` under `tracker: jira`; a list with no
entry but those is invalid. `swarm plan next` picks per runnable row the same way ([plans.md](../orchestrating-sessions/plans.md)). Every pool short:
the one with the most pace room, noted; every one used up: exit 4, naming the resets. An effort is held at its model's top
(an agy model's: the highest `agy models` lists it with). A subagent takes the first Claude entry's family.
Order a list by what each entry does at the effort written, since effort counts as much as the model: a stronger model
at a low effort can trail a weaker one at a high effort. agy's Opus is 5.5 while the host's `opus` is 5.6, which is
still preferred at `medium` to 5.5 at `high`, so `agy-claude-opus-5-5` goes last.

## Size the work

Size by what the hardest step needs, not by the task's label. A "fix" can be `mechanical` and a "doc change" can be
`design`.

| Kind | The work | E.g. |
|---|---|---|
| `scan` | Reads and reports and changes nothing | A status check, a search, a summary of a log |
| `mechanical` | Changes whose every edit is known before you start | A one-file doc fix, a rename, a scrub tweak, a config value, a fix the case already spells out |
| `build` | Code that needs judgement: a cause to find, tests to write, or several files to keep consistent | A bug whose cause isn't known, a small feature in an existing pattern |
| `design` | Choices to make before code: a new interface, a new feature, a plan to split | A new command or skill, a change in how parts fit together |
| `review` | Judging someone else's change (a risky PR gets two: [starting.md](../orchestrating-sessions/starting.md), How many reviews) | A PR review, a diff audit |
| `release` | Landing and releasing work that is already done | Running the release steps, checking the installed version |
| `research` | Answers a question from sources outside the project (the web, docs, other tools' code), judging what is reliable and what applies here; changes nothing (the `research` skill) | An other-tools scan, a library comparison, how another tool solves a problem |

- Between two kinds, take the one the hardest step needs. Too small costs a retry, and a retry costs more than the
  difference.
- A batch takes the kind of its largest item. When one item is far larger than the rest, split it into its own task.
- Say why in a few words where the kind is shown ("mechanical: one-file doc fix"), so the user can amend it.

## Size it within the kind

Add a size when the work sits clearly at one end of its kind, by expected context growth: `S`
≤ 22K (a one-file fix), `M` ≤ 43K, `L` ≤ 65K (several files, tests to write). `build:S` runs one effort step below
`plan.models.build`, `build:L` one above, `build:M` or a bare `build` as configured. Show it with the kind
("build:L: three files and a new test"). Past L stays L: the session hands itself over at its context mark (plans.md). A size changes the effort only; a model
change is the kind's or an escalation's (after the same failure twice: [sessions.md](../orchestrating-sessions/sessions.md), Repeats and reloads).

## Stepping down

Once a session's remaining work is a lower kind (review passed and only release steps remain), step it down:
`swarm session set ID --down --why '…'`. Never go below the kind the remaining work needs.

A model switch throws away the prompt cache, which is per model: the whole context is written again at the new
model's cache-write price, and stepping back up pays it once more. So step a model down only for a phase long enough
to repay that, or when the cache is cold anyway (a resume, a handover, a long idle). A few turns of waiting don't
repay it. An effort-only change keeps the cache. Each switch is logged with its context size (`ctx` in
`settings.jsonl`), which retro can measure.

Going up when the same failure repeats: [sessions.md](../orchestrating-sessions/sessions.md), Repeats and reloads.

## Use it

- **A task start (a background session)**: `swarm session launch <session-name> --kind <kind>[:S|M|L] …` (starting.md) runs
  `swarm model pick` itself and logs the start once; don't run `swarm model pick` first, which logs it twice and double-counts retro's `kinds`.
  Run `swarm model pick <kind>[:S|M|L] <session-name>` alone, as its own call, only for a start `swarm session launch` doesn't
  cover (`<session-name>` is the `-n` value; its usage text says what a name may hold), and paste the
  `--model M --effort E` it prints onto the start line. Exit 2 means a wrong kind or name: fix it, and don't start without the flags. Exit 3: the task isn't the user's to
  start (someone else's ticket or branch): don't start, queue the ask its stderr names. It logs the start for retro,
  so run it once per task: a handover or fresh restart of the same task reuses the flags. To only look a kind's flags
  up, run `swarm model pick <kind>` with no name: it logs nothing (a stand-in name logs a start). `swarm` is in this
  plugin's `skills/orchestrating-sessions/` (`../orchestrating-sessions/swarm` from this skill's folder) and
  isn't on a task session's PATH: run it by that path.
- **A proposal line** (the coordinator's propose-first list): name the kind and the reason on each line.
- **A subagent (Agent tool)**: pass the model of the kind's `plan.models` value (`swarm config get
  plan.models.<kind>` prints it) as `model` when it is an alias the tool takes (`sonnet`, `opus`, `haiku`). A full
  model id: pass its family's alias. Set `effort` only when the user, a CLAUDE.md or a skill asks for that effort.
  Nothing is logged.
- **A retro**: the usage log's start lines (`{"k":"start","what":KIND,"model":…,"effort":…,"sess":…,"size":…,"advisor":…,"alt":N,"pick":RULE}`, size and advisor only when given, alt (the picked entry's index) and pick only for a list) carry
  `sess`, the first 12 hex characters of the session name's sha256 (the hash only keeps the name out of clear text:
  someone who can guess a name can confirm it). retro's `kinds` report joins them to sessions that way and compares
  cost and outcome per kind (a sized start as `build:L`), with the escalations each start's sessions logged.
