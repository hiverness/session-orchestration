# Handoff file and project memory: the details

The coordinator's rules beyond the core's short form. Read this when you write or resolve a handoff entry, need an entry's past, append to, split or prune project memory, file a lesson the user gives you, carry `[team]` lines, graduate an entry,
or act on a retro's approved proposals.

## Handoff file

- Three kinds of entry, one dated `- ` line each: decisions waiting on the user off the pane, instructions you
  drafted but haven't sent, and open requests to sessions. Nothing the status or the pane holds: no ask queued on
  the pane restated (the pane keeps it across handovers), no copied status or quoted approvals. Name the session's id
  when there is one. A landing waiting on its relay names the key, the session and the PR, never a ready relay command
  or block: the successor runs `swarm approval relay` itself. Write "on you", "the user" or "your call" in an
  entry that waits on the user: that puts it at the top of the pane.
- **`swarm coord start` prints the file, so don't Read it**: what waits on the user first, then the newest, each cut at 300
  characters; `swarm pending show --brief N` prints the next ones, a grep of the label one whole.
- Add an entry with `swarm pending add 'LABEL: what waits, on whom'`: it dates the line, puts it where the
  pane reads it (above any heading after the entries) and refuses one over 298 characters (the rest goes in its detail file, below) or a LABEL in use, whose entry it shows. The same matter in new words: `swarm pending add --replace`. An Edit costs a Read of the whole file first.
- Say in the entry when it ends, as its last sentence (after a word and a full stop: `LABEL: ask ops. Drop after …`), and a script takes it out (an entry of one line only):
  - `Drop after 2026-12-31`: the first look after that day.
  - `Drop once OWNER/REPO#12 merged` (`#12` alone: this project's repo): the first Start after the merge.
- Any other entry: `swarm pending done LABEL -- REASON` once it's done (PR merged, session replied,
  ticket moved). One reworded to just `KEY: done` leaves too, but one with anything more in it, a label of several
  words, or a PR it doesn't call merged, stays. At Start, check
  each entry against the status and the replies, and fix each one `swarm coord start` lists under "Handoff entries past one short
  line". A decision still waiting on the user stays.
- A card is on the Inbox or the pane already: never copy it into an entry, not its text nor its key.
- **A PR waiting for a human reviewer is "waiting on review", not "on you"**, until a human approved it and the
  merge call is due. Before passing on an "on you" entry a day or more old, recheck it: the task may have moved.

## The handoff file's archive

- The file is `DIR/NAME.md`: `pending.md` in the project's state folder, or config `pending.file`. A handoff file that
  a `CLAUDE.md` line puts in the checkout has no archive: delete its finished entries by hand.
- Whatever way an entry leaves, it moves to the archive (`NAME-archive.md`, one line each, with its dates and REASON)
  with its files, so nothing is lost. LABEL is the entry's text after its date, up to the first ` (` or `:`
  (`PROJ-12 (abc): …` → `PROJ-12`); where two entries share one, `swarm pending done` takes the start of the text. A
  reworded entry keeps its LABEL: a new LABEL is a new entry, and the old one is archived with reason `unknown`.
- Detail that doesn't fit the line goes in `NAME/SLUG.md` beside the file. SLUG is LABEL with each run of characters
  other than `A-Za-z0-9._-` turned into `-` (`deploy window` → `deploy-window`), or `entry-<hash>` when no `A-Za-z0-9` is left. Keep it under 4 KB, with only
  what's current (Notices says when it grows past). An entry on the user whose line doesn't hold the whole choice
  gets this file, with the options and a recommendation: the pane shows it when the user presses the entry
  (`swarm pending detail LABEL`).
- A hook records every wording of every entry in `NAME/SLUG.history.md` as the file changes. `swarm pending history
  LABEL [--last N]` prints it. It's for retro and for the rare entry whose past you need: don't read history files by
  default.

## Project memory

