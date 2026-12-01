---
name: resolving-a-rebase-conflict
description: Use when `git rebase origin/main` stops on a conflict in a plugin branch (a PR gone DIRTY, or a rebase before review), to merge main's change with yours and finish the rebase without losing either.
---

# Resolving a rebase conflict onto main

LANDING.md gives the rebase and the push. This is what sessions did in between, when the rebase stopped.

1. List the conflicted files: `git diff --name-only --diff-filter=U`.
2. For each, see what main changed there: `git log --oneline <merge-base>..origin/main -- <file>` and
   `git diff <merge-base> origin/main -- <file>`, `<merge-base>` being `git merge-base ORIG_HEAD origin/main`.
3. Find the hunks: `grep -n -E '^(<<<<<<<|=======|>>>>>>>)' <file>`, and Read around each. Keep both sides: main's
   change as it landed plus yours re-applied on top of it (a doc: main's wording plus your sentence; a table: both
   rows; a script: both branches of the logic). Resolve with Edit, not a python or sed rewrite. A conflict in a
   `plugin.json` `version`: take main's (a branch leaves `version` alone).
4. Check none is left: `grep -c '^<<<<<<<' <file>` prints 0; `bash -n <script>` for a shell script.
5. `git add <files>`, then `GIT_EDITOR=true git rebase --continue` (no editor in a background session). Repeat from
   1 while the rebase stops again.
6. Rerun the checks for what the conflict touched: the suite sections of those files
   (`bash <suite>.test.sh SECTION`), `claude plugin test` for a hook, `./docs-lint.py` for a doc.
7. Push: `git push --force-with-lease --force-if-includes origin <branch>`, alone.

Lost midway: `git rebase --abort` puts the branch back as it was. A conflict you can't resolve without a design
choice (both sides changed the same rule): say so in your report with the two versions instead of picking one.
