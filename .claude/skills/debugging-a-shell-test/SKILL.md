---
name: debugging-a-shell-test
description: Use when a plugin shell suite (`*.test.sh`) fails locally without saying which step, or runs far longer than usual and looks hung.
---

# Debugging a shell test

## It fails

1. Run only the section: `bash <suite>.test.sh SECTION > "$CLAUDE_JOB_DIR/tmp/out" 2>&1; echo "exit $?"`, then
   `grep -n -e FAIL -e 'failed at line' -e 'section .* failed' "$CLAUDE_JOB_DIR/tmp/out"`.
   (`grep -n '^if section' <suite>.test.sh` lists the sections.)
2. Find the last step it reached: trace the section in-process (a suite with sections runs each in a child `bash`,
   which `-x` doesn't reach): `TEST_SECTION=SECTION bash -x <suite>.test.sh > "$CLAUDE_JOB_DIR/tmp/trace" 2>&1`, then
   `grep -n -B3 -e 'failed at line' -e '<the message it printed>' "$CLAUDE_JOB_DIR/tmp/trace"`.
3. A long section: copy the suite's header (its fixtures and helpers, up to the first `if section`) plus the failing
   block into a debug copy beside the suite, so `here=` still finds the scripts; add `set -x` just before the step that
   fails and run the copy. Delete it before committing (`git status --short` shows it).
4. Fails only on Ubuntu CI: a BSD/GNU or bash 3.2/5 difference (`tail -r`, `sed -i ''`, `date -v`, main vs master,
   `VAR=x` before an outer `$(…)` instead of inside it).

## It hangs

1. List the suite's process tree: `pgrep -f '<your worktree>/<path>/<suite>.test.sh'`, then
   `pgrep -P <pid> | xargs -I{} ps -o pid,etime,command -p {}` (and once more a level down). The child with the
   large `etime` is the stuck one: a `swarm status watch` or `sleep` loop, a read from a FIFO, a stub that never answers.
2. Kill only your run: `pkill -f '<your worktree>/<path>/<suite>.test.sh'`. Never a bare
   `pkill -f session-status.test.sh`: parallel sessions run the same suites, and it kills theirs too.
3. Rerun that one section alone, in the background with its output in a file, and read the file when it ends.
4. A step that waits on something gets a time limit in the test, so it fails with a message instead of hanging.
