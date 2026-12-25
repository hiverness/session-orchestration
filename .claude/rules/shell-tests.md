---
paths:
  - "**/*.test.sh"
  - "**/orchestrating-sessions/**"
  - "**/session-orchestration/lib.sh"
  - "**/session-init"
  - "**/session-status-adapter"
  - "**/hooks/approved-action.sh"
  - "**/hooks/grants.sh"
  - "**/hooks/context-watch.sh"
  - "**/hooks/coordinator-guard.sh"
  - "**/test-slot.sh"
---

# Running the slow suites

`session-status.test.sh`, `approved-action.test.sh`, `context-watch.test.sh` and `coordinator-guard.test.sh` wait for one
of 3 machine-wide slots before they start (`test-slot.sh`; CI takes none), so start every run of them with
`run_in_background` and `timeout: 7200000` (its default 30 minutes count the wait too), its output in
`$CLAUDE_JOB_DIR/tmp`: a foreground call can spend its 10-minute cap waiting.
`waiting for a test slot` in the output means other sessions are testing, not a hang: leave it running.

In `session-status.test.sh` run only the sections your change touches: `bash session-status.test.sh NAME…`, picking
each `if section NAME; then` block that runs the option or behaviour you changed
(`grep -n -e '--yourflag' -e '^if section'` shows which; a fixture or helper change at the top touches all of them).

A run with `move`, `init` or `config` takes about 10 min; run the other checks and the review meanwhile, each in a later response, never in the same one (it waits for the slowest).

A section whose code calls `gh` stubs it first (`gh_offline`): a real `gh` hung Ubuntu CI for over an hour while macOS passed. While a run is going, don't edit the files it tests (each `run` re-reads `swarm` and `lib.sh`), and keep apostrophes out of comments inside their single-quoted awk programs (one ends the bash quote; `bash -n` catches an odd count only).

In `approved-action.test.sh` the same: `bash approved-action.test.sh NAME…`, picking each section whose checks run the
gate you changed (`grep -n -e '<a command it gates>' -e '^if section'` shows which). A change to the shared parsing
(quotes, heredocs, `$(…)`, chains) runs the parsing sections (`reads misc mentions split delimiters heredoc closed
inert`) plus the gate's own; a review of someone else's PR runs the sections the diff touches (your own `/code-review` runs none: LANDING.md step 2). With no section named the suite refuses
locally (`TEST_ALL=1` forces it, for a change to the fixture at the top or `grants.sh`): the whole suite is CI's.

CI splits the suites over jobs by file and by `if section NAME; then` line (`.github/suites.sh`), so a new suite or section needs no list: `git add` it.
A PR runs them on Ubuntu only; macOS (bash 3.2, BSD tools) runs after the merge, on `main`, so your local run is the only macOS one before it.
`.github/suites.test.sh` fails on a section line in any other form, which nothing would run.

To run `session-status.test.sh` on another commit, extract `git archive <sha> plugins/session-orchestration
plugins/project-memory`, not session-orchestration alone: `pm_dir` (lib.sh) needs the sibling, so handover's `swarm coord start`
check fails on "project-memory isn't installed" in a stripped tree (base too).
