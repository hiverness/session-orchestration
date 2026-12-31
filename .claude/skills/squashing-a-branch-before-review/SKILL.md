---
name: squashing-a-branch-before-review
description: Use before the push, draft PR and code review of a branch (plugin or repo-level) that grew more than one commit (wip, fix-after-test, review fixes), so the review sees one commit and a plugin release takes its name and patch/minor from it.
---

# Squashing a branch before review

`.github/release.sh` names a release after the newest pending commit's subject, and makes it a patch only when
every pending commit carries `Release: patch`. A trailing "fix test" or "wip" commit would name the release, or
turn a fix into a minor. So sessions fold a branch into one commit before reviewing it. A repo-level branch
(`.claude/`, `LANDING.md`, no `plugins/`) releases nothing, but folds the same way, for one reviewable commit.

1. Run the checks LANDING.md step 2 puts before a commit, and the one section that shows your new check fails without
   the fix.
2. Find the base: `git fetch -q origin`, then `git merge-base HEAD origin/main` (or the commit the branch started
   from, when it hasn't been rebased). Stacked on another local branch: use the sha of the parent commit your
   branch sits on now, never that branch's name. Its session may rewrite it, and a soft reset to the
   new tip folds that change in reverse into your commit.
3. Keep a message you already wrote: `git log -1 --format=%B <sha> > "$CLAUDE_JOB_DIR/tmp/msg.txt"`; otherwise write
   one there: `<plugin>: <what changed, in plain words>` (`repo: …` for a branch outside `plugins/`).
4. Fold: read `git status --short` and `git restore <path>` any tracked edit that isn't the branch's (a check's
   leftover). Then `git add -u` (the branch's uncommitted edits, in `plugins/`, `.claude/`, `LANDING.md` or anywhere)
   and `git add <path>` for each untracked (`??`) file the branch needs (never a scratch file; files already
   committed stay in the fold on their own), `git reset -q --soft <base>` (it keeps every committed change staged),
   `git commit -q -F "$CLAUDE_JOB_DIR/tmp/msg.txt"`, adding `--trailer 'Release: patch'` when a plugin change only
   fixes. `git status --short` lists nothing but scratch files left out on purpose, and
   `git log --oneline <base>..HEAD` shows one commit.
5. Push it and open the draft PR (LANDING.md step 2), then review that one commit while CI runs:
   `/code-review high <branch>` (or `origin/main...HEAD`), never a bare `<base>` sha: code-review reads a sha as the commit to review, so it would check main's commit, not your branch.
   Apply what it finds, run the step 1 checks again, and `git commit -q -a --amend --no-edit`, so the branch stays one
   commit; then step 6. `gh pr ready` waits for CI green on that head.
6. Already pushed: `git push --force-with-lease --force-if-includes origin <branch>`, alone (the form the approval
   hook allows on your own open PR's branch).

A branch that already released keeps its released commits: rebase it onto main first and fold only what came after.
