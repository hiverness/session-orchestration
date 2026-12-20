# Changelog

Every change merged to `main` bumps the affected plugin's `version` and creates a `<plugin>--v<version>` tag
(`.github/release.sh`). Because `main` ships many small releases each week, this file groups each week's changes into
user-facing highlights — what changed for you, without reading dozens of per-merge commits.

To stay current, turn on auto-update for the `session-orchestration` marketplace in `/plugin` → **Marketplaces**, or
run `claude plugin marketplace update session-orchestration` followed by `claude plugin update`.

## 2026-12-14 to 2026-12-20

**session-orchestration** `0.329.0`–`0.376.0` · **project-memory** `0.20.1`–`0.21.0`

- **Multi-model pools and pace-based routing** (`0.332.0`, `0.336.0`, `0.359.0`, `0.369.0`, `0.370.0`, `0.373.0`,
  `0.375.0`, `0.376.0`): Tasks can now run on Gemini workers via the Antigravity CLI (`agy`) in isolated worktrees
  behind the same approval hook (`features/gemini.md`), or pick from 2–4 models per task kind (`plan.models`). Instead
  of waiting for a hard 90% cutoff, launches pick the model pool and Claude account with the most pace room relative
  to time until reset.
- **Held messages and quieter digests** (`0.363.0`, `0.366.0`, `0.367.0`, `0.372.0`, `0.374.0`): Routine notes and
  completed reports that need no action can be held (`--hold`) and delivered together on the coordinator's next prompt
  or after `events.batch_s`. Urgent reports (blocked, decisions, approvals, handovers, errors) still wake immediately.
  Works for both terminal and app-hosted coordinators.
- **Keep your Mac awake while tasks run** (`0.364.0`): Turn on `keep_awake` (or `--launch --insomniac`) so the watcher
  prevents system sleep while coordinated work is active.
- **Stronger handoffs and numbered done checks** (`0.329.0`, `0.347.0`, `0.365.0`): Long tasks now run as a single
  session handing itself over rather than forcing artificial chunk splits. Launch briefs use numbered acceptance
  checks (`D1`, `D2`, …) that done reports answer with proof, and code changes run a blind acceptance check against
  the brief before reporting done.
- **Multi-project sweeps and nested approvals** (`0.335.0`, `0.357.0`, `0.361.0`, `0.362.0`): `session-status
  --activity --roots` lists several projects in one sweep, replies to another project's asleep coordinator queue in
  its inbox, and `approvals.from_ancestor: "all"` surfaces nested projects' asks (including bulk merge approvals) on
  the outer pane with 24-hour transcript verification.
- **Faster hooks and deeper retro accounting** (`0.331.0`, `0.342.0`, `0.352.0`, `0.355.0`, `0.358.0`): Shell hooks
  short-circuit earlier before invoking `jq`, and stuck adapter, session-listing, or GitHub calls time out individually
  instead of hanging a sweep. Retro now counts subagent transcripts in waste and spend without double-counting forked
  history, highlights the largest tool results, and supports per-model context handoff marks (`handoff.models`).
- **project-memory** (`0.20.1`–`0.21.0`): Trimmed the reply card and worker instructions to rules not already enforced
  by hooks or schemas, and updated host interface docs.

## 2026-12-07 to 2026-12-13

**session-orchestration** `0.277.0`–`0.328.0` · **project-memory** `0.15.0`–`0.20.0`

- **Coordinator pane redesign and localization** (`0.282.0`, `0.295.0`, `0.299.0`, `0.301.0`): The pane groups
  sections into action bands (Now, Reminders), collapses raw status lines behind details, adds Open / Reply / Archive
  controls on session cards, adds a **Later** snooze on waiting rows (until CI finishes, a turn ends, the 5-hour limit
  resets, or 1h/4h pass), sends the final pending answer right away, approves nested merges in bulk, and adds Ukrainian
  UI support (`ui.language: "uk"`).
- **Lighter, event-driven session context** (`0.304.0`, `0.307.0`, `0.313.0`, `0.326.0`): Generated coordination lines
  now inject through a hook (`hooks/section.sh`) into coordinated sessions only instead of living in `CLAUDE.md`
  (migration `m16` cleans existing sections). Playbook sections inject on demand at their event (relays, pane asks,
  denied posts, post-compaction), skill listings shrank from ~477 to ~280 tokens in plain sessions, and coordinated
  sessions see a `Limits:` line with weekly/5-hour usage and handoff mark.
- **Configurable watcher, PR triage, and file-overlap warnings** (`0.283.0`, `0.284.0`, `0.285.0`, `0.308.0`,
  `0.311.0`, `0.320.0`): Configure per-event watcher reactions (`wake`, `batch`, `off`, `forward`), surface stalled
  turns after API errors or sleep, warn at `--launch` when an open PR or active worktree touches the same files
  (`--overlap`), catch collaborator PR comments, optionally triage CI failures and review requests with a read-only
  Haiku fork (`features.pr_triage`), and keep the coordinator's prompt cache warm when idle.
- **`gh stack` and hardened approval parsing** (`0.300.0`, `0.306.0`, `0.322.0`): The approval gate now handles
  `gh stack` (read/sync/rebase pass; `submit`/`link` follow `approvals.pr_create`; `merge` and others require approval)
  and fixes quoted-parenthesis and `sed` edge cases.
