// An approval the coordinator queued: one question, each option a standalone action naming the task key.
// details: markdown shown when the ask is expanded; target: where the action lands (`app#282 src/a.ts:42`,
// `general`); body: a comment body file as read when queued (its sha256 and text); seen: expanded once;
// kind: a PR review finding's kind, optional and only with body (issue: the code is wrong; suggestion: works,
// could be better; question: scope or intent); sending: when a click's answer began to be submitted (the pane hides it meanwhile).
// The hivemind app reads and edits stored asks too: agree a change with it first (interfaces/app.md, The ask file).
export type AskKind = 'issue' | 'suggestion' | 'question'
export type AskBody = { path: string; sha256: string; text: string; cut: number }
export type Ask = {
  id: string; key: string; question: string; options: string[]; at: number
  details?: string; target?: string; body?: AskBody; kind?: AskKind; seen?: true; sending?: number
  // A GitHub PR, OWNER/REPO#N: the ask applies while it is open (swarm status's Stale section looks it up).
  still_applies?: string
  // The Action a relay of the yes carries (asking.md): the answer prompt ends with `Action: <it>`.
  action?: string
  // The session that runs the action (its name or id): a Yes click grants it the action (relaying.md, Grants).
  session?: string
  // A click on an ancestor coordinator's pane (relaying.md, Nested projects' asks), written there once its prompt went:
  // the option, that coordinator's session id, cwd and name, and the click's time (ms). This project's pane verifies
  // it against that session's transcript and submits it as its own answer.
  answered?: AskAnswered
  // Why the last such answer was put back (it didn't verify, or wasn't taken within 24 hours), drawn on both panes.
  bounced?: string
  // A feature ask (asking.md, Feature asks): the slices (session names) one Yes covers, what it covers of each, for how
  // many days. Its Yes writes a feature grant (feat-*.json) the slices' hooks and swarm approval feature read.
  feature?: AskFeature
}
export type FeatureCover = 'start' | 'land' | 'release'
export type AskFeature = { slices: string[]; covers: FeatureCover[]; days: number }
// A feature grant as the pane reads it back for its live line: the file, its fields, and the slices that landed.
export type FeatureGrant = { file: string; key: string; root: string; slices: string[]; covers: FeatureCover[]; until: number; quote: string; at: number; by: string; landed: string[]; row?: string }
export type AskAnswered = { option: string; by: string; cwd: string; name: string; at: number }
// The project state the pane shows: the status command's output, the adapter's `pending` and `urls` text, and
// the sessions the sweep saw (swarm status agents).
export type Board = { status: string; pending: string; urls: string; agents: string; at: string }
// A project action (.claude/coordinator-actions.json, or a status `fix:` line): a command run in the project root.
export type PaneAction = { label: string; hotkey?: string; command: string; when?: string }
// The file's actions whose `when` passed at the last sweep, the labels of all of them, its validation errors,
// and the project root.
export type Actions = { root: string; shown: PaneAction[]; owned: string[]; errors: string[] }
// The last action run's outcome: its label, whether it exited 0, and its last output line.
export type ActionResult = { label: string; ok: boolean; line: string; at: string }

export type SentFile = { path: string; sha256: string }
export type HandedBody = AskBody & { size?: number } // size: it isn't text, so no text here
// A command a session handed the user (hand_command), as kept in ~/.cache/session-status/commands/<id>.json: the
// task key, the session's id, folder (where Run runs it) and CLAUDE_CONFIG_DIR ('' = the default account), the command (one line, run
// exactly as written) and what it does, when it was handed (ms), and an optional `after` (the id or exact command of
// an earlier handed command under the same key that must succeed first). `host: 'app'`: handed in the hivemind app,
// so no sweep drops it for its age. `run: false`: Copy only, no Run (it needs a terminal or a password, or stops or
// restarts the app). `files`: the files whose text it sends, with their sha256 when handed (approved-action.sh --read); none known: no field.
// The app reads these files too (interfaces/app.md): agree a format change with hivemind. The pane adds `running` while its Run press
// works, the outcome of the last Run that didn't remove it (refused or failed), and `bodies`, the files whose text it posts
// as the card shows them (sha256 '': unreadable).
export type Handed = {
  id: string; key: string; session: string; cwd: string; account: string; command: string; what: string; at: number
  after?: string; host?: 'app'; run?: false; files?: SentFile[]; running?: true; outcome?: string; bodies?: HandedBody[]
  claim?: { state: 'live' | 'dead'; run: string; by: string; aged?: true } // who runs it, from <id>.claim (never in the command file)
}
// A handed command that succeeded (Run exited 0, marked done in the app, or withdrawn as done), kept in ~/.cache/session-status/handed-done/
// for HANDED_TTL so dependent commands (`after`) unlock across sweeps and restarts.
export type HandedDone = { id: string; key: string; command: string; at: number }
// A permission prompt hooks/blocked.sh request waits on for the pane's Allow this call, from
// ~/.cache/session-status/blocked/<sid>.json: the tool, the call as shown, its sha256 and when the wait ends (epoch s).
export type Perm = { sid: string; tool: string; call: string; hash: string; until: number }
// An unread answer the coordinator wrote (features/answers.md): its file's name and mtime (ms), the question (its first
// line) and the rest.
export type Answer = { name: string; at: number; question: string; body: string }

