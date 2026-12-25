# Feature: retro

> **Start**: nothing to do: a retro run reports to you when it ends.
> **Read when**: a retro run's report arrives; the user approves some of its proposals; the user asks about the
> retro's schedule, scope or model; the newest retro report is over 8 days old.

Off by default. On when `features.retro` is `true` in the person's `.claude/coordination.local.json` (or the
person-wide `~/.config/session-orchestration/config.json`). It's a person key, like the whole `retro` block: a
committed file never starts a token-spending scheduled run for anyone, so the repo file can't set either. `/retro` by
hand works with the feature off.

A retro run (the `retro` skill) measures how this setup's sessions turn tokens into finished work and ranks at most 5
changes. It only measures and proposes; the user approves.

`retro.py kinds` groups `start` lines by `(kind, model, effort)`. Alongside the host-transcript columns (`usd`,
`usd_median`, `done_share`, `handovers`, `nudges`, `minutes_to_done`, `escalations`, `advisor_calls_median`,
`advisor_usd`), it reports `fallback` (list starts that fell back past the first entry, `-` for single values) and
`pool_pct` (median weekly pool percent spent per non-overlapping agy run, `~` when runs overlapped, `-` for Claude
rows). Gemini/agy starts join their `agy/NAME.meta` and `.end` records, taking `done_share` from the report's first
line (`· merged` or `· done`), `nudges` from sends in the agy transcript, and `usd` as `-`.

## Settings

`swarm config get KEY` prints each one in effect.

