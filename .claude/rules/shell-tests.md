---
paths:
  - "**/*.test.sh"
  - "**/orchestrating-sessions/**"
  - "**/session-orchestration/lib.sh"
  - "**/session-init"
  - "**/session-status-adapter"
  - "**/hooks/approved-action.sh"
  - "**/hooks/grants.sh"
---

# Running the sectioned suites

In `session-status.test.sh` run only the sections your change touches: `bash session-status.test.sh NAME…`, picking
each `if section NAME; then` block that runs the option or behaviour you changed
(`grep -n -e '--yourflag' -e '^if section'` shows which; a fixture or helper change at the top touches all of them).

A run with `move`, `init` or `config` (about 10 min) starts with `run_in_background`, its output in `$CLAUDE_JOB_DIR/tmp`; run the other checks in their own response meanwhile, never beside it (each waits for the slowest).

A section whose code calls `gh` stubs it first (`gh_offline`): a real `gh` hung Ubuntu CI for over an hour while macOS passed. While a run is going, don't edit `session-status` or `lib.sh` (each `run` re-reads the script), and keep apostrophes out of comments inside their single-quoted awk programs (one ends the bash quote; `bash -n` catches an odd count only).

In `approved-action.test.sh` the same: `bash approved-action.test.sh NAME…`, picking each section whose checks run the
gate you changed (`grep -n -e '<a command it gates>' -e '^if section'` shows which). A change to the shared parsing
(quotes, heredocs, `$(…)`, chains) runs the parsing sections (`reads misc mentions split delimiters heredoc closed
inert`) plus the gate's own; a review runs the sections the diff touches. With no section named the suite refuses
locally (`TEST_ALL=1` forces it, for a change to the fixture at the top or `grants.sh`): the whole suite is CI's.

To run `session-status.test.sh` on another commit, extract `git archive <sha> plugins/session-orchestration
plugins/project-memory`, not session-orchestration alone: `pm_dir` (lib.sh) needs the sibling, so handover's `--start`
check fails on "project-memory isn't installed" in a stripped tree (base too).
