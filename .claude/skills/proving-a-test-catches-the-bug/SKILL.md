---
name: proving-a-test-catches-the-bug
description: Use after writing a bug fix and its new check in a plugin shell suite, to show the check fails on the old code and passes on the fix before you commit or report.
---

# Proving a test catches the bug

A new check that also passes on the unfixed code proves nothing. Sessions ran the check against the old file with
the new test in place.

1. With the fix and the new check both in the worktree, save the fixed file:
   `cp <path> "$CLAUDE_JOB_DIR/tmp/fixed"`.
2. Put the old version back in place: `git show HEAD:<repo path> > <path>` (`origin/main:<repo path>` once the fix is
   committed). The suite finds its script beside it (`here=$(dirname "$0")`), so the old copy has to sit at the same
   path. A suite that only reads one file can instead run from a scratch folder holding the old file, the suite and
   the helpers it sources.
3. Run only the section holding the new check: `bash <suite>.test.sh SECTION > "$CLAUDE_JOB_DIR/tmp/old.out" 2>&1;
   echo "exit $?"`. It must fail, and on the new check (its FAIL line), not on something else.
4. Restore the fix: `cp "$CLAUDE_JOB_DIR/tmp/fixed" <path>`, rerun the section: it passes. `git diff --stat` shows
   only the changes you meant.
5. Say it in the done report or PR body: "the new check fails on the old <script>".

Don't use `git stash` for this: it takes the new test away with the fix. For LANDING.md step 2's "compare with main
before blaming your change", set your work aside in a temporary WIP commit: the stash stack is shared with every
worktree, so another session can pop yours.
