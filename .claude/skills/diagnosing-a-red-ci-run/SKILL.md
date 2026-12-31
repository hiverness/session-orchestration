---
name: diagnosing-a-red-ci-run
description: Use when a PR's or main's test.yml run is red and you must tell your break from a flake or someone else's break before rerunning, fixing or reporting.
---

# Diagnosing a red CI run

LANDING.md says what to do once you know whose red it is (rerun a runner-less job, fix forward, tell the
coordinator). This is how sessions found out. Run each `gh` command alone in its own call.

1. **Which job and step.** `gh pr checks <N> -R OWNER/REPO` names the failing check; `gh run view <RUN> -R OWNER/REPO`
   lists its jobs with their ids. `shell (ubuntu-latest)` only sums up a PR's `ubuntu (N)` jobs, which ran the
   suites; `macos (N)` jobs run on `main` only. Read the red one of those (its last lines name the failed suites). A job with no failed-step log (cancelled, timed out):
   `gh api repos/OWNER/REPO/actions/jobs/<JOB> --jq '.steps[] | "\(.name)\t\(.conclusion)"'`. A failed job, or one
   that hit its time limit (cancelled, with steps), gets a label from the run's `triage` job (`.github/ci-triage.sh`, Haiku on step 3 below): `gh run view <RUN> -R OWNER/REPO` lists its
   `ci-triage` notice, `flake: …` or `real: …`. A hint that tells you where to look first; step 3 still decides.
2. **Save the log once, then read the file.** `gh run view <RUN> -R OWNER/REPO --job <JOB> --log-failed >
   "$CLAUDE_JOB_DIR/tmp/fail.log" 2>&1`. Find the failure:
   `grep -n -e 'section .* failed' -e FAIL -e 'not ok' -e '##\[error\]' "$CLAUDE_JOB_DIR/tmp/fail.log"`. Each line
   starts with a job/step/timestamp prefix: `cut -f3- | cut -d' ' -f2-` strips it (the job and
   step names vary in length, so no fixed column does).
3. **Is it yours?**
   - `gh run list -R OWNER/REPO -w test -b main -L 6`: main red on the same section before your change landed: not
     yours (LANDING.md, "Red before yours too").
   - The failing suite is in no file your change touched (`git diff --name-only origin/main...HEAD`), it passes
     locally, and `git log --oneline -3 origin/main -- <that test file>` shows nothing new: a flake candidate. Check it
     failed the same way elsewhere: `gh run list -R OWNER/REPO -w test --status failure -L 10`, then
     `gh run view <OTHER> -R OWNER/REPO --log-failed | grep -m3 FAIL` for each.
   - A job cut by its time limit: look at the silence before the cut. Many runners name a test only once it ends, so
     "every listed test passed" clears nothing. The log doesn't name what hung and the PR adds or changes a test: yours.
     The log shows something else hanging (another suite's heading, an install or download step): a flake candidate.
   - `macos (N)` red on `main` after a green PR: the PR never ran on macOS, so suspect the landing itself first.
   - Fails on one OS only: a BSD/GNU or bash 3.2/5 difference (the ones already hit: `tail -r`, `sed -i ''`,
     `date -v`, main vs master, `VAR=x` before an outer `$(…)`).
4. **Act.**
   - A runner-less cancel on `main`: `rerun-runnerless.yml` reruns it by itself, up to 3 times: look again in a minute.
   - A flake, or a runner-less cancel nothing reran: `gh run rerun <RUN> -R OWNER/REPO --failed` (denied in a background
     session: hand the user the command with `hand_command`), then
     end the turn: on a PR the watcher wakes you if it fails again (a draft: wait for green, as below). A flake seen a second time is a bug: file it as a
     feedback case (`feedback add bugfixes …`, the section and the failing line) rather than rerunning again.
   - Yours: reproduce with only that section (`bash <suite>.test.sh SECTION`), fix, commit, `git fetch -q origin &&
     git rebase origin/main`, then `git push --force-with-lease --force-if-includes origin <branch>` alone, and end
     the turn: the watcher wakes you if a check goes red. Your PR is still a draft: nothing wakes you on green, so go
     back to LANDING.md step 2's wait for green instead.
5. Say in your report which it was and the line that showed it (the FAIL line, or the earlier run that failed the
   same way).