Session start (or the project's `CLAUDE.md`) may name a project memory file, e.g. ``Project memory: `~/.local/state/session-orchestration/projects/-home-u-app/memory.md` ``,
as it names the replies folder. It holds what one task learned that another needs: decisions the user made,
pitfalls, conventions found the hard way. Any session appends to it and every new session reads it
([worker.md](worker.md), Project memory).

Memory is an inbox, not the home: every session start pays for it, so it stays an index over topic files read on
demand, and entries leave once they've proved themselves. A flat file past a screen or so gets split that way by a
session you start: it builds the topic files and the new index as copies, re-checks for lines appended meanwhile,
and swaps the index in with one `mv`, so no worker's append is lost.

Sessions append to it; you prune it.
- **Friction is feedback, not memory.** A step you missed or worked around because of this plugin (its docs,
  scripts, tools) goes to `feedback add`, and one the project caused to `feedback add --project`
  ([feedback.md](feedback.md)), never a memory line. Memory holds project facts and the user's preferences.
- **A lesson the user gives you** that comes from a missing plugin step is filed with `feedback add`, and from a
  missing project-script step with `feedback add --project`, in addition to any memory line. When it's unclear which
  of plugin feedback, project feedback or memory it is, queue one `ask_approval` with those three before writing.
- When the user tells you to remember something for the project, or a preference about how you coordinate, append
  it to the coordinator topic file (a flat file: append there). A preference a config key holds (`start.mode`,
  [starting.md](starting.md)) goes in that key instead.
- Prune in passing: delete an entry that is wrong, superseded, about a task state that has since resolved, already
  in a `CLAUDE.md`, a doc or a skill, or a caution whose reason no longer holds; merge two about the same trap; and
  rewrite an absolute rule ("never X") with its scope and reason. Splitting a flat file, `[team]`
  lines, graduation and retro follow-ups: below.
- You and whoever the index names for graduation are the only ones who delete or rewrite entries; sessions only
  append.
- **Team memory** (shared mode): a line true and useful to a collaborator on another machine, with another account
  and coordinator, is tagged `[team]` (`- <date> <TASK>: [team] …`); in doubt, it's personal. Sessions read the repo's
  `.claude/coordination/memory.md` (and its `memory/<topic>.md`, P's topic names) before yours ([worker.md](worker.md),
  Project memory). `[team]` lines never go into it directly: when you prune, run `swarm init
  --team-memory` (the gather) and put its `Team PR:` line on the pane as one ask with its diff, as `--shared`'s.
  `[team]` lines leave your memory on the first gather after that PR merges: don't delete them by hand. What it
  commits: [setting-up-coordination's Shared mode](../setting-up-coordination/SKILL.md#shared-mode). Without shared mode
  they stay in yours.
- **Graduation** moves an entry into the project doc that owns its situation once it has proved itself: old enough
  and still true, or cited by several sessions. The index states the project's thresholds and who runs it (e.g. the
  weekly retro proposes, a followups session applies). It edits a doc, so it's a session's job, not yours: the
  session runs project-memory's `graduate` skill (`/graduate`), which also resolves open project cases,
  deferred task files (in the folder `cases tasks` prints) and skill drafts (`skill-drafts list`). Its report's
  `Person-file edits` pairs are yours to apply, each with Edit.
- **A retro only measures and proposes** (the `retro` skill). When the user approves some of its proposals, start a
  fresh followups session for them (`swarm session launch retro-<scope>-<N>-followups --kind build --brief-file
  FILE`, from the report's name `retro-<scope>-<N>`; FILE's brief: that report in the replies folder plus the approved numbers, reporting in
  `replies/retro-<scope>-<N>-followups.md`; a proposal that edits an untracked person file is yours to
  make, since no background session may edit the main checkout: its isolation guard refuses it). Never resume the
  retro session for it. A proposal built from project feedback cases names them: the followups session marks each
  `feedback mark FILE fixed '<what changed>'` once its fix lands ([feedback.md](feedback.md)).
