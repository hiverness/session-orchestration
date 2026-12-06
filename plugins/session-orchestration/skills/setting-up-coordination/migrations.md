# Migrations

What a project set up by an older plugin version needs done when the layout changes. One row per migration; `session-status --init --migrate` runs them in this order: m1 m2 m3 m4 m5 m6 m8 m7 m9 m10 m11 m12 m13 h1 h2 (m8 before m7, so the move sees the `pending.file` m8 brings over; m9 to m13 last). Design: the retro case `claude-plugins-auto-migrate`.

Class: **auto** = applied without asking (personal, untracked, restorable); **ask** = one pane ask `migrate-<id>` (Apply / Decline, what it changes in its details); **hand** = a pane ask `migrate-<id>` (Start a session / Not now).
"From" names the release after which a project needs it ("the release after <feature>", never a version that doesn't exist yet). This file alone says it: other docs ship with
their code, so `docs-lint.py` refuses the note there.

| id | From | Class | Detector (the `--check` line, prefixed `[id class]`, e.g. `[m7 auto]`; m8 prints `auto` or `ask`) | Fix |
|---|---|---|---|---|
| m1 | the release after config files and `approvals.delegate` (0.46) | ask | `delegation found in CLAUDE.md` | sets `approvals.delegate=true` in the person file |
| m2 | the release after the `features.accounts`, `features.review_inbox` and terminal opt-ins (0.47, 0.48); on GitHub, the release after the GitHub review inbox (layout 13) | ask | `second account found`, `review inbox found`, `detected <terminal>` | sets that one key (`features.review_inbox` in the repo file, the others in the person file); a tracked repo file: a team PR |
| m3 | the release after `history.dirs` (0.94) | ask | `project Stop hook commits a folder` | the folder to `history.dirs`, the hook out of `.claude/settings*.json` (the ask shows the diff); a tracked settings file: a team PR |
| m4 | the release after retro replaced rnd (0.98) | auto | `rnd-brief.md` exists | `--write`'s rename to `retro-brief.md` |
| m5 | the release after retro replaced rnd (0.98) | ask | the crontab has the rnd-weekly line | the line's path swapped to `retro-run` |
| m6 | the release after `start.mode` (0.99) | ask | a memory line naming the start mode | write `start.mode`, delete the line |
| m7 | the release after the state folder (0.102; includes 0.56 `pending.file` and the replies move) | auto; ask while sessions are live (or listing them failed); hand while the committed `CLAUDE.md` holds the path lines (no team PR: a session moves them) | `coordinator files outside P` | `--move` |
| m8 | the release after the repo file stopped setting `pending.file` and `history.dirs` (0.112) | auto (untracked repo file), ask (tracked) | `pending.file and history.dirs are ignored in the repo file` | move both keys to the person file; out of a tracked repo file by a team PR |
| m9 | the release after the state folder move (0.102), for a project moved by a move that left the local adapter naming old paths | auto | `.claude/session-status-adapter names files already moved to P` | `--migrate` points the adapter at P |
| m10 | the release after template-drift migration, for a section or adapter an older template wrote | ask | `FILE has lines from an older setup template` (CLAUDE.md, CLAUDE.local.md, an untracked local adapter), each `- OLD`/`+ NEW` pair and each line left alone indented under it (not once m10 is declined, so `--start` doesn't carry them); a line edited by hand alone asks nothing. Covered: the section's approvals paragraph (before 0.46), Reserved, Replies (before 0.64) and task start lines (also the one that pasted only ` --advisor A` from `--kind`, not its ` --disallowedTools=…`), and the github adapter's `+NAME`/`!NAME` review-word pair (rewritten only together) | rewrites those lines to the current template's, each untracked file backed up (a tracked one: a team PR); a line edited by hand stays and is named. The approvals paragraph is rewritten only when `approvals.delegate` agrees with it (delegated: true, so it waits for m1; not delegated: false, so with the key unset, which now reads true, it waits for m13), and never in a tracked file |
| m11 | the release after the adapter owner and claim migration, for a GitHub adapter written before ownership on start | ask | `.claude/session-status-adapter has no owner or claim` (an untracked local adapter whose header says it was written for a GitHub repo, with neither arm) | adds the template's `owner` and `claim` arms above its `*) exit 2 ;;` line (not their header comment), the adapter backed up; one with no such line (edited by hand) refuses: copy them from `templates/github-adapter`. A committed adapter isn't looked at: the team adds them by hand |
| m12 | the release after transcript retention | ask | `cleanupPeriodDays is N (or unset (30)) in ~/…/settings.json, under the 30 days …`, per account `list_accounts` names (with `features.accounts` on, each sharing the transcripts): the host deletes transcripts older than it, and the retro's 30-day windows, project-memory's graduation count and `unused` read them back 30 days. Unset (or an empty file) is asked too; 30 or more, compared as a number (1000.0 too), isn't. A settings file that isn't a JSON object: a plain `m12: … couldn't be read` warning (it doesn't hold the stamp) | sets `cleanupPeriodDays` to 400 in each named account's `settings.json` (other keys kept, written in place so a symlink stays one, backed up), the accounts found again as --check finds them. Per account, so it reaches every project on it: hence ask |
| m13 | the release after delegation on by default | ask | `approvals.delegate is unset, which now reads true` (neither the person file nor the person-wide config has a value, and `CLAUDE.md` has no delegation line: m1 has that one; a committed person file is ignored, so it counts as unset, and the line says to `git rm --cached` it first). An unset key read false before, so the project would flip to delegated unasked | Apply writes `approvals.delegate=false` to the person file (backed up), keeping it as it was; Decline takes the new default. A setup's `--write` now writes `true` (`false` with `--no-delegate`), so only a project set up before asks |
| h1 | the release after memory became index + topic files (0.32.2) | hand | flat `memory.md` | pane ask offering a session |
| h2 | the release after messages modules (0.52) | hand | the adapter mentions msgraph while `messages` is unset | pane ask offering a session |

Answering: `--migrate` stamps nothing while an ask or hand id is open. `--apply=ID [--dry-run]` runs one ask id's fix
(a hand id has none: a session does it), `--decline=ID` adds an ask or hand id to `P/setup.json`'s `declined`, which
`--migrate` then skips (`--check` still names it; `--apply=ID` still applies it). m7 isn't declined but put off: it asks
again while other sessions run and moves unasked once none does.

Team files (from the release after team migration PRs): a fix never writes a file git tracks in the checkout. It
writes that file's copy in a team worktree `.worktrees/coordination/migrate-<id>` on branch
`coordination/migrate-<id>` from `origin/<default>`, one team PR per id: the repo file's `layout` is raised to this
plugin's, the added lines are scrubbed as `--shared`'s are (a home path, an email, a session ID refuses and leaves no
branch), and `--apply` prints a `Team PR:` line handed as one pane ask, as `--shared`'s is. While that branch (local,
or a teammate's on origin) has a commit HEAD lacks by patch, `--migrate` lists `[ID wait]` instead of asking and stamps
nothing; once it merges and you pull, the next run stamps (a PR that won't merge, or merged changed: the line under
`[ID wait]` says how to drop the branch, and it's asked again). The fix reads the checkout's copy, so one that isn't
origin's (an uncommitted edit, an unpushed commit) refuses until it lands. A committed `layout` past this plugin's: `--check` warns
the team's files were migrated by a newer plugin, `--migrate` stops and `--write` refuses; update this account's plugin.

Changes that needed no migration (cosmetic, a feature offer, no reliable detector, or old rows still read): `--init` itself (0.42), the github adapter (0.43), generic coordinator rules in the plugin (0.44), `features.retro` (0.103), adapter `brief` and `standup-template` (0.113), `coordinator.purpose` (from the release after coordinator discovery: a feature offer, asked at `--start` while unset), adapter `owner` and `claim` in a generic adapter (from the release after ownership on start: optional calls; one written before answers neither, so a start checks only the origin branches; an untracked GitHub adapter gains them by m11, a committed one only by hand from the template), the newcomer flow (from the release after the newcomer flow: `--check`'s shared line, the proposal's team-files line, `--plugin`, a `/.worktrees/` exclude: all proposal and write behaviour, nothing already written changes), the section's Worktrees line (from the release after the docs-risk checks: its reason only; the old line still names the same command), the card keys `j` (Up a rung) and `v` (Down a rung) (from the release after live agent settings: the pane leaves out a `.claude/coordinator-actions.json` action on `j` or `v`, shows `✗ .claude/coordinator-actions.json #N "LABEL": hotkey "j" is the pane's own (Up a rung)` in its Actions section and loads the file's other actions; move that action to another key in the file), the GitHub adapter's `(PRs unavailable: …)` cut by characters, not bytes (cosmetic: an adapter written before may split a multibyte character in that line on GNU cut), `--plugin`'s marketplace repo `hiverness/session-orchestration` (from the release after the org move: a committed settings file keeps the old owner's repo, which GitHub redirects; `//=` never overwrites it, so change it by hand).

## Adding a migration

A change to what setup writes, or to where a project's files live, ships its migration in the same PR:

1. A detector: a `--check` line in `session-init` that starts `[<id> <class>] `, and its fix.
2. `LAYOUT` +1 in `lib.sh`.
3. A row here, with the id the code uses.
4. A fixture in `orchestrating-sessions/session-status.test.sh`, marked by a line `# migration fixture: <id>` (an ask-only or hand id may wait, through `no_fixture_yet` in `migrations.test.sh`): build the previous layout, run `--migrate`, assert the layout is current, run it again and assert nothing changed.

`migrations.test.sh` fails on an id in the code with no row here, or with no fixture marker. Two branches that both add one conflict on the `LAYOUT=` line; the second renumbers on rebase.
