---
name: squashing-a-branch-before-review
description: Use before the code review and push of a plugin branch that grew more than one commit (wip, fix-after-test, review fixes), so the release takes its name and patch/minor from one commit.
---

# Squashing a branch before review

`.github/release.sh` names a release after the newest pending commit's subject, and makes it a patch only when
every pending commit carries `Release: patch`. A trailing "fix test" or "wip" commit would name the release, or
turn a fix into a minor. So sessions fold a branch into one commit before reviewing it.

1. Run the checks first (LANDING.md step 2), so the commit you make is the one you tested.
2. Find the base: `git fetch -q origin`, then `git merge-base HEAD origin/main` (or the commit the branch started
   from, when it hasn't been rebased).
3. Keep a message you already wrote: `git log -1 --format=%B <sha> > "$CLAUDE_JOB_DIR/tmp/msg.txt"`; otherwise write
   one there: `<plugin>: <what changed, in plain words>`.
4. Fold: `git add -A plugins` (plugin paths only, never a scratch file), `git reset -q --soft <base>`,
   `git commit -q -F "$CLAUDE_JOB_DIR/tmp/msg.txt"`, adding `--trailer 'Release: patch'` when the change only fixes.
   `git status --short` is empty and `git log --oneline <base>..HEAD` shows one commit.
5. Review that one commit: `/code-review high <branch>` (or `origin/main...HEAD`), never a bare `<base>` sha:
   code-review reads a sha as the commit to review, so it would check main's commit, not your branch.
   Apply what it finds, rerun the touched sections, and `git commit -q -a --amend --no-edit`, so the branch stays
   one commit.
6. Already pushed: `git push --force-with-lease --force-if-includes origin <branch>`, alone (the form the approval
   hook allows on your own open PR's branch).

A branch that already released keeps its released commits: rebase it onto main first and fold only what came after.