// A pane section's state (config pane.sections): open, its rows; line, its title alone; hidden, named in the pane's
// last line.
export type SectionState = 'open' | 'line' | 'hidden'

// A Waiting on you row the user put off with Later (kept in $.store `snoozes`): the session's 8-character id, its
// task key, what brings it back (`ci:OWNER/REPO#N` its PR's checks finish, `turn:ID` a turn of that session ends,
// `reset` the 5-hour limit resets, `time`) and the time (ms): when it was put off, or for reset and time when it returns.
export type Snooze = { id: string; key?: string; until: string; at: number }

// A card's Peek view: the row it shows under (its base id) and swarm session peek's text; loading while that runs.
export type Peek = { row: string; text: string; loading?: true }

// The phone inbox as the pane shows it: the page's url, the devices paired and those asking to pair (their code to
// approve, when they asked), the last sweep's line, and the last error.
export type PhoneView = {
  url: string | null; devices: { fp: string; label: string; code: string }[]
  pairing: { fp: string; label: string; code: string; at: number }[]; last: string | null; error: string | null
  move: string | null // the url a phone_setup waits to move the page to, until the user presses Move page or Keep
  pairUntil: number | null // when the pairing window (the pane's Pair a phone) ends; requests are listed only inside it
}

// refreshing: a sweep is running;
// selected: the item whose actions show; dismissed: notices hidden for this session;
// actions, actionResult, actionBusy: project actions, the last run's outcome, the label of the one running.
declare module 'claude-code' {
  interface PluginState {
    'session-orchestration': {
      asks: Ask[]; board: Board | null; seq: number; refreshing: boolean
      // config pane.sections (slug → state), read each sweep and set by a title press; the hidden sections shown.
      paneSections: Record<string, SectionState>; showHidden: boolean
      // The seen store (on-you section slug → item ids seen); null until this pane reads it.
      seenItems: Record<string, string[]> | null
      selected: string | null; dismissed: string[]
      actions: Actions | null; actionResult: ActionResult | null; actionBusy: string | null
      // swarm status activity's text: what each live session is doing (refreshed every minute).
      activity: string
      // Session ids a Compact press is running for: one at a time per session.
      compacting: string[]
      // Session ids an Up or Down a rung press (swarm session set) is running for: one at a time per session.
      setting: string[]
      // The coordinator's stable name, set by /rename once the turn that called open_pane ends.
      naming: string | null
      // This session's last /rename that worked, kept here so a reload inside RENAME_SETTLE_MS still sees it.
      renamed: { at: number; name: string } | null
      // reload_plugins was called: /reload-plugins runs once the turn ends.
      reloading: boolean
      // Approval groups (`group-KEY`) and asks (`ask-ID`) whose open state the user flipped from its default.
      asksOpen: string[]
      // The open card's Peek view, one at a time.
      peek: Peek | null
      // The pane also lists live sessions of every other project (activity read with --all-projects).
      allProjects: boolean
      // The brief tab is showing; the start day picked in it (null: the last working day).
      yesterday: boolean
      ydDay: string | null
      // swarm status brief --json's text (the daily brief) for that day, when it was read (HH:MM); loading while it runs.
      ydText: { day: string | null; text: string; at: string; loading?: true } | null
      // The standup (standup-summary) written from the reading `of` (its text); loading, or failed with the reason.
      ydSum: { of: string; text: string; loading?: true; failed?: string } | null
      // The brief tab shows every task's list of items, not the brief.
      ydList: boolean
      // The commands sessions handed the user (hand_command), read from their files each minute; the ones that succeeded
      // recently (for `after` ordering); the last Run's result.
      handed: Handed[]
      handedDone: HandedDone[]
      handedResult: ActionResult | null
      // The permission prompts whose card offers Allow this call, read each minute.
      perms: Perm[]
      // The unread answers in the answers folder (features.answers), newest first, read each minute.
      answers: Answer[]
      // The configured terminal (swarm config get terminal), read each sweep: plain shows no tab or split.
      terminal: string
      // The pane's label language (swarm config get ui.language: en | uk), read each sweep.
      uiLang: string
      // The header's details toggle (no hotkey): the cards' raw lines (commands, folders, status·extra·wt·session).
      details: boolean
      // The review inbox open_pane watched in this session: a reopen doesn't watch it again (or repeat its line).
      inboxWatched: string | null
      // This session asked Claude Code Desktop to pin it (register.tsx desktopPin): it doesn't ask again, so the user's unpin holds.
      selfPinned: boolean
      // How many pane answers wait to go out together as one prompt (register.tsx holdAnswer).
      heldAnswers: number
      // The asks of nested projects that opted in (swarm coord nested), read each minute: each project's
      // root, coordinator name, whether it set "all", hex16 of the root, asks store file and the asks this pane lists
      // (register.tsx nestedListed), and how many answered here wait for that project's own pane to take (Ask.answered).
      nested: { root: string; name: string; all?: true; hex: string; file: string; asks: Ask[]; waiting: number }[]
      // The live feature grants for this project and its nested ones (register.tsx loadFeatures), read each minute.
      features: FeatureGrant[]
      // The phone inbox: its page, paired devices, and the last mirror's outcome.
      phone: PhoneView
      // The Waiting on you rows put off (Later), mirrored from $.store each minute; the row whose Later choices show.
      snoozed: Snooze[]
      laterOpen: string | null
    }
  }
}