- **Coordinator app host and moved projects** (`0.281.0`, `0.293.0`, `project-memory 0.15.0`–`0.20.0`): Added
  multi-account and session-adoption support for the companion coordinator app (`interfaces/app.md`, with interactive
  question cards in `project-memory 0.20.0`), and `session-status --moved OLD` (migration `m14`) moves state,
  worktrees, and retro history when a project directory is relocated.
- **Retro tool profiling, batch waste analysis, and blog watch** (`0.288.0`, `0.291.0`, `0.312.0`, `0.328.0`): Added
  `retro.py tools` for per-tool latency and permission outcomes, `waste-batch.py` for batch LLM analysis of rework and
  stalls, `retro.py injections` to measure doc-hook coverage, and blog-post monitoring in docs-watch.
- **project-memory** (`0.15.0`–`0.20.0`): Much faster duplicate detection in `cases add` (`0.16.0`), project-move
  support (`0.15.0`), interactive question cards in app sessions (`0.20.0`), and hook-injected `CLAUDE.md` lines
  (`0.19.0`).

## 2026-11-30 to 2026-12-06

**session-orchestration** `0.209.0`–`0.276.0` · **project-memory** `0.12.0`–`0.14.0`

- **Moved to `hiverness/session-orchestration`** (`0.249.0`, `project-memory 0.14.0`): Updated the marketplace source,
  plugin repository URLs, and install commands to the `hiverness` GitHub organization.
- **Delegation by default and live model/effort adjustments** (`0.210.0`, `0.270.0`): `approvals.delegate` now defaults
  to `true` (opt out with `--no-delegate`; migration `m13` confirms existing setups). `session-status --set` changes a
  running session's model, effort, or mode within your policy, with pane controls to step up or down a rung.
- **Approval gate hardening and inline PR comments** (`0.226.0`, `0.232.0`, `0.247.0`, `0.260.0`, `0.263.0`,
  `0.269.0`): Added approval gating for GitHub inline PR comments (`gh api -X POST .../pulls/N/comments`), preserved
  merge approvals across rebases whose diff is unchanged, made the pane-grant guard fail closed, closed shell quoting
  and escaping edge cases (`$'…'`, bundled flags, wrappers), and added the ask path for app-hosted sessions
  (`SO_HOST=app`).
- **Safer worktree cleanup and snappier pane actions** (`0.224.0`, `0.231.0`, `0.272.0`): Added `session-status
  --remove-worktree PATH` to verify nothing is lost before removing leftover worktrees, made pane clicks return
  immediately without blocking on coordinator-name checks, and sent held answers as soon as the last ask is answered.
- **Smoother handovers and unified host docs** (`0.222.0`, `0.248.0`, `0.252.0`, `0.256.0`, `0.261.0`): Streamlined
  coordinator handovers (including `start.handover: "at_once"` in Desktop), offloaded `--start` in `start-inject` so a
  slow check doesn't time out other start context, and standardized all host docs under one skeleton
  (`interfaces/README.md`).
- **project-memory** (`0.12.0`–`0.14.0`): Tightened `defer-task` triggers (`0.13.0`), updated memory guidance to treat
  entries as claims to verify and to record rejected approaches (`0.12.0`), and updated repository URLs (`0.14.0`).

## 2026-11-23 to 2026-11-29

**session-orchestration** `0.150.0`–`0.208.0` · **project-memory** `0.4.0`–`0.11.0`

- **Cross-coordinator links** (`0.154.0`): Added `session-status --link` (`create`, `join`, `send`, `list`, `renew`,
  `remove`) so coordinators under different accounts or belonging to collaborators can message each other over a shared
  private GitHub repository, with approval gating and outbound scrubbing.
- **Shared team mode and task ownership checks** (`0.150.0`, `0.153.0`, `0.154.2`, `0.158.0`): Added the newcomer setup
  flow for repositories with committed `.claude/coordination/`, task ownership checks before launch (`--claim`), team
  coordination rules (`team.md`), and sub-coordinator scoping.
- **Private report pages** (`0.156.0`): Optional `features.report_artifacts` publishes finished research, retro,
  design, or review reports as private claude.ai pages after scrubbing, linked from the board.
- **Leaner coordinator playbook and reply card** (`0.200.0`, `0.201.0`): Split the coordinator `SKILL.md` under 13,000
  characters by moving event-specific details to dedicated docs, and kept the always-loaded reply card under 1,000
  tokens.
- **Automatic leftover cleanup** (`0.194.0`): The watcher automatically removes finished worktrees whose commits are
  already on origin and stops completed sessions without extra prompts.
- **project-memory** (`0.4.0`–`0.11.0`): Added **skill drafts** (`0.6.0` — recurring 3+ step procedures saved as drafts
  and promoted to `.claude/skills/` via `/graduate` after scrubbing), **unused memory detection and archiving**
  (`0.7.0` — flagging entries uncited for 14 days and archiving past 30 days with restore), plugin-case graduation
  (`0.8.0`), exact doc-edit previews in `/graduate` (`0.9.0`), and faster config loading (`0.4.0`).

---

Earlier releases (`session-orchestration` `0.1.0`–`0.149.0`, `project-memory` `0.1.0`–`0.3.0`) predate the weekly
changelog; see `git log --oneline -- 'plugins/*/.claude-plugin/plugin.json'`.

## Publishing a weekly entry (maintainers)

Once a week, group the per-merge bumps since the last heading into a new `## YYYY-MM-DD to YYYY-MM-DD` section at the
top of this file, written as user-facing changes rather than raw commit subjects. Optionally publish a GitHub Release
on the week's newest `<plugin>--v<version>` tag using the same prose (`gh release create <tag> --title "..." --notes-file …`).