| Key | Values | Default |
|-----|--------|---------|
| `retro.scope` | `project` (this project's sessions) \| `plugin` (every project and account, what the plugin can change) \| `both` (one run each) | `project` |
| `retro.schedule` | `<day> HH:MM`, local time, day `mon`…`sun` (e.g. `mon 12:00`) | unset: by hand only |
| `retro.account` | the Claude config dir a scheduled run starts under (`~` expanded) | the current account |
| `retro.sections` | JSON list of section names: `units`, `context`, `waste`, `spend`, `feedback`, `coordinator`, `memory`, `protocol`, `features`, `sizing`, `app` (project scope: how the user uses the hivemind app; list it only in the app's own project, beside the other sections to keep) | unset: every section of the scope but `app` |
| `retro.groups` | JSON object, `{"project"\|"plugin": {GROUP: [section names]}}`: a scope's section groups (`retro.py sections --groups SCOPE`); a section no group lists is the writer's; the group name `writer` is taken | unset: the default groups in `retro.py`'s `GROUPS` |
| `retro.bug_hunt.schedule` | `<day> HH:MM`, local time, day `mon`…`sun` (e.g. `mon 07:00`): when the weekly bug hunt runs | unset: by hand only |
| `retro.bug_hunt.cap` | dollars, 0.01 to 9999.99: per-repo per-run cap for the weekly bug hunt; a repo's own `.claude/coordination.local.json` can override it (an invalid value there sends nothing), and a lower `cap` in its `bug-hunt/settings.json` wins | unset: sends nothing |
| `retro.bug_hunt.repos` | JSON list of repo folders (absolute or `~/…`) the weekly bug hunt runs on | unset: sends nothing |
| `retro.waste.cap` | dollars, 0.01 to 9999.99: the monthly waste run sends nothing when its estimate is over it | unset: sends nothing |
| `retro.waste.projects` | JSON list of folders (absolute or `~/…`): the only projects whose sessions it may send; list a project's former folder and any script folder its sessions use too | unset: sends nothing |
| `plan.models.retro` | `model/effort` a retro run starts on (`swarm model pick retro NAME`) | `fable/xhigh` under an account `fable.accounts` lists, else `opus/xhigh` |
| `plan.models.research` | `model/effort` for a research task (`swarm model pick research`): a question answered from sources outside the project | `opus/high` |
| `plan.advisor.<kind>` | `fable` \| `opus` \| `sonnet`: the advisor trial's arm for that kind (`swarm model pick` adds `--advisor A` where it pairs); `kinds` reports it as its own row (`build+fable`) | unset: off |

## The monthly waste run

`skills/retro/retro-run --waste ROOT` runs the batch waste pass once a month with nobody present: it builds the excerpts
of the sessions since the last run (the first: 30 days), sends them to the Message Batches API, and writes
`waste-monthly-<N>.md` and `.html` into the replies folder, compared with the run before. It spends the user's money and
sends transcript text off the machine, so it is off until the user sets both `retro.waste.*` keys and installs it.

- **Schedule**: `retro-run --install --waste ROOT` (macOS) loads a daily agent of its own, a no-op until a month after
  the last run; `--uninstall --waste ROOT` and `--status --waste [ROOT]` go with it. It isn't part of the weekly retro's
  agent: that one needs `features.retro` and would pick results up a week late. The first run starts at the install.
  Linux: a daily cron line with `retro-run --waste ROOT`.
- **Before the first install**, when a batch was sent by hand: `python3 -I waste-monthly.py adopt
  <replies folder>/waste-monthly DIR` records its folder as the last run, or its sessions are sent and paid for again.
- **What it sends**: sessions of `retro.waste.projects` only. One stays back when it ran in another project, a tool call
  (a subagent's too) or the excerpt points at one, or the excerpt matches a line of
  `${XDG_CONFIG_HOME:-~/.config}/waste-hold` (one regex per line, `#` a comment). The run folder's `held.tsv` says why, with the match.
  Another project is one a session ran in, or a repo cloned right in the home or in a folder of it that holds a known
  project; its name, a folder above it (`~/clients/globex/`), the first word of either alone (`globex` for `globex-crm`),
  its `OWNER/REPO` and any other repo of an allowed repo's owner count. A worktree of an allowed repo is that repo, wherever it is.
  From a folder above an allowed one, a recursive search or copy, or a path that leads elsewhere, holds the session too.
  Not seen: a tool's output (it isn't sent, bar what the excerpt quotes), a script's own walk through such a folder, a path glued to a flag (`-C../x`), and a path outside the home or
  in a dot folder, `~/Library` or Go's module cache (`/opt/x`, `~/.dotfiles`) no session here ever ran in, and a package's name inside another repo. A path after a variable (`$ROOT/../x`), or a
  `../` one in the excerpt's prose, is seen when it leads to a project known here or a folder still there.
  Add to `waste-hold` what the run can't know: a client's or organisation's name that no folder has, or that is written
  another way (`Globex Bank` for `globexbank/`), a folder named as an allowed one plus a space, and where a symlink in an allowed folder leads.
  A project named with an ordinary or common technical word (`api`, `docs`) is caught by its path or `OWNER/REPO` only, and one
  made of such words (`billing-core`) isn't caught written with a space. A first word of three letters, in the dictionary or in an allowed repo's files isn't
  caught alone. The run prints all three, to add to `waste-hold`.
- **When it stops**: no list, no cap, no deny pattern, no API key, or an estimate over the cap: nothing is sent, and
  `--status --waste` or the log says why. After a stop on the cap it tries again in 7 days, or once the keys change.
- **Cut off**: the next call picks up the batch already sent and never sends it again. When it can't tell whether a
  batch was made, it stops and says what to look for in the Console. After a 5xx answer it settles this itself: with no
  batch listed an hour on, the call after that builds and sends again; one as large within a day of it, no other run's and at a
  time that doesn't fit (this machine's clock is off), stops it too.
- `--dry-run` builds and prints the estimate, sending nothing; `--now` skips the month.

## Your part

- **A report arrives** (the retro's `reply`: its path and top proposals): pass it to the user as it is, with the
  report's path. Don't act on a proposal before the user approves it.
- **The user approves proposals**: start one fresh followups session for them, as
  [memory-rules.md](../skills/orchestrating-sessions/memory-rules.md) says. Never resume the retro session for it.
  A proposal the retro filed as a plugin feedback case is the plugin coordinator's, not yours.
- **The schedule**: `retro.schedule` takes effect once the plugin's `skills/retro/retro-run --install ROOT` loaded
  its LaunchAgent (macOS; setup proposes it, and the retro skill's Scheduling has Linux). It starts one session per
  section group of each scope when a run is due, a time missed in sleep or while off included, and a writer once
  they all end; only the writer reports. `retro-run --status ROOT` shows the agent, each scope's next due time and
  each open run (no report yet). A run whose groups all ended without a writer (`writer not started`): `retro-run
  --join DIR` with the DIR that line names (the scope's next `retro-run` call does it too).
- **An overdue run**: `swarm init --check` (and `retro-run --status ROOT`) prints `retro overdue (SCOPE): newest report N
  days old`. Tell the user once, with `retro-run --status ROOT`'s lines (an agent not loaded is the usual cause), and
  on their yes start it with `retro-run ROOT --now` from the plugin's `skills/retro/`. Its `started "NAME" (ID8)` line is the
  start (one per group): don't start it again while the session listing doesn't show it yet. Rerun only a scope whose line says `didn't start` (`--scope S`).

## The weekly bug hunt

`skills/retro/retro-run --bug-hunt ROOT` runs `bug-batch.py run --tell` once a week over every repo in
`retro.bug_hunt.repos`, with the cap per repo per run from `retro.bug_hunt.cap`. Each run writes its report
(`bug-hunt-DATE-SHA.md` and `.html`) to that repo's replies folder and adds one message to that repo's coordinator
inbox; it fixes, files and posts nothing. So does a run that sends nothing: the estimate is over the cap, nothing new
merged, or it failed (a failed `git fetch` leaves only the message).

- **Schedule**: `retro-run --install --bug-hunt ROOT` (macOS) loads one weekly agent of its own (needs
  `retro.bug_hunt.schedule`, `retro.bug_hunt.cap` and `retro.bug_hunt.repos`, not `features.retro`);
  `--uninstall --bug-hunt ROOT` turns it off and `--status --bug-hunt [ROOT]` shows its state and each repo's next due
  time. Linux: a weekly cron line plus `@reboot` line, both `retro-run --bug-hunt --scheduled ROOT`
  (`--scheduled` retries the fetch while the network comes up).
- **Fault isolation and resume**: one repo's failure doesn't stop the others. A missed week runs once (per-repo stamp);
  a run interrupted midway goes on at the next login or due time and never sends a batch twice. A send that got no
  clear answer may have made one: the run stops, and its message says what to look up in the Console.
