# Running a plan

The coordinator's rules for a long task, and for a plan when parallel work needs one. Read this before you start a
long task or split one into chunks, and on a `handoff ready: KEY cN` (a chunk) or `handoff ready: KEY` (a task) message (a handoff that needs you). Flags and the plan table:
[status-reference.md](status-reference.md#plans-and-chunks).

**A long task runs as one session**, however big: its brief gives the goal, why and done-when, the session picks the
steps and their order, and at its context mark it hands itself over (step 5). Size alone doesn't make a plan: work a
session splits itself costs the same per growth as chunks you size (213 tasks past 3 × L, 2026-12). A design task's
approved plan goes on in that session's chain: hand it to kind build, `session-status --handover ID --model M --effort
E -- 'build stage N'` (M, E: what `session-status --kind build` prints).

**A plan** (a chunk table, run by `--plan`) is for when order or parallel work truly matters: pieces that run at once
in separate sessions, their touches apart, with Deps holding the order between them. Steps one session can take in
turn aren't a plan, kind changes included (`--handover --model`).

**Three chunks or more: propose a sub-coordinator instead**. When
a plan would have 3 or more chunks, don't run it yourself: queue one
`ask_approval`, the same ask that would start the task, "Start KEY under its own coordinator (coordinator: M/E):
<what>. It plans the chunks and asks you for the plan here.", and on the yes start it ([sessions.md](sessions.md),
Sub-coordinators). Under a sub, the sub does everything below and you only start it; smaller plans stay yours.

1. **Split.** One chunk per piece, each with a done-when, its touches, an est and a clean stop point (everything
   committed, nothing running). The est is a signal, not a cap: the growth in context you expect (S ≤ 22K, M ≤ 43K,
   L ≤ 65K; past L is fine, since the chunk hands itself over like any session). A `build` est counts ×1.35, and a
   chunk past 2× its est at a handoff counts as a failure for sessions.md's "same failure twice" rule (step 5).
2. **Write the plan** as a table under `## Plan` in `<replies>/PROJ-123.md`, and run `session-status --plan FILE --check`.
   Write one brief per chunk, `<replies>/PROJ-123-cN.md`, from `--plan FILE --brief N`, plus a shared
   `PROJ-123-chunk-rules.md` (paths, setup, interface, checks, landing by fast-forward). Keep plans in the replies folder.
3. **Start** what `--plan FILE --next` prints; a chunk it lists again died or handed off: start it, or take its
   handoff. With `plan.enabled: false` run the task without a plan. For several chunks to start, land and release on
   one Yes, queue one feature ask listing their names (`KEY-cN`) with each row's done-when in `details`; then start a
   chunk with no start ask once `session-status --feature KEY --covers start KEY-cN` exits 0
   ([relaying.md](relaying.md#feature-approvals)). A changed done-when or a new chunk is a new feature ask.
4. **Models** by kind ([choosing-model-effort](../choosing-model-effort/SKILL.md)), from `plan.models` (`default` in the table); `fable` only under an account config `fable.accounts` lists. A row's Model/effort cell may also be a comma list of 2 to 4 models (`gemini-4-neon/high, opus/medium`, never for `release`): `--plan FILE --next` picks per runnable row from the pool with room (printing each row's reason on stderr, reading agy once), and `--plan FILE --done N` logs the model it picked.
5. **Handoffs** (in the coordinator app the app does them: [app.md](../../interfaces/app.md), Handover). A chunk or task session at its context mark hands itself over (`session-status --handover --self`:
   its successor keeps its name, it is stopped once idle) and sends nothing; its row shows `superseded by`. Don't tell
   the user. It messages you only when that failed, made no progress, or (a chunk) ran past 2× its est:
   **A `handoff ready: PROJ-123 cN` message**: `session-status --handover <id> -- '<next step>'`,
   which takes the chunk's model and effort from its plan row; a chunk with `## cN: done` gets none. A chunk that
   handed off past 2× its est: add `--escalate` (one rung up from the row's). The same failure twice: sessions.md, Repeats and reloads. **A `handoff ready: PROJ-123` message** (a task): `session-status
   --handover <id> -- '<next step>'`, the next step from `## Handoff` in its replies file. Message and attach the
   successor's plain name; a `-prev-K` name is a finished predecessor.
6. **Recalibrate** with `retro.py chunks` (its ratio line, act against est) and size the next ests by it.
