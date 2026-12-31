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

# Running and writing shell tests

CI runs every suite. Locally run one section at a time, for the reasons LANDING.md step 2 lists, never a whole folder.

Pick the section whose checks run the behaviour you changed: `grep -n -e '--yourflag' -e '^if section' <suite>` shows
which, then `bash <suite>.test.sh NAME`. Leave `move`, `init` and `config` of `session-status.test.sh` to CI (about 10
minutes here): prove a new check there in a copy of the suite's header plus your block
(`.claude/skills/debugging-a-shell-test`, "It fails" step 3).

`session-status.test.sh`, `approved-action.test.sh`, `context-watch.test.sh` and `coordinator-guard.test.sh` wait for one
of 3 machine-wide slots before they start (`test-slot.sh`; CI takes none), so start them with `run_in_background` and
`timeout: 7200000` (its default 30 minutes count the wait too), output in `$CLAUDE_JOB_DIR/tmp`. `waiting for a test
slot` means other sessions are testing, not a hang: leave it running.

Run the section locally before the PR when you touched code macOS runs differently, since the PR's own run is Ubuntu
only: `sed -i`, `date`, `stat`, `tail -r`, `mktemp`, `ps`; a `case`, quote or heredoc inside `$(…)`; `${x//a/b}` on long
text; an empty array under `set -u`.

A new check doesn't compare elapsed seconds with a tight limit, which fails on a busy machine. To show that something
doesn't wait, check the order: the result is there while the slow stub is still held. To show that a call is cut off,
let the stub hang for 600 s and allow 300. To show that code isn't slow, limit its
CPU time, which a busy machine barely moves (`cpu` in `pending.test.sh`), or compare with a small run beside it.

A section whose code calls `gh` stubs it first (`gh_offline`): a real `gh` hung Ubuntu CI for over an hour while macOS passed. While a run is going, don't edit the files it tests (each `run` re-reads `swarm` and `lib.sh`), and keep apostrophes out of comments inside their single-quoted awk programs (one ends the bash quote; `bash -n` catches an odd count only).

`session-status.test.sh` and `approved-action.test.sh` refuse to run locally with no section named: the whole suite is
CI's. For a change to the approval hook's shared parsing (quotes, heredocs, `$(…)`, chains) run the one parsing section
nearest your change (`reads misc mentions split delimiters heredoc closed inert`); CI runs the rest. A review runs no
suite, your own or of someone else's PR.

CI splits the suites over jobs by file and by `if section NAME; then` line (`.github/suites.sh`), so a new suite or section needs no list: `git add` it.
A PR runs them on Ubuntu only; macOS (bash 3.2, BSD tools) runs after the merge, on `main`, and holds the install until it is green.
`.github/suites.test.sh` fails on a section line in any other form, which nothing would run.

To run a section of `session-status.test.sh` on another commit, extract `git archive <sha> plugins/session-orchestration
plugins/project-memory`, not session-orchestration alone: `pm_dir` (lib.sh) needs the sibling, so handover's `swarm coord start`
check fails on "project-memory isn't installed" in a stripped tree (base too).
